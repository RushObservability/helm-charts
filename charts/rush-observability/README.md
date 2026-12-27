# rush-observability

![Version: 0.7.0](https://img.shields.io/badge/Version-0.7.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: stride-dev](https://img.shields.io/badge/AppVersion-stride--dev-informational?style=flat-square)

The core chart runs Query API, the frontend and anomaly processing against [StrideDB](../../docs/stridedb.md).

> **Most people should install
> [rush-observability-stack](../rush-observability-stack) instead**, which
> installs this chart plus log collection, an OTLP endpoint, and metric
> discovery. Use this chart directly when you already run your own collectors.

Core Rush observability platform with Query API, frontend, anomaly processing, and StrideDB

**Homepage:** <https://rushobservability.com>

## Install

[Build the native Linux images and create the storage Secret](../../docs/stridedb.md) first.

```bash
helm upgrade --install rush \
  charts/rush-observability \
  --namespace observability -f values.yaml
```

## The values you are most likely to change

| Value | Why |
|---|---|
| `queryApi.config.runtime.environment` | `production` enables fail-closed defaults |
| `queryApi.config.runtime.baseUrl` | Required when environment is `production` |
| `queryApi.config.runtime.trustedProxyCidrs` | Needed for correct client IPs behind an ingress |
| `stridedb.*` | Standalone storage, S3 offload or external service and credentials. See [StrideDB](../../docs/stridedb.md). |
| `imageSecurity.requireDigests` | Recommended for production values files |

Full guides are in [docs/](../../docs/); ready-made values files are in
[examples/](../../examples/).

## Requirements

Kubernetes: `>=1.25.0-0`

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| anomalyEngine.enabled | bool | `false` |  |
| anomalyEngine.env.RUST_LOG | string | `"rush_api=info"` |  |
| anomalyEngine.extraEnvFrom | list | `[]` |  |
| anomalyEngine.extraVolumeMounts | list | `[]` |  |
| anomalyEngine.extraVolumes | list | `[]` |  |
| anomalyEngine.image | object | `{}` | Inherits queryApi.image by default because both workloads run the same Rush API binary. Set only the fields that need to differ for an independent image. |
| anomalyEngine.imagePullSecrets | list | `[]` |  |
| anomalyEngine.inheritGlobalScheduling | bool | `true` | ------------------------------------------------------------------- |
| anomalyEngine.networkPolicy.allowExternalHttpsEgress | bool | `false` |  |
| anomalyEngine.networkPolicy.allowSmtpEgress | bool | `false` |  |
| anomalyEngine.networkPolicy.enabled | bool | `true` |  |
| anomalyEngine.networkPolicy.extraEgress | list | `[]` |  |
| anomalyEngine.networkPolicy.extraIngress | list | `[]` |  |
| anomalyEngine.podAnnotations | object | `{}` |  |
| anomalyEngine.podDisruptionBudget.enabled | bool | `false` |  |
| anomalyEngine.podDisruptionBudget.type | string | `"maxUnavailable"` |  |
| anomalyEngine.podDisruptionBudget.value | int | `1` |  |
| anomalyEngine.podLabels | object | `{}` |  |
| anomalyEngine.priorityClassName | string | `""` |  |
| anomalyEngine.resources.limits.cpu | string | `"1"` |  |
| anomalyEngine.resources.limits.memory | string | `"512Mi"` |  |
| anomalyEngine.resources.requests.cpu | string | `"100m"` |  |
| anomalyEngine.resources.requests.memory | string | `"128Mi"` |  |
| anomalyEngine.rollout | object | `{"minReadySeconds":0,"progressDeadlineSeconds":600,"revisionHistoryLimit":10,"strategy":"Recreate"}` | Recreate prevents duplicate rule evaluation and notification delivery. |
| anomalyEngine.runtimeClassName | string | `""` |  |
| anomalyEngine.scheduling | object | `{}` |  |
| anomalyEngine.serviceAccount.annotations | object | `{}` |  |
| anomalyEngine.serviceAccount.create | bool | `false` |  |
| anomalyEngine.serviceAccount.name | string | `""` |  |
| frontend.apiBaseUrl | string | `""` | Public base URL (scheme + host, no trailing slash) of the Rush API as seen from outside the cluster. Surfaced to the UI wherever it shows or reaches the API by its public address — e.g. the CloudWatch ingest endpoint AWS Firehose must POST to. Set this when the public API host differs from where admins load the UI (e.g. internal UI + public ingest endpoint). Empty → the UI uses its own origin. |
| frontend.containerPort | int | `8080` | The Rush frontend image runs nginx as uid 65532 and cannot bind below 1024. The Service targetPort follows this via the named "http" port. |
| frontend.extraEnvFrom | list | `[]` |  |
| frontend.extraVolumeMounts | list | `[]` |  |
| frontend.extraVolumes | list | `[]` |  |
| frontend.image.digest | string | `""` |  |
| frontend.image.pullPolicy | string | `"IfNotPresent"` |  |
| frontend.image.repository | string | `"ghcr.io/rushobservability/frontend"` |  |
| frontend.image.tag | string | see values.yaml | Frontend release. |
| frontend.imagePullSecrets | list | `[]` |  |
| frontend.inheritGlobalScheduling | bool | `true` | ------------------------------------------------------------------- |
| frontend.networkPolicy.allowSameNamespaceIngress | bool | `true` | Allows same-namespace ingress controllers and port-forward helpers. |
| frontend.networkPolicy.enabled | bool | `true` |  |
| frontend.networkPolicy.extraEgress | list | `[]` |  |
| frontend.networkPolicy.extraIngress | list | `[]` |  |
| frontend.podAnnotations | object | `{}` |  |
| frontend.podDisruptionBudget.enabled | bool | `false` |  |
| frontend.podDisruptionBudget.type | string | `"maxUnavailable"` |  |
| frontend.podDisruptionBudget.value | int | `1` |  |
| frontend.podLabels | object | `{}` |  |
| frontend.priorityClassName | string | `""` |  |
| frontend.probes.liveness.enabled | bool | `true` |  |
| frontend.probes.liveness.failureThreshold | int | `3` |  |
| frontend.probes.liveness.initialDelaySeconds | int | `5` |  |
| frontend.probes.liveness.path | string | `"/"` |  |
| frontend.probes.liveness.periodSeconds | int | `10` |  |
| frontend.probes.liveness.successThreshold | int | `1` |  |
| frontend.probes.liveness.timeoutSeconds | int | `2` |  |
| frontend.probes.readiness.enabled | bool | `true` |  |
| frontend.probes.readiness.failureThreshold | int | `3` |  |
| frontend.probes.readiness.initialDelaySeconds | int | `3` |  |
| frontend.probes.readiness.path | string | `"/"` |  |
| frontend.probes.readiness.periodSeconds | int | `5` |  |
| frontend.probes.readiness.successThreshold | int | `1` |  |
| frontend.probes.readiness.timeoutSeconds | int | `2` |  |
| frontend.probes.startup.enabled | bool | `true` |  |
| frontend.probes.startup.failureThreshold | int | `30` |  |
| frontend.probes.startup.initialDelaySeconds | int | `0` |  |
| frontend.probes.startup.path | string | `"/"` |  |
| frontend.probes.startup.periodSeconds | int | `2` |  |
| frontend.probes.startup.successThreshold | int | `1` |  |
| frontend.probes.startup.timeoutSeconds | int | `2` |  |
| frontend.proxyQueryApiMetrics | bool | `false` | Forward /metrics and the caller's credentials to Query API. Keep this disabled unless the scraper needs the frontend route. Older Query API versions expose metrics anonymously. The admin Capacity endpoint is separate. |
| frontend.replicas | int | `1` |  |
| frontend.resources.limits.cpu | string | `"500m"` |  |
| frontend.resources.limits.memory | string | `"256Mi"` |  |
| frontend.resources.requests.cpu | string | `"50m"` |  |
| frontend.resources.requests.memory | string | `"64Mi"` |  |
| frontend.rollout.maxSurge | int | `1` |  |
| frontend.rollout.maxUnavailable | int | `0` |  |
| frontend.rollout.minReadySeconds | int | `0` |  |
| frontend.rollout.progressDeadlineSeconds | int | `600` |  |
| frontend.rollout.revisionHistoryLimit | int | `10` |  |
| frontend.rollout.strategy | string | `"RollingUpdate"` |  |
| frontend.rum | object | `{"appName":"rush-ui","enabled":false,"endpoint":"/api/v1/frontend/telemetry"}` | Optional browser health telemetry. Requires a frontend image with runtime RUM configuration support; no credentials are exposed in browser config. |
| frontend.runtimeClassName | string | `""` |  |
| frontend.scheduling | object | `{}` |  |
| frontend.service.port | int | `80` |  |
| frontend.service.type | string | `"ClusterIP"` |  |
| frontend.serviceAccount.annotations | object | `{}` |  |
| frontend.serviceAccount.create | bool | `false` |  |
| frontend.serviceAccount.name | string | `""` |  |
| global.extraEnvFrom | list | `[]` |  |
| global.extraVolumeMounts | list | `[]` |  |
| global.extraVolumes | list | `[]` |  |
| global.image.registry | string | `""` | Optional registry mirror. This replaces an image repository's registry while preserving its path, tag, digest, and pull policy. Example: mirror.example.com or mirror.example.com/dockerhub |
| global.imagePullSecrets | list | `[]` |  |
| global.podAnnotations | object | `{}` | Shared pod defaults. Non-empty component values replace shared lists and scalar values; annotations and labels merge with component values winning. |
| global.podLabels | object | `{}` |  |
| global.priorityClassName | string | `""` |  |
| global.runtimeClassName | string | `""` |  |
| global.rush.ingestApiKeySecret | object | `{"autoGenerate":false,"key":"api-key","name":"","value":""}` | The stack chart fills this in so Query API can register the same ingest credential mounted by its collectors. Core-only installs leave it off. |
| global.rush.queryApiIngressComponents | list | `[]` | Component labels allowed to send telemetry to Query API. The umbrella chart fills this with its enabled add-on component identities. |
| global.scheduling | object | `{"affinity":{},"nodeSelector":{},"tolerations":[],"topologySpreadConstraints":[]}` | Shared scheduling defaults for core Rush workloads: Query API, frontend, and anomaly engine. StrideDB scheduling is managed separately. Component scheduling maps deep-merge over these defaults. Component lists replace these lists. Set a component's inheritGlobalScheduling=false to opt out. |
| global.serviceAccount.annotations | object | `{}` |  |
| helmTests | object | `{"activeDeadlineSeconds":180,"backoffLimit":1,"enabled":true,"resources":{"limits":{"cpu":"100m","memory":"64Mi"},"requests":{"cpu":"10m","memory":"16Mi"}}}` | Run app health and readiness checks with `helm test`. |
| imageSecurity.requireDigests | bool | `false` | Recommended for every production values file. When enabled, the chart refuses tag-only first-party Rush workloads. |
| queryApi.auditSpoolPersistence | object | `{"accessModes":["ReadWriteOnce"],"enabled":true,"existingClaim":"","size":"1Gi","storageClass":""}` | Storage for the Query API audit spool. StatefulSets create one claim per ordinal. existingClaim is only supported with one replica. Disable only for disposable testing. storageClass="-" selects no StorageClass. |
| queryApi.config | object | `{"audit":{"keyId":"primary","previousKeysJson":"","spoolMaxBytes":268435456},"authentication":{"allowAnonymousDefault":false,"loginRateLimit":{"accountPerMinute":10,"ipPerMinute":50},"session":{"absoluteTimeoutSeconds":86400,"idleTimeoutSeconds":7200,"renewalIntervalSeconds":300}},"ingest":{"buffer":{"backend":"disk","maxBytes":2147483648,"objectStore":{"bucket":"","credentialsSecret":{"accessKeyKey":"access-key","name":"","secretKeyKey":"secret-key"},"endpoint":"","prefix":"ingest/","region":"us-east-1"}},"limits":{"decodeConcurrency":4,"maxCompressedBytes":8388608,"maxDecompressedBytes":33554432,"maxEntities":200000,"maxLabelNameBytes":256,"maxLabelValueBytes":4096,"maxLabelsPerSeries":128,"maxMetadata":10000,"maxSamples":200000,"maxSeries":20000}},"leaderElection":{"leaseTtlSeconds":15},"promql":{"lookbackSecs":300},"retention":{"defaults":{"logsDays":30,"metricsDays":30,"tracesDays":30},"enforcer":{"dryRun":false,"enabled":true,"intervalSeconds":3600},"metrics":[],"traces":[]},"runtime":{"baseUrl":"","environment":"development","extraEnv":{"RUST_LOG":"rush_api=info,tower_http=info"},"trustedProxyCidrs":[]},"secrets":{"adminPassword":"","apiKeyHmacSecret":"","auditHmacSecret":"","configEncryptionKey":"","existingSecret":"","metricsTokenSecret":{"key":"token","name":""},"sessionHmacSecret":"","ssoTransactionSecret":""},"statsEngine":{"intervalSecs":15}}` | Query API application behavior. Kubernetes workload controls remain at the queryApi level below this block. |
| queryApi.config.audit.keyId | string | `"primary"` | Change keyId whenever auditHmacSecret is deliberately rotated. Supply old keys as a JSON object so historical segments remain verifiable. |
| queryApi.config.authentication.allowAnonymousDefault | bool | `false` | Authentication is fail-closed by default. Anonymous-default is only for local development and leaves /readyz unhealthy in production. |
| queryApi.config.authentication.session | object | `{"absoluteTimeoutSeconds":86400,"idleTimeoutSeconds":7200,"renewalIntervalSeconds":300}` | Browser sessions use a renewable idle deadline plus a hard maximum age. Settings > Users > Idle logout overrides the initial idle timeout. |
| queryApi.config.ingest.buffer | object | `{"backend":"disk","maxBytes":2147483648,"objectStore":{"bucket":"","credentialsSecret":{"accessKeyKey":"access-key","name":"","secretKeyKey":"secret-key"},"endpoint":"","prefix":"ingest/","region":"us-east-1"}}` | The persistent disk queue is for one API pod. HA API replicas must share an object-store queue and use exactly one dedicated drain worker. |
| queryApi.config.ingest.limits | object | `{"decodeConcurrency":4,"maxCompressedBytes":8388608,"maxDecompressedBytes":33554432,"maxEntities":200000,"maxLabelNameBytes":256,"maxLabelValueBytes":4096,"maxLabelsPerSeries":128,"maxMetadata":10000,"maxSamples":200000,"maxSeries":20000}` | Shared request/decompression/entity budgets for every telemetry protocol. |
| queryApi.config.leaderElection.leaseTtlSeconds | int | `15` | Every query-api replica runs the alert, SLO, anomaly, detection, and retention engines, and each engine only acts on the replica holding its StrideDB lease. A shorter TTL fails over faster after a crash and renews more often; a clean shutdown hands over immediately either way. |
| queryApi.config.promql.lookbackSecs | int | `300` | Staleness/lookback window for carrying the last metric value through a range query. Keep it at least as long as the slowest scrape interval. |
| queryApi.config.retention.defaults | object | `{"logsDays":30,"metricsDays":30,"tracesDays":30}` | Signal-wide defaults apply when no more specific rule matches. |
| queryApi.config.retention.enforcer | object | `{"dryRun":false,"enabled":true,"intervalSeconds":3600}` | - serviceName: gateway   retainDays: 60 |
| queryApi.config.retention.metrics | list | `[]` | Metric rules are evaluated in order and may match an exact name, a name regex, labels, or a combination of them. |
| queryApi.config.retention.traces | list | `[]` | - nameRegex: "^(node_|kube_)"   labels: {environment: production}   retainDays: 365 Trace rules may match a service name or one span attribute. |
| queryApi.config.runtime.baseUrl | string | `""` | Required when environment is production. Use the externally reachable HTTPS origin without a trailing path, query, or fragment. |
| queryApi.config.runtime.extraEnv | object | `{"RUST_LOG":"rush_api=info,tower_http=info"}` | Additional environment variables passed to Query API and its optional drain worker. |
| queryApi.config.runtime.trustedProxyCidrs | list | `[]` | Forwarded client addresses are ignored unless the direct peer belongs to one of these proxy networks. Use pod/ingress CIDRs, never 0.0.0.0/0. |
| queryApi.config.secrets | object | `{"adminPassword":"","apiKeyHmacSecret":"","auditHmacSecret":"","configEncryptionKey":"","existingSecret":"","metricsTokenSecret":{"key":"token","name":""},"sessionHmacSecret":"","ssoTransactionSecret":""}` | Leave generated secrets blank to create them on first install and preserve them across upgrades. Use existingSecret to bring your own Secret. |
| queryApi.config.secrets.metricsTokenSecret | object | `{"key":"token","name":""}` | Secret with a dedicated bearer token for Query API /metrics. Use a Query API release with scrape authentication. Never reuse an ingest key. |
| queryApi.config.statsEngine.intervalSecs | int | `15` | Cadence for the internal rush_stats_* gauges. Increase it to reduce the sample volume, while keeping it short enough for rate-based queries. |
| queryApi.drainWorker | object | `{"auditSpoolPersistence":{"accessModes":["ReadWriteOnce"],"enabled":true,"existingClaim":"","size":"1Gi","storageClass":""},"enabled":false,"extraEnvFrom":[],"extraVolumeMounts":[],"extraVolumes":[],"imagePullSecrets":[],"inheritGlobalScheduling":true,"podAnnotations":{},"podDisruptionBudget":{"enabled":false,"type":"maxUnavailable","value":1},"podLabels":{},"priorityClassName":"","resources":{"limits":{"cpu":"1","memory":"512Mi"},"requests":{"cpu":"100m","memory":"128Mi"}},"rollout":{"minReadySeconds":0,"progressDeadlineSeconds":600,"revisionHistoryLimit":10,"strategy":"Recreate"},"runtimeClassName":"","scheduling":{},"serviceAccount":{"annotations":{},"create":false,"name":""},"terminationGracePeriodSeconds":120}` | Optional singleton workload that drains a shared object-store ingest queue. |
| queryApi.drainWorker.auditSpoolPersistence | object | `{"accessModes":["ReadWriteOnce"],"enabled":true,"existingClaim":"","size":"1Gi","storageClass":""}` | Dedicated audit outbox for the singleton worker; never shares API claims. |
| queryApi.drainWorker.rollout | object | `{"minReadySeconds":0,"progressDeadlineSeconds":600,"revisionHistoryLimit":10,"strategy":"Recreate"}` | Recreate is deliberate: the queue contract allows exactly one drainer. |
| queryApi.extraEnvFrom | list | `[]` |  |
| queryApi.extraVolumeMounts | list | `[]` |  |
| queryApi.extraVolumes | list | `[]` |  |
| queryApi.image.digest | string | `""` |  |
| queryApi.image.pullPolicy | string | `"IfNotPresent"` |  |
| queryApi.image.repository | string | `"localhost/rushobservability/query-api"` | Use a native StrideDB build. Query API 0.1.18 and earlier require ClickHouse. |
| queryApi.image.tag | string | `"stride-dev"` |  |
| queryApi.imagePullSecrets | list | `[]` |  |
| queryApi.ingestSpoolPersistence | object | `{"accessModes":["ReadWriteOnce"],"enabled":true,"existingClaim":"","size":"4Gi","storageClass":""}` | Durable disk ingest backlog. Used only with backend=disk. Leave room above buffer.maxBytes for filesystem overhead. Disable only for disposable testing. storageClass="" uses the cluster default; "-" selects no StorageClass. |
| queryApi.ingress | object | `{"annotations":{},"api":{"annotations":{},"enabled":false,"host":"","path":"/","pathType":"Prefix","tls":{"enabled":true,"secretName":""}},"className":"","enabled":false,"frontend":{"enabled":true,"host":"","path":"/","pathType":"Prefix","tls":{"enabled":true,"secretName":""}},"trustedProxyCidrs":[]}` | Optional public entry points. The frontend host also proxies /api, /auth, and /prom, plus /metrics when frontend.proxyQueryApiMetrics=true. Enable the API host only when a separate direct API origin is required. trustedProxyCidrs are merged into the Query API trust list so forwarded client addresses are accepted only from known proxies. |
| queryApi.inheritGlobalScheduling | bool | `true` | ------------------------------------------------------------------- |
| queryApi.integrations | object | `{"argocd":{"enabled":false,"namespace":"argocd"},"cloudwatch":{"enabled":false},"fluxcd":{"enabled":false,"namespace":"flux-system"},"infrastructure":{"tenantNamespaces":{}},"kubernetes":{"clusterWide":false,"enabled":false,"namespaces":[]},"sreAgent":{"enabled":false,"githubApp":{"enabled":false,"tenantRepositories":{}},"internalAuthToken":"","port":8081,"service":{"port":8081},"url":""}}` | Query API integrations and their access boundaries. |
| queryApi.integrations.infrastructure | object | `{"tenantNamespaces":{}}` | Operator-owned tenant-to-namespace grants shared by the Kubernetes, Argo CD, and Flux integrations. Missing tenant entries deny access. |
| queryApi.integrations.sreAgent | object | `{"enabled":false,"githubApp":{"enabled":false,"tenantRepositories":{}},"internalAuthToken":"","port":8081,"service":{"port":8081},"url":""}` | The core chart does not deploy the agent; the stack chart extends this block with SRE agent workload settings. |
| queryApi.integrations.sreAgent.url | string | `""` | Verified HTTPS endpoint for Query API requests to the agent in production. |
| queryApi.networkPolicy.allowExternalHttpsEgress | bool | `false` | Broad Internet access is off by default. Enable only for OIDC/SAML discovery, Kubernetes API access, webhooks, or other HTTPS integrations. |
| queryApi.networkPolicy.allowSmtpEgress | bool | `false` |  |
| queryApi.networkPolicy.enabled | bool | `true` | Allows HTTP from this release namespace and restricts egress to DNS plus the ports used for Kubernetes/HTTPS, StrideDB, SRE-agent, and SMTP. |
| queryApi.networkPolicy.extraEgress | list | `[]` |  |
| queryApi.networkPolicy.extraIngress | list | `[]` |  |
| queryApi.podAnnotations | object | `{}` |  |
| queryApi.podDisruptionBudget.enabled | bool | `false` |  |
| queryApi.podDisruptionBudget.type | string | `"maxUnavailable"` |  |
| queryApi.podDisruptionBudget.value | int | `1` |  |
| queryApi.podLabels | object | `{}` |  |
| queryApi.port | int | `8080` |  |
| queryApi.priorityClassName | string | `""` |  |
| queryApi.probes.liveness.enabled | bool | `true` |  |
| queryApi.probes.liveness.failureThreshold | int | `3` |  |
| queryApi.probes.liveness.initialDelaySeconds | int | `10` |  |
| queryApi.probes.liveness.path | string | `"/healthz"` |  |
| queryApi.probes.liveness.periodSeconds | int | `10` |  |
| queryApi.probes.liveness.successThreshold | int | `1` |  |
| queryApi.probes.liveness.timeoutSeconds | int | `2` |  |
| queryApi.probes.readiness.enabled | bool | `true` |  |
| queryApi.probes.readiness.failureThreshold | int | `3` |  |
| queryApi.probes.readiness.initialDelaySeconds | int | `3` |  |
| queryApi.probes.readiness.path | string | `"/readyz"` |  |
| queryApi.probes.readiness.periodSeconds | int | `5` |  |
| queryApi.probes.readiness.successThreshold | int | `1` |  |
| queryApi.probes.readiness.timeoutSeconds | int | `2` |  |
| queryApi.probes.startup.enabled | bool | `true` |  |
| queryApi.probes.startup.failureThreshold | int | `60` |  |
| queryApi.probes.startup.initialDelaySeconds | int | `0` |  |
| queryApi.probes.startup.path | string | `"/healthz"` |  |
| queryApi.probes.startup.periodSeconds | int | `5` |  |
| queryApi.probes.startup.successThreshold | int | `1` |  |
| queryApi.probes.startup.timeoutSeconds | int | `2` |  |
| queryApi.replicas | int | `1` |  |
| queryApi.resources.limits.cpu | string | `"1"` |  |
| queryApi.resources.limits.memory | string | `"512Mi"` |  |
| queryApi.resources.requests.cpu | string | `"100m"` |  |
| queryApi.resources.requests.memory | string | `"128Mi"` |  |
| queryApi.rollout.maxSurge | int | `1` |  |
| queryApi.rollout.maxUnavailable | int | `0` |  |
| queryApi.rollout.minReadySeconds | int | `0` |  |
| queryApi.rollout.progressDeadlineSeconds | int | `600` |  |
| queryApi.rollout.revisionHistoryLimit | int | `10` |  |
| queryApi.rollout.strategy | string | `"Recreate"` | Deployments with persistent spools require Recreate. StatefulSets use ordered rolling updates and only inherit minReadySeconds/revisionHistoryLimit. |
| queryApi.runtimeClassName | string | `""` |  |
| queryApi.scheduling | object | `{}` |  |
| queryApi.service.port | int | `8080` |  |
| queryApi.service.type | string | `"ClusterIP"` |  |
| queryApi.serviceAccount.annotations | object | `{}` |  |
| queryApi.serviceAccount.create | bool | `true` |  |
| queryApi.serviceAccount.name | string | `""` |  |
| queryApi.spoolInit | object | see values.yaml | Non-root helper creates private spool directories and moves legacy pending records into it before startup. Mirror this image for disconnected clusters. |
| queryApi.terminationGracePeriodSeconds | int | `120` | On SIGTERM, query-api fails readiness, flushes in-memory batches, and drains its durable ingest queue before exiting. Increase this for large backlogs or a StrideDB recovery window. |
| queryApi.workloadKind | string | `"Deployment"` | Deployment keeps the existing single-pod claim names. Use StatefulSet for HA: each ordinal owns its audit PVC. See docs/reliability.md before migrating. |
| stridedb.controlTokenKey | string | `"control"` |  |
| stridedb.existingSecret | string | `"rush-stridedb"` | Pre-create this Secret with two distinct tokens of at least 32 bytes each. |
| stridedb.image | object | `{"digest":"","pullPolicy":"IfNotPresent","repository":"localhost/rushobservability/stridedb","tag":"stride-dev"}` | Build the storage and API images together. See docs/stridedb.md. |
| stridedb.inheritGlobalScheduling | bool | `false` |  |
| stridedb.maintenanceTokenKey | string | `"maintenance"` |  |
| stridedb.migrationPrepared | bool | `false` | Only for a prepared in-place upgrade after draining and preserving the old database. |
| stridedb.mode | string | `"standalone"` | standalone deploys a single persistent node. For a managed service set external and url. |
| stridedb.offload | object | `{"after":"14d","destination":"","indexes":true,"region":""}` | Optional cold storage. Supply an exclusive s3://bucket/prefix and use workload identity. |
| stridedb.persistence.existingClaim | string | `""` | Use a dedicated, pre-provisioned claim instead of a StatefulSet claim template. |
| stridedb.persistence.size | string | `"100Gi"` |  |
| stridedb.persistence.storageClass | string | `""` | Empty uses the default StorageClass. Set "-" to disable dynamic provisioning. |
| stridedb.resources.limits.memory | string | `"8Gi"` |  |
| stridedb.resources.requests.cpu | string | `"1"` |  |
| stridedb.resources.requests.memory | string | `"2Gi"` |  |
| stridedb.scheduling | object | `{}` |  |
| stridedb.serviceAccount.annotations | object | `{}` |  |
| stridedb.serviceAccount.create | bool | `true` |  |
| stridedb.serviceAccount.name | string | `""` |  |
| stridedb.url | string | `""` | External StrideDB origin. Production requires trusted HTTPS. |
| workerMetrics | object | `{"enabled":true,"port":9090,"scraperComponents":["metrics-agent"]}` | The anomaly engine evaluates anomaly detectors and sends their notifications. query-api runs it in-process by default, and a StrideDB lease keeps it to one replica at a time, so any queryApi.replicas count is safe. Enable this Deployment to move anomaly evaluation off the API pods; the chart then sets RUSH_RUN_ANOMALY_ENGINE=false on them. |
| workerMetrics.enabled | bool | `true` | Scrape listener on drain-only API and standalone anomaly workers. |
| workerMetrics.scraperComponents | list | `["metrics-agent"]` | Same-release, same-namespace components allowed through worker policies. |

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| Mike Zupan | <mike@zcentric.com> | <https://github.com/mzupan> |

## Source Code

* <https://github.com/RushObservability/helm-charts>
* <https://github.com/RushObservability/query-api>
* <https://github.com/RushObservability/frontend>
