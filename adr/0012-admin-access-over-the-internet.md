# ADR 0012: Administrator access over the internet

**Status:** accepted · **Date:** 2026-12

## Context
Phase 3 part 1 kept the Keycloak admin console private, reached through an SSH tunnel to `localhost`. That works from one prepared machine and fails when traveling, and a tunnel hides access from the records instead of controlling it. Administrators need to reach every console from any browser, with controls strong enough that the internet is not the weak point.

## Decision
- **Everything over HTTPS at `<name>.<domain>`.** No tunnels and no `localhost` in any procedure. The admin console for the polyclave realm is public at `auth.<domain>/admin/polyclave/console/`.
- **Passkeys or security keys for administrators.** The realm's sign-in flow requires WebAuthn after the password for anyone with the role `platform-admin` (group `platform-admins`). Authenticator codes are not accepted for administrators, because they can be phished. Administrators enroll two keys.
- **The master realm is never public.** The Gateway answers 404 for `/realms/master`, `/admin/master` and `/admin/realms/master`. Keycloak's own administrator is used only inside the cluster: by the job that applies the realm, and by the break-glass script.
- **Break-glass from the admin server only.** `62-keycloak-breakglass.sh` opens a shell in the Keycloak pod through `kubectl`, asks for a reason, records each use, and is followed every time by a rotation of the bootstrap password, written encrypted to Git.
- **Per-address rate limits at the Gateway,** ahead of Keycloak's own lockout: sign-in form submissions, token requests and all requests to `auth.<domain>`, counted in a small Redis. Envoy already sees each visitor's own address through the DigitalOcean load balancer, so limits apply per visitor. (The PROXY protocol was tried and removed: it is not needed here, and a mismatch between the load balancer and Envoy resets every connection.)
- **The realm is declared in Git** and applied after every sync by keycloak-config-cli, so the sign-in flow, lockout, sessions and records cannot drift through console clicks. People (accounts, membership, credentials) stay in the console.
- **One handbook,** `docs/admin/README.md`, holds every procedure, and `70-verify-identity.sh` checks the controls from outside.

## Consequences
Administrators can work from anywhere with a passkey, and a stolen password alone reaches nothing. Losing every key needs the admin server and break-glass, by design. A new administrator must enroll a key before joining the group, or a stolen password could register one in their name; the handbook makes that the rule. Settings changed in the console that are also in Git are put back at the next sync, which surprises anyone who skips the handbook.
