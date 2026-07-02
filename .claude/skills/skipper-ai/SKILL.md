---
name: skipper-ai
description: Guardrails for touching Skipper AI features (AiController, AzureService). Use when changing AI chat, prompts, usage limits, or Azure integration.
---

# Skipper AI — cost controls are load-bearing

Skipper runs on Azure OpenAI via `AzureService` (`lib/azure_service.rb`). Every layer of limiting below is deliberate; **never remove or loosen one to fix a bug or add a feature** without flagging it.

## The limit stack (`app/controllers/ai_controller.rb`)

- `GUEST_PROMPT_LIMIT` (3/day per IP), `USER_PROMPT_LIMIT` (10/day), `GLOBAL_DAILY_PROMPT_LIMIT` (1,000/day app-wide) — all counted via `ThrottleLog`.
- `MAX_HISTORY_MESSAGES` (6) bounds tokens per request — don't grow chat history unbounded.
- Over-limit raises `AiUsageError` → friendly message; guests hit a signup wall.
- Guest access is also gated by Cloudflare Turnstile (fails **open** without `TURNSTILE_*` keys) and rack-attack throttles.
- Admin analytics read `ThrottleLog` for AI-usage trends — changing how usage is logged breaks those charts (bounded by the prune window).

## AzureService

- Raises `AzureServiceError` on failure/429; controllers must rescue and show a fallback, never a 500.
- The *hard* spend ceiling lives in Azure (TPM quota + budget alerts), not the app — see `docs/azure_cost_controls.md` before changing anything cost-related.
- Keys in credentials/env (`azure_api_key`, `azure_url`); never committed, two keys for zero-downtime rotation.

## Testing

- No real Azure calls in tests: `spec/support/azure_stub.rb` stubs responses (WebMock blocks the rest). Stub new AI endpoints there.
- When changing limits, update the specs that assert the caps — they exist to catch accidental loosening.
