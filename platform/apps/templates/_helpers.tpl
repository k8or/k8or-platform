{{/*
polyclave.chartApp renders an Argo CD Application that installs a mirrored chart from
.Values.chartRegistry, with values from this repo at the deployed revision:
platform/values/<name>.yaml, then platform/values/<cloud>/<name>.yaml for an app called with
"cloudValues" true. Every listed file must exist: a missing one stops the sync with an error,
never a render with the chart's defaults (which would name objects differently and prune ours).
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
    {{- if .serverSideDiff }}
    # Compare with the API server's own dry run, so fields it fills in with defaults (as in the
    # Gateway API's safe-upgrades policy) are not reported as drift.
    argocd.argoproj.io/compare-options: ServerSideDiff=true
    {{- end }}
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
        valueFiles:
          - $values/platform/values/{{ .name }}.yaml
          {{- if .cloudValues }}
          - $values/platform/values/{{ $v.cloud }}/{{ .name }}.yaml
          {{- end }}
        {{- with .parameters }}
        parameters:
          {{- toYaml . | nindent 10 }}
        {{- end }}
        {{- with .valuesYaml }}
        valuesObject:
          {{- . | nindent 10 }}
        {{- end }}
    - repoURL: {{ $v.git.repoURL }}
      targetRevision: {{ $v.git.revision }}
      ref: values
  {{- if .ignoreWebhookCABundle }}
  # The chart's setup job writes the CA bundle into its webhook after install; that is
  # expected, not drift, so Argo CD neither reports nor reverts it.
  ignoreDifferences:
    - group: admissionregistration.k8s.io
      kind: MutatingWebhookConfiguration
      jqPathExpressions:
        - .webhooks[]?.clientConfig.caBundle
  {{- end }}
  syncPolicy:
    automated:
      prune: {{ .prune }}
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - ServerSideApply=true
      {{- if .ignoreWebhookCABundle }}
      - RespectIgnoreDifferences=true
      {{- end }}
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
        {{- with .values }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - SkipDryRunOnMissingResource=true
      # server-side apply: no last-applied copy in an annotation (capped at 256 KB), which
      # the site's fonts in a ConfigMap would come close to
      - ServerSideApply=true
    retry:
      limit: 10
      backoff:
        duration: 15s
        factor: 2
        maxDuration: 5m
{{- end -}}

{{/*
polyclave.pathApp renders an Argo CD Application for plain manifests or a kustomization
(no Helm values), for example vendored upstream manifests in this repository, or a deployment's
encrypted secrets in the deployment's repository (.repoURL and .revision; default: this one).
*/}}
{{- define "polyclave.pathApp" -}}
{{- $v := .root.Values -}}
{{- $repo := .repoURL | default $v.git.repoURL -}}
{{- $rev := .revision | default $v.git.revision -}}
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
    repoURL: {{ $repo }}
    targetRevision: {{ $rev }}
    path: {{ .path }}
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - ServerSideApply=true
      - SkipDryRunOnMissingResource=true
    retry:
      limit: 10
      backoff:
        duration: 15s
        factor: 2
        maxDuration: 5m
{{- end -}}
