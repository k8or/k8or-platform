# ADR 0003: LiteLLM gateway in front of every model

**Status:** accepted · **Date:** 2026-12

## Context
Compliance profiles, budgets, fallbacks and cost tracking must apply to every call, including agents.

## Decision
Route all model calls through a LiteLLM gateway at K8AI layer 2.

## Consequences
One enforcement point and one audit log. The gateway becomes a critical component and must be highly available.
