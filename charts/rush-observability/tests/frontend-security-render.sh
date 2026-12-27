#!/usr/bin/env bash
set -euo pipefail

chart_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
rendered="$(helm template frontend-security "$chart_dir" --set queryApi.config.runtime.environment=production --set queryApi.config.runtime.baseUrl=https://rush.example.com --set queryApi.networkPolicy.allowExternalHttpsEgress=true --set stridedb.mode=external --set stridedb.url=https://db.example.test)"

if grep -q 'Content-Security-Policy' <<<"$rendered"; then
  echo 'Helm must not duplicate the CSP policy baked into the frontend image' >&2
  exit 1
fi
for required in \
  'include /etc/nginx/security-headers.conf;' \
  'readOnlyRootFilesystem: true' \
  'runAsNonRoot: true' \
  'runAsUser: 65532' \
  'allowPrivilegeEscalation: false' \
  'mountPath: /tmp' \
  'name: RUSH_ENVIRONMENT' \
  'value: "production"'; do
  if ! grep -Fq "$required" <<<"$rendered"; then
    echo "rendered frontend security policy is missing: $required" >&2
    exit 1
  fi
done

# A URI part on proxy_pass makes nginx forward the decoded, normalized path, so
# an encoded "/" or ".." inside one path segment would reach a different route.
if [[ "$(grep -cE '^ *proxy_pass ' <<<"$rendered")" != 3 ]] \
  || [[ "$(grep -cF 'proxy_pass http://${QUERY_API_HOST};' <<<"$rendered")" != 3 ]]; then
  echo 'frontend /api/, /auth/ and /prom/ must proxy_pass without a URI part' >&2
  exit 1
fi
grep -Fq 'proxy_pass http://${QUERY_API_HOST}/metrics;' <<<"$(helm template frontend-security "$chart_dir" --set frontend.proxyQueryApiMetrics=true)" || {
  echo 'the exact /metrics proxy must keep forwarding /metrics' >&2
  exit 1
}

# The frontend must not publish the scrape path by default.
if grep -Fq 'location = /metrics' <<<"$rendered"; then
  echo 'frontend proxies the unauthenticated query-api /metrics by default' >&2
  exit 1
fi
if grep -Fq '/metrics"' <<<"$rendered"; then
  echo 'production connectivity tests must not require anonymous scraping' >&2
  exit 1
fi
dev="$(helm template frontend-security "$chart_dir")"
grep -Fq 'wget -q -T 10 -O /dev/null "${QUERY_API_URL}/metrics"' <<<"$dev"
if helm template frontend-security "$chart_dir" --set queryApi.image.tag=0.1.18 --set queryApi.config.secrets.metricsTokenSecret.name=scraper >/dev/null 2>&1; then
  echo 'accepted a scraper secret with an image that ignores it' >&2
  exit 1
fi
private="$(helm template frontend-security "$chart_dir" --set queryApi.image.tag=security-test --set queryApi.config.secrets.metricsTokenSecret.name=scraper --set queryApi.config.secrets.metricsTokenSecret.key=api-token)"
grep -A4 'name: RUSH_QUERY_API_METRICS_TOKEN' <<<"$private" | grep -Fq 'key: "api-token"'
grep -A4 'name: RUSH_QUERY_API_METRICS_TOKEN' <<<"$private" | grep -Fq 'name: "scraper"'
if grep -Fq '/metrics"' <<<"$private"; then
  echo 'connectivity tests must not use the scraper credential' >&2
  exit 1
fi
grep -Fq 'location = /metrics' <<<"$(helm template frontend-security "$chart_dir" --set frontend.proxyQueryApiMetrics=true)" || {
  echo 'frontend.proxyQueryApiMetrics=true did not proxy /metrics' >&2
  exit 1
}

notes="$(<"$chart_dir/templates/NOTES.txt")"
grep -q 'Strict-Transport-Security' <<<"$notes" || {
  echo 'production install notes must document HSTS at the TLS terminator' >&2
  exit 1
}

echo 'frontend nginx and runtime security Helm renders passed'
