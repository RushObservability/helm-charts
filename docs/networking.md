# Networking

[← Documentation](README.md)

## Network isolation

The core chart enables NetworkPolicies for Query API, frontend, anomaly engine,
and drain worker. The stack adds policies for SRE agent,
OpenTelemetry Collector, and Vector.

Default rules allow required component traffic, DNS, and same-namespace
collector ingestion. Query API does not accept traffic from every pod in the
namespace and has no broad Internet egress by default.

Enable broad destinations only when required. Prefer CIDR-specific
`extraEgress` rules when possible:

```yaml
rush:
  queryApi:
    networkPolicy:
      allowExternalHttpsEgress: true   # OIDC/SAML, webhooks, S3 buffer
      allowSmtpEgress: false
      extraIngress: []                 # ingress controller or external collector
      extraEgress: []
    integrations:
      sreAgent:
        enabled: true
        networkPolicy:
          allowExternalHttpsEgress: true # GitHub or an external Kubernetes API
```

LLM provider traffic leaves from query-api, not the SRE agent. Allow query-api
HTTPS egress when a configured provider is outside the cluster.

Standalone StrideDB accepts TCP 9428 from Query API, the drain worker and
the anomaly engine in the same release and namespace. The external-mode
rule allows TCP 9428 to same-namespace pods labeled
`app.kubernetes.io/name: stridedb`. For other destinations, add explicit
`extraEgress` rules for every API and worker that contacts storage. Include
DNS and access to the S3 and workload identity endpoints when applicable.

## Ingress and TLS

The optional Ingress exposes the frontend, which proxies `/api`, `/auth`, and
`/prom`. You can also expose a direct API host for integrations that should not
use the frontend proxy. The direct API host serves every Query API path,
including `/metrics`. Keep this host private or restrict access at the ingress.

```yaml
rush:
  queryApi:
    ingress:
      enabled: true
      className: nginx
      annotations:
        cert-manager.io/cluster-issuer: letsencrypt
      trustedProxyCidrs: [10.42.0.0/16]
      frontend:
        host: rush.example.com
        tls:
          enabled: true
          secretName: rush-tls
      api:
        enabled: true
        host: api.rush.example.com
        tls:
          enabled: true
          secretName: rush-api-tls
```

When `queryApi.config.runtime.baseUrl` is empty, the chart derives it from the
frontend TLS host. `queryApi.ingress.trustedProxyCidrs` is merged into Query API's
trusted proxy list.

If the ingress controller runs outside the release namespace, add an
`extraIngress` rule matching its namespace and pod labels.

## SRE agent transport

Production installs with the agent enabled need trusted HTTPS endpoints in
both directions. Provide TLS listeners in front of the services and allow the
specific proxy addresses and ports in both workloads’ network policies.
Use certificates trusted by the clients. Protect the hop from each proxy to
the workload with an encrypted mesh or a loopback connection.

```yaml
rush:
  queryApi:
    integrations:
      sreAgent:
        enabled: true
        url: https://agent.internal.example.com
        queryApiUrl: https://api.internal.example.com
```

The core chart only needs `queryApi.integrations.sreAgent.url` when talking to
an external agent. Development installs can still use the local HTTP Services.

## Prometheus metrics

Use a Query API image that supports `RUSH_QUERY_API_METRICS_TOKEN`. Versions
through 0.1.18 ignore this setting and expose metrics anonymously. Keep the
NetworkPolicy in place during upgrades and verify that a request without a
token returns 401 before opening any additional access.

Provision a dedicated random token of at least 32 visible ASCII characters
without spaces. Reference the Secret below and configure Prometheus to read
the same token from its own mounted secret as a bearer credential. Scrape
`/metrics` over HTTPS or an encrypted service mesh. Restrict the source pods
to the intended scraper.

```yaml
rush:
  queryApi:
    config:
      secrets:
        metricsTokenSecret:
          name: rush-api-scrape
          key: token
    networkPolicy:
      extraIngress:
        - from:
            - namespaceSelector:
                matchLabels:
                  kubernetes.io/metadata.name: monitoring
              podSelector:
                matchLabels:
                  app.kubernetes.io/name: prometheus
          ports:
            - protocol: TCP
              port: 8080
```

The frontend leaves `/metrics` disabled by default. The admin Capacity page
uses `/api/v1/system/metrics` with a browser session. The Helm connectivity
test checks the public probes without access to the scraper Secret.
