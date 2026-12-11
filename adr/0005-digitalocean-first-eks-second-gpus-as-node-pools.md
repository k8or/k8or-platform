# ADR 0005: DigitalOcean first, EKS second, GPUs as node pools

**Status:** accepted · **Date:** 2026-12

## Context
We start small and cheap but need wider GPU choice later.

## Decision
Phase 1 runs on DigitalOcean managed Kubernetes on CPU. EKS becomes the second target. GPUs are added as node pools, most likely on AWS first.

## Consequences
Low starting cost and a portable platform. Two clouds to support once EKS arrives.
