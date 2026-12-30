#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# query-api writes temporary files at runtime and exits with "Read-only file
# system" without a writable /tmp. Both workloads that run the binary keep a
# read-only root filesystem and get a size-limited emptyDir at /tmp instead.
assert_runtime_tmp() {
  local rendered="$1"
  local workload="$2"
  for expected in 'readOnlyRootFilesystem: true' 'mountPath: /tmp' 'name: runtime-tmp' 'sizeLimit: 256Mi'; do
    grep -Fq "$expected" <<<"$rendered" || {
      echo "${workload} render missing: ${expected}" >&2
      exit 1
    }
  done
}

query_api="$(helm template runtime "$chart_dir" --show-only templates/query-api-deployment.yaml)"
assert_runtime_tmp "$query_api" 'query-api'

worker="$(helm template runtime "$chart_dir" \
  --show-only templates/query-api-drain-worker-deployment.yaml \
  --set queryApi.workloadKind=StatefulSet \
  --set queryApi.replicas=3 \
  --set clickhouse.keeper.enabled=true \
  --set queryApi.config.ingest.buffer.backend=object_store \
  --set queryApi.networkPolicy.allowExternalHttpsEgress=true \
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer \
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer \
  --set queryApi.drainWorker.enabled=true)"
assert_runtime_tmp "$worker" 'query-api drain worker'

assert_rejected() {
  local message="$1" output
  shift
  if output="$(helm template runtime "$chart_dir" "$@" 2>&1 >/dev/null)"; then
    echo "accepted a configuration that must fail with: $message" >&2
    exit 1
  fi
  grep -Fq "$message" <<<"$output" || {
    echo "expected '$message', got: $output" >&2
    exit 1
  }
}

# Private LLM hosts.
allowlist() { helm template runtime "$chart_dir" --set-json "queryApi.config.llm.privateAllowlist=$1" "${@:2}"; }
rendered="$(allowlist '["llm.corp.internal","vllm.models.svc","gpu_1","xn--bcher-kva.corp","LLM.Corp.Internal."]' \
  --show-only templates/query-api-deployment.yaml)"
grep -A1 'name: RUSH_LLM_PRIVATE_ALLOWLIST' <<<"$rendered" \
  | grep -Fq 'value: "llm.corp.internal,vllm.models.svc,gpu_1,xn--bcher-kva.corp,LLM.Corp.Internal."'
for unset in '[]' 'null'; do
  if allowlist "$unset" | grep -Fq RUSH_LLM_PRIVATE_ALLOWLIST; then
    echo 'an empty LLM allowlist rendered a variable' >&2
    exit 1
  fi
done
for entry in 10.0.0.5 10.0.0.0/8 fd00::1 '[fd00::1]' llm.corp:8443 https://llm.corp '*.llm.corp' .llm.corp \
  llm..corp 'llm.corp;db.corp' "'llm.corp'" . '' ' a.b' 1 0x7f.1 'a.b,c.d'; do
  assert_rejected 'privateAllowlist[1] must be an exact hostname' \
    --set-json "queryApi.config.llm.privateAllowlist=[\"llm.corp.internal\",\"$entry\"]"
done
# A pasted URL can contain a credential, so the error must not repeat the entry.
if output="$(allowlist '["https://user:hunter2@llm.corp"]' 2>&1)" || grep -Fq hunter2 <<<"$output"; then
  echo 'the LLM allowlist accepted a URL or printed its credential' >&2
  exit 1
fi
assert_rejected 'requires Query API 0.1.21 or newer' \
  --set-json 'queryApi.config.llm.privateAllowlist=["llm.corp"]' --set queryApi.image.tag=0.1.20

# Private CA for Query API and the drain worker.
drain=(--set clickhouse.keeper.enabled=true
  --set queryApi.config.ingest.buffer.backend=object_store
  --set queryApi.networkPolicy.allowExternalHttpsEgress=true
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer
  --set queryApi.drainWorker.enabled=true --set anomalyEngine.enabled=true)
helm template runtime "$chart_dir" "${drain[@]}" --set queryApi.caBundle.configMapName=corp-ca | python3 -c '
import sys
import yaml
seen = 0
for doc in yaml.safe_load_all(sys.stdin):
    if not doc or doc["kind"] != "Deployment":
        continue
    component = doc["metadata"]["labels"].get("app.kubernetes.io/component")
    pod = doc["spec"]["template"]["spec"]
    container = pod["containers"][0]
    env = {entry["name"]: entry.get("value") for entry in container.get("env", [])}
    mounts = [m for m in container.get("volumeMounts", []) if m["name"] == "ca-bundle"]
    volumes = [v for v in pod.get("volumes", []) if v["name"] == "ca-bundle"]
    if component not in ("query-api", "query-api-drain-worker"):
        assert "SSL_CERT_DIR" not in env and not mounts and not volumes, component
        continue
    seen += 1
    assert env["SSL_CERT_DIR"] == "/etc/ssl/certs:/etc/rush-ca-bundle", component
    assert "SSL_CERT_FILE" not in env, component
    assert mounts == [{"name": "ca-bundle", "mountPath": "/etc/rush-ca-bundle", "readOnly": True}], component
    assert volumes == [{"name": "ca-bundle", "configMap": {"name": "corp-ca", "items": [{"key": "ca.crt", "path": "ca.crt"}]}}], component
assert seen == 2, seen
'
rendered="$(helm template runtime "$chart_dir" --set queryApi.caBundle.secretName=corp-ca \
  --set queryApi.caBundle.key=root.pem --show-only templates/query-api-deployment.yaml)"
grep -Fq 'secretName: "corp-ca"' <<<"$rendered"
grep -Fq 'key: "root.pem"' <<<"$rendered"
helm template runtime "$chart_dir" --set queryApi.caBundle=null >/dev/null
assert_rejected 'set only one of queryApi.caBundle' --set queryApi.caBundle.configMapName=a --set queryApi.caBundle.secretName=b
assert_rejected 'remove SSL_CERT_DIR' --set queryApi.caBundle.configMapName=a --set queryApi.config.runtime.extraEnv.SSL_CERT_DIR=/certs

echo 'query-api runtime renders passed'
