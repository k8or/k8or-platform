# Deploy on DigitalOcean

**Covers:** v0.2 Phase 1, the cluster · **Maturity:** implemented · **Time:** about 30 minutes, 10 of them waiting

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

## 7. Stop the charges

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
| `BucketAlreadyExists` during step 6 | Someone else has that bucket name. Change the suffix in `do.env`. |
| `the saved plan is more than an hour old` | Run `20-plan-cluster.sh` again, read it, then apply. |
| Anything else | Open an issue with the full output of `00-check-prereqs.sh` and the failing script. Remove any keys from it first. |

Scripts and code for this guide: [`scripts/do/`](../scripts/do/README.md) and [`infra/tofu/do/`](../infra/tofu/do/README.md).
