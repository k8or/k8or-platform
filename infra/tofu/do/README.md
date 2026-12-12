# OpenTofu: DigitalOcean

**Maturity:** implemented (Phase 1)

Two stacks, run through the scripts in [`scripts/do/`](../../../scripts/do/README.md), never by hand:

| Stack | Creates | State |
| --- | --- | --- |
| `bootstrap/` | One private, versioned Spaces bucket for OpenTofu state | Local file, ignored by Git |
| `cluster/` | VPC `polyclave-sfo3`, DOKS cluster `polyclave-do` (autoscaling 3 to 4 nodes of `s-4vcpu-8gb`), managed PostgreSQL `polyclave-pg` with `litellm` and `keycloak` databases and users, a firewall that admits only the cluster, the Velero backups bucket, and a `Polyclave` project in the console | Spaces bucket from `bootstrap/`, encrypted on your machine with your passphrase |

Versions come from [`versions.lock`](../../../versions.lock): the provider is pinned exactly here and in each stack's committed `.terraform.lock.hcl`; Kubernetes is pinned to a minor version (`K8S_MINOR_DO`) and never upgrades on its own.

Account-specific values (bucket names, region, keys) live in `~/.polyclave/do.env` on your machine, not in this repo.

Not here yet: DNS records (Phase 2, written by external-dns), MongoDB (decided before Phase 5).
