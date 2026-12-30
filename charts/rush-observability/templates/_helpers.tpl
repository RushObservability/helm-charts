{{- define "rush.fullname" -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "rush.labels" -}}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version | replace "+" "_" }}
{{- end -}}

{{/* Stable component resource name. */}}
{{- define "rush.componentName" -}}
{{- printf "%s-%s" (include "rush.fullname" .root) .component | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Immutable labels used by workload selectors and pod templates. */}}
{{- define "rush.selectorLabels" -}}
app.kubernetes.io/component: {{ .component }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- end -}}

{{/* Complete metadata labels for a component resource. */}}
{{- define "rush.componentLabels" -}}
app.kubernetes.io/component: {{ .component }}
{{ include "rush.labels" .root }}
{{- end -}}

{{/* Canonical in-cluster service endpoints. Always use Service ports here. */}}
{{- define "rush.queryApiServiceName" -}}
{{- include "rush.componentName" (dict "root" . "component" "query-api") -}}
{{- end -}}

{{- define "rush.queryApiUrl" -}}
{{- printf "http://%s:%v" (include "rush.queryApiServiceName" .) .Values.queryApi.service.port -}}
{{- end -}}

{{/* Optional stack-managed ingest key that Query API registers at startup. */}}
{{- define "rush.bootstrapIngestApiKeySecretName" -}}
{{- $config := .Values.global.rush.ingestApiKeySecret | default dict -}}
{{- if ($config.name | default "") -}}
{{- $config.name -}}
{{- else if or ($config.autoGenerate | default false) ($config.value | default "") -}}
{{- printf "%s-ingest" .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "rush.sreAgentServiceName" -}}
{{- include "rush.componentName" (dict "root" . "component" "sre-agent") -}}
{{- end -}}

{{/* "true" when the stack-managed SRE agent serves HTTPS itself. */}}
{{- define "rush.sreAgentTlsEnabled" -}}
{{- if dig "tls" "enabled" false . }}true{{- end -}}
{{- end -}}

{{/* Name that the agent certificate must cover when no URL is configured. */}}
{{- define "rush.sreAgentTlsHost" -}}
{{- printf "%s.%s.svc" (include "rush.sreAgentServiceName" .) .Release.Namespace -}}
{{- end -}}

{{- define "rush.sreAgentUrl" -}}
{{- $agent := .Values.queryApi.integrations.sreAgent -}}
{{- if $agent.url -}}
{{- trimSuffix "/" $agent.url -}}
{{- else if include "rush.sreAgentTlsEnabled" $agent -}}
{{- printf "https://%s:%v" (include "rush.sreAgentTlsHost" .) $agent.service.port -}}
{{- else if eq .Values.queryApi.config.runtime.environment "production" -}}
{{- fail "production requires queryApi.integrations.sreAgent.url pointing to a trusted HTTPS endpoint" -}}
{{- else -}}
{{- printf "http://%s:%v" (include "rush.sreAgentServiceName" .) $agent.service.port -}}
{{- end -}}
{{- end -}}

{{/* "true" when nginx, Vector, and metrics-agent must also listen on IPv6. */}}
{{- define "rush.ipv6Enabled" -}}
{{- if dig "networking" "ipv6" "enabled" false .Values.global }}true{{- end -}}
{{- end -}}

{{/* IPv6 equivalent of a 0.0.0.0/0 egress peer; empty while IPv6 is off. */}}
{{- define "rush.ipv6ExternalPeer" -}}
{{- if include "rush.ipv6Enabled" . -}}
- ipBlock:
    cidr: "::/0"
{{- end -}}
{{- end -}}

{{/* DNS servers outside kube-system, for example a node-local resolver. */}}
{{- define "rush.dnsEgressPeers" -}}
{{- range $index, $cidr := (dig "networking" "dnsCidrs" list .Values.global) -}}
{{- if $index }}{{ "\n" }}{{ end -}}
- ipBlock:
    cidr: {{ $cidr | quote }}
{{- end -}}
{{- end -}}

