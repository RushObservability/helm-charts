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

{{- define "rush.stackOtelEnabled" -}}
{{- if or (eq .Values.collectors.mode "otel") (eq .Values.collectors.mode "hybrid") }}true{{- end -}}
{{- end -}}

{{- define "rush.stackVectorEnabled" -}}
{{- if or (eq .Values.collectors.mode "vector") (eq .Values.collectors.mode "hybrid") }}true{{- end -}}
{{- end -}}

{{- define "rush.stackVectorFullOtel" -}}
{{- if and (eq .Values.collectors.mode "vector") (eq .Values.collectors.vector.mode "full-otel") }}true{{- end -}}
{{- end -}}

{{- define "rush.stackSreMetricsEnabled" -}}
{{- if and .Values.metricsAgent.enabled .Values.metricsAgent.precedence.enabled .Values.metricsAgent.scrape.enabled .Values.metricsAgent.sreMetrics.enabled .Values.rush.queryApi.integrations.sreAgent.enabled -}}
true
{{- end -}}
{{- end -}}

{{- define "rush.stackSreMetricsSecretName" -}}
{{- default (printf "%s-sre-metrics" (.Release.Name | trunc 51 | trimSuffix "-")) .Values.metricsAgent.sreMetrics.tokenSecret.name -}}
{{- end -}}
