# ADR 0020: Every address behaves well

**Status:** accepted · **Date:** 2026-12

## Context
After Phase 6.2 every app signed people in through one page, but two still drew their own screen for a moment first: the workspace's "Welcome back" and the deployment console's login page. Both are single-page apps: the browser loads the app, the app draws its login screen, and only then does its code send the visitor to sign-in. A made-up address such as `jack.<domain>` did not answer at all, and an unknown page of the council answered with a bare error.

## Decision
- **A sign-in check at the front door.** For the workspace and the deployment console, the Gateway looks for the app's session cookie on page requests (`refreshToken` for the workspace, `argocd.token` for the console). Without it, the Gateway sends the visitor straight to the app's sign-in start (`/oauth/openid`, `/auth/login`), so the app never loads and nothing flashes. With it, or for the app's files, API, sign-in and error paths, requests go to the app as before. The cookie is only a routing hint: the app still checks every session itself. The cluster console already signs in at the Gateway; the council redirects on the server.
- **Drawn once.** The sign-in page, the public pages and the council fetch their fonts with the page (preload) and show the fallback font for at most a moment (`font-display: fallback`), so text is not redrawn in a new type.
- **Any address under the domain.** One wildcard DNS record, `*.<domain>`, and a catch-all route serve the Polyclave "not found" page with a 404 status for every name that has no route of its own; exact names keep their own DNS records and routes. The page never repeats what was typed, is not indexed, and is rate limited. `www.<domain>` goes to `<domain>` when its name reaches the platform.
- **Unknown pages of the council** show the same page; its API keeps JSON errors.
- **No cookie for the whole domain**: every app keeps its cookies on its own address, checked by the exit test, so a made-up address never receives one.

## Consequences
A deep link opened while signed out (for example a workspace conversation) lands on the app's start page after sign-in. If an app renames its session cookie in an upgrade, its pages would loop through sign-in; the exit test catches that. Two-level names (`a.b.<domain>`) are not covered by the certificate and show a browser warning.
