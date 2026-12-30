#!/usr/bin/env bash
set -euo pipefail
chart="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
args=(--set rush.queryApi.integrations.sreAgent.enabled=true
      --set rush.queryApi.config.runtime.environment=production
      --set rush.queryApi.config.runtime.baseUrl=https://rush.example.org
      --set rush.clickhouse.mode=operator --set rush.clickhouse.enabled=true
      --set rush.clickhouse.keeper.enabled=true --set rush.clickhouse.tls.enabled=true)
reject() {
  if helm template transport "$chart" "${args[@]}" "$@" >/dev/null 2>&1; then
    echo "accepted an insecure production configuration" >&2
    exit 1
  fi
}
reject
args+=(--set rush.queryApi.integrations.sreAgent.url=https://agent.example.org)
reject
reject --set rush.queryApi.integrations.sreAgent.queryApiUrl=http://api.example.org
args+=(--set rush.queryApi.integrations.sreAgent.queryApiUrl=https://api.example.org)
reject --set rush.clickhouse.tls.enabled=false
rendered="$(helm template transport "$chart" "${args[@]}")"
grep -A1 'name: SRE_AGENT_URL' <<<"$rendered" | grep -Fq 'value: "https://agent.example.org"'
grep -A1 'name: QUERY_API_URL' <<<"$rendered" | grep -Fq 'value: "https://api.example.org"'

# TLS in the agent pod.
agent=rush.queryApi.integrations.sreAgent
reject_with() {
  local message="$1" output
  shift
  if output="$(helm template transport "$chart" "$@" 2>&1 >/dev/null)"; then
    echo "accepted a configuration that must fail with: $message" >&2
    exit 1
  fi
  grep -Fq "$message" <<<"$output" || {
    echo "expected '$message', got: $output" >&2
    exit 1
  }
}
tls=("${args[@]}" --set "$agent.url=" --set "$agent.tls.enabled=true")
issuer=(--set "$agent.tls.certManager.issuerRef.name=private-ca")
github=(--set "$agent.githubApp.enabled=true" --set "$agent.githubApp.appId=1"
  --set "$agent.githubApp.privateKeySecret.name=github")
extra=(--set-json "$agent.extraVolumes=[{\"name\":\"extra\",\"emptyDir\":{}}]"
  --set-json "$agent.extraVolumeMounts=[{\"name\":\"extra\",\"mountPath\":\"/extra\"}]")
render_dir="$(mktemp -d)"
trap 'rm -rf "$render_dir"' EXIT
render() { helm template transport "$chart" -n obs "${@:2}" > "$render_dir/$1.yaml"; }
render plain "${args[@]}"
render plain-github-extra "${args[@]}" "${github[@]}" "${extra[@]}"
render plain-extra "${args[@]}" "${extra[@]}"
render tls-issuer "${tls[@]}" "${issuer[@]}"
render tls-issuer-github-extra "${tls[@]}" "${issuer[@]}" "${github[@]}" "${extra[@]}"
render tls-existing-extra "${tls[@]}" "${extra[@]}" --set "$agent.tls.existingSecret=agent-cert"
render tls-names "${tls[@]}" "${issuer[@]}" --set "$agent.tls.certManager.issuerRef.kind=ClusterIssuer" \
  --set "$agent.url=https://agent.example.org" --set "$agent.tls.certManager.dnsNames={agent.example.org}" \
  --set "$agent.tls.certManager.duration=2160h" --set "$agent.tls.certManager.renewBefore=720h"
python3 - "$render_dir" <<'PY'
import pathlib
import sys
import yaml

directory = '/var/run/rush-sre-agent-tls'
for path in sorted(pathlib.Path(sys.argv[1]).glob('*.yaml')):
    options = path.stem.split('-')
    tls = options[0] == 'tls'
    docs = [doc for doc in yaml.safe_load_all(path.read_text()) if doc]

    def find(kind, name):
        return next(doc for doc in docs if doc['kind'] == kind and doc['metadata']['name'] == name)

    pod = find('Deployment', 'transport-sre-agent')['spec']['template']['spec']
    container = pod['containers'][0]
    env = {entry['name']: entry.get('value') for entry in container['env']}
    assert env.get('SRE_AGENT_TLS_CERT_FILE') == (f'{directory}/tls.crt' if tls else None)
    assert env.get('SRE_AGENT_TLS_KEY_FILE') == (f'{directory}/tls.key' if tls else None)
    for probe in ('startupProbe', 'readinessProbe', 'livenessProbe'):
        assert container[probe]['httpGet']['scheme'] == ('HTTPS' if tls else 'HTTP')

    expected = (['github-app-private-key', 'repository-cache'] if 'github' in options else []) \
        + (['tls'] if tls else []) + (['extra'] if 'extra' in options else [])
    assert [volume['name'] for volume in pod.get('volumes', [])] == expected, path.name
    assert [mount['name'] for mount in container.get('volumeMounts', [])] == expected, path.name
    secret = 'agent-cert' if 'existing' in options else 'transport-sre-agent-tls'
    if tls:
        volume = next(volume['secret'] for volume in pod['volumes'] if volume['name'] == 'tls')
        assert volume == {'secretName': secret, 'defaultMode': 0o440, 'items': [
            {'key': 'tls.crt', 'path': 'tls.crt'}, {'key': 'tls.key', 'path': 'tls.key'}]}
        mount = next(mount for mount in container['volumeMounts'] if mount['name'] == 'tls')
        assert mount == {'name': 'tls', 'mountPath': directory, 'readOnly': True}

    port = find('Service', 'transport-sre-agent')['spec']['ports'][0]
    assert port['name'] == 'http' and port.get('appProtocol') == ('https' if tls else None)

    api = find('Deployment', 'transport-query-api')['spec']['template']['spec']
    api_env = {entry['name']: entry.get('value') for entry in api['containers'][0]['env']}
    named = not tls or 'names' in options
    assert api_env['SRE_AGENT_URL'] == (
        'https://agent.example.org' if named else 'https://transport-sre-agent.obs.svc:8081')
    # Only the agent pod may mount the agent key.
    for doc in docs:
        if doc['kind'] in ('Deployment', 'StatefulSet', 'DaemonSet') and doc['metadata']['name'] != 'transport-sre-agent':
            assert secret not in yaml.safe_dump(doc), doc['metadata']['name']

    certificates = [doc for doc in docs if doc['kind'] == 'Certificate']
    if not tls or 'existing' in options:
        assert not certificates, path.name
        continue
    assert len(certificates) == 1
    spec = certificates[0]['spec']
    assert certificates[0]['apiVersion'] == 'cert-manager.io/v1'
    assert spec['secretName'] == secret
    assert spec['privateKey'] == {'rotationPolicy': 'Always'}
    assert spec['usages'] == ['digital signature', 'key encipherment', 'server auth']
    assert spec['issuerRef'] == {'name': 'private-ca', 'group': 'cert-manager.io',
                                 'kind': 'ClusterIssuer' if 'names' in options else 'Issuer'}
    assert spec['dnsNames'] == (['agent.example.org'] if 'names' in options else ['transport-sre-agent.obs.svc'])
    assert (spec.get('duration'), spec.get('renewBefore')) == (('2160h', '720h') if 'names' in options else (None, None))
PY
helm template transport "$chart" --set "$agent.enabled=true" --set "$agent.tls=null" >/dev/null
# --reuse-values keeps the values of a release that had no tls block.
reused="$render_dir/reused"
cp -R "$chart" "$reused"
python3 - "$reused/values.yaml" <<'PY'
import pathlib
import sys
import yaml

path = pathlib.Path(sys.argv[1])
values = yaml.safe_load(path.read_text())
del values['rush']['queryApi']['integrations']['sreAgent']['tls']
path.write_text(yaml.safe_dump(values))
PY
helm template transport "$reused" "${tls[@]}" --set "$agent.tls.existingSecret=agent-cert" >/dev/null
certificate="$(helm template transport "$reused" "${tls[@]}" "${issuer[@]}" \
  --show-only templates/sre-agent-certificate.yaml)"
grep -Fq 'kind: "Issuer"' <<<"$certificate"
grep -Fq 'group: "cert-manager.io"' <<<"$certificate"
reject_with 'requires tls.existingSecret or tls.certManager.issuerRef.name' "${tls[@]}"
reject_with 'set only one of' "${tls[@]}" "${issuer[@]}" --set "$agent.tls.existingSecret=agent-cert"
reject_with 'dnsNames must contain transport-sre-agent.default.svc' "${tls[@]}" "${issuer[@]}" \
  --set "$agent.tls.certManager.dnsNames={agent.example.org}"
reject_with 'remove it from sreAgent.env' "${tls[@]}" "${issuer[@]}" --set "$agent.env.SRE_AGENT_TLS_KEY_FILE=/key"
reject_with 'requires SRE agent 0.2.6 or newer' "${tls[@]}" "${issuer[@]}" --set "$agent.image.tag=0.2.5"
reject_with 'existingSecrets' "${tls[@]}" --set "$agent.tls.existingSecrets=agent-cert"
echo 'SRE production transport checks passed'
