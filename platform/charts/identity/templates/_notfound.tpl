{{- /* The "not found" page for closed and unknown paths on auth.<domain>, served by the
Gateway (templates/route.yaml). A copy of the page in platform/charts/hello: keep the two alike.
Takes the chart's context; links use .Values.domain. */}}
{{- define "identity.notFoundPage" -}}
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>Not found · Polyclave</title>
<link rel="icon" href="https://app.{{ .Values.domain }}/theme/logo.svg" type="image/svg+xml">
<link rel="stylesheet" href="https://app.{{ .Values.domain }}/theme/polyclave.css">
</head>
<body>
<div class="pc-404">
  <a class="pc-brand" href="https://app.{{ .Values.domain }}/" target="_blank" rel="noopener noreferrer"><img src="https://app.{{ .Values.domain }}/theme/logo.svg" alt="">Polyclave</a>
  <div>
    <div class="pc-code">404 · not found</div>
    <h1>There is nothing for you at this address</h1>
    <p>Some parts of the platform are closed to the internet on purpose. The public addresses, and what each one is for, are listed on the About page.</p>
  </div>
  <nav aria-label="Where to go">
    <a href="https://app.{{ .Values.domain }}/" target="_blank" rel="noopener noreferrer">About this platform</a>
    <a href="https://{{ .Values.domain }}" target="_blank" rel="noopener noreferrer">{{ .Values.domain }}</a>
  </nav>
</div>
</body>
</html>
{{- end }}
