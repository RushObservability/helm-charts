# Security

[← Documentation](README.md)

## Ingest keys

Fresh tenants require authentication. Query and user keys cannot write
telemetry. Collectors need an ingest-only key scoped to their tenant, signals,
request rate, and optional source CIDRs.

For a new stack installation:

1. Install `rush-observability-stack`; hybrid collection is enabled by default.
2. Change `collectors.mode` if you use external collectors.
3. Helm creates `<release>-ingest`, preserves it across upgrades, and Query API
   registers its HMAC for the default tenant.

```bash
helm upgrade rush \
  oci://ghcr.io/rushobservability/helm-charts/rush-observability-stack \
  -n observability \
  --set collectors.mode=otel
```

Generated OpenTelemetry Collector and Vector configurations send the key as a
Bearer token. Set `global.rush.ingestApiKeySecret.autoGenerate=false` only when
authenticated add-ons are disabled or the tenant explicitly allows anonymous
ingest.

To use an externally managed Secret instead:

```bash
kubectl -n observability create secret generic rush-collector-ingest \
  --from-literal=api-key='rush_ing_...'

helm upgrade rush \
  oci://ghcr.io/rushobservability/helm-charts/rush-observability-stack \
  -n observability \
  --set collectors.mode=otel \
  --set global.rush.ingestApiKeySecret.name=rush-collector-ingest
```

Query API registers the external key automatically if needed. It stores only
the HMAC; the plaintext stays in the Kubernetes Secret.

If the target tenant has **Require ingest key** turned off, explicitly allow
anonymous collector ingestion:

```bash
helm upgrade rush \
  oci://ghcr.io/rushobservability/helm-charts/rush-observability-stack \
  -n observability \
  --set collectors.mode=otel \
  --set collectors.allowAnonymousIngest=true
```

Both the Helm flag and tenant policy must allow anonymous ingestion. Secure-key
ingestion remains the default.

### Upgrade notes

- Existing tenant rows are unchanged. Tenants without an explicit ingest policy
  inherit their query-auth setting, so previously open tenants stay open for
  ingestion.
- Existing API keys become `legacy` query-only keys. Create ingest keys before
  enabling or upgrading in-chart collectors.
- `queryApi.config.runtime.environment` defaults to `development`, and
  `queryApi.config.authentication.allowAnonymousDefault` defaults to `false`.
- To allow anonymous default-tenant reads during local development, set
  `queryApi.config.authentication.allowAnonymousDefault: true`. `/healthz`
  marks the deployment insecure.

Source restrictions use the direct peer address seen by Query API. If a proxy
terminates the collector connection, allowlist the proxy CIDR instead of an
untrusted forwarding header.

## Registry mirrors

Set one top-level registry to redirect images rendered by the Rush charts to an
internal mirror. Do not include `http://` or `https://`.

```yaml
global:
  image:
    registry: registry.example.com/rush-mirror
```

The registry replaces any registry already present in an image repository. The
repository path, tag, digest, and pull policy stay component-specific. For
example, `ghcr.io/rushobservability/frontend` becomes
`registry.example.com/rush-mirror/rushobservability/frontend`. The stack chart
uses the same top-level value; do not place it under `rush`.

This setting covers core workloads, standalone ClickHouse, the SRE agent,
collectors, and metrics-agent. The upstream Altinity operator chart does not
consume this value. Mirror operator-mode ClickHouse images with its repository
values:

```yaml
rush: # Remove this level when installing the core chart directly.
  clickhouse:
    clickhouse:
      image:
        repository: registry.example.com/rush-mirror/clickhouse/clickhouse-server
    keeper:
      image: registry.example.com/rush-mirror/altinity/clickhouse-keeper
    operator:
      operator:
        image:
          repository: registry.example.com/rush-mirror/altinity/clickhouse-operator
      metrics:
        image:
          repository: registry.example.com/rush-mirror/altinity/metrics-exporter
      crdHook:
        image:
          repository: registry.example.com/rush-mirror/bitnami/kubectl
```

