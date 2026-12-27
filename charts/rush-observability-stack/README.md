# rush-observability-stack

![Version: 0.6.0](https://img.shields.io/badge/Version-0.6.0-informational?style=flat-square) ![Type: application](https://img.shields.io/badge/Type-application-informational?style=flat-square) ![AppVersion: stride-dev](https://img.shields.io/badge/AppVersion-stride--dev-informational?style=flat-square)

The stack installs [Rush](../rush-observability) with Kubernetes log collection,
an OTLP endpoint and metric discovery.

Rush Observability with optional cluster agents and telemetry collectors

**Homepage:** <https://rushobservability.com>

## Quick start

[Build the native images and prepare the Secret](../../docs/stridedb.md) first.
The default stack includes one persistent StrideDB node.

```bash
helm dependency build charts/rush-observability-stack
helm upgrade --install rush \
  charts/rush-observability-stack \
  --namespace observability -f values.yaml
```

Then get the generated admin password and open the UI:

```bash
kubectl -n observability get secret rush-bootstrap \
  -o jsonpath='{.data.initial-admin-password}' | base64 -d; echo
kubectl -n observability port-forward svc/rush-frontend 8080:80
```

Read [Getting started](../../docs/getting-started.md) before installing in
production.

## Guides

| Goal | Guide |
|---|---|
| First install and login | [Getting started](../../docs/getting-started.md) |
| Pick core vs stack | [Choose a chart](../../docs/stack.md) |
| Storage and upgrades | [StrideDB](../../docs/stridedb.md) |
| Replicas and safe rollouts | [Reliability](../../docs/reliability.md) |
| NetworkPolicies, ingress, TLS | [Networking](../../docs/networking.md) |
| Ingest keys, secrets, image digests | [Security](../../docs/security.md) |

Ready-made values files live in [examples/](../../examples/).

## Requirements

Kubernetes: `>=1.27.0-0`

| Repository | Name | Version |
|------------|------|---------|
| file://../metrics-agent | metricsAgent(metrics-agent) | 0.1.13 |
| file://../rush-observability | rush(rush-observability) | 0.7.0 |

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| collectors | object | see values.yaml | Telemetry collection. Hybrid means OTel receives traces and metrics while Vector tails Kubernetes logs. Set mode to none to use external collectors. |
| collectors.otel.configOverride | string | `""` | Full collector config to use instead of the generated one. Include the health_check extension on 0.0.0.0:13133; the pod probes depend on it. |
| global | object | `{"extraEnvFrom":[],"extraVolumeMounts":[],"extraVolumes":[],"image":{"registry":""},"imagePullSecrets":[],"podAnnotations":{},"podLabels":{},"priorityClassName":"","runtimeClassName":"","rush":{"ingestApiKeySecret":{"autoGenerate":true,"key":"api-key","name":"","value":""},"queryApi":{"port":8080,"serviceName":""},"queryApiIngressComponents":["otel-collector","vector","metrics-agent"],"stack":{"enabled":true}},"scheduling":{"affinity":{},"nodeSelector":{},"tolerations":[],"topologySpreadConstraints":[]},"serviceAccount":{"annotations":{}}}` | Shared Kubernetes defaults inherited by application and collector workloads. |
| global.image.registry | string | `""` | Optional registry mirror for images rendered by the Rush charts. Example: mirror.example.com or mirror.example.com/dockerhub |
| global.rush | object | `{"ingestApiKeySecret":{"autoGenerate":true,"key":"api-key","name":"","value":""},"queryApi":{"port":8080,"serviceName":""},"queryApiIngressComponents":["otel-collector","vector","metrics-agent"],"stack":{"enabled":true}}` | Stack plumbing. Leave stack, ingress component names, and service details unchanged. ingestApiKeySecret may point to an externally managed Secret. |
| global.rush.ingestApiKeySecret | object | `{"autoGenerate":true,"key":"api-key","name":"","value":""}` | Rush ingest-only API key shared by Query API, OTel Collector, Vector, and metrics-agent. By default Helm generates and registers it automatically. |
| global.rush.ingestApiKeySecret.autoGenerate | bool | `true` | Generate <release>-ingest on first install and preserve it on upgrades. Set false only for anonymous ingest or when no authenticated add-on is used. |
| global.rush.ingestApiKeySecret.name | string | `""` | Set a name to use an externally managed Secret instead. |
| global.rush.ingestApiKeySecret.value | string | `""` | Optional explicit key. This creates the chart-managed Secret and takes precedence over automatic generation. It is stored in release history. |
| global.rush.queryApi.serviceName | string | `""` | Blank resolves to <release>-query-api. |
| metricsAgent | object | `{"enabled":true,"extraLabels":{"env":"dev"},"nameOverride":"metrics-agent","rushRemoteWrite":{"allowAnonymous":false,"enabled":true,"url":""},"sreMetrics":{"discovery":{"enabled":true}}}` | Prometheus-compatible target discovery and remote write. |
| rush | object | see values.yaml | The core chart deploys a single persistent StrideDB node by default. Build the native images and create rush.stridedb.existingSecret. See docs/stridedb.md. |
| rush.queryApi.config.secrets.metricsTokenSecret | object | `{"key":"token","name":""}` | Secret with a dedicated bearer token for Query API /metrics. Use a Query API release with scrape authentication. Never reuse an ingest key. |
| rush.queryApi.integrations.sreAgent.enabled | bool | `false` | Optional investigation service. Provider credentials remain in Query API; the agent receives only short-lived requests and its internal token. |
| rush.queryApi.integrations.sreAgent.queryApiUrl | string | `""` | Verified HTTPS endpoint for the agent to call Query API in production. |
| rush.queryApi.integrations.sreAgent.url | string | `""` | Verified HTTPS endpoint for Query API requests to the agent in production. |
| selfMonitoring.interval | string | `"30s"` |  |
| selfMonitoring.workerScrapes | bool | `true` | Discover worker /metrics endpoints using the bundled VictoriaMetrics CRD. |

## Maintainers

| Name | Email | Url |
| ---- | ------ | --- |
| Mike Zupan | <mike@zcentric.com> | <https://github.com/mzupan> |

## Source Code

* <https://github.com/RushObservability/helm-charts>
