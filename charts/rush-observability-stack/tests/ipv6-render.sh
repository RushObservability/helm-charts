#!/usr/bin/env bash
set -euo pipefail
chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
render_dir="$(mktemp -d)"
trap 'rm -rf "$render_dir"' EXIT
base=(--set rush.queryApi.integrations.sreAgent.enabled=true
  --set rush.queryApi.integrations.sreAgent.networkPolicy.allowExternalHttpsEgress=true)
vector=(--set collectors.mode=vector --set collectors.vector.mode=full-otel)
network=(--set global.networking.ipv6.enabled=true
  --set-json 'global.networking.dnsCidrs=["fd00:100::a/128"]')
helm template net "$chart_dir" "${base[@]}" > "$render_dir/off-hybrid.yaml"
helm template net "$chart_dir" "${base[@]}" "${vector[@]}" > "$render_dir/off-vector.yaml"
helm template net "$chart_dir" "${base[@]}" --set global.networking=null > "$render_dir/off-reused.yaml"
helm template net "$chart_dir" "${base[@]}" "${network[@]}" > "$render_dir/ipv6-hybrid.yaml"
helm template net "$chart_dir" "${base[@]}" "${vector[@]}" "${network[@]}" > "$render_dir/ipv6-vector.yaml"
python3 - "$render_dir" <<'PY'
import pathlib
import sys
import yaml

root = pathlib.Path(sys.argv[1])
ANY4 = {'ipBlock': {'cidr': '0.0.0.0/0'}}
ANY6 = {'ipBlock': {'cidr': '::/0'}}
DNS = {'ipBlock': {'cidr': 'fd00:100::a/128'}}

for path in sorted(root.glob('*.yaml')):
    ipv6 = path.stem.startswith('ipv6')
    docs = [doc for doc in yaml.safe_load_all(path.read_text()) if doc]

    def find(kind, name):
        return next(doc for doc in docs if doc['kind'] == kind and doc['metadata']['name'] == name)

    # One global value reaches the stack, the core chart, and metrics-agent.
    host = '[::]' if ipv6 else '0.0.0.0'
    vector = yaml.safe_load(find('ConfigMap', 'net-vector')['data']['vector.yaml'])
    assert vector['api']['address'] == f'{host}:8686'
    if path.stem.endswith('vector'):
        assert vector['sources']['otlp']['grpc']['address'] == f'{host}:4317'
        assert vector['sources']['otlp']['http']['address'] == f'{host}:4318'
    nginx = find('ConfigMap', 'net-frontend-nginx')['data']['default.conf.template']
    assert ('listen [::]:8080;' in nginx) == ipv6
    agent = find('Deployment', 'net-metrics-agent')['spec']['template']['spec']['containers'][0]
    assert f"--http-address={'[::]' if ipv6 else ''}:7070" in agent['args']
    assert {'name': 'METRICS_AGENT_UI_ADDRESS', 'value': f'{host}:7070'} in agent['env']

    rules = [rule for doc in docs if doc['kind'] == 'NetworkPolicy'
             for rule in doc['spec'].get('egress', [])]
    external = [rule['to'] for rule in rules if ANY4 in rule['to']]
    resolver = [rule['to'] for rule in rules if {'protocol': 'UDP', 'port': 53} in rule['ports']]
    # SRE agent and Vector; then query-api, frontend, ClickHouse, SRE agent, and collectors.
    assert len(external) == 2, (path.name, len(external))
    assert len(resolver) == (5 if path.stem.endswith('vector') else 6), (path.name, len(resolver))
    assert all((ANY6 in peers) == ipv6 for peers in external)
    assert all((DNS in peers) == ipv6 for peers in resolver)
PY
echo 'one IPv6 switch configures the stack, core, and metrics-agent charts'
