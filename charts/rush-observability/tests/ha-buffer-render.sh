#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if helm template ha-buffer "$chart_dir" \
  --set queryApi.replicas=2 \
  --set clickhouse.keeper.enabled=true >/dev/null 2>&1; then
  echo 'multi-replica query-api accepted a pod-local disk buffer' >&2
  exit 1
fi

if helm template ha-buffer "$chart_dir" \
  --set queryApi.config.ingest.buffer.backend=object_store \
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer >/dev/null 2>&1; then
  echo 'object-store buffering accepted a missing credentials Secret' >&2
  exit 1
fi

if helm template ha-buffer "$chart_dir" \
  --set queryApi.drainWorker.enabled=true >/dev/null 2>&1; then
  echo 'the dedicated drain worker accepted a disk buffer' >&2
  exit 1
fi

rendered="$(helm template ha-buffer "$chart_dir" \
  --set queryApi.workloadKind=StatefulSet \
  --set queryApi.replicas=3 \
  --set clickhouse.keeper.enabled=true \
  --set queryApi.config.ingest.buffer.backend=object_store \
  --set queryApi.networkPolicy.allowExternalHttpsEgress=true \
  --set queryApi.config.ingest.buffer.objectStore.endpoint=https://s3.example.test \
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer \
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer \
  --set queryApi.drainWorker.enabled=true)"

for expected in \
  'name: ha-buffer-query-api-drain-worker' \
  'name: RUSH_DRAIN_WORKER_ONLY' \
  'value: "object_store"' \
  'name: rush-buffer' \
  'value: "2147483648"'; do
  grep -Fq "$expected" <<<"$rendered" || {
    echo "HA buffer render missing: $expected" >&2
    exit 1
  }
done

worker="$(helm template ha-buffer "$chart_dir" \
  --set queryApi.workloadKind=StatefulSet \
  --show-only templates/query-api-drain-worker-deployment.yaml \
  --set queryApi.replicas=3 \
  --set clickhouse.keeper.enabled=true \
  --set queryApi.config.ingest.buffer.backend=object_store \
  --set queryApi.networkPolicy.allowExternalHttpsEgress=true \
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer \
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer \
  --set queryApi.drainWorker.enabled=true)"
for expected in 'replicas: 1' 'type: Recreate' 'value: "true"'; do
  grep -Fq "$expected" <<<"$worker" || {
    echo "drain worker contract missing: $expected" >&2
    exit 1
  }
done

api="$(helm template ha-buffer "$chart_dir" \
  --set queryApi.workloadKind=StatefulSet \
  --show-only templates/query-api-deployment.yaml \
  --set queryApi.replicas=3 \
  --set clickhouse.keeper.enabled=true \
  --set queryApi.config.ingest.buffer.backend=object_store \
  --set queryApi.networkPolicy.allowExternalHttpsEgress=true \
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer \
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer \
  --set queryApi.drainWorker.enabled=true)"
grep -Fq 'name: RUSH_RUN_REPLAYER' <<<"$api"
grep -Fq 'value: "false"' <<<"$api"
if grep -Fq 'name: RUSH_DRAIN_WORKER_ONLY' <<<"$api"; then
  echo 'API pods were incorrectly rendered as drain-only workers' >&2
  exit 1
fi

# Role mode uses the AWS credential chain. query-api selects it only when both
# key variables are absent, so an empty value is not sufficient.
role=(--set queryApi.workloadKind=StatefulSet
  --set queryApi.replicas=3
  --set clickhouse.keeper.enabled=true
  --set queryApi.config.ingest.buffer.backend=object_store
  --set queryApi.networkPolicy.allowExternalHttpsEgress=true
  --set queryApi.config.ingest.buffer.objectStore.bucket=rush-buffer
  --set queryApi.config.ingest.buffer.objectStore.credentialsMode=role
  --set queryApi.drainWorker.enabled=true)
