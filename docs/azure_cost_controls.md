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
  so you can rotate with zero downtime). Keep them in Rails encrypted
  credentials or the environment, never in the repo.
- Keep Azure's **content filtering** at default or stricter to block abusive
  prompt patterns.

## Image moderation (Azure AI Content Safety)

Uploaded photos (post photos, catch photos, profile avatars) are screened for
offensive content — sexual, violent, hateful, self-harm imagery — by
`ContentModerationService`, which calls **Azure AI Content Safety's
`image:analyze` API**. This is a *separate* Azure resource from the OpenAI
deployment above, with its own endpoint and key; it does not touch Skipper or the
prompt caps. It only checks for unsafe content, **not** whether a photo is
fishing-related.

How it works: on a new upload, `PhotoModeratable` (mixed into `Post`, `Catch`,
`User`) enqueues `ModeratePhotoJob`. On a failure the job reuses the existing
report pipeline — `Post`/`Catch` get an auto-filed system `Report` (hidden via
`not_under_review`, surfaced in `Admin::ReportsController`), while a flagged
avatar is purged back to the default silhouette.

Setup:

- It needs its own **Content Safety** resource in Azure, with its endpoint and
  key kept in credentials or the environment like the OpenAI ones.
- It **fails open**: with no keys configured (development, test, CI),
  `ContentModerationService.configured?` is false and moderation is skipped, so
  uploads aren't blocked. Enforcement only kicks in once the keys are set.
- Auto-filed reports need an owner: ensure at least one `User` with `admin: true`
  exists (the lowest-id admin owns them).
- `content_safety_threshold` (default `4`) tunes strictness — Content Safety
  severities are `0/2/4/6`; lower = stricter, higher = more permissive.
- Content Safety is billed per image analyzed; like the OpenAI resource, set a
  Cost Management budget + alerts (item 2) on its resource group.

### The unscreened-photo sweep and what it costs

A photo is only known to be screened when it has a `photo_screenings` row. A
photo with none (its job failed or was lost, or it was uploaded before
screening or before the upload-ordering fix) is put through `ModeratePhotoJob`
again by `PhotoModerationSweep`, an hourly recurring task. Every photo it
re-queues is one paid `image:analyze` call, so it is bounded:

- **`PHOTO_MODERATION_SWEEP_DAILY_LIMIT`** (config var, default `48`): the most
  photos the sweep re-queues in a day. It is spread over the 24 hourly runs,
  rounded up: 2 per run by default. `0` switches the sweep off. Values are
  clamped to 0..10,000; anything unreadable means the default.
- Newest photos first, and only photos older than 30 minutes (a fresh upload
  is left to its own job).
- A photo whose job fails is retried by at most 3 sweeps, then left alone and
  reported (`Photos could not be screened by moderation`). An Azure 4xx (other
  than 429) costs 1 call per job, so at most 3 per photo; a transient failure
  (429, 5xx, network) still costs up to 5 calls per job, so at most 15 per
  photo.
- One-time re-screen: a photo given up on before
  `PhotoModerationSweep::RESCREEN_ABANDONED_BEFORE` (2027-01-01; most failed
  with an Azure 400 before photos were downscaled) gets exactly one more job,
  so at most 20 calls in its lifetime. If that job fails too, nothing
  re-queues it again.
- The daily limit and its arithmetic are unchanged: at most 48 jobs a day, so
  never more than 240 calls (48 jobs that all fail 5 times). Re-screens come
  out of that limit, after the photos that still have attempts left.
- Preset avatars and the house personas' avatars are never sent.
- With no Content Safety keys it does nothing.

Cost at the default: 48 images a day is about 1,440 a month. At the standard
tier's list price of about US$0.75 per 1,000 images (check Azure's current
pricing page; the free tier covers 5,000 images a month) that is roughly
**US$1.10 a month**, on top of new uploads. A backlog of N old photos clears in
N / 48 days: 1,000 photos take three weeks and cost about US$0.75 in total. To
clear a backlog faster, raise the variable for a while (`480` is ten times the
speed and still about US$0.36 a day), then set it back.

Photos that were screened before `photo_screenings` existed have no row either
and are screened once more by the sweep: a one-time cost of one call each,
inside the same daily limit.

## App-side knobs (for reference)

- `AiController::USER_PROMPT_LIMIT` — per-user prompts / 24h.
- `AiController::GUEST_PROMPT_LIMIT` — per-IP guest prompts / 24h.
- `AiController::GLOBAL_DAILY_PROMPT_LIMIT` — app-wide prompts / 24h backstop.
- `AzureService::DEFAULT_MAX_TOKENS` — output cap per response.
- `SkipperSlots` (`lib/skipper_slots.rb`) — questions one process may have
  waiting on Azure at once: one fewer than its web threads. It is there for the
  rest of the app (a slow Azure used to take every thread), and it caps parallel
  spend too. A refused question never reaches Azure and isn't counted.
- `config/initializers/rack_attack.rb` — per-IP and global burst throttles.
  Note: `Rack::Attack` uses `Rails.cache`; for multi-process/host deployments
  point it at a shared store (e.g. Redis) so counters are global.
  If Redis is unreachable the cache fails open, so these burst throttles stop
  counting until it is back (`CacheErrorReporter` sends that to Sentry, at most
  once a minute per process). The daily caps above are counted in Postgres
  (`ThrottleLog`) and keep working.
- `ThrottleLog.prune!` runs daily from `config/recurring.yml` (Solid Queue's
  scheduler; `rake throttle_logs:prune` is the same thing by hand) so the
  throttle table stays bounded. It keeps `ThrottleLog::RETENTION` (31 days):
  the caps only need 24h, but the admin AI-usage charts read 30 days.
