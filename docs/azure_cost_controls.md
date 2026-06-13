# Azure OpenAI cost controls

The app-level limits (`AiController` daily caps, `Rack::Attack` throttles) reduce
abuse, but they **cannot guarantee** your Azure bill stays bounded — a bug, a
leaked API key, or a distributed flood from many IPs can still drive spend. The
only hard ceiling lives in Azure itself. Configure all three of the following.

## 1. Deployment rate limit (the real cap)

In **Azure AI Foundry / OpenAI Studio → Deployments → [your deployment] → Edit**,
set the **Tokens per Minute (TPM)** quota as low as your traffic allows. TPM is a
hard rate limit: once exceeded, Azure returns HTTP 429 and stops billing for
further calls that minute. This bounds the *maximum possible* spend per hour/day
regardless of any application-side bug.

- Pick a TPM that covers expected peak (e.g. users × ~500 tokens/request) with
  modest headroom — not the account maximum.
- Requests over quota return 429; `AzureService#generate_text` raises
  `AzureServiceError` and the controller shows a friendly fallback.

## 2. Budget + alerts

In **Azure Cost Management → Budgets → Add**:

- Scope it to the resource group (or subscription) holding the OpenAI resource.
- Set a monthly amount and **alert thresholds** (e.g. 50%, 80%, 100%) emailing
  the team. Alerts are notifications, not hard stops — pair them with item 1.
- Optionally trigger an Action Group (webhook/Logic App) to disable the key at
  100%.

## 3. Key hygiene & content filtering

- **Rotate keys** periodically and on any suspected leak (two keys are provided
  so you can rotate with zero downtime). Store them in Rails encrypted
  credentials or env (`azure_api_key`, `azure_url`) — never commit them.
- Keep Azure's **content filtering** at default or stricter to block abusive
  prompt patterns.

## App-side knobs (for reference)

- `AiController::USER_PROMPT_LIMIT` — per-user prompts / 24h.
- `AiController::GUEST_PROMPT_LIMIT` — per-IP guest prompts / 24h.
- `AiController::GLOBAL_DAILY_PROMPT_LIMIT` — app-wide prompts / 24h backstop.
- `AzureService::DEFAULT_MAX_TOKENS` — output cap per response.
- `config/initializers/rack_attack.rb` — per-IP and global burst throttles.
  Note: `Rack::Attack` uses `Rails.cache`; for multi-process/host deployments
  point it at a shared store (e.g. Redis) so counters are global.
- Schedule `ThrottleLog.prune!` (daily) so the throttle table stays small.
