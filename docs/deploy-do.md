# Deploy on DigitalOcean

**Covers:** v0.2 Phase 1, the cluster; Phase 2, GitOps and HTTPS; Phase 3, secrets and sign-in · **Maturity:** Phases 1 and 2 lab-tested, Phase 3 implemented · **Time:** about 30 minutes per phase, much of it waiting

At the end you have, in your own DigitalOcean account: a private network, a Kubernetes cluster of 3 nodes that can grow to 4, a managed PostgreSQL database for the platform, a bucket for backups, and `kubectl` on your machine pointed at the cluster. The later phases (HTTPS, sign-in, the model gateway, the workspace) build on this one.

Every script says whether it is **READ-ONLY** or **CHANGES** something, and the ones that change something show you the changes and ask first.

## What you need

- A DigitalOcean account with billing set up. The cluster costs money from the moment it is created; step 7 shows how to delete it.
- A computer with Git Bash (Windows), or a terminal (Linux or macOS).
- About 10 minutes for the cluster to be created.

## Where to run this

Any machine with the tools below works. We recommend a small admin server in the cloud, so the tools and keys live in one place and you can work from any laptop or phone over SSH: [`scripts/admin/`](../scripts/admin/README.md) builds one in four scripts and installs every tool, which replaces steps 1 and 2.

## 1. Install the tools