## Immutable production images

Every Rush image supports a `digest`. A valid `sha256:<64 lowercase hex
characters>` digest takes precedence over the tag.

```yaml
imageSecurity:
  requireDigests: true

queryApi:
  image:
    repository: ghcr.io/rushobservability/query-api
    digest: sha256:<release-digest>

frontend:
  image:
    repository: ghcr.io/rushobservability/frontend
    digest: sha256:<release-digest>
```

`imageSecurity.requireDigests=true` rejects tag-only core Rush images. In the
stack, set `rush.imageSecurity.requireDigests=true`; the same
policy also covers enabled SRE agent and collector images. Empty and `latest`
tags are always rejected.

Copy digests from each component's release workflow summary. Verify GitHub
provenance and SBOM attestations before deployment, and retain the named SPDX
artifact.

## Bootstrap secrets

The chart provisions:

- An initial admin password
- An API-key HMAC key
- An audit-log HMAC key
- A separate session-token HMAC key
- SSO and configuration encryption keys
- An internal SRE-agent token

Generated values live in the `<release>-bootstrap` Secret and are preserved
across upgrades.

### Option 1: Generate automatically

This is the default. Leave the values blank and retrieve the generated admin
password after installation:

```bash
kubectl -n <namespace> get secret <release>-bootstrap \
  -o jsonpath="{.data.initial-admin-password}" | base64 -d ; echo
```

Query API reads the password only while creating the initial account and never
prints credentials to its logs.

Explicit passwords must contain 12–1,024 UTF-8 bytes, include at least one
non-whitespace character, and not match a bundled common password. The default
24-character generated password meets this policy.

### Option 2: Set values

```bash
helm install rush \
  oci://ghcr.io/rushobservability/helm-charts/rush-observability \
  --set queryApi.config.secrets.adminPassword="$(openssl rand -base64 18)" \
  --set queryApi.config.secrets.apiKeyHmacSecret="$(openssl rand -hex 32)" \
  --set queryApi.config.secrets.auditHmacSecret="$(openssl rand -hex 32)" \
  --set queryApi.config.secrets.sessionHmacSecret="$(openssl rand -hex 32)" \
  --set queryApi.integrations.sreAgent.internalAuthToken="$(openssl rand -hex 32)"
```

### Option 3: Bring your own Secret

Create the Secret before installing the chart:

```bash
kubectl create secret generic rush-bootstrap -n <namespace> \
  --from-literal=initial-admin-password="$(openssl rand -base64 18)" \
  --from-literal=api-key-hmac-secret="$(openssl rand -hex 32)" \
  --from-literal=audit-hmac-secret="$(openssl rand -hex 32)" \
  --from-literal=session-hmac-secret="$(openssl rand -hex 32)" \
  --from-literal=sso-transaction-secret="$(openssl rand -hex 32)" \
  --from-literal=config-encryption-key="$(openssl rand -hex 32)" \
  --from-literal=sre-agent-internal-token="$(openssl rand -hex 32)"

helm install rush \
  oci://ghcr.io/rushobservability/helm-charts/rush-observability \
  -n <namespace> \
  --set queryApi.config.secrets.existingSecret=rush-bootstrap
```

Or create it declaratively:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: rush-bootstrap
  namespace: <namespace>
type: Opaque
stringData:
  initial-admin-password: "choose-a-strong-password"
  audit-hmac-secret: "<random string, at least 32 bytes>"
  session-hmac-secret: "<random string, at least 32 bytes>"
  sso-transaction-secret: "<random string, at least 32 bytes>"
  config-encryption-key: "<random string, at least 32 bytes>"
  audit-hmac-previous-keys: ""
  sre-agent-internal-token: "<random string>"
