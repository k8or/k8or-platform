{{- /* The "not found" page, in the Polyclave theme. Served by this chart for unknown paths on
app.<domain>; platform/charts/identity carries a copy for closed paths on auth.<domain>.
Takes the chart's context; links use .Values.domain. */}}
{{- define "hello.notFoundPage" -}}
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
  <div class="pc-hero-split">
  <div>
    <div class="pc-code">404 · not found</div>
    <h1>There is nothing for you at this address</h1>
    <p>Some parts of the platform are closed to the internet on purpose. The public addresses, and what each one is for, are listed on the About page.</p>
  </div>
  <svg class="pc-orbit" viewBox="0 0 400 400" aria-hidden="true">
    <circle cx="200" cy="200" r="170" fill="none" stroke="#1d2333" stroke-width="1"/>
    <circle cx="200" cy="200" r="132" fill="none" stroke="#263049" stroke-width="1.5" stroke-dasharray="2 10"/>
    <g class="pc-orbit-seats">
      <circle cx="200" cy="68" r="26" fill="#2F80ED"/>
      <circle cx="325.5" cy="159.2" r="26" fill="#6E56CF"/>
      <circle cx="277.6" cy="306.8" r="26" fill="#E5484D"/>
      <circle cx="122.4" cy="306.8" r="26" fill="#F5B700"/>
      <circle cx="74.5" cy="159.2" r="26" fill="#0FA3B1"/>
    </g>
    <circle cx="200" cy="200" r="46" fill="#178A4A"/>
    <path d="M184 201l12 13 22-26" fill="none" stroke="#fff" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>
  </svg>
  </div>
  <nav aria-label="Where to go">
    <a href="https://app.{{ .Values.domain }}/" target="_blank" rel="noopener noreferrer">About this platform</a>
    <a href="https://{{ .Values.domain }}" target="_blank" rel="noopener noreferrer">{{ .Values.domain }}</a>
  </nav>
</div>
</body>
</html>
{{- end }}
