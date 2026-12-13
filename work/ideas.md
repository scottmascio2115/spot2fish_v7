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

## I-016: Lapsed anglers on /admin (win-back measurement)
- Kind: feature
- Source: scott (win-back plan, 2026-12-12; Scott chose to build it tonight)
- Status: carded
- Problem: /admin's "active" numbers come from Devise's `last_sign_in_at`, not the strategy's definition (logged a catch or saved a spot). Nobody can see how many anglers have gone quiet, or whether any win-back effort brings them back.
- Why anglers would use it: admin-only; it is how Scott sees who to win back and whether the win-back features work.
- Evidence: `AdminMetrics#active_users_snapshot` uses `last_sign_in_at`; work/strategy.md defines active as a catch or a spot saved in the window and asks every card to be measurable on /admin.
- Proposal: On /admin, show weekly active anglers (catch logged or spot saved that week) for recent weeks, and lapsed anglers: real anglers who were once active but have had no catch or spot for 30, 60 and 90+ days, plus how many lapsed anglers came back (active again this week after 30+ quiet days). Counts only, aggregated in `AdminMetrics`, no per-user list of activity.
- Value: high  ·  Effort: S
- Risks: query cost on catches/user_spots (use indexed aggregates); excludes smoke-test and house accounts (`User.real`, `official`).

## I-007: "Your spots are waiting" win-back email for lapsed anglers
- Kind: feature
- Source: scott (win-back plan, 2026-12-12; Scott chose to build it tonight)
- Status: carded
- Problem: an angler who stops logging hears nothing from Spot2Fish unless someone follows or comments on them, so quiet anglers drift away for good.
- Why anglers would use it: a reminder, at the start of a trip, of the spots and catches they already saved, with one tap back to log the next catch.
- Evidence: no win-back or re-engagement email exists (app/mailers); the only emails are welcome, first follower, new comment, trip summary and one-off announcements.
- Proposal: A one-time email to real anglers who were active once but have had no catch or spot for 30 days: a recap from their own logbook (number of spots, their best catch, last trip) and a button to log a catch. At most one per angler per 90 days, never to `email_enrolled: false` users. The first slice also replaces the unsigned `?email=` unsubscribe with a signed one-click link (plus a `List-Unsubscribe` header) and adds a per-type opt-out switch in settings, as the strategy requires for any new email type. Runs as a daily recurring job; flag `winback_email` ships `admins` (only admins receive it) and Scott turns on real sends himself.
- Value: high  ·  Effort: M
- Risks: bulk send and deliverability (cap per run); spot names only to their owner, never coordinates; additive migration for the opt-out/last-sent columns.

## I-008: Welcome-back screen for returning anglers
- Kind: feature
- Source: scott (win-back plan, 2026-12-12; Scott chose to build it tonight)
- Status: carded
- Problem: an angler who comes back after weeks away lands on the normal feed with no reason to log anything, so the return doesn't turn into a catch or a spot.
- Why anglers would use it: the first visit after a break shows what their crew did while they were away and offers a one-tap "log a catch" or "save a spot".
- Evidence: no "since your last visit" surface exists; strategy behaviour 2 (comes back because the crew did something) and the active-angler definition.
- Proposal: On the first visit after 30+ days with no catch or spot, show a dismissible welcome-back card at the top of the feed: counts of crew catches and spots since they were last active (public items only, display locations only), and buttons to log a catch or save a spot. Shown once per return. Flag `welcome_back`.
- Value: medium  ·  Effort: S
- Risks: feed invariants (seed/anchor untouched); must not count as "active" from page views alone.

## I-009: "Your record was beaten" trophy notice
- Kind: feature
- Source: scott (win-back plan, 2026-12-12; scheduled for a Mon/Wed/Fri run)
- Status: carded
- Problem: when another angler takes a Trophy Case record, the old holder never finds out, though it's the strongest reason to come back and fish.
- Why anglers would use it: "Your 24-inch walleye record was just beaten" pulls them back to the water and the app.
- Evidence: `TrophyAwarder` already recomputes the holder on every catch save; no notification exists.
- Proposal: When a trophy's holder changes to a different angler, email and push the previous holder (respecting opt-out, at most one per day), linking to the Trophy Case. Flag `trophy_beaten_notice`.
- Value: medium  ·  Effort: S
- Risks: must not fire on moderation removals or revocations, only a real new record.

## I-010: "While you were away" crew email for lapsed anglers
- Kind: feature
- Source: scott (win-back plan, 2026-12-12; scheduled for a Mon/Wed/Fri run)
- Status: new
- Problem: lapsed anglers don't see that their crew is still fishing.
- Why anglers would use it: seeing friends' catches is the strongest pull back to the app.
- Evidence: strategy theme 4 (crew digest example); no digest email exists.
- Proposal: A weekly email, only to lapsed anglers (no catch or spot for 30+ days) whose followed anglers logged public catches or spots since they were last active: counts and a few items, display locations only. Uses I-007's opt-out. Flag `crew_away_email`.
- Value: medium  ·  Effort: M
- Risks: privacy (public items only, fuzzy locations, respects blocks); depends on I-007's unsubscribe work.