```

HMAC secrets must be at least 32 bytes. Production startup rejects a weak audit
key.

To rotate the audit key, change `queryApi.config.audit.keyId` and retain old key
material in `audit-hmac-previous-keys` as a JSON object, such as
`{"primary":"old-secret"}`. The new segment stays linked to the previous tail,
and historical verification selects the key by ID.

## Audit durability

The audit outbox uses a retained 1 GiB PVC by default. StatefulSet API replicas
each get their own claim, and the drain worker has a separate claim. It fsyncs every event
before ordered ClickHouse delivery. `/readyz` fails and audit queue metrics rise
while delivery is degraded.

Use `queryApi.auditSpoolPersistence.existingClaim` for an operator-owned PVC with
one API replica. Disable persistence only for local testing. The non-root init
container prepares the private outbox directory and migrates pending records
from the old flat layout. See [storage and upgrade procedures](reliability.md)
before changing controller kinds, scaling down, or rolling back.

## SSO replay protection

In production, or with more than one Query API replica, Query API consumes SAML
assertion IDs, OIDC transactions, and delegated SSO setup links atomically in
ClickHouse Keeper, and keeps its engine leader leases there. Enable Keeper:

```yaml
queryApi:
  workloadKind: StatefulSet
  replicas: 2
  config:
    authentication:
      ssoReplayStore: auto

clickhouse:
  keeper:
    enabled: true
```

Combine these settings with the [HA ingest buffer configuration](reliability.md#high-availability-ingest-buffering).
External ClickHouse must configure Keeper and `keeper_map_path_prefix`. Query
API fails startup instead of using a process-local replay cache in production
or with multiple replicas. The chart rejects production mode on standalone
ClickHouse, and in operator mode without `clickhouse.keeper.enabled=true`.

## Browser sessions

Sessions default to a two-hour idle timeout and a 24-hour absolute limit.
Authenticated activity rotates the HttpOnly bearer at most every five minutes.
Rotation renews only the idle deadline.

```yaml
queryApi:
  config:
    authentication:
      session:
        idleTimeoutSeconds: 7200
        absoluteTimeoutSeconds: 86400
        renewalIntervalSeconds: 300
```

The renewal interval must be at least 30 seconds and shorter than the idle
timeout. The absolute timeout must be at least the idle timeout and no longer
than 31 days. Invalid combinations stop Query API at startup.

Administrators can inspect and revoke sessions under **Settings → Users**.
Inventory reads, revocations, and bearer rotations are audited without storing
tokens or token hashes. ClickHouse stores keyed HMAC digests only. The first
upgrade to keyed storage revokes legacy raw or unkeyed session rows.

## Authenticated SRE metrics

Enable `metricsAgent.sreMetrics.enabled` on the stack with image versions that
support the metrics-only credential and verified EndpointSlice discovery. The
stack creates a dedicated `<release>-sre-metrics` Secret when no Secret name is
provided. To supply your own, set `metricsAgent.sreMetrics.tokenSecret.name`
and store a distinct token under `sre-agent-metrics-token` or the configured
key. Restart the SRE agent after rotating the Secret so its environment reloads.

Replica discovery accepts ready, non-host-network Pods selected by the SRE
Service. It checks the EndpointSlice owner and the Pod identity, IP, and port
before the metrics agent sends its token. For network-level egress enforcement,
enable `metricsAgent.networkPolicy.enabled` and provide the extra egress rules
your cluster needs for DNS, the Kubernetes API, remote write, and workload
scrapes. The chart adds the SRE Pod rule for the release namespace and HTTP port.

Replica discovery does not work when the agent serves TLS, because it scrapes Pod
IPs over HTTP. The chart rejects that combination. To collect the metrics over
TLS, set `metricsAgent.sreMetrics.discovery.enabled: false` and an `https://`
URL in `metricsAgent.sreMetrics.url`. metrics-agent trusts only public roots, so
the certificate cannot come from a private CA.