{{/* ClickHouse writer connection environment for Rush application workloads. */}}
{{- define "rush.clickhouseWriteEnv" -}}
- name: CLICKHOUSE_URL
  value: {{ include "rush.clickhouseUrl" . | quote }}
{{- if include "rush.clickhouseCaSecret" . }}
- name: CLICKHOUSE_CA_FILE
  value: /etc/rush-clickhouse-ca/ca.crt
{{- end }}
- name: CLICKHOUSE_USER
  valueFrom:
    secretKeyRef:
      name: {{ include "rush.clickhouseCredentialsSecret" . }}
      key: {{ include "rush.clickhouseUserKey" . }}
- name: CLICKHOUSE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "rush.clickhouseCredentialsSecret" . }}
      key: {{ include "rush.clickhousePasswordKey" . }}
{{- end -}}

{{/* Tenant-scoped SELECT-only ClickHouse identity. */}}
{{- define "rush.clickhouseReadEnv" -}}
- name: CLICKHOUSE_READ_USER
  valueFrom:
    secretKeyRef:
      name: {{ include "rush.clickhouseReadCredentialsSecret" . }}
      key: {{ include "rush.clickhouseReadUserKey" . }}
- name: CLICKHOUSE_READ_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "rush.clickhouseReadCredentialsSecret" . }}
      key: {{ include "rush.clickhouseReadPasswordKey" . }}
{{- end -}}

{{/* Baseline hardened container policy for first-party stateless workloads. */}}
{{- define "rush.hardenedContainerSecurityContext" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop: ["ALL"]
{{- end -}}

{{/*
Layer shared Rush-workload scheduling defaults with a component override.

Maps (nodeSelector and affinity) are deep-merged, with component keys winning.
Lists (tolerations and topologySpreadConstraints) are replaced when the
component supplies that key. Set inheritGlobalScheduling=false on a workload to
ignore every global scheduling default. ClickHouse is intentionally excluded;
its operator/keeper and standalone values remain independent.
*/}}
{{- define "rush.workloadScheduling" -}}
{{- $root := .root -}}
{{- $workload := .workload | default dict -}}
{{- $global := $root.Values.global.scheduling | default dict -}}
{{- $local := $workload.scheduling | default dict -}}
{{- $inherit := true -}}
{{- if hasKey $workload "inheritGlobalScheduling" -}}
{{- $inherit = $workload.inheritGlobalScheduling -}}
{{- end -}}

{{- $nodeSelector := dict -}}
{{- $affinity := dict -}}
{{- $tolerations := list -}}
{{- $topologySpreadConstraints := list -}}
{{- if $inherit -}}
{{- $nodeSelector = deepCopy ($global.nodeSelector | default dict) -}}
{{- $affinity = deepCopy ($global.affinity | default dict) -}}
{{- $tolerations = deepCopy ($global.tolerations | default list) -}}
{{- $topologySpreadConstraints = deepCopy ($global.topologySpreadConstraints | default list) -}}
{{- end -}}

{{- if hasKey $local "nodeSelector" -}}
{{- $nodeSelector = mergeOverwrite $nodeSelector (deepCopy ($local.nodeSelector | default dict)) -}}
{{- end -}}
{{- if hasKey $local "affinity" -}}
{{- $affinity = mergeOverwrite $affinity (deepCopy ($local.affinity | default dict)) -}}
{{- end -}}
{{- if hasKey $local "tolerations" -}}
{{- $tolerations = deepCopy ($local.tolerations | default list) -}}
{{- end -}}
{{- if hasKey $local "topologySpreadConstraints" -}}
{{- $topologySpreadConstraints = deepCopy ($local.topologySpreadConstraints | default list) -}}
{{- end -}}

{{- with $nodeSelector }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with $tolerations }}
tolerations:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with $affinity }}
affinity:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with $topologySpreadConstraints }}
topologySpreadConstraints:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end -}}

{{/* Merge global and component pod annotations. */}}
{{- define "rush.podAnnotations" -}}
{{- $global := deepCopy (.root.Values.global.podAnnotations | default dict) -}}
{{- $local := deepCopy (.workload.podAnnotations | default dict) -}}
{{- $merged := mergeOverwrite $global $local -}}
{{- with $merged }}{{ toYaml . }}{{- end -}}
{{- end -}}

