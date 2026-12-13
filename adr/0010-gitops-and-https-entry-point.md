# ADR 0010: GitOps layout and the HTTPS entry point

**Status:** accepted · **Date:** 2026-12

## Context
Phase 2 needs one way to install everything in the cluster, one public entry point over HTTPS, and DNS records, on DigitalOcean now and EKS later. ingress-nginx was retired by the Kubernetes project in March 2026.

## Decision
- **Argo CD app of apps.** A small chart (`platform/apps`) renders one Application per component. It holds the only copy of the chart versions. Argo CD manages its own upgrades after a one-time install by script. The root Application follows the branch being deployed.
- **Gateway API with Envoy Gateway** as the single entry point: one Gateway for `*.<domain>`, one cloud load balancer, every service attaches an HTTPRoute.
- **One wildcard certificate per cluster** from Let's Encrypt through DNS-01, issued by cert-manager from the Gateway annotation. DNS-01 needs no inbound HTTP and works the same on every cloud's DNS.
- **external-dns opt-in and append-only:** only routes annotated `polyclave.com/dns: "true"`, policy `upsert-only`, ownership in TXT records. Records it did not create (the website, mail) are never touched.
- **Cloud-specific parts are values, not forks:** load balancer annotations, the DNS-01 solver and the external-dns provider are selected by the `cloud` value.

## Consequences
Adding a service means adding an HTTPRoute with the annotation; no new load balancer, certificate or DNS work. A DNS token lives in the cluster (a Domains-only token, as a Kubernetes secret until Phase 3 moves secrets to SOPS). external-dns never deletes records, so removing a service leaves its DNS record to delete by hand.

**Update, Phase 2 deploy:** external-dns 0.21 and later no longer include the DigitalOcean provider; it moved to external webhook providers, and the one listed for DigitalOcean is a small community project. We hold external-dns at 0.20.0 (chart 1.20.0), the last release with DigitalOcean built in, and will revisit when a maintained DigitalOcean webhook exists. AWS (Route 53) is still built in to current releases, so EKS can use the current version.
