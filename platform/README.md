# Platform

Everything that runs inside the cluster, installed by Argo CD from this folder. Nothing here is applied by hand.

| Path | What it is |
| --- | --- |
| `apps/` | App of apps: one Argo CD Application per component, and the **single place for chart versions** (`apps/values.yaml`) |
| `values/<component>.yaml` | Chart values used on every cloud |
| `values/<cloud>/<component>.yaml` | Chart values for one cloud only (for example DigitalOcean DNS for external-dns) |
| `charts/gateway/` | The shared HTTPS entry point: GatewayClass, Gateway for `*.<domain>`, HTTP-to-HTTPS redirect, Let's Encrypt issuers |
| `charts/hello/` | Phase 2 test page at `app.<domain>` |
| `charts/identity/` | Keycloak at `auth.<domain>`, the `polyclave` realm and its clients |
| `secrets/<cloud>/` | Encrypted secrets (SOPS), decrypted inside the cluster ([README](secrets/README.md)) |
| `vendor/` | Upstream manifests kept unchanged in Git, such as the Keycloak operator |

## Components

| Application | Sync wave | What it does |
| --- | --- | --- |
| `argocd` | -1 | Argo CD upgrades itself from Git (first install: `scripts/do/40-install-argocd.sh`); at `deploy.<domain>` with Keycloak sign-in |
| `envoy-gateway` | 0 | Gateway API types and the Envoy Gateway controller; creates the cloud load balancer |
| `sops-secrets-operator` | 0 | Decrypts the encrypted secrets in `secrets/<cloud>/` inside the cluster |
| `secrets` | 1 | The encrypted secrets themselves, and the namespaces they go into |
| `cert-manager` | 2 | Certificates from Let's Encrypt, issued for the Gateway through DNS-01 |
| `external-dns` | 2 | Writes DNS records for routes annotated `polyclave.com/dns: "true"`; never deletes, never touches records it did not create |
| `keycloak-operator` | 2 | The official Keycloak operator (`vendor/keycloak-operator`) |
| `gateway` | 3 | `charts/gateway` |
| `identity` | 3 | `charts/identity`: Keycloak, the realm, the public sign-in route |
| `cluster-console` | 3 | `charts/cluster-console`: the cluster console's sign-in at the Gateway and its Polyclave look (Phase 6.2) |
| `hello` | 4 | `charts/hello`: the About page, the shared "signed out" page and the Polyclave theme |
| `headlamp` | 4 | The cluster console at `kube.<domain>` |

## How a change reaches the cluster

The root Application `polyclave-platform` follows one Git branch. `scripts/do/42-deploy-platform.sh` points it at the branch you are on, so you deploy and test from your branch, then merge and run the script again on `main` ([how we work](../CONTRIBUTING.md#how-we-work)).

Every chart and image comes from our mirror (`ghcr.io/polyclave`), never from upstream ([ADR 0009](../adr/0009-mirror-and-pin-open-source-components.md)). To upgrade a component: change its version in `apps/values.yaml` and its images in [`mirror/images.txt`](../mirror/images.txt), run `scripts/mirror/mirror-artifacts.sh` and `scripts/mirror/check-images.sh`, then deploy from the branch.
