#!/usr/bin/env bash
set -euo pipefail
chart="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
args=(--set rush.queryApi.integrations.sreAgent.enabled=true
      --set rush.queryApi.config.runtime.environment=production
      --set rush.queryApi.config.runtime.baseUrl=https://rush.example.org
      --set rush.queryApi.networkPolicy.allowExternalHttpsEgress=true
      --set rush.stridedb.mode=external --set rush.stridedb.url=https://storage.example.org)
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
reject --set rush.stridedb.url=http://storage.example.org
rendered="$(helm template transport "$chart" "${args[@]}")"
grep -A1 'name: SRE_AGENT_URL' <<<"$rendered" | grep -Fq 'value: "https://agent.example.org"'
grep -A1 'name: QUERY_API_URL' <<<"$rendered" | grep -Fq 'value: "https://api.example.org"'
echo 'SRE production transport checks passed'