| Tool | Windows (PowerShell) | Linux or macOS |
| --- | --- | --- |
| Git | `winget install Git.Git` | your package manager |
| OpenTofu 1.13.11 or newer | `winget install OpenTofu.Tofu` | [opentofu.org/docs/intro/install](https://opentofu.org/docs/intro/install/) |
| doctl | `winget install DigitalOcean.Doctl` | [docs.digitalocean.com/reference/doctl/how-to/install](https://docs.digitalocean.com/reference/doctl/how-to/install/) |
| kubectl | `winget install Kubernetes.kubectl` | [kubernetes.io/docs/tasks/tools](https://kubernetes.io/docs/tasks/tools/) |
| jq | `winget install jqlang.jq` | your package manager |

On Windows, open a new Git Bash window afterward so it finds the tools.

## 2. Get the code

```bash
git clone https://github.com/polyclave/polyclave.git
cd polyclave
```

Run every command below from this folder.

## 3. Create your keys in DigitalOcean

1. **API token:** control panel → API → Tokens → Generate New Token. Full Access is simplest; with custom scopes, include Kubernetes, Databases, VPC, Projects and Spaces.
2. **Spaces access key:** control panel → Spaces Object Storage → Access Keys → Create Access Key, with read and write access to all buckets. Copy the secret now; it is shown once.
3. **State passphrase:** make up a passphrase of at least 16 characters and save it in your password manager. It encrypts the record OpenTofu keeps of your cluster, which includes database passwords. Without it, that record cannot be read.

## 4. Write your settings file

```bash
mkdir -p ~/.polyclave
cp scripts/do/do.env.example ~/.polyclave/do.env
chmod 600 ~/.polyclave/do.env      # Linux and macOS only
```

Open `~/.polyclave/do.env` in an editor and fill in:

- `DIGITALOCEAN_TOKEN`, `SPACES_ACCESS_KEY_ID`, `SPACES_SECRET_ACCESS_KEY` from step 3
- `TF_VAR_state_passphrase` from step 3
- `PC_STATE_BUCKET` and `PC_BACKUPS_BUCKET`: replace `CHANGE-ME` with a short suffix of your own, such as your initials and four digits. Bucket names are shared across all DigitalOcean customers, so they must be unique.

The optional lines at the end change the region, size or names; the defaults work as they are.

This file stays on your machine. It is outside the repo, so it can never be committed.

## 5. Check everything

```bash
bash scripts/do/00-check-prereqs.sh
```

READ-ONLY. It confirms the tools, your settings, that the token works, that the region, Kubernetes version and node size are offered, the node price, and that the new network does not overlap one you already have. Fix anything marked FAIL and run it again until it ends with "All checks passed".

## 6. Build

```bash
bash scripts/do/10-create-state-bucket.sh   # CHANGES: one private bucket for OpenTofu's records; asks first
bash scripts/do/20-plan-cluster.sh          # READ-ONLY: shows everything that would be created
bash scripts/do/21-apply-cluster.sh         # CHANGES, COSTS MONEY: creates it; asks first; about 10 minutes
bash scripts/do/30-verify-cluster.sh        # READ-ONLY: the exit test
```

Read the plan from `20-plan-cluster.sh` before you apply it: `21-apply-cluster.sh` carries out exactly that plan and nothing else, and refuses a plan more than an hour old.

You are done when `30-verify-cluster.sh` prints **Phase 1 exit test: PASS**. To use `kubectl` yourself:

```bash
source scripts/do/use-cluster.sh
kubectl get nodes
```

## 7. Phase 2: GitOps and HTTPS

At the end of Phase 2, Argo CD installs everything in the cluster from Git, and `https://app.<your domain>` serves a page with a real certificate (from v0.2.3, the public About page: [`platform/charts/hello/`](../platform/charts/hello/README.md)). You need:

- **Your domain in DigitalOcean DNS** (control panel → Networking → Domains). Existing records are never changed or deleted.
- **A second DigitalOcean token with only the Domains scope** (read and write). It goes into the cluster, so it must not be your full-access token. Add it to `~/.polyclave/do.env` as `DO_DNS_TOKEN`, and set `PC_DOMAIN` to your domain.
- **The admin server tools updated** (adds `crane` and `python3-yaml`): `sudo bash scripts/admin/03-install-tools.sh`

### 7a. Mirror (once per version)

Every chart and image is copied into our registry first; the cluster pulls only from there.

```bash
bash scripts/mirror/mirror-artifacts.sh   # CHANGES ghcr.io/polyclave; asks first
bash scripts/mirror/check-images.sh       # READ-ONLY
```

If you deploy from our public mirror, skip `mirror-artifacts.sh`: `check-images.sh` confirms everything is there. To run your own mirror, see [`mirror/README.md`](../mirror/README.md).

### 7b. Deploy

```bash
bash scripts/do/40-install-argocd.sh      # CHANGES the cluster: Argo CD, once
bash scripts/do/41-create-dns-secret.sh   # CHANGES the cluster: the Domains-only token as a secret
bash scripts/do/42-deploy-platform.sh     # CHANGES the cluster: follows your current branch; creates a load balancer
bash scripts/do/50-verify-platform.sh     # READ-ONLY: the exit test
```

`42-deploy-platform.sh` deploys the branch you are on, after checking it is pushed. Run it again on `main` after merging. You are done when `50-verify-platform.sh` prints **Phase 2 exit test: PASS**.

To look at Argo CD: `bash scripts/do/argocd-ui.sh` on the server, then `ssh -L 8080:127.0.0.1:8080 <you>@<server>` from your PC and open `https://localhost:8080`.

## 8. Phase 3: secrets and sign-in

At the end of Phase 3, every secret is an encrypted file in Git, Keycloak runs at `https://auth.<your domain>` with its realm applied from Git, administrators sign in with a password and a passkey or security key, sign-in pages are rate limited per visitor, Argo CD is at `https://argocd.<your domain>` with Keycloak sign-in, and the cluster console (Headlamp) is at `https://kube.<your domain>`, where you sign in to the cluster itself through Keycloak. Everything is reached over the internet; nothing needs a tunnel. Nothing new is billed: it runs on the existing nodes and database. You need two passkeys or security keys (your phone can be one), and your password manager.

Read the [administrator handbook](admin/README.md) before you start: it explains the access model and every procedure after install.

```bash
sudo bash scripts/admin/03-install-tools.sh   # adds k9s
bash scripts/mirror/mirror-artifacts.sh       # CHANGES ghcr.io: 2 charts, 6 images; make new packages public
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/60-setup-sops.sh              # CHANGES the cluster and .sops.yaml: your age key; save it in your password manager
bash scripts/do/61-write-secrets.sh           # CHANGES repo files: encrypted secrets in platform/secrets/do/
git add .sops.yaml platform/secrets/do && git commit -m "Encrypted secrets for Phase 3" && git push
bash scripts/do/63-grant-db-access.sh         # CHANGES the database: app users may create their tables
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: deploys your branch
bash scripts/do/62-keycloak-breakglass.sh first-password   # READ-ONLY: your one-time first password
bash scripts/do/70-verify-identity.sh         # READ-ONLY: the exit test
```


`70-verify-identity.sh` ends with the one check only you can do: open `https://deploy.<your domain>` (`argocd.` before Phase 6.2), sign in with the first password, set your own password, and register your passkey when asked. Then enroll your second key ([handbook](admin/README.md#enroll-your-passkey-or-security-key)). The rate limit check in `70` uses up the server's sign-in allowance for about a minute.

**Upgrading an install from Phase 3 part 1** (authenticator app, no passkey): mirror (one new image), commit, push, run `42-deploy-platform.sh`, then sign in to `https://argocd.<your domain>` right away. After your password, Keycloak asks you to register a security key: use your phone or a hardware key. Then enroll your second key in the account console (**Two-factor authentication → Passkey → Set up Passkey**) and run `70-verify-identity.sh`. (Part 1's account page answers 401, because the first administrator was imported without the realm's default roles; part 2 grants them, so keys are enrolled after the deploy.)

Then turn off Argo CD's built-in admin login, so Keycloak is the only way in: set `argocdLocalAdmin: false` in `platform/apps/values.yaml`, commit, push, and run `70-verify-identity.sh` again. If sign-in ever breaks, `bash scripts/do/argocd-ui.sh` still reaches Argo CD through a tunnel.

**Cluster console.** Once Keycloak runs, let the cluster trust it, so you can sign in to `https://kube.<your domain>`:

```bash
nano ~/.polyclave/do.env                      # set PC_CLUSTER_SSO=on
bash scripts/do/20-plan-cluster.sh            # READ-ONLY: shows one change, the sso block on the cluster
bash scripts/do/21-apply-cluster.sh           # CHANGES the cluster: trusts Keycloak; token sign-in stays on
bash scripts/do/70-verify-identity.sh         # READ-ONLY: "the cluster trusts Keycloak"
```

Then open `https://kube.<your domain>`, choose **Sign In**, and check that you see the nodes. Only members of `platform-admins` with a verified email see anything ([handbook, Cluster console](admin/README.md#cluster-console)). `kubectl` on the server is not affected.

The Keycloak admin console is at `https://auth.<your domain>/admin/polyclave/console/`. Keycloak's own master realm is closed to the internet; for emergencies, `62-keycloak-breakglass.sh` reaches it from the server ([handbook, Break-glass](admin/README.md#break-glass)).

## 9. Phase 4: model gateway

At the end of Phase 4, one gateway (LiteLLM) inside the cluster answers for every model: seven council seats and a cheap "clerk" model, through two providers, DigitalOcean serverless inference and Google's Gemini API. Apps call the gateway with their own keys and budgets; the provider keys never leave it. It has no public address. The whole platform's spending is capped each month (`budget` in `platform/charts/models/values.yaml`). No GPUs: the models are hosted by the providers.

You need two keys, created in your own accounts:

- **DigitalOcean model access key:** control panel, **Inference → Serverless Inference → Create model access key** (starts with `sk-do-`).
- **Gemini API key:** Google AI Studio, on a project with billing turned on (the paid tier), so your prompts are not used to improve Google's products.

Put both in your settings file, then write them encrypted, mirror the gateway, and deploy:

```bash
vi ~/.polyclave/do.env                        # set DO_INFERENCE_KEY=... and GEMINI_API_KEY=...
bash scripts/do/61-write-secrets.sh           # CHANGES repo files: adds platform/secrets/do/litellm.sops.yaml (encrypted)
bash scripts/mirror/mirror-artifacts.sh       # CHANGES ghcr.io: 1 image (LiteLLM); make the new package public
bash scripts/mirror/check-images.sh           # READ-ONLY
git add -A && git commit -m "Phase 4: model gateway" && git push
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster
bash scripts/do/81-verify-gateway.sh          # READ-ONLY: the exit test; costs well under one cent
```

The first start of the gateway sets up its tables in the `litellm` database (granted in section 8 by `63-grant-db-access.sh`), which takes a few minutes. Day-to-day use (status, spend, a question to one model, keys for apps) is `bash scripts/do/80-gateway.sh`; see the [handbook, Model gateway](admin/README.md#model-gateway).

To change a seat, a price or the budget, edit `platform/charts/models/values.yaml` in a pull request.

## 10. Phase 5: workspace

At the end of this part of Phase 5, the research workspace (LibreChat) runs at `https://chat.<your domain>`. People sign in only through Keycloak, with the password and passkey they already use; LibreChat has no passwords of its own and nobody can sign themselves up. Only people with the Keycloak realm role `workspace-user` get in (platform admins have it). The workspace's only model endpoint is the gateway from section 9, through its own key with its own monthly limit, so the provider keys never reach it. Conversations live in a managed MongoDB on the private network, reachable only from the cluster, over TLS, with the database's certificate verified. Share links are off. LibreChat is installed from its official chart with no changes to its code or look.

The new pieces cost money each month: a managed MongoDB (`db-s-1vcpu-1gb`, about $15) and a 5 GB disk for pictures people upload (about $0.50).

```bash
bash scripts/do/20-plan-cluster.sh            # READ-ONLY: should add the MongoDB cluster, its firewall and the librechat login
bash scripts/do/21-apply-cluster.sh           # CHANGES DigitalOcean: creates the MongoDB cluster (about 10 minutes)
bash scripts/do/30-verify-cluster.sh          # READ-ONLY: MongoDB is online
bash scripts/do/61-write-secrets.sh           # CHANGES repo files: adds platform/secrets/do/librechat.sops.yaml, updates keycloak.sops.yaml
bash scripts/mirror/mirror-artifacts.sh       # CHANGES ghcr.io: 1 chart and 1 image (LibreChat); make the new packages public
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/64-check-mongo-tls.sh         # READ-ONLY: the database's certificate is trusted, from inside the cluster
git add -A && git commit -m "Phase 5: workspace" && git push
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster
bash scripts/do/82-gateway-keys.sh            # CHANGES the gateway: registers the workspace's own key
```

Then open `https://chat.<your domain>`, choose **Sign in with Polyclave**, sign in, pick a council seat and ask it something. Then:

```bash
bash scripts/do/83-verify-workspace.sh        # READ-ONLY: the exit test; costs a fraction of a cent
```

To let someone else use the workspace, give them a Keycloak account in the group `workspace-users`; see the [handbook, Workspace](admin/README.md#workspace).

## 11. Phase 5: the council

The council service sends one brief to all seven seats at once, each answering from its role, then the clerk sums up where they agree, where they differ, and what to do. In the workspace it is the **Council**, where new chats open. Every run is kept as a decision record in a new `council` database on the managed PostgreSQL. The service has no public address, accepts calls only with its own key, and reaches models only through the gateway with its own key and monthly limit ([ADR 0017](../adr/0017-council-service.md)). Which providers keep prompts, and for how long, is in [ADR 0016](../adr/0016-provider-data-terms.md).

The image `ghcr.io/polyclave/council` is built by GitHub Actions from `apps/council` when you push; the first time, make the package public (as for mirrored images).

```bash
bash scripts/do/20-plan-cluster.sh            # READ-ONLY: should add the council database and its user
bash scripts/do/21-apply-cluster.sh           # CHANGES DigitalOcean: creates them
bash scripts/do/63-grant-db-access.sh         # CHANGES the database: lets the council user create its table
bash scripts/do/61-write-secrets.sh           # CHANGES repo files: adds council.sops.yaml, the council key to librechat.sops.yaml
bash scripts/mirror/mirror-artifacts.sh       # CHANGES ghcr.io: the Python base image for the council
git add -A && git commit -m "Phase 5: council" && git push
#   wait for the council-image workflow on GitHub, then make ghcr.io/polyclave/council public
bash scripts/mirror/check-images.sh           # READ-ONLY: includes ghcr.io/polyclave/council:<VERSION>
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster
bash scripts/do/82-gateway-keys.sh            # CHANGES the gateway: registers the council's own key
```

Then open `https://chat.<your domain>`; new chats start on the **Council**. Write a short brief and watch the seats answer, then the clerk. Then:

```bash
bash scripts/do/84-verify-council.sh          # READ-ONLY: the exit test; one test run, about 10 to 20 cents
```

A council run costs roughly seven answers plus a summary, about 10 to 20 cents. Limits are in `platform/charts/council/files/council.yaml`.

## 12. Phase 6.1: the council front end

The council gets its own web app at `https://council.<your domain>`: write a brief and convene the council, watch the seats in an arc answer one by one, read the clerk's summary and verdict, and keep every decision record, with the steps, who backs which claim, every answer and where the brief went. People sign in with Keycloak as for the workspace (realm role `workspace-user`); the browser holds only a signed session cookie. The council service stays internal; the front end talks to it inside the cluster ([ADR 0018](../adr/0018-council-front-end.md)).

Both images are built by GitHub Actions when you push: the council service 0.2.0 (now with a stream of events and structured records) and the new `ghcr.io/polyclave/council-web`. The first time, give the repository write access to the new package and make it public, as for the council.

```bash
bash scripts/do/61-write-secrets.sh           # CHANGES repo files: adds council-web.sops.yaml, the front end's client secret to keycloak.sops.yaml
git add -A && git commit -m "Phase 6.1: council front end" && git push
#   wait for the council-image and council-web-image workflows; make ghcr.io/polyclave/council-web public
bash scripts/mirror/check-images.sh           # READ-ONLY: includes council:0.2.1 and council-web:0.1.0
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster
```

Then open `https://council.<your domain>`, sign in, write a short brief and convene the council. Then:

```bash
bash scripts/do/84-verify-council.sh          # READ-ONLY: the council still passes (one test run)
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: the exit test for the front end
```

## 13. Phase 6.2: one sign-in and one look

Every public address now signs people in the same way, on one Polyclave sign-in page that says where they are going and offers a passkey first, and signing out of any app lands on `https://app.<your domain>/signed-out` ([ADR 0019](../adr/0019-one-sign-in-one-look.md)):

- the workspace (`chat.`) goes straight to sign-in, with no page of its own
- the deployment console moves to `deploy.<your domain>`; `argocd.<your domain>` redirects there, and its own login page is skipped
- the cluster console (`kube.`) is signed in at the Gateway before any page loads (Keycloak client `cluster-console`, `platform/charts/cluster-console`) and shows the Polyclave look
- the About page names no product; the repository does

```bash
bash scripts/do/61-write-secrets.sh           # CHANGES repo files: the cluster-console client secret (keycloak.sops.yaml, new headlamp.sops.yaml)
git add -A && git commit -m "Phase 6.2: one sign-in and one look" && git push
#   wait for the council-web-image workflow (council-web 0.1.1: signs out to app.<domain>/signed-out)
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster; the new application cluster-console
bash scripts/do/87-verify-public-pages.sh     # READ-ONLY: the exit test, then sign in and out yourself
bash scripts/do/70-verify-identity.sh         # READ-ONLY: Phase 3 still passes at the new address
```

Then add a passkey for signing in on your account page (administrator handbook, "Sign in with a passkey alone").

## 14. Phase 6.3: every address behaves well

No app draws its own screen before sign-in any more: the Gateway sends a page request without the app's session cookie straight to sign-in (workspace and deployment console). Pages fetch their fonts with the page. Any made-up address under your domain shows the Polyclave "not found" page through one wildcard DNS record, and unknown pages of the council do too ([ADR 0020](../adr/0020-every-address-behaves.md)).

```bash
git add -A && git commit -m "Phase 6.3: every address behaves well" && git push
#   wait for the council-web-image workflow (council-web 0.1.2: its not-found page)
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster; external-dns adds *.<domain>
bash scripts/do/88-verify-smooth.sh           # READ-ONLY: the exit test, then the walk-through
bash scripts/do/87-verify-public-pages.sh     # READ-ONLY: Phase 6.2 still passes
```

The wildcard DNS record can take a few minutes to appear. Names with their own record (the apps, `www`, mail) are not affected.

## 15. Phase 7.0: folders, tags and archive

Decision records go into folders: private or shared, nested, with tags and an archive where nothing is deleted. A folder can allow only some seats, or zero-retention seats only, and the council service enforces that for every brief and follow-up convened in it ([ADR 0021](../adr/0021-folders.md)). The council service makes its new tables on start; existing records start in Unfiled.

```bash
git add -A && git commit -m "Phase 7.0: folders, tags and archive" && git push
#   wait for the council-image workflow (council 0.3.1) and the council-web-image workflow (council-web 0.2.1)
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster; the council service adds its tables
bash scripts/do/89-verify-folders.sh          # CHANGES: test folders and one one-seat run (about a cent); the exit test
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: Phase 6.1 still passes
```

Then the walk-through the script prints: make a folder, convene in it, move and tag records, archive one and restore it.

## 16. Phase 7.1 step 1: the library service

Folders, their rules, where each record sits, tags, the archive and saved briefs move out of the council service into a new internal service, the library, with its own database and its own key ([ADR 0022](../adr/0022-service-boundaries.md), [architecture](architecture.md)). The council asks the library for a folder's rules and files each new record there; the front end shows the same pages as before.

```bash
git add -A && git commit -m "Phase 7.1 step 1: library service" && git push
#   wait for library-image (library 0.1.0), council-image (council 0.4.0) and council-web-image (council-web 0.2.2)
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/20-plan-cluster.sh            # READ-ONLY: plans the library database and its user
bash scripts/do/21-apply-cluster.sh           # CHANGES: creates them
bash scripts/do/61-write-secrets.sh           # CHANGES: library-env; LIBRARY_API_KEY in council-env and council-web-env
git add platform/secrets/do && git commit -m "Library secrets" && git push
bash scripts/do/63-grant-db-access.sh         # CHANGES: the library user's rights on its database
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the library, then council 0.4.0 and council-web 0.2.2
bash scripts/do/66-move-folders-to-library.sh # CHANGES the library database: copies Phase 7.0's folders, drafts and record places
bash scripts/do/89-verify-folders.sh          # CHANGES: test folders and one one-seat run (about a cent); the exit test
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: Phase 6.1 still passes
```

Run the move (66) right after the deploy: until it has run, records made before this step are not shown in lists (a record the library does not know is shown nowhere). The move keeps ids and is safe to run again.

## 17. Phase 7.1 step 2: the catalog service

Models, prices, what each provider keeps, typical answers, estimates and the month's budget move into a new internal service, the catalog, with its own database and key ([ADR 0022](../adr/0022-service-boundaries.md), [architecture](architecture.md)). It reads the models from the gateway, so `platform/charts/models/values.yaml` stays the one place for them (it gains `maker` per model). The council asks it before each run and refuses one that would go over the month's budget, and reports each run's cost and answer counts.

```bash
git add -A && git commit -m "Phase 7.1 step 2: catalog service" && git push
#   wait for catalog-image (catalog 0.1.0), council-image (council 0.5.0) and council-web-image (council-web 0.2.3)
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/20-plan-cluster.sh            # READ-ONLY: plans the catalog database and its user
bash scripts/do/21-apply-cluster.sh           # CHANGES: creates them
bash scripts/do/61-write-secrets.sh           # CHANGES: catalog-env; CATALOG_API_KEY in council-env and council-web-env
git add platform/secrets/do && git commit -m "Catalog secrets" && git push
bash scripts/do/63-grant-db-access.sh         # CHANGES: the catalog user's rights on its database
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the gateway (new model details), the catalog, council 0.5.0, council-web 0.2.3
bash scripts/do/82-gateway-keys.sh            # CHANGES the gateway: registers the catalog's key (it reads the model list)
bash scripts/do/91-verify-catalog.sh          # READ-ONLY: the exit test (calls no model)
bash scripts/do/89-verify-folders.sh          # CHANGES: one one-seat run (about a cent); folders still pass
```

## 18. Phase 7.1 step 3a: pick seats and models, the estimate, the account menu

The brief page lets each person turn seats off and pick the model in each seat and the clerk's, shows the estimate and what is left of the month's budget, and refuses what the folder's rules or the budget do not allow. The account menu under the initials shows who is signed in and how. New versions: council 0.6.0, council-web 0.3.0, catalog 0.2.0, library 0.2.0. No new database, secret or key.

```bash
git add -A && git commit -m "Phase 7.1 step 3a: pick seats and models" && git push
#   wait for council-image, council-web-image, catalog-image and library-image
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the four new versions
bash scripts/do/91-verify-catalog.sh          # READ-ONLY: the catalog, and an estimate for picked seats and models
bash scripts/do/89-verify-folders.sh          # CHANGES: one one-seat run (about a cent); folders still pass
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: the front end still passes
```

## 19. Phase 7.1 step 3b-1: scenarios, scored points and your call

The brief page offers four ways for the council to work (One model, Draft and check, Focused council, Full council with round 2), each with its price and time; every record gets scored points, and the person who convened it accepts, rejects or edits each and writes the final decision ([ADR 0023](../adr/0023-scenarios-and-calls.md)). New versions: council 0.7.0, council-web 0.4.0, catalog 0.3.0. No new database, secret or key.

```bash
git add -A && git commit -m "Phase 7.1 step 3b-1: scenarios" && git push
#   wait for council-image, council-web-image and catalog-image
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the three new versions
bash scripts/do/92-verify-scenarios.sh        # CHANGES: three short runs as a test identity (a few cents); the exit test
bash scripts/do/91-verify-catalog.sh          # READ-ONLY: the catalog still passes
bash scripts/do/89-verify-folders.sh          # CHANGES: one one-seat run (about a cent); folders still pass
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: the front end still passes
```

## 20. Phase 7.1 step 3b-2: saved councils

On the brief page "+ Save this council" keeps the scenario, seats and models under a name; your councils show as chips there and in the account menu, where one can be made the default (every new brief starts with it). Kept by the library service ([ADR 0023](../adr/0023-scenarios-and-calls.md)). New versions: library 0.3.0 (adds the table `councils` on start), council-web 0.5.0.

```bash
git add -A && git commit -m "Phase 7.1 step 3b-2: saved councils" && git push
#   wait for library-image and council-web-image
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the two new versions
bash scripts/do/89-verify-folders.sh          # CHANGES: one one-seat run (about a cent); the library still passes
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: the front end still passes
```

## 21. Phase 7.2 step 1: each person's look

Two settings in the account menu, kept by the library for each person: density (compact, the new default, or comfortable, the earlier look) and theme (light, the default, dark, or system). Every signed-in page opens in the person's look ([ADR 0024](../adr/0024-each-persons-look.md)). New versions: library 0.4.0 (adds the table `preferences` on start), council-web 0.6.0. No new database, secret or key.

```bash
git add -A && git commit -m "Phase 7.2 step 1: each person's look" && git push
#   wait for library-image and council-web-image
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the two new versions
bash scripts/do/93-verify-look.sh             # CHANGES: a test identity's look, set then reset; the exit test
bash scripts/do/89-verify-folders.sh          # CHANGES: one one-seat run (about a cent); the library still passes
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: the front end still passes
```

## 22. Phase 7.2 step 2: the compact records list and record

In the compact look, a folder shows the folders down the left, its records as dense rows and the picked record in a preview pane (`J` and `K` move, `Enter` opens); a record shows its points as a table, with the estimate beside the actual cost and time. Comfortable and phones keep the cards. The council's record summaries now say each record's scenario and how far the person's calls have got (counts only). New versions: council 0.8.0, council-web 0.7.0. No new database, secret or key.

```bash
git add -A && git commit -m "Phase 7.2 step 2: the compact records list and record" && git push
#   wait for council-image and council-web-image
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the two new versions
bash scripts/do/93-verify-look.sh             # CHANGES: a test identity's look, set then reset; the exit test
bash scripts/do/92-verify-scenarios.sh        # CHANGES: three short runs (a few cents); scenarios still pass
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: the front end still passes
```

## 23. Phase 7.2 step 3: the compact brief page and live session

In the compact look, a new brief shows the brief on the left, the council drawn in the middle (the clerk at the center, wired to each seat; seats that sit out the scenario are greyed; click one to pick its model) and the estimate on the right. A live session shows each seat as a panel with a few lines of its answer, its cost and time, how far the run got as a thin line, an events log, and cost and time against the estimate. Comfortable and phones keep the earlier layout. New version: council-web 0.8.0. No new database, secret or key.

```bash
git add -A && git commit -m "Phase 7.2 step 3: the compact brief page and live session" && git push
#   wait for council-web-image
bash scripts/mirror/check-images.sh           # READ-ONLY
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the new version
bash scripts/do/93-verify-look.sh             # CHANGES: a test identity's look, set then reset; the exit test
bash scripts/do/86-verify-council-web.sh      # READ-ONLY: the front end still passes
```

## 24. Phase 7.3: the public website on the platform

The website at `polyclave.com` moves from the shared server onto the cluster: its own namespace (`website`) and pods, its pages in the private repository `polyclave/polyclave-website`, deployed by Argo CD on every change to that repository's main branch ([ADR 0025](../adr/0025-public-website-on-the-platform.md)). The Gateway gets listeners and a certificate for the bare domain. Any address that is not a page gets the site's own "not found" page. Gateway chart 0.4.0. No new database. One new secret: the read-only key for the website repository. The runner `phase-7-3-step1` in `polyclave-ops` does all of this in order.

```bash
# the private repository holds the pages; push them first
bash scripts/do/67-website-repo-key.sh        # CHANGES: the read-only key (made once), on GitHub, encrypted in platform/secrets/do/
git add -A && git commit -m "Phase 7.3: the public website on the platform" && git push
bash scripts/do/42-deploy-platform.sh         # CHANGES the cluster: the website, the Gateway's bare-domain listeners
bash scripts/do/94-verify-website.sh          # READ-ONLY: the site through the Gateway, before DNS moves
bash scripts/do/68-website-dns.sh             # CHANGES DNS: <domain> to the Gateway, www to the wildcard (saves the old records)
bash scripts/do/94-verify-website.sh --dns    # READ-ONLY: the same, with public DNS pointing here
```

To publish a page change later: commit and push to the website repository's main branch. Argo CD deploys it within about three minutes, and the pods roll over with no gap.

On a rebuild of the platform, run `67-website-repo-key.sh` before `42-deploy-platform.sh` (it keeps the key it finds in `~/.polyclave/`).

**Step 2: signing out of the cluster console.** The console's own "Log out" only forgot the console's copy of the sign-in; the Gateway still held the session and handed it straight back, so the page flickered and the person stayed signed in. The console's Polyclave plugin now sends every "Log out" to `https://kube.<domain>/logout`, where the Gateway ends the session and lands on `app.<domain>/signed-out` (cluster-console chart 0.1.2). The plugin is read when the console starts, so the deploy is followed by a restart of the console.

```bash
bash scripts/do/42-deploy-platform.sh                      # CHANGES: the new plugin
kubectl -n headlamp rollout restart deploy/headlamp        # CHANGES: the console reads it
bash scripts/do/87-verify-public-pages.sh                  # READ-ONLY: includes the sign-out checks
```

**Step 3: an ended sign-in in the cluster console.** After 30 minutes without activity, or after signing out of another Polyclave app, the Gateway answered the console's background requests with "go sign in"; a browser does not follow that inside a background request, so the console said "Unreachable" or "Failed to get authentication information". The plugin now asks the Gateway, when a request fails, whether the session has ended, and if so reloads the page once so the Gateway can send the person to sign in (at most once every 30 seconds; a real outage still shows). cluster-console chart 0.1.3; deployed and checked the same way as step 2.

**Step 4: signing out of one app signs out of all of them.** Signing out ended the Keycloak session, but each app kept its own short-lived session until it expired (up to 5 minutes for the cluster console). Keycloak now uses front-channel sign-out: its sign-out page opens each app's own sign-out address in a hidden frame, so every app in that browser is signed out at once. The addresses: `deploy.<domain>/auth/logout`, `kube.<domain>/logout`, `council.<domain>/logout`, and for the workspace, which has no such address of its own, `chat.<domain>/polyclave-signout`, served by the hello chart and clearing the workspace's session cookies. identity chart 0.6.1 (the realm is applied after every sync), hello chart 0.5.5. Sessions in other browsers or devices still end within 5 minutes, when their pass can no longer be renewed. Checked by `87-verify-public-pages.sh`.

## Stop the charges

Phase 2 adds a load balancer that Kubernetes created, which OpenTofu does not know about. Remove the platform first, so the load balancer goes with it:

```bash
source scripts/do/use-cluster.sh
kubectl -n argocd delete application polyclave-platform   # removes the components and the load balancer
```

Then delete the cluster and the databases:

```bash
bash scripts/do/90-destroy-cluster.sh       # CHANGES, DELETES DATA: asks you to type the cluster name
```

The state bucket is kept, so you can build again later with step 6.

## If something goes wrong

| Message | What to do |
| --- | --- |
| `the token was refused` | The token is wrong, expired, or missing a scope. Make a new one (step 3). |
| `Kubernetes 1.xx is not offered` | DigitalOcean has retired that version. The message lists the ones offered; ask in an issue before changing `versions.lock` yourself. |
| `a VPC already uses ...` | Set `PC_VPC_RANGE` in `do.env` to a range you do not use, such as `10.210.0.0/20`. |
| `region has insufficient capacity for requested cluster for slug` during step 6 | DigitalOcean is out of that node type in the region for now. Pick a similar size (list them with `doctl kubernetes options sizes -o json \| jq -r '.. \| objects \| .slug? // empty' \| grep 8gb`), set `PC_NODE_SIZE` in `do.env`, then run `00`, `20` and `21` again. Everything already created stays; only the rest is added. |
| `doctl` commands you type return errors, but the scripts work | The scripts read your token from `do.env`; your shell does not. Run `doctl auth init` once and paste the token. |
| `mirror-artifacts.sh` lists packages that are still private | New GitHub packages start private. Open each link it prints, choose Change visibility → Public, then run it again. |
| `the token cannot read the domain` (41) | The Domains token lacks the Domains scope, or the domain is not in DigitalOcean DNS. |
| `your branch and GitHub differ` (42) | Push your commits (`git push`) so Argo CD deploys what you tested. |
| Certificate not ready after 15 minutes (50) | `kubectl -n polyclave-gateway describe certificate wildcard-tls` and `kubectl -n cert-manager logs deploy/cert-manager`. Usually the Domains token or a typo in `PC_DOMAIN`. |
| `encrypted secrets need the age key in the cluster` (42) | Run `60-setup-sops.sh` first. |
| A component cannot find a secret (Phase 3) | `kubectl -n sops-secrets-operator logs deploy/sops-secrets-operator`. Usually the age key in the cluster does not match `.sops.yaml`. |
| Keycloak log: `permission denied for schema public` | Run `63-grant-db-access.sh`, then `kubectl -n keycloak delete pod keycloak-0`. |
| Keycloak log: `The '--optimized' flag was used for first ever server start` | The Keycloak resource needs `startOptimized: false` (already set in `platform/charts/identity`). |
| `realm not applied` (70) | `kubectl -n keycloak logs job/realm-config`. The job runs after every sync; after a fix, refresh the platform in Argo CD to run it again. |
| `429 Too Many Requests` on the sign-in page | The per-address limit; wait a minute. Limits are in `platform/charts/identity/values.yaml` (`rateLimits`). |
| Every HTTPS address resets the connection | Run `bash scripts/do/71-check-gateway.sh` (READ-ONLY) and read the Envoy and load balancer sections. |
| Headlamp shows nothing, or says you are not allowed | [Handbook, Cluster console](admin/README.md#cluster-console): verified email, `platform-admins`, and `PC_CLUSTER_SSO=on` applied with 20 and 21. |
| The workspace says you are not allowed, or sends you back to its sign-in page | Your Keycloak account needs the realm role `workspace-user` (group `workspace-users`, or `platform-admins`). Sign out at `auth.<domain>` and in again so the new role is in your token. |
| LibreChat does not start: `MongoServerSelectionError` or a certificate error | `kubectl -n librechat logs deploy/librechat`. Check that `30-verify-cluster.sh` shows MongoDB online, then run `61-write-secrets.sh` again (it reads the connection from OpenTofu), commit, push and deploy. |
| The council answers `HTTP 401` or the Council endpoint shows an error | The workspace and the council must share `COUNCIL_API_KEY`: run `61-write-secrets.sh`, commit, push and deploy; LibreChat restarts with the new secret. |
| A seat shows "No answer: HTTP 401" or "403" in a council run | The council's gateway key is not registered or does not allow that model: run `82-gateway-keys.sh`. |
| `check-images.sh`: `ghcr.io/polyclave/council:<VERSION> is not published or not public yet` | Check the council-image workflow on GitHub; then on GitHub, organization **Packages → council → Package settings → Change visibility → Public**. |
| `council.<domain>` says "Sign-in did not finish" | The Keycloak client `council-web` needs the secret from `61-write-secrets.sh`: run it, commit, push and deploy; then sign in again. |
| `kube.<domain>` shows "Use A Token" or no access after signing in | The cluster refused the token from the Gateway: check that `87-verify-public-pages.sh` passes, that your email is verified, and that `70-verify-identity.sh` shows "the cluster trusts Keycloak". |
| `council.<domain>` says "You do not have access to the council" | The account needs the realm role `workspace-user` (group `workspace-users`); sign out and in again after adding it. |
| The answer stops after 15 minutes | The longest request the Gateway allows (`requestTimeout` in `platform/charts/workspace/values.yaml`). |
| A model fails in `81-verify-gateway.sh` | Ask it directly: `bash scripts/do/80-gateway.sh ask <model> "hello"` shows the provider's error. A wrong model ID or a key without access is the usual cause. |
| Locked out of Keycloak | [Handbook, Break-glass](admin/README.md#break-glass). |
| Keycloak not ready after 10 minutes (70) | `kubectl -n keycloak describe keycloak keycloak` and `kubectl -n keycloak logs keycloak-0`. Usually the database: check `keycloak-db`. |
| `BucketAlreadyExists` during step 6 | Someone else has that bucket name. Change the suffix in `do.env`. |
| `the saved plan is more than an hour old` | Run `20-plan-cluster.sh` again, read it, then apply. |
| Anything else | Open an issue with the full output of `00-check-prereqs.sh` and the failing script. Remove any keys from it first. |

Scripts and code for this guide: [`scripts/do/`](../scripts/do/README.md) and [`infra/tofu/do/`](../infra/tofu/do/README.md).
