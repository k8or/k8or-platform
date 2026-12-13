{{/*
polyclave.chartApp renders an Argo CD Application that installs a mirrored chart from
.Values.chartRegistry, with values from this repo at the deployed revision:
platform/values/<name>.yaml, then platform/values/<cloud>/<name>.yaml (if present).
*/}}
{{- define "polyclave.chartApp" -}}
{{- $v := .root.Values -}}
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: {{ .name }}
  namespace: argocd
  annotations:
    argocd.argoproj.io/sync-wave: {{ .wave | quote }}
  {{- if .cascade }}
  finalizers:
    - resources-finalizer.argocd.argoproj.io
  {{- end }}
spec:
  project: default
  destination:
    server: https://kubernetes.default.svc
    namespace: {{ .chart.namespace }}
  sources:
    - repoURL: {{ $v.chartRegistry }}
      chart: {{ .chart.chart }}
      targetRevision: {{ .chart.version | quote }}
      helm:
        releaseName: {{ .release }}
        ignoreMissingValueFiles: true
        valueFiles:
          - $values/platform/values/{{ .name }}.yaml
          - $values/platform/values/{{ $v.cloud }}/{{ .name }}.yaml
        {{- with .parameters }}
        parameters:
          {{- toYaml . | nindent 10 }}
        {{- end }}
    - repoURL: {{ $v.git.repoURL }}
      targetRevision: {{ $v.git.revision }}
      ref: values
  syncPolicy:
    automated:
      prune: {{ .prune }}
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - ServerSideApply=true
    retry:
      limit: 10
      backoff:
        duration: 15s
        factor: 2
        maxDuration: 5m
{{- end -}}

{{/*
polyclave.localApp renders an Argo CD Application for a chart kept in this repo
(platform/charts/<name>), passing cloud and domain.
*/}}
{{- define "polyclave.localApp" -}}
{{- $v := .root.Values -}}
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: {{ .name }}
  namespace: argocd
  annotations:
    argocd.argoproj.io/sync-wave: {{ .wave | quote }}
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: default
  destination:
    server: https://kubernetes.default.svc
    namespace: {{ .namespace }}
  source:
    repoURL: {{ $v.git.repoURL }}
    targetRevision: {{ $v.git.revision }}
    path: platform/charts/{{ .name }}
    helm:
      valuesObject:
        cloud: {{ $v.cloud }}
        domain: {{ $v.domain }}
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - SkipDryRunOnMissingResource=true
    retry:
      limit: 10
      backoff:
        duration: 15s
        factor: 2
        maxDuration: 5m
{{- end -}}