## I-011: "A year ago this week" email for lapsed anglers
- Kind: feature
- Source: scott (win-back plan, 2026-12-12; scheduled for a Mon/Wed/Fri run)
- Status: new
- Problem: anglers who quit after a season don't come back when the bite returns.
- Why anglers would use it: "A year ago this week you caught 3 bass at Mill Pond" is a personal, timely reason to go again.
- Evidence: catches carry `caught_at`; repeat anglers fish the same waters each season (strategy, who it's for).
- Proposal: A weekly check that emails lapsed anglers who logged catches in the same week last year, with their own catches from that week and a log-a-catch button. Uses I-007's opt-out and caps. Flag `year_ago_email`.
- Value: medium  ·  Effort: S
- Risks: own data only; depends on I-007's unsubscribe work.

## I-012: Heroku build smoke check fails when a recurring job fires during it
- Kind: health
- Source: qa (S2F-004 run, 2026-12-13)
- Status: new
- Problem: CI check "Heroku buildpacks build, release and web" fails with `FAILED: before the request no job has ever been stored` (`script/runtime_smoke/heroku_image_stage.rb:342`) when it runs at a minute a recurring task fires (`sweep_failed_jobs` at minute 42; possibly `operations_check` every 10 minutes). It turned CI gate red on PR 262 head e4691fd (test-only commit; same check green on 89f23c7) and on PR 258 round 1.
- Evidence: PR 262 check run on e4691fd at 03:42:02Z; config/recurring.yml schedules.
- Proposal: make the "before the request" assertion count only jobs the request enqueues (for example UnfurlLinkJob), not recurring-task executions, with a spec that runs it while a recurring job is stored.
- Value: medium  ·  Effort: S
- Risks: gate_integrity if the file counts as a CI gate script; Scott merges.

## I-013: Release of S2F-004 failed the post-deploy gate (sign-up journey), rolled back to v135
- Kind: health
- Source: release
- Status: carded
- Fixes: S2F-004
- Release attempt: 1
- Problem: Heroku v136 (merge b0ac961, PR 262) went live at 2026-12-13T07:05:19Z. Post-deploy gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49080014542 failed: gate 1 (bin/post-deploy-check) passed, gate 2 (Playwright smoke) had 57 passed, 1 failed: `e2e/smoke.spec.ts:147` "signing up > a new angler signs up, confirms, signs in to the feed, and is removed again". Failed on the first try and on retry 1 at `expectFlash` (e2e/support/journey.ts:154, called from smoke.spec.ts:180): the `#flash` text "confirmation link has been sent" never became visible within 10s. The previous release (v135, 9533772) passed this same gate (run 49074751731).
- Evidence: gate run above; Sentry watch did not complete (rolled back before it ran to term); no Sentry issue ids read. The card's diff touches admin views, e2e/support/journey.ts (new chooseOption helper) and e2e/journeys.spec.ts, so the cause is unproven: candidates are the sign-up flash or confirmation mail path in production (S2F-020 and S2F-010 shipped earlier, passing), or a production-only effect of the e2e helper change. The refiner must reproduce before choosing between a fix and a revert.
- Rollback: `bin/release-watch rollback 135` created Heroku release v137 running the v135 code. The flag lapsed_anglers_admin was never on in production, so flag-off did not apply. The post-rollback gate could not be started from this session (HTTP 403 on workflow dispatch).
- Value: high  ·  Effort: S

## I-014: Queue-in-Puma check counts recurring jobs as test jobs
- Kind: health
- Source: release thread + merge-conflict-resolver (PR 265 head 490990e, 2026-12-13)
- Status: new
- Problem: "Jobs run inside Puma (single mode)" in `bin/ci-queue-in-puma` (~line 227, SIGTERM step) asserts the ready count is 1, but counts every ready job. When SIGTERM lands on a 10-minute boundary, OperationsCheck's recurring enqueue makes it 2 ("expected 1, got 2"). Turned CI gate red on PR 265; main passed the same job. Sibling of I-012.
- Proposal: scope the count to the test job's class or id; spec that runs it with a recurring job enqueued.
- Value: medium  ·  Effort: S
- Risks: gate_integrity (CI script); Scott merges.

## I-015: Follow-ups from the win-back and trophy-notice reviews
- Kind: polish
- Source: reviewers/privacy-auditor, 2026-12-13
- Status: new
- Items: (1) unsubscribe page "Manage email settings" link is gated only by winback_email, so a trophy_beaten unsubscribe shows no link when only trophy_beaten_notice is on (S2F-035 review); (2) TrophyBeatenMailer renders later via deliver_later without re-checking Trophy.visible (S2F-033 privacy LOW); (3) welcome-back card close leaves focus on BODY and the button sits inside role=status (S2F-024 review); (4) `bin/rails fonts:material_symbols` fails since Google Fonts returns /l/font?kit= URLs (S2F-021 dev).
- Value: low-medium  ·  Effort: S each
