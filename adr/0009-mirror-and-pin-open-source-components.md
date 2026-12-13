# ADR 0009: Mirror and pin open-source components

**Status:** accepted · **Date:** 2026-12

## Context
Polyclave is built from many open-source projects and will run on several clouds (DigitalOcean now, AWS next, Azure and Google later). Upstream projects move, rename or remove published images and charts; in 2025 Bitnami moved its versioned images to an unmaintained legacy catalog, and clusters still pointing at the old location could not pull images after node restarts. Forking every project would make us the maintainer of each one, including its security fixes.

## Decision
We mirror and pin. Every component is pinned to an exact, tested version in `versions.lock`. Container images and Helm charts are copied into a registry we own (GitHub Container Registry under the polyclave org) and clusters pull only from there. Provider checksums are pinned in committed `.terraform.lock.hcl` files. Managed Kubernetes cannot be forked, so each cloud's Kubernetes minor version is pinned in `versions.lock` and changes only through a pull request. We fork a project only when we must change its code.

## Consequences
Builds keep working when upstream changes, and every cloud runs the same tested versions. We take on a mirror step for each upgrade, and an update bot proposes new versions as pull requests. The mirror script arrives with the first charts in Phase 2; Phase 1 starts the lock file and the provider pins.

**Update, Phase 2:** the mirror is public on GitHub Container Registry, so clusters and anyone following our docs pull without credentials; confidential images will use a separate private registry. Chart versions live in `platform/apps/values.yaml` (read by Argo CD) and images in `mirror/images.txt`; `scripts/mirror/check-images.sh` keeps them in step.
