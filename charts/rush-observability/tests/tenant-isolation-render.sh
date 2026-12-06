#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_render() {
  local rendered="$1"
  local pattern="$2"
  local description="$3"
  if ! grep -Fq "$pattern" <<<"$rendered"; then
    echo "missing ${description}: ${pattern}" >&2
    return 1
  fi
}

operator="$(helm template tenant-policy "$chart_dir")"
assert_render "$operator" '<custom_settings_prefixes>rush_</custom_settings_prefixes>' 'operator custom setting'
assert_render "$operator" 'rushquery/grants/query:' 'operator read-only principal'
assert_render "$operator" 'GRANT SELECT ON observability.logs' 'operator telemetry grant'
assert_render "$operator" 'name: CLICKHOUSE_READ_USER' 'query-api read identity'
assert_render "$operator" 'path: /readyz' 'fail-closed readiness endpoint'

# The Altinity operator names the CHI service clickhouse-<CHI name>; query-api must use it.
chi_name="$(awk '/^kind: ClickHouseInstallation/{f=1} f&&/^  name:/{print $2; exit}' <<<"$operator" | tr -d '"')"
[[ -n "$chi_name" ]] || { echo 'operator render has no ClickHouseInstallation' >&2; exit 1; }
assert_render "$operator" "value: \"https://clickhouse-${chi_name}:8443\"" 'operator ClickHouse service URL'

standalone="$(helm template tenant-policy "$chart_dir" \
  --set clickhouse.enabled=false \
  --set clickhouse.mode=standalone)"
assert_render "$standalone" '<custom_settings_prefixes>rush_</custom_settings_prefixes>' 'standalone custom setting'
assert_render "$standalone" '<rushquery>' 'standalone read-only principal'
assert_render "$standalone" 'RUSH_CLICKHOUSE_READ_PASSWORD' 'standalone read credential injection'

# query-api verifies every row-policy table, including the views' .inner_id.* backing
# tables, by reading it as rushquery, so each one needs a SELECT grant in both modes.
for rendered_mode in operator standalone; do
  rendered="${!rendered_mode}"
  for table in logs spans spans_by_trace services profile_samples signal_query_stats '`.inner_id.`*'; do
    assert_render "$rendered" "GRANT SELECT ON observability.${table}" "${rendered_mode} rushquery grant"
  done
  # The read identity must never reach configuration or audit data.
  if grep -Eq 'GRANT SELECT ON observability\.(\*|config_|audit_events)' <<<"$rendered"; then
    echo "${rendered_mode} rushquery grant reaches config or audit tables" >&2
    exit 1
  fi
done

external="$(helm template tenant-policy "$chart_dir" \
  --set clickhouse.enabled=false \
  --set clickhouse.mode=external \
  --set queryApi.networkPolicy.allowExternalClickHouseEgress=true \
  --set clickhouse.external.url=https://clickhouse.example:8443 \
  --set clickhouse.external.credentialsSecret=clickhouse-writer \
  --set clickhouse.external.readCredentialsSecret=clickhouse-reader)"
assert_render "$external" 'name: clickhouse-reader' 'external read credential Secret'

# Clients get only the CA, never the server key.
python3 - "$chart_dir" <<'TEST'
import base64
from pathlib import Path
import subprocess
import sys
import tempfile

import yaml

chart = sys.argv[1]

def render(*overrides):
    output = subprocess.check_output(
        ["helm", "template", "tls-test", chart, *overrides], text=True
    )
    return [doc for doc in yaml.safe_load_all(output) if doc]

def pod(docs, name):
    return next(
        doc["spec"]["template"]["spec"] for doc in docs
        if doc["kind"] == "Deployment" and doc["metadata"]["name"] == name
    )

def secrets(docs):
    return {doc["metadata"]["name"]: doc for doc in docs if doc["kind"] == "Secret"}

standalone = ("--set", "clickhouse.mode=standalone,clickhouse.enabled=false")
docs = render(*standalone, "--set", "anomalyEngine.enabled=true")
tls = secrets(docs)["rushobs-clickhouse-tls"]["data"]
with tempfile.TemporaryDirectory() as directory:
    ca = Path(directory) / "ca.crt"
    crt = Path(directory) / "tls.crt"
    ca.write_bytes(base64.b64decode(tls["ca.crt"]))
    crt.write_bytes(base64.b64decode(tls["tls.crt"]))
    subprocess.run(["openssl", "verify", "-CAfile", str(ca), "-verify_hostname",
                    "clickhouse-tls-test-clickhouse", str(crt)], check=True, capture_output=True)
for name in ("tls-test-query-api", "tls-test-anomaly-engine"):
    spec = pod(docs, name)
    volume = next(v["secret"] for v in spec["volumes"] if v["name"] == "clickhouse-ca")
    assert volume["secretName"] == "rushobs-clickhouse-tls"
    assert volume["items"] == [{"key": "ca.crt", "path": "ca.crt"}]
    env = {item["name"]: item.get("value") for item in spec["containers"][0]["env"]}
    assert env["CLICKHOUSE_URL"] == "https://clickhouse-tls-test-clickhouse:8443"
    assert env["CLICKHOUSE_CA_FILE"] == "/etc/rush-clickhouse-ca/ca.crt"

docs = render(*standalone, "--set", "clickhouse.tls.generateCertificate=false")
assert "rushobs-clickhouse-tls" not in secrets(docs)
assert any(v.get("secret", {}).get("secretName") == "rushobs-clickhouse-tls"
           for v in pod(docs, "tls-test-query-api")["volumes"])

docs = render(*standalone, "--set", "clickhouse.tls.enabled=false")
assert "rushobs-clickhouse-tls" not in secrets(docs)
spec = pod(docs, "tls-test-query-api")
env = {item["name"]: item.get("value") for item in spec["containers"][0]["env"]}
assert env["CLICKHOUSE_URL"] == "http://clickhouse-tls-test-clickhouse:8123"
assert "CLICKHOUSE_CA_FILE" not in env

docs = render(
    "--set", "clickhouse.mode=external,clickhouse.enabled=false",
    "--set", "clickhouse.external.url=https://external.example:8443",
    "--set", "clickhouse.external.credentialsSecret=writer,clickhouse.external.readCredentialsSecret=reader",
    "--set", "clickhouse.external.caSecret=external-ca",
    "--set", "queryApi.networkPolicy.allowExternalClickHouseEgress=true",
)
assert "rushobs-clickhouse-tls" not in secrets(docs)
assert any(v.get("secret", {}).get("secretName") == "external-ca"
           for v in pod(docs, "tls-test-query-api")["volumes"])
TEST

echo 'tenant-isolation Helm renders passed'
