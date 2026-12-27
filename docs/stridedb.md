# Deploy Rush with StrideDB

The core chart and the full stack deploy a single StrideDB node by default.
Query API, the drain worker and the anomaly engine use the same private
Service and Secret. Collectors send telemetry to Query API. The frontend and
collectors receive no database credentials.

**Start with a new release and namespace for a migration.** Helm does not
copy existing data. See [the cutover steps](#upgrade-from-clickhouse) before
upgrading an installation that owns a database.

## Build the Linux images

This branch uses local development image names. Query API releases through
0.1.18 expect ClickHouse. Use matching source trees with StrideDB's control,
maintenance, tenant block and retry receipt support, and the native Query API
client. The API image must include both `rush-api` and `anomaly_engine`.
Build from the root of this checkout with paths to those sources.

```sh
docker build -t localhost/rushobservability/stridedb:stride-dev \
  -f build/stridedb.Dockerfile "$STRIDEDB_SOURCE"
docker build -t localhost/rushobservability/query-api:stride-dev \
  --build-arg RUST_IMAGE=rust:1.95.0-slim-bookworm@sha256:d7482085ff5b415f84dba5647ae71606650bdef00db7aeb69f4b3d170c3e4082 \
  "$QUERY_API_SOURCE"
```

For a local Linux cluster, preload both images on all eligible nodes. For
example, use `kind load docker-image` with the two full image references.
For a remote cluster, build for the nodes' architecture, push to your
registry and set both image overrides in your stack values file. Use unique
tags or digests for each build. The local tags are not published releases.

```yaml
rush:
  queryApi:
    image:
      repository: registry.example.com/rush/query-api
      tag: "my-native-build"
  stridedb:
    image:
      repository: registry.example.com/rush/stridedb
      tag: "my-native-build"
    persistence:
      storageClass: gp3
      size: 500Gi
```

For the core chart, remove the outer `rush:` level. Configure private pull
credentials with `global.imagePullSecrets` at the top level of either chart.

## Prepare credentials and install

Create the namespace first. Use two distinct random token files, each at
least 32 bytes long with no trailing newline. For an external service,
use the tokens already configured on that service. Preserve them for upgrades.

```sh
kubectl create namespace observability
kubectl -n observability create secret generic rush-stridedb \
  --from-file=control=/secure/stride-control \
  --from-file=maintenance=/secure/stride-maintenance

helm dependency build charts/rush-observability-stack
helm install rush charts/rush-observability-stack -n observability \
  -f examples/rush-stack.yaml -f my-stack-values.yaml --wait --timeout 15m
helm test rush -n observability --logs
kubectl -n observability get pods,pvc
```

Omit `-f my-stack-values.yaml` when using preloaded images and the default
StorageClass. Check Query API's `/readyz`, `rush_stridedb_up` and a write
followed by a search. A release named `rush` uses `rush-stridedb:9428`.
The Service is headless and private. Use a network plugin that enforces
NetworkPolicy to limit access to the three Rush clients. Standalone mode
uses HTTP in the cluster and is intended for development.

## Storage and S3 offload

The StatefulSet writes to `/data/stridedb` on a dedicated 100 GiB
ReadWriteOnce claim by default. The claim survives uninstall. Use
`stridedb.persistence.existingClaim` to mount a restored volume. Keep this
claim separate from the API ingest and audit queues. Size it before install.
StatefulSet claim templates cannot be resized in place by Helm. A single
node has downtime during replacement. Back up the volume and test restore.

For optional tiering, use an exclusive S3 prefix and assign workload identity
to the StrideDB service account. For a release named `rush`, its default name
is `rush-stridedb`. Scope list access to that prefix and grant object read,
write and deletion there. Allow network access to S3 and the identity
provider. [Example values](../examples/rush-s3-tiering.yaml) keep data local
for 14 days and make older segments and their indexes eligible for offload.
Retention still controls deletion. The default disk size is for development.
Size it for the hot data, indexes, write-ahead log and operational headroom.
Offload does not replace backups or the Query API ingest buffer.

## External service and production

Production requires a trusted HTTPS endpoint. Run the service behind a
trusted TLS endpoint and supply the same Secret as above. The following
core values allow outbound HTTPS. For a narrower policy, use explicit
`extraEgress` rules for each enabled client. The drain worker uses the
Query API policy. See [networking](networking.md).

```yaml
stridedb:
  mode: external
  url: https://stridedb.example.com
  existingSecret: rush-stridedb
queryApi:
  networkPolicy:
    allowExternalHttpsEgress: true
anomalyEngine:
  networkPolicy:
    allowExternalHttpsEgress: true
```

External mode creates no database workload, volume, service account or
Service. Configure offload on that service. The API still needs a native image.

## Upgrade from ClickHouse

Prefer a parallel installation. When upgrading in place, Helm checks the
live Query API for `CLICKHOUSE_URL` and stops until you explicitly set
`stridedb.migrationPrepared=true`. Offline rendering cannot check live
objects. Never rely on this check alone to protect a database.

1. Stop incoming writes, drain ingest and audit on every replica and back up
   the data, claims, bootstrap Secret and signing keys. Preserve the old
   database outside the release before Helm removes resources it used to own.
2. Stop old writers. Use the API repository's offline
   `scripts/import-stridedb-control.py` against an empty control store if
   preserving users, settings and audit history. Historical telemetry needs
   a separate migration. Keep the source available for reads and rollback.
3. For object-store buffering, grant the API and drain worker
   `s3:ListBucket` for the new prefix plus
   `s3:GetObject`, `s3:PutObject` and `s3:DeleteObject` for its objects.
   **A policy limited to `ingest/*` must also allow `ingest-stridedb/*`.**
   The API appends `-stridedb` to the configured directory name. Leave the
   configured prefix at `ingest/`. For `team/ingest/`, grant
   `team/ingest-stridedb/*`. Check the bucket policy, role and any KMS key.
   Missing list access prevents startup when the object store is required.
4. Remove `clickhouse`, `clickhouseStandalone`, `global.storage` and old
   SSO replay-store settings. Configure the storage mode, Secret and images.
   Use `--reset-values` with the updated file.
   The disk queue is now `queue-stridedb/`. Drain any legacy `*.spool` files
   with their original release. Never rename or mix the queues.
5. Verify users, dashboards, saved views, audit continuity, ingest and search
   before resuming traffic. If rolling back, pause writes again and preserve
   all data received since cutover. The old backend has no copy of those writes.
