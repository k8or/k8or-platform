# k8or-platform

**A Kubernetes platform you can run any application on: from Git, behind one front door, with a test for every release.**

Website: [k8or.com](https://www.k8or.com/platform/) · License: Apache 2.0 · Author: Raj Mars Marni · Status: **v0.1.0**, running in production

---

k8or-platform is the platform layer under [Polyclave](https://github.com/polyclave/polyclave), now its own open-source project. It sets up a cluster and everything an application needs around it, and keeps it that way from Git:

| Layer | What it gives you |
| --- | --- |
| Cluster | OpenTofu for the cloud (DigitalOcean first, Amazon EKS next), node setup with Ansible |
| GitOps | Argo CD keeps the cluster equal to this repository; what is merged is what runs |
| Mirror and pin | every chart and image copied into your own registry and pinned to a version |
| Front door | Envoy Gateway on the Gateway API, HTTPS from cert-manager, DNS from external-dns, rate limits, a "not found" page for every unknown address |
| Sign-in | Keycloak with passkeys first, one sign-in for every application and console, sign out once and you are signed out everywhere |
| Secrets | SOPS with age; only encrypted secrets in Git, decrypted in the cluster |
| Model gateway | one door to every model, with per-application keys and budgets and no prompt text kept |
| Consoles | the deployment console (Argo CD) and the cluster console (Headlamp), both behind the same sign-in |

Every decision is written down in [`adr/`](adr/README.md), and every component came with an exit test (`scripts/do/*-verify-*.sh`).

## Run your application on it

Your application stays in its own repository. The platform reads one settings file, kept in a repository of your cluster's: your domain and registry, where your encrypted secrets are, and your applications, each an app of apps in its own repository. See [`examples/deploy-values.yaml`](examples/deploy-values.yaml).

1. Clone this repository next to your cluster's settings repository and your applications.
2. Name your settings file in `~/.polyclave/do.env`: `K8OR_DEPLOY=~/github/<your-cluster>/deploy/do/platform-values.yaml`.
3. Build the cluster and deploy with the scripts in [`scripts/do/`](scripts/do/README.md), each of which says on its first line whether it reads or changes something. The guide: [`docs/deploy-do.md`](docs/deploy-do.md).

A site at a domain of its own gets listeners and certificates from the Gateway through `gateway.sites` in the settings file.

## Status

**v0.1.0** (Dec 20, 2026): extracted from Polyclave with the history of every file, deployment settings with neutral defaults, a site's own domain on the Gateway, and in production on DigitalOcean with [Polyclave](https://github.com/polyclave/polyclave) and k8or.com as its applications. What changed: [CHANGELOG.md](CHANGELOG.md).

Still carrying Polyclave's names, and generalized next: the sign-in realm and its clients, the brand of the sign-in and status pages, the About page's addresses, and the model gateway's seats. The scripts that write a deployment's secrets live with the deployment for now.

## Where things are

| Folder | What |
| --- | --- |
| [`infra/`](infra/) | the cluster: OpenTofu and Ansible |
| [`platform/`](platform/) | the Argo CD app of apps, the platform charts, values for the upstream charts |
| [`scripts/do/`](scripts/do/) | setup, deploy and verify scripts for DigitalOcean, each marked READ-ONLY or CHANGES |
| [`scripts/mirror/`](scripts/mirror/), [`mirror/`](mirror/) | copying and pinning charts and images |
| [`adr/`](adr/README.md) | the architecture decisions |
| [`docs/`](docs/) | deploy guide, administrator handbook, architecture |
| [`modules/`](modules/) | platform modules in the [K8AI](https://k8ai.app) module format |

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