{{/* Merge global and component pod labels without replacing selector labels. */}}
{{- define "rush.podLabels" -}}
{{- $global := deepCopy (.root.Values.global.podLabels | default dict) -}}
{{- $local := deepCopy (.workload.podLabels | default dict) -}}
{{- $merged := mergeOverwrite $global $local -}}
{{- $_ := unset $merged "app.kubernetes.io/component" -}}
{{- $_ := unset $merged "app.kubernetes.io/instance" -}}
{{- with $merged }}{{ toYaml . }}{{- end -}}
{{- end -}}

{{/* Shared pod-spec options with non-empty component values taking priority. */}}
{{- define "rush.podSpecOptions" -}}
{{- $root := .root -}}
{{- $workload := .workload | default dict -}}
{{- $pullSecrets := $root.Values.global.imagePullSecrets | default list -}}
{{- if $workload.imagePullSecrets }}{{- $pullSecrets = $workload.imagePullSecrets -}}{{- end -}}
{{- $priority := $workload.priorityClassName | default $root.Values.global.priorityClassName -}}
{{- $runtime := $workload.runtimeClassName | default $root.Values.global.runtimeClassName -}}
{{- with $pullSecrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with $priority }}
priorityClassName: {{ . | quote }}
{{- end }}
{{- with $runtime }}
runtimeClassName: {{ . | quote }}
{{- end }}
{{- end -}}

{{/* Shared envFrom list; non-empty component values replace the global list. */}}
{{- define "rush.extraEnvFrom" -}}
{{- $items := .root.Values.global.extraEnvFrom | default list -}}
{{- if .workload.extraEnvFrom }}{{- $items = .workload.extraEnvFrom -}}{{- end -}}
{{- with $items }}
envFrom:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end -}}

{{/* Shared extra volume mounts; non-empty component values replace globals. */}}
{{- define "rush.extraVolumeMounts" -}}
{{- $items := .root.Values.global.extraVolumeMounts | default list -}}
{{- if .workload.extraVolumeMounts }}{{- $items = .workload.extraVolumeMounts -}}{{- end -}}
{{- with $items }}{{ toYaml . }}{{- end -}}
{{- end -}}

{{/* Shared extra volumes; non-empty component values replace globals. */}}
{{- define "rush.extraVolumes" -}}
{{- $items := .root.Values.global.extraVolumes | default list -}}
{{- if .workload.extraVolumes }}{{- $items = .workload.extraVolumes -}}{{- end -}}
{{- with $items }}{{ toYaml . }}{{- end -}}
{{- end -}}

{{/* Resolve a component's generated, existing, or default ServiceAccount. */}}
{{- define "rush.serviceAccountName" -}}
{{- $sa := .workload.serviceAccount | default dict -}}
{{- if $sa.name -}}
{{- $sa.name -}}
{{- else if $sa.create -}}
{{- include "rush.componentName" (dict "root" .root "component" .component) -}}
{{- else -}}
default
{{- end -}}
{{- end -}}

{{/* Merge shared and component ServiceAccount annotations. */}}
{{- define "rush.serviceAccountAnnotations" -}}
{{- $global := deepCopy (.root.Values.global.serviceAccount.annotations | default dict) -}}
{{- $local := deepCopy (.workload.serviceAccount.annotations | default dict) -}}
{{- $merged := mergeOverwrite $global $local -}}
{{- with $merged }}{{ toYaml . }}{{- end -}}
{{- end -}}

