# ADR 0006: Cilium on DigitalOcean, Calico in the lab

**Status:** accepted · **Date:** 2026-12

## Context
DigitalOcean managed Kubernetes ships with Cilium and does not allow replacing it; the K8AI lab uses Calico.

## Decision
Write tenant isolation rules once and test them on both plugins.

## Consequences
No fight with the managed service, and a useful comparison. Policies must stay within features both support.
