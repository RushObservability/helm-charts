{{/* Stack-specific helpers. Core Rush helpers are provided by the dependency. */}}
{{- define "rush.stackQueryApiServiceName" -}}
{{- default (printf "%s-query-api" .Release.Name) .Values.global.rush.queryApi.serviceName | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "rush.stackQueryApiUrl" -}}
{{- printf "http://%s:%v" (include "rush.stackQueryApiServiceName" .) .Values.global.rush.queryApi.port -}}
{{- end -}}

{{/* Existing ingest Secret, or the release-owned generated/value Secret. */}}
{{- define "rush.stackIngestApiKeySecretName" -}}
{{- if .Values.global.rush.ingestApiKeySecret.name -}}
{{- .Values.global.rush.ingestApiKeySecret.name -}}
{{- else if or .Values.global.rush.ingestApiKeySecret.autoGenerate .Values.global.rush.ingestApiKeySecret.value -}}
{{- printf "%s-ingest" .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "rush.stackClickhouseService" -}}
{{- $ch := .Values.rush.clickhouse -}}
{{- if eq $ch.mode "standalone" -}}
{{- printf "%s-clickhouse" .Release.Name -}}
{{- else -}}
{{- $name := $ch.fullnameOverride | default "" -}}
{{- if not $name -}}
  {{- if contains "clickhouse" .Release.Name -}}
    {{- $name = .Release.Name -}}
  {{- else -}}
    {{- $name = printf "%s-clickhouse" .Release.Name -}}
  {{- end -}}
{{- end -}}
{{- printf "%s-service" $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "rush.stackClickhouseUrl" -}}
{{- if eq .Values.rush.clickhouse.mode "external" -}}
{{- required "rush.clickhouse.external.url is required in external mode" .Values.rush.clickhouse.external.url -}}
{{- else -}}
{{- printf "http://%s:8123" (include "rush.stackClickhouseService" .) -}}
{{- end -}}
{{- end -}}

{{- define "rush.stackClickhouseWriteEnv" -}}
- name: CLICKHOUSE_URL
  value: {{ include "rush.stackClickhouseUrl" . | quote }}
- name: CLICKHOUSE_USER
  valueFrom:
    secretKeyRef:
      name: {{ if eq .Values.rush.clickhouse.mode "external" }}{{ required "rush.clickhouse.external.credentialsSecret is required in external mode" .Values.rush.clickhouse.external.credentialsSecret }}{{ else }}rushobs-clickhouse-credentials{{ end }}
      key: {{ if eq .Values.rush.clickhouse.mode "external" }}{{ .Values.rush.clickhouse.external.userKey }}{{ else }}user{{ end }}
- name: CLICKHOUSE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ if eq .Values.rush.clickhouse.mode "external" }}{{ required "rush.clickhouse.external.credentialsSecret is required in external mode" .Values.rush.clickhouse.external.credentialsSecret }}{{ else }}rushobs-clickhouse-credentials{{ end }}
      key: {{ if eq .Values.rush.clickhouse.mode "external" }}{{ .Values.rush.clickhouse.external.passwordKey }}{{ else }}password{{ end }}
{{- end -}}

{{- define "rush.stackOtelEnabled" -}}
{{- if or (eq .Values.collectors.mode "otel") (eq .Values.collectors.mode "hybrid") }}true{{- end -}}
{{- end -}}

{{- define "rush.stackVectorEnabled" -}}
{{- if or (eq .Values.collectors.mode "vector") (eq .Values.collectors.mode "hybrid") }}true{{- end -}}
{{- end -}}

{{- define "rush.stackVectorFullOtel" -}}
{{- if and (eq .Values.collectors.mode "vector") (eq .Values.collectors.vector.mode "full-otel") }}true{{- end -}}
{{- end -}}

{{/* Vector parses these as socket addresses. The brackets need YAML quotes. */}}
{{- define "rush.stackVectorAddress" -}}
{{- if include "rush.ipv6Enabled" .root -}}
{{- printf "[::]:%v" .port | quote -}}
{{- else -}}
{{- printf "0.0.0.0:%v" .port -}}
{{- end -}}
{{- end -}}

{{- define "rush.stackSreMetricsEnabled" -}}
{{- if and .Values.metricsAgent.enabled .Values.metricsAgent.precedence.enabled .Values.metricsAgent.scrape.enabled .Values.metricsAgent.sreMetrics.enabled .Values.rush.queryApi.integrations.sreAgent.enabled -}}
true
{{- end -}}
{{- end -}}

{{- define "rush.stackSreMetricsSecretName" -}}
{{- default (printf "%s-sre-metrics" (.Release.Name | trunc 51 | trimSuffix "-")) .Values.metricsAgent.sreMetrics.tokenSecret.name -}}
{{- end -}}

{{/* Secret with tls.crt and tls.key for the agent listener. */}}
{{- define "rush.stackSreTlsSecretName" -}}
{{- $tls := .Values.rush.queryApi.integrations.sreAgent.tls -}}
{{- $tls.existingSecret | default (include "rush.componentName" (dict "root" . "component" "sre-agent-tls")) -}}
{{- end -}}

{{- define "rush.stackSreVolumeMounts" -}}
{{- $sreAgent := .Values.rush.queryApi.integrations.sreAgent -}}
{{- if $sreAgent.githubApp.enabled }}
- name: github-app-private-key
  mountPath: /var/run/rush-github
  readOnly: true
- name: repository-cache
  mountPath: /var/run/rush-repositories
{{- end }}
{{- if include "rush.sreAgentTlsEnabled" $sreAgent }}
# Mount the directory, not single files: the agent reloads a renewed certificate.
- name: tls
  mountPath: /var/run/rush-sre-agent-tls
  readOnly: true
{{- end }}
{{- with (include "rush.extraVolumeMounts" (dict "root" . "workload" $sreAgent)) }}
{{ . }}
{{- end }}
{{- end -}}

{{- define "rush.stackSreVolumes" -}}
{{- $sreAgent := .Values.rush.queryApi.integrations.sreAgent -}}
{{- if $sreAgent.githubApp.enabled }}
- name: github-app-private-key
  secret:
    secretName: {{ required "queryApi.integrations.sreAgent.githubApp.privateKeySecret.name is required when GitHub App access is enabled" $sreAgent.githubApp.privateKeySecret.name }}
    items:
      - key: {{ $sreAgent.githubApp.privateKeySecret.key }}
        path: private-key.pem
        mode: 0440
- name: repository-cache
  emptyDir:
    sizeLimit: {{ $sreAgent.githubApp.cacheSizeLimit }}
{{- end }}
{{- if include "rush.sreAgentTlsEnabled" $sreAgent }}
- name: tls
  secret:
    secretName: {{ include "rush.stackSreTlsSecretName" . | quote }}
    defaultMode: 0440
    items:
      - { key: tls.crt, path: tls.crt }
      - { key: tls.key, path: tls.key }
{{- end }}
{{- with (include "rush.extraVolumes" (dict "root" . "workload" $sreAgent)) }}
{{ . }}
{{- end }}
{{- end -}}

{{/* Probe body. The kubelet must use HTTPS when the agent serves TLS. */}}
{{- define "rush.stackSreProbe" -}}
{{- $probe := .probe -}}
{{- if .tls }}{{- $probe = mergeOverwrite (deepCopy $probe) (dict "scheme" "HTTPS") -}}{{- end -}}
{{- include "rush.httpProbe" (dict "probe" $probe "port" "http") -}}
{{- end -}}
