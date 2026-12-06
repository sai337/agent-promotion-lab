{{- define "sbx-zone.labels" -}}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: agent-sandbox-platform
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
platform.sbx/zone: {{ .Values.zone | quote }}
platform.sbx/data-class: {{ .Values.dataClass | quote }}
platform.sbx/owner: {{ .Values.owner | quote }}
{{- end -}}
{{- define "sbx-zone.peer" -}}
- namespaceSelector:
    matchLabels:
      kubernetes.io/metadata.name: {{ .namespace }}
  podSelector:
    matchLabels:
{{ toYaml .podLabels | indent 6 }}
{{- end -}}
