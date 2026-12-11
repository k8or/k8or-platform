# ADR 0007: No first-party endpoints outside the allowlist

**Status:** accepted · **Date:** 2026-12

## Context
Confidential work must not reach providers or jurisdictions the owner has not approved.

## Decision
Hosted models only through each lab's first-party API; open-weight models only through US hosts with zero data retention, or self-hosted. No first-party endpoints hosted in China.

## Consequences
Diversity of models without sending data where it should not go. Zero-retention policies cannot be audited by us; self-hosting removes that dependency.
