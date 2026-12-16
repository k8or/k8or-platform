# ADR 0016: What each provider keeps of a prompt

**Status:** accepted · **Date:** 2026-12 · **Checked:** Dec 16, 2026

## Context
Every council seat sends the brief to a model provider. Before confidential material (the Tensor program) goes through the platform, we need to know, for each seat, whether the provider keeps prompts and answers, for how long, and whether it trains on them. The terms differ by provider and by the path a model is reached through.

## What the providers say

| Seat | Reached through | What is kept | Trained on | `dataTerms` |
| --- | --- | --- | --- | --- |
| `claude-opus-5.5` | DigitalOcean, to Anthropic | Deleted after the answer under Anthropic's zero-retention policy, except where the law requires or to deal with misuse; Anthropic may run automated risk checks | Not stated by DigitalOcean | `zero-retention` |
| `gpt-6.1-sol` | DigitalOcean, to OpenAI | DigitalOcean's privacy page says OpenAI's zero-retention policy applies; its limits page says OpenAI models through serverless inference do not support zero retention | Not stated | `unconfirmed` |
| `gemini-4-carbon` | Google Gemini API, paid tier (billing on) | Logged for 55 days, only to detect misuse and for required legal disclosures | No (paid tier) | `logged-55-days` |
| `kimi-k3.1-pro`, `deepseek-v4-pro`, `glm-5.3`, `qwen3.8-max`, `clerk` | DigitalOcean, which runs the model itself | Not stored by DigitalOcean; never sent to the model's maker | No | `zero-retention` |

Sources: [DigitalOcean AI data privacy](https://docs.digitalocean.com/products/inference/details/data-privacy/) (last verified Nov 10, 2026), [DigitalOcean available models](https://docs.digitalocean.com/products/inference/details/models/) (last verified Dec 15, 2026), [DigitalOcean serverless inference limits](https://docs.digitalocean.com/products/inference-hub/details/limits), [Gemini API Additional Terms](https://aistudio.google.com/docs/terms) (effective Mar 23, 2026), [Gemini API abuse monitoring](https://ai.google.dev/gemini-api/docs/usage-policies).

## Decision
- Each model in `platform/charts/models/values.yaml` carries `dataTerms`: `zero-retention`, `logged-55-days` or `unconfirmed`.
- **Confidential material goes only to `zero-retention` models.** Today that is five of the seven seats and the clerk. GPT-6.1 Sol stays out until DigitalOcean confirms zero retention in writing; Gemini 4 Carbon stays out while Google logs prompts.
- The council service keeps its own decision records in the platform's database; that is our retention, under our control, and is separate from the providers'.
- These terms are checked again before each confidential program starts and whenever a seat changes. The date above records the last check.

## Consequences
General council work uses all seven seats. Confidential programs (Tensor) get a council of the five `zero-retention` seats, enforced when that program is added. Asking DigitalOcean support to confirm OpenAI zero retention could bring GPT-6.1 Sol back in; Google's Vertex AI offers zero-retention terms and could replace the Gemini API for that seat later.
