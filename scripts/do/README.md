# Scripts: DigitalOcean

Phase 1 of the v0.2 plan: a Kubernetes cluster, managed PostgreSQL and storage on DigitalOcean, built by OpenTofu from [`infra/tofu/do`](../../infra/tofu/do/README.md).

Every script says on its first line whether it is **READ-ONLY** or **CHANGES** something, and writes a copy of its output to `~/.polyclave/logs/<script>-<date>-<time>.log` (outside the repo; `argocd-ui.sh` is not logged because it prints a password). Scripts that change something list the changes and ask first; `AUTO_APPROVE=1` skips the question (except deletion, which always asks you to type the name). Run them from the repo root, in Git Bash on Windows or a terminal on Linux or macOS.

## Run order

| Script | Kind | What it does |
| --- | --- | --- |
| `00-check-prereqs.sh` | READ-ONLY | Checks tools, your settings file, the token, the region, the pinned Kubernetes version, the node size and its price, and VPC overlaps |
| `10-create-state-bucket.sh` | CHANGES | Creates the private Spaces bucket that holds the OpenTofu state. Once. |
| `20-plan-cluster.sh` | READ-ONLY | Shows what would be created or changed, and saves that plan |
| `21-apply-cluster.sh` | CHANGES, COSTS MONEY | Carries out the saved plan, nothing else. About 10 minutes for a new cluster |
| `30-verify-cluster.sh` | READ-ONLY | Phase 1 exit test: nodes Ready, Kubernetes version, system pods, PostgreSQL and MongoDB online. Writes `~/.polyclave/kubeconfig-do` |
| `use-cluster.sh` | READ-ONLY | `source` it to point kubectl in your shell at the cluster |
| `40-install-argocd.sh` | CHANGES the cluster | Phase 2: installs Argo CD once, from our chart mirror |
| `41-create-dns-secret.sh` | CHANGES the cluster | Phase 2 only: puts the Domains-only token into the cluster (Phase 3 replaces it with an encrypted file) |
| `42-deploy-platform.sh` | CHANGES the cluster | Phase 2: points Argo CD at your current branch and waits until every component is healthy |
| `50-verify-platform.sh` | READ-ONLY | Phase 2 exit test: components healthy, certificate issued, DNS record written, HTTPS page loads, HTTP redirects |
| `60-setup-sops.sh` | CHANGES the cluster and `.sops.yaml` | Phase 3: your age key, the SOPS settings, and the key in the cluster for decryption |
| `61-write-secrets.sh` | CHANGES repo files | Phase 3: writes the encrypted secrets in `platform/secrets/do/` (never prints a value) |
| `62-keycloak-breakglass.sh` | not logged; `rotate` CHANGES Keycloak and a secret file | Phase 3: emergency shell in the Keycloak pod (recorded), password rotation after every use, and `first-password` (READ-ONLY) for a new install. See [docs/admin](../../docs/admin/README.md) |
| `63-grant-db-access.sh` | CHANGES the database | Phase 3, 5 and 7.1: lets the keycloak, litellm, council, library and catalog users create their tables (PostgreSQL 15+ needs explicit rights on schema public) |
| `64-check-mongo-tls.sh` | READ-ONLY (one short-lived pod) | Phase 5, before deploying the workspace: the managed MongoDB's TLS certificate is trusted, checked from inside the cluster |
| `67-website-repo-key.sh` | CHANGES a key file in `~/.polyclave`, a deploy key on GitHub and a repo file | Phase 7.3: the read-only key Argo CD uses for the private website repository: made once, added to GitHub, and written encrypted to `platform/secrets/do/` (never prints the key). Run before the deploy on a rebuild |
| `68-website-dns.sh` | CHANGES DigitalOcean DNS (`--check` READ-ONLY) | Phase 7.3: points `<domain>` at the Gateway and removes www's own record so the wildcard answers for it; saves the records first; never touches mail or other names |
| `66-move-folders-to-library.sh` | CHANGES the library database (reads the council database) | Phase 7.1 step 1, once after deploying the library: copies Phase 7.0's folders, saved briefs and record places into the library, keeping ids; safe to run again; prints counts only |
| `70-verify-identity.sh` | READ-ONLY | Phase 3 exit test: secrets, Keycloak, sign-in controls, Argo CD and the cluster console |
| `71-check-gateway.sh` | READ-ONLY | When a public address fails: the load balancer and Envoy sides, answers from this server, and recent Envoy logs |
| `80-gateway.sh` | READ-ONLY, except `ask` (a few cents), `key` and `revoke` (CHANGE the gateway) | Phase 4: the model gateway's status, spend, app keys, and a question to one model |
| `81-verify-gateway.sh` | READ-ONLY (costs well under one cent) | Phase 4 exit test: every seat answers through the gateway, budget set, no public route, no prompt text stored |
| `82-gateway-keys.sh` | CHANGES the gateway | Phase 5: registers each app's own gateway key (the workspace and the council service; `appKeys` in `platform/charts/models/values.yaml`) from its encrypted secret, never shown, with its models and monthly limit. Safe to re-run |
| `83-verify-workspace.sh` | READ-ONLY (costs a fraction of a cent) | Phase 5 exit test: workspace at `chat.<domain>`, Keycloak-only sign-in, private MongoDB over verified TLS, its own gateway key, a person signed in and a conversation saved |
| `84-verify-council.sh` | READ-ONLY (one test run, about 10 to 20 cents) | Phase 5 exit test for the council: own image, internal only, keys enforced, a full council run (every seat and the clerk) stored as a decision record, and a run from the workspace |
| `86-verify-council-web.sh` | READ-ONLY | Phase 6.1 exit test: the council front end at `council.<domain>`: own image, Keycloak sign-in with PKCE, nothing without a session, strict browser security headers, the council's API not exposed, and a full run convened from it |
| `87-verify-public-pages.sh` | READ-ONLY | Phase 6.2 exit test: the About page names no product, one Polyclave sign-in page with the passkey first and where it continues to, no app login pages, the deployment console at `deploy.<domain>`, the cluster console signed in at the Gateway with the Polyclave look, every sign-out landing on `app.<domain>/signed-out` |
| `88-verify-smooth.sh` | READ-ONLY | Phase 6.3 exit test: no app screen before sign-in (front door), fonts fetched with the page, the not-found page for any made-up address and for unknown council pages, no cookie for the whole domain |
| `89-verify-folders.sh` | CHANGES (two private test folders, one one-seat run, about a cent; archived at the end) | Folders exit test (Phase 7.0, library service since 7.1): folders, tags and archive in the library; private folders hidden from others; a folder's seat rules from the library enforced by the council service and kept in the record; the council files each record in the library; each service takes only its own key; drafts belong to their author |
| `91-verify-catalog.sh` | READ-ONLY (asks the catalog to read the gateway's model list again) | Phase 7.1 step 2 exit test: the catalog's models, prices and data terms match the models chart; the budget is the council's limit; an estimate before convening; each service takes only its own key; calls no model |
| `93-verify-look.sh` | CHANGES (sets, then resets, a test identity's look; no model, no cost) | Phase 7.2 exit test: the library keeps each person's density and theme and refuses other values, one person's look is theirs alone, every signed-in page opens in the person's look, the look's API needs a session; the council's summaries carry each record's scenario and call counts, and the compact records list has its folder rail and preview; the compact brief page and live session have their council device, progress line and events log |
| `94-verify-website.sh` | READ-ONLY (`--dns` also requires public DNS to point here) | Phase 7.3 exit test: the website deployed by Argo CD from its private repository, its certificate and listener, every linked page, clean addresses, the site's own not-found page (404, never shows the address), the security headers, HTTP and www sent to `https://<domain>/` |
| `92-verify-scenarios.sh` | CHANGES (three short runs as a test identity, a few cents) | Phase 7.1 step 3b exit test: One model, Draft and check (the check reads the draft), Full council (round 2 kept with the record), scored points, only the convener makes the calls, the final decision from the calls |
| `85-council-runs.sh [N]` | READ-ONLY | The council's recent runs: when, status, seats answered, cost and time; never a brief or an answer |
| `argocd-ui.sh` | READ-ONLY | Opens the private Argo CD page through a tunnel and prints the admin password |
| `90-destroy-cluster.sh` | CHANGES, DELETES DATA | Deletes the cluster, database and VPC to stop charges. Asks you to type the cluster name |

Step-by-step guide from a fresh clone: [`docs/deploy-do.md`](../../docs/deploy-do.md).

To change the cluster later (for example a new Kubernetes minor in `versions.lock`): make a branch, edit, run `20-plan-cluster.sh`, read the plan, run `21-apply-cluster.sh` and `30-verify-cluster.sh` from the branch, and merge through a pull request only once the exit test passes ([how we work](../../CONTRIBUTING.md#how-we-work)).

## Tools

| Tool | Windows (PowerShell) | Linux or macOS |
| --- | --- | --- |
| OpenTofu 1.13.11 or newer | `winget install OpenTofu.Tofu` | [opentofu.org/docs/intro/install](https://opentofu.org/docs/intro/install/) |
| doctl | `winget install DigitalOcean.Doctl` | [docs.digitalocean.com/reference/doctl/how-to/install](https://docs.digitalocean.com/reference/doctl/how-to/install/) |
| kubectl | `winget install Kubernetes.kubectl` | [kubernetes.io/docs/tasks/tools](https://kubernetes.io/docs/tasks/tools/) |
| jq | `winget install jqlang.jq` | your package manager |

Open a new Git Bash window after installing so the tools are on your path.

## Settings file

Your keys and names live in `~/.polyclave/do.env`, outside the repo:

```bash
mkdir -p ~/.polyclave
cp scripts/do/do.env.example ~/.polyclave/do.env
chmod 600 ~/.polyclave/do.env      # Linux and macOS
```

Fill in the token, the Spaces key, a state passphrase of 16 or more characters, and two bucket names with your own suffix. Store the passphrase in your password manager: the state cannot be read without it.

Cluster settings (region, names, node size and count, VPC range, database size) have their defaults in one place, `load_env` in [`lib.sh`](lib.sh). Override any of them in `do.env`; every script and every OpenTofu run picks them up from there.

## What it costs

`00-check-prereqs.sh` prints the current monthly price of one node from the DigitalOcean API. The cluster runs 3 nodes and may scale to 4. PostgreSQL (`db-s-1vcpu-2gb`) and Spaces are billed on top; check the DigitalOcean pricing page for those. The control plane itself is free while high availability stays off. `90-destroy-cluster.sh` stops the charges.
