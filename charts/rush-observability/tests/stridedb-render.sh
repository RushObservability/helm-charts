#!/usr/bin/env bash
set -euo pipefail
chart="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rendered="$(helm template storage "$chart" --set stridedb.mode=external --set stridedb.url=https://storage.example.test --set stridedb.existingSecret=storage-tokens \
  --set anomalyEngine.enabled=true --set anomalyEngine.networkPolicy.allowExternalHttpsEgress=true --set queryApi.drainWorker.enabled=true --set queryApi.config.ingest.buffer.backend=object_store \
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush --set queryApi.networkPolicy.allowExternalHttpsEgress=true)"
if grep -qiE 'clickhouse|keepermap|RUSH_BUFFER_S3_(ACCESS|SECRET)_KEY' <<<"$rendered"; then
  echo 'Unexpected database or static credentials in keyless S3 deployment' >&2
  exit 1
fi
for env in STRIDEDB_URL STRIDEDB_CONTROL_TOKEN STRIDEDB_MAINTENANCE_TOKEN; do
  test "$(grep -c "name: $env" <<<"$rendered")" = 3
done
test "$(grep -c 'name: "storage-tokens"' <<<"$rendered")" = 6
grep -Fq 'cidr: 169.254.170.23/32' <<<"$rendered"
grep -Fq 'value: "https://storage.example.test"' <<<"$rendered"

RUSH_CHART="$chart" "${RUSH_TEST_PYTHON:-python3}" - <<'PY'
import os
from pathlib import Path
import subprocess

import yaml

core = Path(os.environ['RUSH_CHART'])
stack = core.parent / 'rush-observability-stack'

def render(chart, values):
    command = ['helm', 'template', 'blue', str(chart), '--namespace', 'observability']
    for name, value in values.items():
        command.extend(['--set', ('rush.' if chart == stack else '') + name + '=' + value])
    result = subprocess.check_output(command, text=True)
    for old in ('clickhouse', 'altinity', 'keepermap'):
        assert old not in result.lower()
    return {(d['kind'], d['metadata']['name']): d for d in yaml.safe_load_all(result) if d}

def env(pod):
    return {e['name']: e for e in pod['containers'][0]['env']}

storage = 'blue-stridedb'
clients = ('query-api', 'query-api-drain-worker', 'anomaly-engine')
for chart in (core, stack):
    docs = render(chart, {
        'queryApi.config.ingest.buffer.backend': 'object_store',
        'queryApi.config.ingest.buffer.objectStore.bucket': 'ingest',
        'queryApi.drainWorker.enabled': 'true',
        'queryApi.networkPolicy.allowExternalHttpsEgress': 'true',
        'anomalyEngine.enabled': 'true',
        'stridedb.existingSecret': 'storage-access',
        'stridedb.controlTokenKey': 'write-control',
        'stridedb.maintenanceTokenKey': 'lifecycle',
        'stridedb.persistence.size': '500Gi',
        'stridedb.persistence.storageClass': 'gp3',
        'stridedb.scheduling.nodeSelector.pool': 'database',
        'stridedb.serviceAccount.name': 'cold-store',
        'stridedb.offload.destination': 's3://test/blue/segments',
        'stridedb.offload.region': 'us-west-2',
    })
    db = docs['StatefulSet', storage]['spec']
    svc = docs['Service', storage]['spec']
    policy = docs['NetworkPolicy', storage]['spec']
    assert db['serviceName'] == storage and db['replicas'] == 1
    assert svc['clusterIP'] == 'None' and svc['ports'][0]['port'] == 9428
    assert svc['selector'] == db['selector']['matchLabels'] == policy['podSelector']['matchLabels']
    assert set(svc['selector'].items()) <= set(db['template']['metadata']['labels'].items())
    allowed = [p['podSelector']['matchLabels'] for p in policy['ingress'][0]['from']]
    assert len(allowed) == len(clients)
    assert policy['ingress'][0]['ports'] == [{'protocol': 'TCP', 'port': 9428}]
    assert db['volumeClaimTemplates'][0]['spec'] == {
        'accessModes': ['ReadWriteOnce'], 'storageClassName': 'gp3',
        'resources': {'requests': {'storage': '500Gi'}}}
    pod = db['template']['spec']
    assert pod['serviceAccountName'] == 'cold-store' and not pod['automountServiceAccountToken']
    assert pod['nodeSelector'] == {'pool': 'database'}
    container = pod['containers'][0]
    assert container['securityContext']['readOnlyRootFilesystem']
    assert {'name': 'data', 'mountPath': '/data'} in container['volumeMounts']
    for probe in ('startupProbe', 'readinessProbe', 'livenessProbe'):
        assert container[probe]['httpGet'] == {'path': '/health', 'port': 'http'}
    settings = env(pod)
    for key, value in {
        'STRIDEDB_LISTEN': '0.0.0.0:9428', 'STRIDEDB_DATA': '/data/stridedb',
        'STRIDEDB_TENANT_BLOCKS': 'true', 'STRIDEDB_RETRY_RECEIPTS': 'true',
        'OFFLOAD_DESTINATION': 's3://test/blue/segments', 'OFFLOAD_AFTER': '14d',
        'OFFLOAD_INDEXES': 'true', 'AWS_REGION': 'us-west-2',
    }.items():
        assert settings[key]['value'] == value
    for key, name in [('STRIDEDB_CONTROL_TOKEN', 'write-control'), ('STRIDEDB_MAINTENANCE_TOKEN', 'lifecycle')]:
        assert settings[key]['valueFrom']['secretKeyRef'] == {'name': 'storage-access', 'key': name}
    for client in clients:
        workload = docs['Deployment', 'blue-' + client]['spec']
        assert workload['selector']['matchLabels'] in allowed
        config = env(workload['template']['spec'])
        assert config['STRIDEDB_URL']['value'] == 'http://blue-stridedb:9428'
        for key in ('STRIDEDB_CONTROL_TOKEN', 'STRIDEDB_MAINTENANCE_TOKEN', 'STRIDEDB_RETRY_RECEIPTS'):
            assert config[key] == settings[key]
        rules = docs['NetworkPolicy', 'blue-' + client]['spec']['egress']
        assert any(r.get('to') == [{'podSelector': policy['podSelector']}] and
                   r['ports'] == [{'protocol': 'TCP', 'port': 9428}] for r in rules)
    for (kind, name), obj in docs.items():
        if kind in ('DaemonSet', 'Deployment', 'StatefulSet') and name not in [storage, *('blue-' + c for c in clients)]:
            assert 'storage-access' not in str(obj)
    reused = render(chart, {'stridedb.persistence.existingClaim': 'restored'})
    db = reused['StatefulSet', storage]['spec']
    assert 'volumeClaimTemplates' not in db
    pod = db['template']['spec']
    assert {'name': 'data', 'persistentVolumeClaim': {'claimName': 'restored'}} in pod['volumes']
    assert 'OFFLOAD_DESTINATION' not in env(pod)
    external = render(chart, {'stridedb.mode': 'external', 'stridedb.url': 'https://storage.example.test',
                              'queryApi.networkPolicy.allowExternalHttpsEgress': 'true'})
    assert all(name != storage for kind, name in external)
    assert env(external['Deployment', 'blue-query-api']['spec']['template']['spec'])['STRIDEDB_URL']['value'] == 'https://storage.example.test'
print('Standalone and external StrideDB, client access, persistent storage and S3 renders passed')
PY
