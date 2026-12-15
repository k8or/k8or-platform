# Public pages and the Polyclave theme

This chart serves `https://app.<domain>`, the public **About this platform** page, and the
**Polyclave theme** that every public page shares: the same colors, type and logo as
polyclave.com.

| Page | Where it comes from |
| --- | --- |
| `app.<domain>` About page | `templates/page.yaml` (`index.html`) |
| Not-found page on `app.<domain>` | `templates/_helpers.tpl` |
| Not-found page on `auth.<domain>` (closed and unknown paths) | `platform/charts/identity/templates/_notfound.tpl`, a copy of the one above |
| Keycloak sign-in pages | `platform/charts/identity/templates/theme.yaml` (a child of Keycloak's `keycloak.v2` theme) and `displayNameHtml` in `realm-config.yaml` |
| Argo CD sign-in page and banner | `files/theme/argocd.css`, set in `platform/apps/templates/argocd.yaml` (`ui.cssurl`, `ui.banner*`) |

## The theme

`files/theme/` is served at `https://app.<domain>/theme/`:

- `polyclave.css`: colors, type and the page styles (About and not-found pages)
- `argocd.css`: the Argo CD overrides
- `logo.svg`: the council mark
- `fonts/`: Geist and Geist Mono, variable weights, from the `geist` npm package 1.10.0, under the SIL Open Font License (`fonts/OFL.txt`). Served from here, never from a font CDN.

`/theme/` allows cross-origin reads (`Access-Control-Allow-Origin: *`), so the Keycloak and
Argo CD pages on their own addresses can load the fonts and logo. Everything there is public
and read-only.

## Changing a page

Edit the file named above on a branch, deploy the branch (`42-deploy-platform.sh`), check the
page, then pull request as usual. The palette lives in three places that must stay alike:
`polyclave.css` (`:root`), `argocd.css`, and `identity/templates/theme.yaml`. Keycloak
restarts by itself when its theme changes (a checksum on its pod).

`scripts/do/70-verify-identity.sh` checks the pages (section "Public pages").
