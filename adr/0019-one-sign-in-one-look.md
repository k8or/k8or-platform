# ADR 0019: One sign-in and one look for every public address

**Status:** accepted · **Date:** 2026-12

## Context
Each public address greeted people differently. The workspace showed its own "Welcome back" page with a "Sign in with Polyclave" button before sending them to sign-in; the deployment console flashed its own login page and a "Log in via Keycloak" button; the cluster console showed an "Authentication" chooser and, signed out, still opened its (browser-only) settings page. The About page named the open-source products behind each address, which the repository already documents. The deployment console's address, `argocd.<domain>`, named one too.

## Decision
- **One sign-in page.** Keycloak's login pages get a Polyclave template: the dark panel says where the sign-in continues to (the app's name and address, by Keycloak client), the security status, and the card offers **Sign in with a passkey** first, with a "waiting for your passkey" state, then the password form. Only the panel of Keycloak's own template is replaced, so every sign-in screen keeps working.
- **Passkeys as a first way in.** Passkeys are enabled for signing in (user verification required). Signing in with one skips the second factor (Keycloak's "Condition - credential"); signing in with a password still requires a passkey or security key for administrators and an authenticator code for others who set one up.
- **No app login pages.** The workspace sends people straight to sign-in (`OPENID_AUTO_REDIRECT`). The Gateway sends the deployment console's `/login` straight to its sign-in (`/auth/login`). The cluster console is signed in at the Gateway (Envoy Gateway OIDC, Keycloak client `cluster-console`) before any page loads; the Gateway hands the console the person's ID token, which names the audience `kubernetes` so the cluster accepts it.
- **One way out.** Every app's sign-out ends the Keycloak session and lands on `app.<domain>/signed-out`.
- **`deploy.<domain>`** replaces `argocd.<domain>`, which redirects for now.
- **No product names on public pages.** The About page describes each address by what it does and points to the repository for how it is built.
- **The cluster console's look** comes from a small plugin (logo, colors, type) with no build step; if a console upgrade changes the plugin interface, the console keeps working with its own look.

## Consequences
Keycloak's `template.ftl` is a copy from 26.8.2 with one block replaced; a Keycloak upgrade means copying the new version's file and putting the block back. Administrators add a passkey for signing in on their account page; their existing second-factor keys keep working with the password. The cluster console's own Keycloak sign-in stays configured as a fallback. Phase 6.3 removes the remaining flicker between pages.
