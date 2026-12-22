# Changelog

Every release of k8or-platform, newest first. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Author: Raj Mars Marni.

## [Unreleased]

### Fixed
- envoy-gateway stays Synced: the chart's install-time setup objects are ignored when Argo CD judges sync and never pruned, and the Application compares with a server-side diff, so the Gateway API's safe-upgrades policy no longer shows drift.

## [v0.1.0] - 2026-12-20

The platform under Polyclave becomes its own project.

### Added
- Extracted from `polyclave/polyclave` with the history of every file: the cluster stack (OpenTofu, Ansible), the Argo CD app of apps, the platform's charts (gateway, identity, cluster console, rate limits, model gateway, platform pages), the values for the upstream charts, the mirror, the scripts, and the decision records 0003 to 0007, 0009 to 0014, 0016, 0019, 0020 and 0025.
- Deployment settings: the root chart reads a deployment's own settings file (domain, chart registry, its encrypted secrets, its applications) with neutral defaults; [`examples/deploy-values.yaml`](examples/deploy-values.yaml).
- The scripts run for the deployment named by `K8OR_DEPLOY`: its secrets folder, its root Application, its own charts and images in the mirror and the image check.
- Gateway chart 0.5.0: sites at a domain of their own (`gateway.sites`), with listeners and certificates for the domain and its www name that only the site's namespace may use.
- An application may list its own sync options (for example server-side apply for large ConfigMaps).

### Changed
- `42-deploy-platform.sh` builds a root Application with two sources: the platform's charts from this repository and the deployment's settings file. Its own values carry only which branch each source is deployed from; everything else comes from the settings file. It refuses a root that would prune anything.
- A missing values file stops a sync with an error instead of a render with the chart's defaults; cloud-specific values files are listed per application.

### Removed
- Polyclave's own parts: its charts, its app templates and its scripts stay with Polyclave.
