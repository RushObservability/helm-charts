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

{{- define "rush.sreAgentUrl" -}}
{{- $agent := .Values.queryApi.integrations.sreAgent -}}
{{- if $agent.url -}}
{{- trimSuffix "/" $agent.url -}}
{{- else if eq .Values.queryApi.config.runtime.environment "production" -}}
{{- fail "production requires queryApi.integrations.sreAgent.url pointing to a trusted HTTPS endpoint" -}}
{{- else -}}
{{- printf "http://%s:%v" (include "rush.sreAgentServiceName" .) $agent.service.port -}}
{{- end -}}
{{- end -}}

{{- define "rush.stridedbUrl" -}}
{{- if eq .Values.stridedb.mode "standalone" -}}
{{- printf "http://%s:9428" (include "rush.componentName" (dict "root" . "component" "stridedb")) -}}
{{- else -}}
{{- required "stridedb.url is required for external storage" .Values.stridedb.url -}}
{{- end -}}
{{- end -}}

{{- define "rush.stridedbEnv" -}}
- name: STRIDEDB_URL
  value: {{ include "rush.stridedbUrl" . | quote }}
{{- if eq .Values.stridedb.mode "standalone" }}
- name: STRIDEDB_RETRY_RECEIPTS
  value: "true"
{{- end }}
{{ include "rush.stridedbTokens" . }}
{{- end -}}

{{- define "rush.stridedbTokens" -}}
- name: STRIDEDB_CONTROL_TOKEN
  valueFrom:
    secretKeyRef:
      name: {{ .Values.stridedb.existingSecret | quote }}
      key: {{ .Values.stridedb.controlTokenKey | quote }}
- name: STRIDEDB_MAINTENANCE_TOKEN
  valueFrom:
    secretKeyRef:
      name: {{ .Values.stridedb.existingSecret | quote }}
      key: {{ .Values.stridedb.maintenanceTokenKey | quote }}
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
component supplies that key. Set inheritGlobalScheduling=false to opt out.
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
- name: RUSH_BUFFER_S3_ENDPOINT
  value: {{ $buffer.objectStore.endpoint | quote }}
- name: RUSH_BUFFER_S3_BUCKET
  value: {{ $buffer.objectStore.bucket | quote }}
- name: RUSH_BUFFER_S3_PREFIX
  value: {{ $buffer.objectStore.prefix | quote }}
- name: RUSH_BUFFER_S3_REGION
  value: {{ $buffer.objectStore.region | quote }}
{{- if $buffer.objectStore.credentialsSecret.name }}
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
