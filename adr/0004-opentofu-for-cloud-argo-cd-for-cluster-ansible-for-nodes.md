# ADR 0004: OpenTofu for cloud, Argo CD for cluster, Ansible for nodes

**Status:** accepted · **Date:** 2026-12

## Context
Each layer has a different job: cloud resources, in-cluster state, and self-managed hosts.

## Decision
OpenTofu for cloud resources, Argo CD with Helm for everything in the cluster, Ansible for lab and GPU nodes, Bash wrappers for hands-on operations.

## Consequences
Each tool does what it is best at. Three tools to learn instead of one.
