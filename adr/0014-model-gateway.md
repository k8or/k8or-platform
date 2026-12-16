# ADR 0014: Model gateway with hosted models

**Status:** accepted · **Date:** 2026-12

## Context
Polyclave's purpose is a council of models from different makers answering the same brief. The first user is the confidential Tensor research program, so prompts must stay protected, spending must be capped, and no app should hold a provider's key. GPUs are not needed yet: the models are available as hosted services.

## Decision
- **LiteLLM is the single gateway** to every model, run in the cluster from our mirror, pinned (1.113.4). Apps call it with their own keys and monthly budgets; the provider keys stay in its encrypted secret.
- **Two providers.** DigitalOcean serverless inference supplies Anthropic, OpenAI and the Chinese models (Kimi, DeepSeek, GLM, Qwen), on DigitalOcean's own infrastructure, under one key and one bill. Google's Gemini API supplies Gemini, which DigitalOcean does not offer, on a paid-tier project so prompts are not used to improve Google's products.
- **Seven seats and a clerk:** Claude Opus 5.5, GPT-6.1 Sol, Gemini 4 Carbon (Google closed Gemini 4 Argon to new API users), Kimi K3.1 Pro, DeepSeek V4 Pro, GLM-5.3, Qwen3.8-Max, and a clerk for routine summaries (DeepSeek V4 Pro for now; DeepSeek V4 Flash, cheaper, once the access key includes it). Seats, model IDs and prices are values in Git.
- **Internal only.** No public route; administrators use `80-gateway.sh` through `kubectl`.
- **A platform-wide monthly budget** ($100 to start) on top of the per-app budgets, counted from the prices in Git.
- **No prompt text stored.** Spend is recorded per key and model; questions and answers are not.

## Consequences
One place to add, swap or price a model, and one place to cut off spending. The gateway's spend is only as accurate as the prices in Git, so they are checked against the providers' bills. Some providers keep prompts for a period for their own safety reviews (DigitalOcean states a 30-day retention for some Claude models); before confidential material goes through, each provider's current data terms are checked and recorded. Hosting on DigitalOcean ties the hosted seats to its catalog; a direct provider key can replace any seat with a one-line change.
