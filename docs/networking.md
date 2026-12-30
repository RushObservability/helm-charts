# Networking

[← Documentation](README.md)

## Network isolation

The core chart enables NetworkPolicies for Query API, frontend, anomaly engine,
drain worker, and standalone ClickHouse. The stack adds policies for SRE agent,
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
      allowExternalClickHouseEgress: false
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

External ClickHouse needs
`allowExternalClickHouseEgress` or an explicit rule. The chart fails rendering
when a required external service would be unreachable.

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

Production installs with the agent enabled need trusted HTTPS in both
directions. Query API verifies the certificate and the host name.

### Query API to the agent

The agent can serve HTTPS itself. This needs SRE agent 0.2.6 or newer. With
cert-manager, reference an existing issuer and give Query API the CA:

```yaml
rush:
  queryApi:
    caBundle:
      configMapName: rush-private-ca # key ca.crt
    integrations:
      sreAgent:
        enabled: true
        tls:
          enabled: true
          certManager:
            issuerRef:
              name: private-ca
              kind: ClusterIssuer
```

The chart creates a `Certificate` for `<release>-sre-agent.<namespace>.svc` and
sends Query API to that name. The chart does not install cert-manager or create
an issuer. Without cert-manager, set `tls.existingSecret` to a
`kubernetes.io/tls` Secret whose certificate covers that name. If the
certificate has a different name, set `sreAgent.url` to a URL with that name.

The agent loads a renewed certificate without a restart. During the first
rollout, calls to the agent fail until both workloads use HTTPS.

You can also keep a TLS proxy in front of the agent and set only `sreAgent.url`.
Protect the hop from the proxy to the pod with an encrypted mesh or a loopback
connection.

The core chart only needs `queryApi.integrations.sreAgent.url` when talking to
an external agent. Development installs can still use the local HTTP Services.

### The agent to Query API

Query API does not serve HTTPS itself. Put a TLS listener in front of it and set
`sreAgent.queryApiUrl`:

```yaml
rush:
  queryApi:
    integrations:
      sreAgent:
        queryApiUrl: https://api.internal.example.com
```

Allow the proxy addresses and ports in the network policies of both workloads.
The agent trusts the public roots. For a private CA, mount the certificate with
`sreAgent.extraVolumes` and `sreAgent.extraVolumeMounts`, and add its directory
to `sreAgent.env`, for example `SSL_CERT_DIR: /etc/ssl/certs:/etc/private-ca`.

### Private certificate authorities

`queryApi.caBundle` adds CA certificates for Query API and its drain worker. The
public roots stay trusted. Set `configMapName` or `secretName`, not both.

- Use a trust-manager target or a separate copy of the root certificate. Do not
  use `ca.crt` from the agent's own Secret: that Secret also holds the private
  key, and its CA changes at the same moment as the certificate.
- Restart Query API and the drain worker after a CA change.
- Limit who can edit the object. A person who can change it controls which
  servers Query API trusts.
- The bundle applies to HTTPS clients. SMTP does not use it.

## Private LLM providers

In production, Query API refuses an LLM provider that resolves to a private
address. To allow one, list its exact hostname:

```yaml
rush:
  queryApi:
    config:
      llm:
        privateAllowlist: [llm.corp.example.com]
```

An entry cannot be an IP address, a network, a URL, or a wildcard. Write
internationalized names in their `xn--` form. Listed hosts can use private
networks, but not loopback or link-local addresses, and still need HTTPS. Add an
`extraEgress` rule for the provider, and `queryApi.caBundle` if its certificate
comes from a private CA. This needs Query API 0.1.21 or newer.

## IPv6 clusters

Turn on one switch when pods have IPv6 addresses:

```yaml
global:
  networking:
    ipv6:
      enabled: true
```

The frontend, Vector, and metrics-agent then listen on IPv6 and IPv4. Each
enabled `allowExternal*Egress` or `allowSmtpEgress` rule also allows `::/0`. The
switch is off by default, because these programs do not start on a node with
IPv6 disabled. The other Rush workloads need no switch. If you set
`metricsAgent.ui.address`, clear it.

Add your IPv6 pod or ingress ranges to `trustedProxyCidrs`, and use IPv6 blocks
in your own `extraEgress` rules.

Query API and the agent listen on all addresses. To limit them to one address,
set `RUSH_LISTEN_ADDR` in `queryApi.config.runtime.extraEnv` or
`SRE_AGENT_LISTEN_ADDR` in `sreAgent.env`. Each value is one IP address without a
port. A loopback address makes the Kubernetes probes fail.

### EKS Auto Mode

EKS Auto Mode runs DNS as a service on each node, not as pods in `kube-system`.
The default DNS rules do not match it, so allow the cluster DNS address. Read it
from any pod:

```bash
kubectl run dns-check --rm -i --restart=Never --image=busybox:1.38.0 \
  -- cat /etc/resolv.conf
```

```yaml
global:
  networking:
    ipv6:
      enabled: true
    dnsCidrs: ["fd00:100::a/128"] # the nameserver, as a /128 or /32
```

IPv4 clusters with EKS Auto Mode need `dnsCidrs` too.

In an EKS IPv6 cluster, pods also get a route to IPv4 addresses, and network
policies do not filter that traffic. To close it, set
`spec.advancedNetworking.enableV4Egress: false` in the NodeClass. Services that
have only IPv4 addresses then stop working:

| Service | Result |
|---|---|
| GitHub | The GitHub App integration needs NAT64 and DNS64 |
| Default S3 endpoint | Set `endpoint: https://s3.dualstack.<region>.amazonaws.com` |
| Regional STS endpoint | IRSA fails; use [EKS Pod Identity](reliability.md#s3-access-with-an-iam-role) |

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
