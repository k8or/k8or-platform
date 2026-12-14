# ADR 0011: Secrets in Git and sign-in with Keycloak

**Status:** accepted · **Date:** 2026-12

## Context
Phase 3 needs secrets that live with the code instead of being typed into the cluster by scripts, and one sign-in for every Polyclave service. Bitnami's Keycloak images moved to an unmaintained catalog in 2025, so the usual Bitnami chart is out.

## Decision
- **SOPS with age, decrypted inside the cluster.** Every secret is a `SopsSecret` file in `platform/secrets/<cloud>/`; only the values are encrypted, so reviews still show names and structure. sops-secrets-operator decrypts them with the age private key, which exists only on the admin server, in the cluster and in a password manager. CI fails any secret file with a plain-text value.
- **Keycloak through the official operator**, running the official Keycloak image. The operator ships as plain manifests, so they are vendored unchanged in `platform/vendor/keycloak-operator/<version>/` and pointed at our mirror with a small kustomization.
- **Public sign-in only.** `auth.<domain>` routes only `/realms/` and `/resources/`. The admin console is reached through a tunnel from the admin server. *Superseded by [ADR 0012](0012-admin-access-over-the-internet.md): the polyclave admin console is public behind passkeys, and only the master realm stays closed.*
- **One realm, `polyclave`,** imported once from `platform/charts/identity`. Secret values reach the import through placeholders, never from Git in plain text. The first administrator must set a new password and an authenticator app before reaching anything. *Changed in part 2 ([ADR 0012](0012-admin-access-over-the-internet.md)): the realm is applied from Git after every sync by keycloak-config-cli, and administrators use a passkey or security key.*
- **Argo CD signs in through Keycloak** (group `platform-admins` is full admin), at `argocd.<domain>`. Its built-in admin login is switched off once Keycloak sign-in is proven.

## Consequences
Secrets change through Git like everything else, and a new cluster needs only the age key to read them. Losing the age key means re-creating every secret, so it must be in a password manager. Realm settings change through Git (keycloak-config-cli, since part 2); accounts and membership are managed in the admin console.
