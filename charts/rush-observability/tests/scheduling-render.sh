#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$chart_dir/tests/fixtures/scheduling-values.yaml"

query_api="$(helm template scheduling "$chart_dir" \
  --show-only templates/query-api-deployment.yaml -f "$fixture")"
for expected in \
  'nodegroup: query-api' \
  'topology-zone: west' \
  'key: rush-apps' \
  'nodeAffinity:' \
  'topologySpreadConstraints:'; do
  grep -Fq "$expected" <<<"$query_api" || {
    echo "query-api scheduling merge is missing: $expected" >&2
    exit 1
  }
done

frontend="$(helm template scheduling "$chart_dir" \
  --show-only templates/frontend-deployment.yaml -f "$fixture")"
grep -Fq 'nodegroup: frontend-only' <<<"$frontend" || {
  echo 'frontend scheduling override was not rendered' >&2
  exit 1
}
for inherited in 'topology-zone: west' 'key: rush-apps' 'nodeAffinity:' 'topologySpreadConstraints:'; do
  if grep -Fq "$inherited" <<<"$frontend"; then
    echo "inheritGlobalScheduling=false retained global value: $inherited" >&2
    exit 1
  fi
done

for workload_template in templates/anomaly-engine-deployment.yaml; do
  workload="$(helm template scheduling "$chart_dir" \
    --show-only "$workload_template" -f "$fixture")"
  grep -Fq 'nodegroup: rush-apps' <<<"$workload" || {
    echo "$workload_template did not inherit global scheduling" >&2
    exit 1
  }
done


echo 'workload scheduling Helm renders passed'
