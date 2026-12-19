# ADR 0025: The public website runs on the platform, from a private repository

**Status:** accepted · **Date:** 2026-12

## Context
The public website at polyclave.com was a folder of static pages on a shared server outside the platform, published by hand, with its own nginx and its own certificate. Everything else at polyclave.com runs on the cluster, is deployed by Argo CD from Git, and is checked by an exit test. The website's pages are the company's own material and are not published in the open-source repository.

## Decision
- **Its own namespace and pod.** The site runs in the namespace `website`: nginx from our mirror (the same image as the platform's other public pages, [ADR 0009](0009-mirror-and-pin-open-source-components.md)), two pods, read-only filesystem, no service account token, no privileges.
- **Its pages in a private repository,** `polyclave/polyclave-website`: the pages and pictures in `chart/site/`, and a small chart that puts them in two ConfigMaps (text and pictures) mounted into nginx. No image is built for the site, so a page change needs no build and no registry login.
- **Argo CD deploys every change to that repository's main branch** on its own (it checks about every three minutes). It reads the repository over SSH with a read-only deploy key; the key lives in `~/.polyclave/` on the admin server and, encrypted, in `platform/secrets/do/` ([ADR 0011](0011-secrets-and-sign-in.md)). A change to any page changes the pods' checksum, so they roll over one at a time with no gap.
- **The bare domain at the Gateway.** The Gateway gets two listeners for `polyclave.com` itself, with their own certificate (`apex-tls`, issued by DNS-01, so it is ready before DNS moves); only the namespace `website` may attach a route there. Plain HTTP goes to HTTPS, and `www.polyclave.com` goes to `https://polyclave.com/` (301), as before.
- **Every address behaves** ([ADR 0020](0020-every-address-behaves.md)): clean addresses (`/about` serves `about.html`); any other address gets the site's own "not found" page with status 404, in the site's look, with its search, and it never shows the address that was asked for. Every answer carries the security headers: a content security policy that allows scripts only from the site, no framing, no sniffing, HSTS.
- **DNS.** The record for `polyclave.com` itself is set by `scripts/do/68-website-dns.sh`, not by external-dns: external-dns writes its ownership record at `extdns-<name>`, which for the bare domain would fall outside the zone. `www` keeps no record of its own: the wildcard record kept by external-dns answers for it. Mail and every other record are never touched.

## Consequences
Publishing the website is a push to its repository; the platform's exit test for it (`scripts/do/94-verify-website.sh`) checks the pages, the not-found page, the headers and the redirects. The old server no longer serves polyclave.com once DNS has moved and the site there is retired. A rebuild of the platform needs the website key file in `~/.polyclave/` (or a new one, made by script 67) before the deploy. The pages stay small: both ConfigMaps must stay under 1 MiB each, which the repository's check enforces; large media would go to object storage instead.
