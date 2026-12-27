#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

helm lint "$chart_dir" >/dev/null

assert_rejected() {
  local description="$1"
  shift
  if helm template schema "$chart_dir" "$@" >/dev/null 2>&1; then
    echo "values schema accepted ${description}" >&2
    exit 1
  fi
}

assert_rejected 'zero API replicas' --set queryApi.replicas=0
assert_rejected 'the removed collectors block' --set collectors.mode=otel
assert_rejected 'the old global SRE agent block' --set global.sreAgent.enabled=true
assert_rejected 'the old top-level SRE agent block' --set sreAgent.enabled=true
assert_rejected 'the old top-level Kubernetes integration block' --set kubernetes.enabled=true
assert_rejected 'the old Query API Kubernetes access block' --set queryApi.kubernetesAccess.enabled=true
assert_rejected 'the old Query API licensed integration path' --set queryApi.integrations.kubernetesAccess.enabled=true
assert_rejected 'the old top-level Kubernetes access block' --set kubernetesAccess.enabled=true
assert_rejected 'the old top-level Kubernetes access gateway' --set kubernetesAccessGateway.enabled=true
assert_rejected 'the removed enterprise license' --set enterprise.license.enabled=true
assert_rejected 'the removed enterprise Kubernetes access recording' --set enterprise.kubernetesAccess.enabled=true
assert_rejected 'the old Query API runtime path' --set queryApi.environment=development
assert_rejected 'the old Query API secret path' --set queryApi.existingSecret=rush-bootstrap
assert_rejected 'the old Query API authentication path' --set queryApi.ssoReplayStore=local
assert_rejected 'the old Query API ingest path' --set queryApi.buffer.backend=disk
assert_rejected 'the old Query API integration path' --set queryApi.config.integrations.argocd.enabled=true
assert_rejected 'the old top-level ingress path' --set ingress.enabled=true
assert_rejected 'the old top-level PromQL path' --set promql.lookbackSecs=120
assert_rejected 'the old top-level stats engine path' --set statsEngine.intervalSecs=30
assert_rejected 'the old rushConfig root' --set rushConfig.retention.defaults.metrics_days=30
assert_rejected 'a snake_case retention key' --set queryApi.config.retention.defaults.metrics_days=30
assert_rejected 'a zero-day retention rule' --set queryApi.config.retention.metrics[0].name=requests --set queryApi.config.retention.metrics[0].retainDays=0
assert_rejected 'an unknown Query API config group' --set queryApi.config.runtim.environment=development
assert_rejected 'an unknown Query API integration' --set queryApi.integrations.kuberentes.enabled=true
assert_rejected 'a zero-second PromQL lookback' --set queryApi.config.promql.lookbackSecs=0
assert_rejected 'a zero-second stats interval' --set queryApi.config.statsEngine.intervalSecs=0
assert_rejected 'legacy storage tiering' --set global.storage.s3.enabled=true
assert_rejected 'incompatible API version' --set queryApi.image.tag=0.1.18
assert_rejected 'override through extraEnv' --set queryApi.config.runtime.extraEnv.STRIDEDB_URL=http://other
assert_rejected 'overridden scraper token' --set queryApi.config.runtime.extraEnv.RUSH_QUERY_API_METRICS_TOKEN=plain
assert_rejected 'URL in standalone mode' --set stridedb.url=https://storage.example.test
assert_rejected 'missing external URL' --set stridedb.mode=external
assert_rejected 'blocked external HTTPS' --set stridedb.mode=external --set stridedb.url=https://storage.example.test
assert_rejected 'unsafe shared claim' --set stridedb.persistence.existingClaim=data --set queryApi.auditSpoolPersistence.existingClaim=data
assert_rejected 'generated API claim' --set stridedb.persistence.existingClaim=schema-query-api-audit
assert_rejected 'generated storage claim' --set queryApi.ingestSpoolPersistence.existingClaim=data-schema-stridedb-0
assert_rejected 'invalid offload age' --set stridedb.offload.after=0d
assert_rejected 'offload with no prefix' --set stridedb.offload.destination=s3://bucket
assert_rejected 'floating database image' --set stridedb.image.tag=latest
assert_rejected 'obsolete storage values' --set clickhouse.mode=standalone
assert_rejected 'empty control token reference' --set stridedb.controlTokenKey=
assert_rejected 'duplicate token references' --set stridedb.maintenanceTokenKey=control
assert_rejected 'credentials in URL' --set queryApi.networkPolicy.allowExternalHttpsEgress=true --set stridedb.mode=external --set stridedb.url=https://user:pass@db
assert_rejected 'empty storage Secret' --set stridedb.existingSecret=
assert_rejected 'production mode without a public URL' --set queryApi.config.runtime.environment=production --set queryApi.config.runtime.baseUrl=
production=(--set queryApi.config.runtime.environment=production --set queryApi.config.runtime.baseUrl=https://rush.example.test)
assert_rejected 'plaintext external StrideDB in production' "${production[@]}" --set stridedb.mode=external --set stridedb.url=http://storage:9428
assert_rejected 'plaintext StrideDB in production' "${production[@]}"
helm template schema "$chart_dir" "${production[@]}" --set queryApi.networkPolicy.allowExternalHttpsEgress=true --set stridedb.mode=external --set stridedb.url=https://storage.example.test >/dev/null
assert_rejected 'an invalid image digest' --set queryApi.image.digest=sha256:nope
assert_rejected 'a zero probe timeout' --set queryApi.probes.readiness.timeoutSeconds=0
assert_rejected 'an unknown rollout strategy' --set frontend.rollout.strategy=BlueGreen
assert_rejected 'an invalid PDB type' --set frontend.podDisruptionBudget.type=both
assert_rejected 'an invalid Ingress path type' --set queryApi.ingress.frontend.pathType=Sometimes
assert_rejected 'a malformed image pull secret' --set-json 'queryApi.imagePullSecrets=[{}]'
assert_rejected 'a malformed extra volume mount' --set-json 'frontend.extraVolumeMounts=[{"name":"data"}]'
assert_rejected 'a negative Helm test deadline' --set helmTests.activeDeadlineSeconds=-1

retention="$(helm template schema "$chart_dir" \
  --show-only templates/rush-config-configmap.yaml \
  --set queryApi.config.retention.defaults.metricsDays=45 \
  --set-string 'queryApi.config.retention.metrics[0].nameRegex=http_.*' \
  --set-string 'queryApi.config.retention.metrics[0].labels.environment=prod' \
  --set 'queryApi.config.retention.metrics[0].retainDays=90' \
  --set-string 'queryApi.config.retention.traces[0].serviceName=checkout' \
  --set 'queryApi.config.retention.traces[0].retainDays=120' \
  --set queryApi.config.retention.enforcer.intervalSeconds=600 \
  --set queryApi.config.retention.enforcer.dryRun=true)"
for expected in \
  'metrics_days = 45' \
  'name_regex = "http_.*"' \
  'labels = {environment = "prod" }' \
  'retain_days = 90' \
  'service_name = "checkout"' \
  'retain_days = 120' \
  'interval_secs = 600' \
  'dry_run = true'; do
  grep -Fq "$expected" <<<"$retention" || {
    echo "retention config render is missing: $expected" >&2
    exit 1
  }
done

promql="$(helm template schema "$chart_dir" \
  --show-only templates/query-api-deployment.yaml \
  --set queryApi.config.promql.lookbackSecs=120)"
grep -Fq 'value: "120"' <<<"$promql" || {
  echo 'Query API PromQL lookback did not render from queryApi.config.promql' >&2
  exit 1
}

stats_engine="$(helm template schema "$chart_dir" \
  --show-only templates/query-api-deployment.yaml \
  --set queryApi.config.statsEngine.intervalSecs=30)"
grep -Fq 'value: "30"' <<<"$stats_engine" || {
  echo 'Query API stats interval did not render from queryApi.config.statsEngine' >&2
  exit 1
}

echo 'values schema validation passed'
