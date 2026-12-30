#!/usr/bin/env bash
set -euo pipefail
chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Print the --http-address value and the UI address.
addresses() {
  helm template agent "$chart_dir" --show-only templates/deployment.yaml "$@" | python3 -c '
import sys
import yaml
container = yaml.safe_load(sys.stdin)["spec"]["template"]["spec"]["containers"][0]
http = next(arg.split("=", 1)[1] for arg in container["args"] if arg.startswith("--http-address="))
ui = next(entry["value"] for entry in container["env"] if entry["name"] == "METRICS_AGENT_UI_ADDRESS")
print(http, ui)'
}
expect() {
  local expected="$1" actual
  shift
  actual="$(addresses "$@")"
  [[ "$actual" == "$expected" ]] || {
    echo "metrics-agent listens on '$actual', expected '$expected'" >&2
    exit 1
  }
}
ipv6=(--set global.networking.ipv6.enabled=true)
expect ':7070 0.0.0.0:7070'
expect ':7070 0.0.0.0:7070' --set global.networking=null
expect '[::]:7070 [::]:7070' "${ipv6[@]}"
expect '[::]:7171 [::]:7171' "${ipv6[@]}" --set ui.port=7171
expect '[::]:7070 [::1]:7272' "${ipv6[@]}" --set 'ui.address=[::1]:7272'
if helm template agent "$chart_dir" --set global.networking.ipv6.enabled=maybe >/dev/null 2>&1; then
  echo 'metrics-agent accepted an invalid IPv6 switch' >&2
  exit 1
fi
echo 'metrics-agent listener addresses render correctly'
