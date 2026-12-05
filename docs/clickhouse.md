# ClickHouse

[← Documentation](README.md)

Rush supports three ClickHouse deployment modes.

The examples below use `rush-observability-stack`, where core settings are
nested under `rush`. If you install the core `rush-observability` chart, remove
the `rush` wrapper.

## TLS

Rush connects to bundled ClickHouse over HTTPS on port 8443. Query API and
its workers verify the server name and certificate using the CA mounted by
the chart. Helm creates a per-installation certificate in
`rushobs-clickhouse-tls` and reuses it on upgrades. The Secret is retained if
you disable generation or uninstall the release.

To use your own certificate, set `clickhouse.tls.generateCertificate=false`
and create `rushobs-clickhouse-tls` in the release namespace with
`tls.crt`, `tls.key`, and `ca.crt`. Include the ClickHouse Service name in the
certificate's DNS SANs. This also works for GitOps renderers that cannot read
the existing Secret at template time. Restart the ClickHouse pods and Rush
workloads after replacing the certificate or CA.

For Altinity overrides, preserve the TLS entries in
`clickhouse.clickhouse.extraPorts`, `extraVolumes` and `extraVolumeMounts`.
If you replace the generated `extraConfig`, include the HTTPS listener and
certificate paths from the chart helper.

Use Query API v0.1.17 or later with this chart. For an existing Helm release,
upgrade with your saved values file or `--reset-then-reuse-values` so Helm picks
up the new defaults. If your values pin an older API image, update the pin or
set `clickhouse.tls.enabled=false` until the API is upgraded. The bundled
database retains its existing HTTP and native listeners for administration.

## Operator-managed

Operator mode uses the bundled Altinity ClickHouse Operator. Use it in
production when you want the operator to manage configuration, storage,
scaling, upgrades, and cluster reconciliation.

```yaml
rush:
  clickhouse:
    mode: operator
    enabled: true
    clickhouse:
      replicasCount: 1
      persistence:
        size: 500Gi
    keeper:
      enabled: true
```

The Altinity dependency reads topology, storage, and resources only under
`clickhouse.clickhouse`. The chart rejects the top-level `clickhouse.replicasCount`,
`clickhouse.shardsCount`, and `clickhouse.persistence` keys, which earlier
examples used but which never took effect: those installs run one replica on a
10 GiB volume. Size the volume before the first install. Growing it later
resizes each replica's PVC and needs a StorageClass with `allowVolumeExpansion`.

Production mode needs ClickHouse Keeper. With `queryApi.config.runtime.environment=production`,
query-api stores SSO replay claims and engine leader leases in Keeper and does
not start without it, so the chart requires `clickhouse.keeper.enabled=true` in
operator mode and rejects standalone mode.

## Standalone

The stack defaults to an operator-free ClickHouse pod with a 20 GiB volume.
Increase its storage with:

```yaml
rush:
  clickhouse:
    mode: standalone
    enabled: false
  clickhouseStandalone:
    persistence:
      storageClass: fast-ssd
      size: 100Gi
```

This creates one StatefulSet, Service, PVC, and configuration Secret. It does
not provide replicated ClickHouse or Keeper-based high availability.

See [the standalone example](../examples/rush-clickhouse-standalone.yaml).

## External

To connect Rush to an existing ClickHouse deployment:

```yaml
rush:
  queryApi:
    networkPolicy:
      # Prefer a CIDR-specific extraEgress rule when possible.
      allowExternalClickHouseEgress: true
  clickhouse:
    enabled: false
    mode: external
    external:
      url: https://clickhouse.example:8443
      # caSecret: rush-clickhouse-ca # If the server uses a private CA.
      credentialsSecret: rush-clickhouse-credentials
      userKey: user
      passwordKey: password
      readCredentialsSecret: rush-clickhouse-read-credentials
      readUserKey: user
      readPasswordKey: password
```

Create both credential Secrets in the release namespace before installation.
For a private CA, set `clickhouse.external.caSecret` to a Secret containing
the PEM bundle under `ca.crt`. Public CA certificates use the client's bundled
trust roots. Outside Helm, set `CLICKHOUSE_URL` to the HTTPS endpoint and
`CLICKHOUSE_CA_FILE` to the PEM bundle path when using a private CA.
The first identity owns migrations and writes. The second must be a different,
SELECT-only user limited to the telemetry tables listed under
`clickhouse.clickhouse.users` in the chart values.

External ClickHouse must set `custom_settings_prefixes` to `rush_`. Query API
refuses to start when it cannot verify that setting, strict row policies, read
grants, or separate read and write identities.

See [the external ClickHouse example](../examples/rush-clickhouse-external.yaml).
