# Ideas backlog

The brainstormer appends ideas here; Scott can add, edit, or strike any of them.
Newest at the bottom. Status: `new` | `picked` | `carded` | `needs-scott` (waits for Scott: a hard stop, or `bin/untrusted-scan` listed it) | `dropped`.

<!--
## I-001: Title
- Kind: feature | health
- Source: scott | brainstormer | maintainer
- Status: new
- Problem: who has it and what they experience
- Why anglers would use it: the moment on the water or at home where this helps
- Evidence: metric, Sentry issue, report count, user quote, or "creative bet"
- Sentry: issue ids this idea fixes, comma-separated (triager, daily Sentry intake only; omit otherwise)
- Proposal: what we would build, in 2 to 3 sentences
- Value: high | medium | low  ·  Effort: S | M | L
- Risks: privacy, cost, migration, iOS
-->

## I-001: Finalize the trophy species list
- Kind: feature
- Source: scott
- Status: new
- Problem: the species catalog started as a placeholder seed, so some catches may land on a generic or missing species and trophies split or never form.
- Why anglers would use it: picking the exact fish they landed when logging a catch, and seeing a trophy for it.
- Evidence: deferred from the Trophy Case spec (docs/history/trophy_case_feature.md)
- Proposal: review db/data/fish_species.yml against what anglers actually log (catch counts per species, free-text gaps), add or merge species, and keep the seed idempotent.
- Value: medium  ·  Effort: S
- Risks: renaming species re-awards trophies; check TrophyAwarder idempotency.

## I-002: Metric units for catches and trophies
- Kind: feature
- Source: scott
- Status: new
- Problem: lengths and weights are stored and shown in inches and pounds only (Catch::LENGTH_UNIT / WEIGHT_UNIT).
- Why anglers would use it: anglers outside the US log and read sizes in cm and kg.
- Evidence: deferred from the Trophy Case spec
- Proposal: a per-user unit preference that converts on input and display while storage stays imperial.
- Value: low  ·  Effort: M
- Risks: rounding must not change who holds a trophy.

## I-003: Backfill trophies for legacy catches
- Kind: health
- Source: scott
- Status: new
- Problem: catches logged before Trophy Case shipped may hold records that were never awarded.
- Why anglers would use it: long-time members see their old personal bests in the Trophy Case.
- Evidence: deferred from the Trophy Case spec; prod trophy count vs eligible public catches with photos
- Proposal: an idempotent rake task that runs TrophyAwarder over every species, dry-run first, then run once in production by Scott.
- Value: medium  ·  Effort: S
- Risks: touches production data (Scott runs it).

## I-004: Trophy Case visual polish
- Kind: feature
- Source: scott
- Status: new
- Problem: the trophy case shipped with functional styling and no badge art.
- Why anglers would use it: a trophy should feel like an award worth sharing.
- Evidence: deferred from the Trophy Case spec
- Proposal: Material 3 polish for the trophy card and case page, with badge art for length and weight records.
- Value: medium  ·  Effort: M
- Risks: visual-reviewer needs before/after screenshots.

## I-005: Make signup ~1s faster by following the house accounts in the background
- Kind: health
- Source: triager (daily Sentry intake); Scott chose to fix it 2026-12-12
- Status: carded
- Problem: web signup (`Users::RegistrationsController#create`) follows every official house account inline, one at a time (about 10 queries each, ~9 accounts), adding about 1 s to the signup request. Sentry's N+1 detector flags it.
- Evidence: Sentry SPOT2FISH_INTEGRATION-10 (N+1 Query, info), 18 events since 2026-08-06; work/triage/2026-12-12.md
- Sentry: 7657357571
- Proposal: move `follow_official_accounts` (and the founder follow-back) into an Active Job enqueued after signup, keeping `Follow` validations and callbacks. Make sure a brand-new user's first feed is not empty while the job is pending.
- Value: low  ·  Effort: S
- Risks: first-feed experience if the job lags; follow callbacks (first-follower mail, push) must still fire exactly once.

## I-006: Stop photos failing moderation with Azure 400 (and the red operations-check)
- Kind: health
- Source: triager
- Status: carded (S2F-030, S2F-038)
- Problem: some uploaded photos (large ones, and probably iPhone HEIC/HEIF) are never screened. Azure Content Safety answers 400, the job retries a permanent failure 5 times, the hourly sweep gives up after 3 attempts, and `OperationsCheck#photos_screened?` then reports the abandoned photos every 10 minutes and checks in `:error`. Those photos stay visible and unscreened. Users do not see an error.
- Evidence: work/triage/2026-12-13.md; 14 job errors and 32 alert and cron events, 0 users, since 2026-12-12 21:33 UTC. Not a regression: all three are new on 2026-12-12 and no earlier fix PR was searched for.
- Sentry: 7896817350, 7896911376, 7896911416
- Proposal: in `ContentModerationService#analyze_image` (called from `ModeratePhotoJob#perform`), send Azure a downscaled JPEG instead of the original bytes. Use the existing `image_processing`/mini_magick variant (the same transcode `ApplicationHelper#web_image` does for HEIC) with a size cap that keeps the payload under Azure's 4 MB limit. Treat a 4xx answer as permanent: do not retry it, record it as failed at once and report it once. For photos already abandoned, the existing sweep re-queues them once the cause is fixed, or an admin looks at them by hand. Do NOT make an abandoned photo silently green: decide whether the cron check-in should fail for it. Suggested answer: keep the Sentry warning `Photos could not be screened by moderation` for abandoned photos, but check in `:ok` when the only problem is abandoned photos. The cron monitor then means "queue and process alive", and a stuck photo is not a down alarm. Scott or the product judge should confirm, because `docs/operations.md` currently treats it as unhealthy.
- Spec: `spec/services/content_moderation_service_spec.rb` (the large and HEIC input is converted before posting), `spec/jobs/moderate_photo_job_spec.rb` (a 4xx is not retried and records a failure), `spec/services/operations_check_spec.rb` (the chosen check-in behaviour).
- Value: high  ·  Effort: M
- Risks: photo moderation is a safety net for UGC (App Store requirement), so the fix must not skip screening or fail open more than today. Azure spend: a retry change must not raise the call count (`docs/azure_cost_controls.md`). No new route, env var, host or credential. If the fix needs a new image-size setting or changes the monitor's meaning in `docs/operations.md`, flag it to Scott. Cause not yet proved from a live event: confirm with the 400 response body (`code`/`message`) in the latest event before building.
