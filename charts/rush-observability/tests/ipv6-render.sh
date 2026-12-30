#!/usr/bin/env bash
set -euo pipefail
chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
render_dir="$(mktemp -d)"
trap 'rm -rf "$render_dir"' EXIT

# Enable every workload and every external egress option.
all=(--set queryApi.workloadKind=StatefulSet --set queryApi.replicas=3
  --set queryApi.config.ingest.buffer.backend=object_store
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer
  --set queryApi.drainWorker.enabled=true --set anomalyEngine.enabled=true
  --set queryApi.networkPolicy.allowExternalHttpsEgress=true
  --set queryApi.networkPolicy.allowExternalClickHouseEgress=true
  --set queryApi.networkPolicy.allowSmtpEgress=true
  --set anomalyEngine.networkPolicy.allowExternalHttpsEgress=true
  --set anomalyEngine.networkPolicy.allowSmtpEgress=true
  --set clickhouse.mode=external --set clickhouse.enabled=false
  --set clickhouse.external.url=https://clickhouse.example.test:8443
  --set clickhouse.external.credentialsSecret=writer
  --set clickhouse.external.readCredentialsSecret=reader)
standalone=(--set clickhouse.mode=standalone --set clickhouse.enabled=false
  --set clickhouseStandalone.networkPolicy.allowExternalHttpsEgress=true)
ipv6=(--set global.networking.ipv6.enabled=true --set frontend.containerPort=8088)
dns=(--set-json 'global.networking.dnsCidrs=["fd00:100::a/128","172.20.0.10/32"]')

helm template net "$chart_dir" "${all[@]}" > "$render_dir/off-all.yaml"
helm template net "$chart_dir" "${standalone[@]}" > "$render_dir/off-standalone.yaml"
helm template net "$chart_dir" "${all[@]}" "${ipv6[@]}" > "$render_dir/ipv6-all.yaml"
helm template net "$chart_dir" "${standalone[@]}" "${ipv6[@]}" > "$render_dir/ipv6-standalone.yaml"
helm template net "$chart_dir" "${all[@]}" "${dns[@]}" > "$render_dir/dns-all.yaml"
helm template net "$chart_dir" "${standalone[@]}" "${dns[@]}" > "$render_dir/dns-standalone.yaml"
# Releases that upgrade with --reuse-values do not have the new values.
helm template net "$chart_dir" --set global.networking=null > "$render_dir/off-reused.yaml"

python3 - "$render_dir" <<'PY'
import pathlib
import sys
import yaml

root = pathlib.Path(sys.argv[1])
ANY4 = {'ipBlock': {'cidr': '0.0.0.0/0'}}
ANY6 = {'ipBlock': {'cidr': '::/0'}}
KUBE_DNS = {'namespaceSelector': {'matchLabels': {'kubernetes.io/metadata.name': 'kube-system'}}}
CIDRS = [{'ipBlock': {'cidr': 'fd00:100::a/128'}}, {'ipBlock': {'cidr': '172.20.0.10/32'}}]
# Count the rules, so that a new policy without these peers fails here.
EXPECTED = {'all': (8, 3 + 1), 'standalone': (1, 3)}

for path in sorted(root.glob('*.yaml')):
    mode, case = path.stem.split('-', 1)
    docs = [doc for doc in yaml.safe_load_all(path.read_text()) if doc]
    rules = [rule for doc in docs if doc['kind'] == 'NetworkPolicy'
             for rule in doc['spec'].get('egress', [])]
    external = [rule['to'] for rule in rules if ANY4 in rule['to']]
    resolver = [rule['to'] for rule in rules if {'protocol': 'UDP', 'port': 53} in rule['ports']]
    if case in EXPECTED:
        assert (len(external), len(resolver)) == EXPECTED[case], (path.name, len(external), len(resolver))
    for peers in external:
        assert peers == ([ANY4, ANY6] if mode == 'ipv6' else [ANY4]), (path.name, peers)
    for peers in resolver:
        assert peers == [KUBE_DNS] + (CIDRS if mode == 'dns' else []), (path.name, peers)
    nginx = next(doc for doc in docs if doc['kind'] == 'ConfigMap' and doc['metadata']['name'] == 'net-frontend-nginx')
    listeners = [line.strip() for line in nginx['data']['default.conf.template'].splitlines()
                 if line.strip().startswith('listen ')]
    assert listeners == (['listen 8088;', 'listen [::]:8088;'] if mode == 'ipv6' else ['listen 8080;']), listeners
PY

assert_rejected() {
  if helm template net "$chart_dir" "$@" >/dev/null 2>&1; then
    echo "accepted an invalid network setting: $*" >&2
    exit 1
  fi
}
assert_rejected --set-json 'global.networking.dnsCidrs=["fd00:100::a"]'
assert_rejected --set-json 'global.networking.dnsCidrs=["dns.example.test/32"]'
assert_rejected --set global.networking.ipv6.enabled=maybe
assert_rejected --set global.networking.ipv6.enable=true
echo 'IPv6 listeners, external egress, and DNS peers render correctly'