worker_account=(--set queryApi.drainWorker.serviceAccount.create=true)

assert_rejected() {
  local message="$1" output
  shift
  if output="$(helm template ha-buffer "$chart_dir" "$@" 2>&1 >/dev/null)"; then
    echo "accepted a configuration that must fail with: $message" >&2
    exit 1
  fi
  grep -Fq "$message" <<<"$output" || {
    echo "expected '$message', got: $output" >&2
    exit 1
  }
}

for template in query-api-deployment query-api-drain-worker-deployment; do
  workload="$(helm template ha-buffer "$chart_dir" "${role[@]}" "${worker_account[@]}" \
    --show-only "templates/$template.yaml")"
  grep -Fq 'name: RUSH_BUFFER_S3_BUCKET' <<<"$workload"
  if grep -Eq 'RUSH_BUFFER_S3_(ACCESS|SECRET)_KEY' <<<"$workload"; then
    echo "$template sets static S3 keys in role mode" >&2
    exit 1
  fi
done
grep -Fq 'serviceAccountName: ha-buffer-query-api-drain-worker' <<<"$workload"

# query-api stops at startup when the endpoint variable is set but empty. Both
# credential modes must omit it for AWS S3 and keep it for another S3 service.
secret=("${role[@]}" --set queryApi.config.ingest.buffer.objectStore.credentialsMode=secret
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer)
for template in query-api-deployment query-api-drain-worker-deployment; do
  for mode in role secret; do
    if [[ $mode == role ]]; then args=("${role[@]}"); else args=("${secret[@]}"); fi
    args+=("${worker_account[@]}" --show-only "templates/$template.yaml")
    workload="$(helm template ha-buffer "$chart_dir" "${args[@]}")"
    if grep -Fq 'RUSH_BUFFER_S3_ENDPOINT' <<<"$workload"; then
      echo "$template sets an empty S3 endpoint in $mode mode" >&2
      exit 1
    fi
    workload="$(helm template ha-buffer "$chart_dir" "${args[@]}" \
      --set queryApi.config.ingest.buffer.objectStore.endpoint=https://s3.example.test)"
    for expected in 'name: RUSH_BUFFER_S3_ENDPOINT' 'value: "https://s3.example.test"'; do
      grep -Fq "$expected" <<<"$workload" || {
        echo "$template does not set the S3 endpoint in $mode mode" >&2
        exit 1
      }
    done
  done
done

assert_rejected 'dedicated drain worker ServiceAccount' "${role[@]}"
assert_rejected 'dedicated drain worker ServiceAccount' "${role[@]}" --set queryApi.drainWorker.serviceAccount.name=default
assert_rejected 'dedicated Query API ServiceAccount' "${role[@]}" "${worker_account[@]}" --set queryApi.serviceAccount.create=false
assert_rejected 'must be empty when credentialsMode=role' "${role[@]}" "${worker_account[@]}" \
  --set queryApi.config.ingest.buffer.objectStore.credentialsSecret.name=rush-buffer
assert_rejected 'requires Query API 0.1.21 or newer' "${role[@]}" "${worker_account[@]}" --set queryApi.image.tag=0.1.20
assert_rejected 'credentialsMode' "${role[@]}" "${worker_account[@]}" --set queryApi.config.ingest.buffer.objectStore.credentialsMode=node
assert_rejected 'credentialsSecret' "${role[@]}" "${worker_account[@]}" --set queryApi.config.ingest.buffer.objectStore.credentialsMode=secret
assert_rejected 'credentialsSecret' "${role[@]}" "${worker_account[@]}" --set queryApi.config.ingest.buffer.objectStore.credentialsMode=null
# A digest or a custom tag does not tell the version.
helm template ha-buffer "$chart_dir" "${role[@]}" "${worker_account[@]}" --set queryApi.image.tag=main-1a2b3c4 >/dev/null

echo 'HA ingest-buffer Helm renders passed'