{{/* Render one optional component ServiceAccount. */}}
{{- define "rush.serviceAccount" -}}
{{- if .workload.serviceAccount.create }}
apiVersion: v1
kind: ServiceAccount
metadata:
  name: {{ include "rush.serviceAccountName" . }}
  labels:
    {{- include "rush.componentLabels" (dict "root" .root "component" .component) | nindent 4 }}
  {{- with (include "rush.serviceAccountAnnotations" .) }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
automountServiceAccountToken: false
{{- end }}
{{- end -}}

{{/* Public browser origin used by SSO, links, and CSRF validation. */}}
{{- define "rush.effectiveBaseUrl" -}}
{{- if .Values.queryApi.config.runtime.baseUrl -}}
{{- trimSuffix "/" .Values.queryApi.config.runtime.baseUrl -}}
{{- else if and .Values.queryApi.ingress.enabled .Values.queryApi.ingress.frontend.enabled .Values.queryApi.ingress.frontend.host -}}
{{- $scheme := ternary "https" "http" .Values.queryApi.ingress.frontend.tls.enabled -}}
{{- printf "%s://%s" $scheme .Values.queryApi.ingress.frontend.host -}}
{{- end -}}
{{- end -}}

{{/* Explicit trusted proxies plus ingress-controller CIDRs. */}}
{{- define "rush.trustedProxyCidrs" -}}
{{- concat (.Values.queryApi.config.runtime.trustedProxyCidrs | default list) (.Values.queryApi.ingress.trustedProxyCidrs | default list) | uniq | join "," -}}
{{- end -}}

{{/* Configurable Deployment rollout policy. Singleton workers use Recreate. */}}
{{- define "rush.deploymentRollout" -}}
{{- $rollout := .rollout -}}
strategy:
  type: {{ $rollout.strategy }}
  {{- if eq $rollout.strategy "RollingUpdate" }}
  rollingUpdate:
    maxUnavailable: {{ $rollout.maxUnavailable }}
    maxSurge: {{ $rollout.maxSurge }}
  {{- end }}
minReadySeconds: {{ $rollout.minReadySeconds }}
progressDeadlineSeconds: {{ $rollout.progressDeadlineSeconds }}
revisionHistoryLimit: {{ $rollout.revisionHistoryLimit }}
{{- end -}}

{{/* Configurable DaemonSet rollout policy for node-local collectors. */}}
{{- define "rush.daemonSetRollout" -}}
{{- $rollout := .rollout -}}
updateStrategy:
  type: {{ $rollout.strategy }}
  {{- if eq $rollout.strategy "RollingUpdate" }}
  rollingUpdate:
    maxUnavailable: {{ $rollout.maxUnavailable }}
    maxSurge: {{ $rollout.maxSurge }}
  {{- end }}
minReadySeconds: {{ $rollout.minReadySeconds }}
revisionHistoryLimit: {{ $rollout.revisionHistoryLimit }}
{{- end -}}

{{/* HTTP startup/readiness/liveness probe body. The caller owns the probe key. */}}
{{- define "rush.httpProbe" -}}
{{- $probe := .probe -}}
httpGet:
  path: {{ $probe.path }}
  port: {{ .port }}
  scheme: {{ $probe.scheme | default "HTTP" }}
initialDelaySeconds: {{ $probe.initialDelaySeconds }}
periodSeconds: {{ $probe.periodSeconds }}
timeoutSeconds: {{ $probe.timeoutSeconds }}
failureThreshold: {{ $probe.failureThreshold }}
successThreshold: {{ $probe.successThreshold }}
{{- end -}}

{{/* Shared durable ingest-buffer contract for API pods and the drain worker. */}}
{{- define "rush.queryApiBufferEnv" -}}
{{- $root := .root -}}
{{- $buffer := $root.Values.queryApi.config.ingest.buffer -}}
{{- $drainOnly := .drainOnly | default false -}}
- name: RUSH_SPOOL_MAX_BYTES
  value: {{ $buffer.maxBytes | int64 | quote }}
- name: RUSH_BUFFER_BACKEND
  value: {{ $buffer.backend | quote }}
- name: RUSH_BUFFER_REQUIRE_OBJECT_STORE
  value: {{ eq $buffer.backend "object_store" | quote }}
- name: RUSH_EXPECTED_QUERY_API_REPLICAS
  value: {{ $root.Values.queryApi.replicas | quote }}
- name: RUSH_RUN_REPLAYER
  value: {{ or $drainOnly (not $root.Values.queryApi.drainWorker.enabled) | quote }}
{{- if $drainOnly }}
- name: RUSH_DRAIN_WORKER_ONLY
  value: "true"
{{- end }}
{{- if eq $buffer.backend "object_store" }}
{{- /* query-api rejects an empty endpoint at startup. Absent means AWS S3. */}}
{{- with $buffer.objectStore.endpoint }}
- name: RUSH_BUFFER_S3_ENDPOINT
  value: {{ . | quote }}
{{- end }}
- name: RUSH_BUFFER_S3_BUCKET
  value: {{ $buffer.objectStore.bucket | quote }}
- name: RUSH_BUFFER_S3_PREFIX
  value: {{ $buffer.objectStore.prefix | quote }}
- name: RUSH_BUFFER_S3_REGION
  value: {{ $buffer.objectStore.region | quote }}
{{- /* query-api uses the AWS credential chain only when both key variables are
absent, so role mode must not render them, not even empty. */}}
{{- if ne (dig "credentialsMode" "secret" $buffer.objectStore) "role" }}
- name: RUSH_BUFFER_S3_ACCESS_KEY
  valueFrom:
    secretKeyRef:
      name: {{ $buffer.objectStore.credentialsSecret.name }}
      key: {{ $buffer.objectStore.credentialsSecret.accessKeyKey }}
- name: RUSH_BUFFER_S3_SECRET_KEY
  valueFrom:
    secretKeyRef:
      name: {{ $buffer.objectStore.credentialsSecret.name }}
      key: {{ $buffer.objectStore.credentialsSecret.secretKeyKey }}
{{- end }}
{{- end }}
{{- end -}}

{{/* Render a policy/v1 PodDisruptionBudget for one component. */}}
{{- define "rush.podDisruptionBudget" -}}
{{- if .pdb.enabled }}
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: {{ include "rush.componentName" (dict "root" .root "component" (printf "%s-pdb" .component)) }}
  labels:
    {{- include "rush.componentLabels" (dict "root" .root "component" .component) | nindent 4 }}
spec:
  {{ .pdb.type }}: {{ .pdb.value }}
  selector:
    matchLabels:
      {{- include "rush.selectorLabels" (dict "root" .root "component" .component) | nindent 6 }}
{{- end }}
{{- end -}}

{{/*
Render an immutable OCI digest when supplied, otherwise an explicit tag. The
digest is deliberately separate from repository so values remain readable and
policy validation can distinguish immutable production configuration.
*/}}
{{- define "rush.imageRepository" -}}
{{- $source := required "image.repository is required" .image.repository -}}
{{- $registry := default "" .root.Values.global.image.registry -}}
{{- if and $registry (not (regexMatch "^[A-Za-z0-9][A-Za-z0-9._-]*(:[0-9]+)?(/[A-Za-z0-9][A-Za-z0-9._-]*)*/?$" $registry)) -}}
{{- fail "global.image.registry must be a registry host with an optional port or path, without a URL scheme" -}}
{{- end -}}
{{- $registry = trimSuffix "/" $registry -}}
{{- if $registry -}}
{{- $parts := splitList "/" $source -}}
{{- $first := first $parts -}}
{{- $repository := $source -}}
{{- if and (gt (len $parts) 1) (or (contains "." $first) (contains ":" $first) (eq $first "localhost")) -}}
{{- $repository = join "/" (rest $parts) -}}
{{- end -}}
{{- printf "%s/%s" $registry $repository -}}
{{- else -}}
{{- $source -}}
{{- end -}}
{{- end -}}

{{- define "rush.image" -}}
{{- $image := .image -}}
{{- $repository := include "rush.imageRepository" (dict "root" .root "image" $image) -}}
{{- $digest := default "" $image.digest -}}
{{- if $digest -}}
{{- if not (regexMatch "^sha256:[0-9a-f]{64}$" $digest) -}}
{{- fail (printf "invalid image digest for %s: expected sha256 followed by 64 lowercase hex characters" $repository) -}}
{{- end -}}
{{- printf "%s@%s" $repository $digest -}}
{{- else -}}
{{- $tag := default .defaultTag $image.tag -}}
{{- if or (not $tag) (eq $tag "latest") (hasPrefix "latest-" $tag) -}}
{{- fail (printf "floating or empty image tag is not allowed for %s" $repository) -}}
{{- end -}}
{{- printf "%s:%s" $repository $tag -}}
{{- end -}}
{{- end -}}

{{/*
ClickHouse service DNS name inside the cluster. The Altinity operator names the
CHI service clickhouse-<CHI name>; the standalone StatefulSet uses the same name.
*/}}
{{- define "rush.clickhouseService" -}}
{{- if eq .Values.clickhouse.mode "operator" -}}
{{- $name := .Values.clickhouse.fullnameOverride -}}
{{- if not $name -}}
{{- if contains "clickhouse" .Release.Name -}}
{{- $name = .Release.Name -}}
{{- else -}}
{{- $name = printf "%s-clickhouse" .Release.Name -}}
{{- end -}}
{{- end -}}
{{- printf "clickhouse-%s" $name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "clickhouse-%s-clickhouse" .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{/* URL used by Rush workloads to reach ClickHouse. */}}
{{- define "rush.clickhouseUrl" -}}
{{- if eq .Values.clickhouse.mode "external" -}}
{{- required "clickhouse.external.url is required when clickhouse.mode=external" .Values.clickhouse.external.url -}}
{{- else if .Values.clickhouse.tls.enabled -}}
https://{{ include "rush.clickhouseService" . }}:8443
{{- else -}}
http://{{ include "rush.clickhouseService" . }}:8123
{{- end -}}
{{- end -}}

{{- define "rush.clickhouseCaSecret" -}}
{{- if eq .Values.clickhouse.mode "external" -}}
{{- .Values.clickhouse.external.caSecret | default "" -}}
{{- else if .Values.clickhouse.tls.enabled -}}
rushobs-clickhouse-tls
{{- end -}}
{{- end -}}

{{- define "rush.clickhouseCaVolume" -}}
{{- with (include "rush.clickhouseCaSecret" .) -}}
- name: clickhouse-ca
  secret:
    secretName: {{ . | quote }}
    items:
      - key: ca.crt
        path: ca.crt
{{- end -}}
{{- end -}}

{{- define "rush.clickhouseCaMount" -}}
{{- if include "rush.clickhouseCaSecret" . -}}
- name: clickhouse-ca
  mountPath: /etc/rush-clickhouse-ca
  readOnly: true
{{- end -}}
{{- end -}}

{{/*
Extra CA certificates for Query API and its drain worker. SSL_CERT_DIR lists the
system directory first, so the public roots stay trusted. SSL_CERT_FILE would
replace them.
*/}}
{{- define "rush.caBundle" -}}
{{- $bundle := .Values.queryApi.caBundle | default dict -}}
{{- if or $bundle.configMapName $bundle.secretName }}true{{- end -}}
{{- end -}}

{{- define "rush.caBundleEnv" -}}
{{- if include "rush.caBundle" . -}}
- name: SSL_CERT_DIR
  value: /etc/ssl/certs:/etc/rush-ca-bundle
{{- end -}}
{{- end -}}

{{- define "rush.caBundleVolume" -}}
{{- if include "rush.caBundle" . -}}
{{- $bundle := .Values.queryApi.caBundle -}}
- name: ca-bundle
  {{- if $bundle.configMapName }}
  configMap:
    name: {{ $bundle.configMapName | quote }}
  {{- else }}
  secret:
    secretName: {{ $bundle.secretName | quote }}
  {{- end }}
    items:
      - key: {{ $bundle.key | default "ca.crt" | quote }}
        path: ca.crt
{{- end -}}
{{- end -}}

{{- define "rush.caBundleMount" -}}
{{- if include "rush.caBundle" . -}}
- name: ca-bundle
  mountPath: /etc/rush-ca-bundle
  readOnly: true
{{- end -}}
{{- end -}}

{{/*
"true" when an image tag is a release older than the given version. Digests and
custom tags do not tell the version, so they pass.
*/}}
{{- define "rush.imageOlderThan" -}}
{{- $tag := default .defaultTag .image.tag -}}
{{- if and (not .image.digest) (regexMatch "^v?[0-9]+[.][0-9]+[.][0-9]+$" $tag) -}}
{{- if semverCompare (printf "<%s" .version) $tag }}true{{- end -}}
{{- end -}}
{{- end -}}

{{/* Secret containing ClickHouse credentials for Rush workloads. */}}
{{- define "rush.clickhouseCredentialsSecret" -}}
{{- if eq .Values.clickhouse.mode "external" -}}
{{- required "clickhouse.external.credentialsSecret is required when clickhouse.mode=external" .Values.clickhouse.external.credentialsSecret -}}
{{- else -}}
rushobs-clickhouse-credentials
{{- end -}}
{{- end -}}

{{- define "rush.clickhouseUserKey" -}}
{{- if eq .Values.clickhouse.mode "external" }}{{ .Values.clickhouse.external.userKey }}{{ else }}user{{ end -}}
{{- end -}}

{{- define "rush.clickhousePasswordKey" -}}
{{- if eq .Values.clickhouse.mode "external" }}{{ .Values.clickhouse.external.passwordKey }}{{ else }}password{{ end -}}
{{- end -}}

{{/* SELECT-only identity used for tenant-scoped telemetry reads. */}}
{{- define "rush.clickhouseReadCredentialsSecret" -}}
{{- if eq .Values.clickhouse.mode "external" -}}
{{- required "clickhouse.external.readCredentialsSecret is required when clickhouse.mode=external" .Values.clickhouse.external.readCredentialsSecret -}}
{{- else -}}
rushobs-clickhouse-read-credentials
{{- end -}}
{{- end -}}

{{- define "rush.clickhouseReadUserKey" -}}
{{- if eq .Values.clickhouse.mode "external" }}{{ .Values.clickhouse.external.readUserKey }}{{ else }}user{{ end -}}
{{- end -}}

{{- define "rush.clickhouseReadPasswordKey" -}}
{{- if eq .Values.clickhouse.mode "external" }}{{ .Values.clickhouse.external.readPasswordKey }}{{ else }}password{{ end -}}
{{- end -}}

{{/*
Build the ClickHouse S3 disk endpoint from the single `global.storage.s3` config.
- Custom endpoint set (MinIO/RustFS/etc.): path-style "<endpoint>/<bucket>/clickhouse/"
- Blank endpoint (AWS native): virtual-hosted "https://<bucket>.s3.<region>.amazonaws.com/clickhouse/"
*/}}
{{- define "rush.s3Endpoint" -}}
{{- $s3 := .Values.global.storage.s3 -}}
{{- if $s3.endpoint -}}
{{- printf "%s/%s/clickhouse/" (trimSuffix "/" $s3.endpoint) $s3.bucket -}}
{{- else -}}
{{- printf "https://%s.s3.%s.amazonaws.com/clickhouse/" $s3.bucket $s3.region -}}
{{- end -}}
{{- end -}}

{{/*
Generate the entire ClickHouse extra server config (config.d/extra_config.xml) from
the single source of truth `global.storage.s3`. Users enable S3 tiering with only
that block. The chart wires the ClickHouse storage_configuration (S3 disk, cache,
and cold volume) automatically, with no hand-written XML. When s3.enabled is false,
only the local-disk `tiered` policy is
emitted (required so tables created with storage_policy='tiered' don't fail).

Invoked from clickhouse.clickhouse.extraConfig, which the Altinity subchart renders
through `tpl`. Reads `.Values.global.storage` (shared with subcharts via global) and
`.Values.clickhouse.*` cache sizes (subchart-scoped).
*/}}
{{- define "rush.clickhouseExtraConfig" -}}
{{- $s3 := .Values.global.storage.s3 -}}
{{- /* Operator mode renders this inside the Altinity subchart, where
.Values.clickhouse is already the server block. Standalone mode renders it from
this chart, where the same settings live one level down in clickhouse.clickhouse. */ -}}
{{- $ch := .Values.clickhouse -}}
{{- $tls := .Values.tls -}}
{{- if kindIs "map" (get $ch "clickhouse") -}}
{{- $tls = $ch.tls -}}
{{- $ch = get $ch "clickhouse" -}}
{{- end -}}
<clickhouse>
  {{- if and $tls $tls.enabled }}
  <https_port>8443</https_port>
  <openSSL>
    <server>
      <certificateFile>/etc/clickhouse-server/rush-tls/tls.crt</certificateFile>
      <privateKeyFile>/etc/clickhouse-server/rush-tls/tls.key</privateKeyFile>
    </server>
  </openSSL>
  {{- end }}
  <!-- Required for the per-query rush_tenant_id row-policy setting. This helper
       is rendered into config.d in both operator and standalone modes. -->
  <custom_settings_prefixes>rush_</custom_settings_prefixes>
  <!-- KeeperMap is the linearizable one-time-claim store used by SSO when
       query-api has multiple replicas. The engine remains unused for a
       single-replica deployment unless queryApi.config.authentication.ssoReplayStore=keeper. -->
  <keeper_map_path_prefix>/rush</keeper_map_path_prefix>
  <!-- The operator's default log level is `debug`, which writes every executed
       query (full SQL, including user search terms) to the server log as
       `<Debug> executeQuery`. Vector tails that log back into the `logs` table,
       so each search re-ingested its own term and became searchable. `information`
       keeps warnings/errors but drops the per-query debug spam. Override via
       clickhouse.clickhouse.logLevel. -->
  <logger>
    <level>{{ $ch.logLevel | default "information" }}</level>
  </logger>
  <mark_cache_size>{{ $ch.markCacheSize | int64 }}</mark_cache_size>
  <uncompressed_cache_size>{{ $ch.uncompressedCacheSize | int64 }}</uncompressed_cache_size>
  <!-- Text-index cache budgets (26.6+). ClickHouse defaults are 1+1+2 GiB — too
       large next to the 2 GiB mark cache inside the 8Gi memory baseline. Queries
       only use these global caches because the default profile (extraUsers) sets
       use_text_index_{tokens,header,postings,dictionary}_cache=1. -->
  <text_index_tokens_cache_size>{{ $ch.textIndexTokensCacheSize | int64 }}</text_index_tokens_cache_size>
  <text_index_header_cache_size>{{ $ch.textIndexHeaderCacheSize | int64 }}</text_index_header_cache_size>
  <text_index_postings_cache_size>{{ $ch.textIndexPostingsCacheSize | int64 }}</text_index_postings_cache_size>
  <storage_configuration>
    {{- if $s3.enabled }}
    <disks>
      <s3>
        <type>s3</type>
        <endpoint>{{ include "rush.s3Endpoint" . }}</endpoint>
        {{- if $s3.access_key_id }}
        <access_key_id>{{ $s3.access_key_id }}</access_key_id>
        <secret_access_key>{{ $s3.secret_access_key }}</secret_access_key>
        <use_environment_credentials>0</use_environment_credentials>
        {{- else }}
        <!-- Keyless: credentials come from the pod's IAM role (IRSA / EKS Pod Identity) -->
        <use_environment_credentials>1</use_environment_credentials>
        {{- end }}
        <region>{{ $s3.region }}</region>
        <metadata_path>/var/lib/clickhouse/disks/s3/</metadata_path>
        <!-- Skip the startup write-test: with keyless auth the pod only has creds
             once running as its IAM-bound SA, so a startup probe would crash-loop. -->
        <skip_access_check>1</skip_access_check>
      </s3>
      <s3_cache>
        <type>cache</type>
        <disk>s3</disk>
        <path>/var/lib/clickhouse/s3_cache/</path>
        <max_size>{{ $ch.s3CacheSize | int64 }}</max_size>
      </s3_cache>
    </disks>
    {{- end }}
    <policies>
      <tiered>
        <volumes>
          <!-- Hot volume MUST be named `default` so tables on the built-in `default`
               policy can switch to `tiered` (ClickHouse requires the new policy to
               contain a volume named `default`). -->
          <default>
            <disk>default</disk>
            <max_data_part_size_bytes>1073741824</max_data_part_size_bytes>
          </default>
          {{- if $s3.enabled }}
          <cold>
            <disk>s3_cache</disk>
          </cold>
          {{- end }}
        </volumes>
        {{- if $s3.enabled }}
        <move_factor>0.2</move_factor>
        {{- end }}
      </tiered>
    </policies>
  </storage_configuration>
</clickhouse>
{{- end -}}
