# ADR 0013: Cluster console and cluster sign-in through Keycloak

**Status:** accepted · **Date:** 2026-12

## Context
Administrators need to see and act on the cluster from any browser, as themselves, without copying kubeconfig files to laptops or opening tunnels (ADR 0012). DigitalOcean Kubernetes can now trust an external OpenID Connect provider per cluster, set through its API, doctl or the OpenTofu provider.

## Decision
- **Headlamp at `kube.<domain>`,** from its official chart, mirrored and pinned like every component. Its own service account gets no rights (`clusterRoleBinding.create: false`).
- **Each person acts as themselves.** Headlamp signs people in through Keycloak and passes their ID token to the Kubernetes API; Kubernetes RBAC decides. The Keycloak client `kubernetes` is public with PKCE, so no secret exists.
- **The cluster trusts Keycloak** through DigitalOcean cluster SSO, declared in OpenTofu (`sso` block, switched by `PC_CLUSTER_SSO`), never `required`, so the admin server's `kubectl` and the scripts keep token sign-in. DigitalOcean maps the `team_role` claim to groups `do-role-name:<value>`; the client puts the user's realm roles there.
- **One binding:** `do-role-name:platform-admin` → `cluster-admin`, in Git. Narrower roles are added the same way when needed.

## Consequences
Cluster access follows Keycloak: removing someone from `platform-admins` removes their cluster rights at their next sign-in, and every action is recorded in the cluster's audit trail under their email. Sign-in needs a verified email. Realm roles must never be named after DigitalOcean team roles, which DigitalOcean binds by itself. Cluster SSO can only be turned on once Keycloak answers, so a new install applies OpenTofu a second time in Phase 3.
