# Ideas backlog

The brainstormer appends ideas here; Scott can add, edit, or strike any of them.
Newest at the bottom. Status: `new` | `picked` | `carded` | `needs-scott` (waits for Scott: a hard stop, or `bin/untrusted-scan` listed it) | `dropped`.

<!--
## I-001: Title
- Kind: feature | health
- Source: scott | brainstormer | market | maintainer
- Status: new
- Problem: who has it and what they experience
- Why anglers would use it: the moment on the water or at home where this helps
- Evidence: metric, Sentry issue, report count, user quote, or "creative bet"
- Sentry: issue ids this idea fixes, comma-separated (triager, weekly Sentry intake only; omit otherwise)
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
- Status: dropped (judge 2026-12-14: work/strategy.md puts metric units "not this quarter", no evidence of non-US users)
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
- Status: fix in PR for Scott to merge (thread "Clear the backlog to grow users", 2026-12-16): ready/claimed counts scoped to the script's own jobs; the SIGTERM step now enqueues a recurring-task job on purpose, so every run exercises the race
- Problem: "Jobs run inside Puma (single mode)" in `bin/ci-queue-in-puma` (~line 227, SIGTERM step) asserts the ready count is 1, but counts every ready job. When SIGTERM lands on a 10-minute boundary, OperationsCheck's recurring enqueue makes it 2 ("expected 1, got 2"). Turned CI gate red on PR 265; main passed the same job. Sibling of I-012.
- Proposal: scope the count to the test job's class or id; spec that runs it with a recurring job enqueued.
- Value: medium  ·  Effort: S
- Risks: gate_integrity (CI script); Scott merges.

## I-015: Follow-ups from the win-back and trophy-notice reviews
- Kind: polish
- Source: reviewers/privacy-auditor, 2026-12-13
- Status: carded (S2F-045, S2F-046, S2F-047; judge 2026-12-16 second tech-debt loop, health pick 1 of 2, score 3.8; slice items 1-3 only, item 4 stays open)
- Items: (1) unsubscribe page "Manage email settings" link is gated only by winback_email, so a trophy_beaten unsubscribe shows no link when only trophy_beaten_notice is on (S2F-035 review); (2) TrophyBeatenMailer renders later via deliver_later without re-checking Trophy.visible (S2F-033 privacy LOW); (3) welcome-back card close leaves focus on BODY and the button sits inside role=status (S2F-024 review); (4) `bin/rails fonts:material_symbols` fails since Google Fonts returns /l/font?kit= URLs (S2F-021 dev).
- Value: low-medium  ·  Effort: S each

## I-017: Conditions filled in automatically when you log a catch
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the catch form's "Weather / conditions" field is free text hidden under "Add details", so almost nobody fills it in, and the logbook can never say "they bite here on falling pressure and a south wind". Anglers want to know that, but typing it at the water with wet hands is too much.
- Why anglers would use it: you land a fish, tap Save, and the catch already says "48°F air, SW wind 9 mph, 30.02 inHg and falling, overcast, waxing gibbous". Months later you can look back at what the conditions were on your good days without having written anything down.
- Evidence: creative bet. `catches.weather_conditions` is a free-text string with no structure (db/schema.rb). Strategy theme 2 names "conditions captured with a catch" from free sources as an example. `MoonPhase` (app/services/moon_phase.rb) already computes the moon phase offline.
- Proposal: Slice 1 (M): an additive nullable `catches.conditions` jsonb column and a `CatchConditionsJob`, enqueued after a catch is saved with a spot and a `caught_at` in the last 3 hours. The job calls the National Weather Service API (api.weather.gov: `/points/{lat},{lon}` gives the nearest stations, then `/stations/{id}/observations/latest`), which is free and keyless but needs a User-Agent header with a generic app name and contact address, has unpublished rate limits (back off and retry after about 5 s), covers the US only, and can lag about 20 minutes. It stores air temperature, wind speed and direction, pressure and its trend, and sky cover, plus `MoonPhase.for(date)`, and shows them as a chip row on the owner's catch card. Catches from outside the US or older than 3 hours get the moon phase only. Slice 2 (S): show the same chips on public catches, for the angler's crew. Flag `catch_conditions`.
- Value: high  ·  Effort: M (slice 1), S (slice 2)
- Risks: spot privacy. Never send a private spot's exact coordinates to a third party: call NWS with `display_lat/display_long`-style rounding (2 decimals, about 1 km, finer than the NWS grid needs anyway) and never log coordinates or station-to-spot distances. Add one hostname to the outbound allowlist if one exists (`lib/allowed_hosts.rb`). Rate limits: one cached `/points` lookup per rounded cell (Redis, 30 days), at most one call per catch, and the job gives up quietly after 2 failures. This is an additive migration. No AI spend.

## I-018: "What works here": patterns from your own catches on the spot page
- Kind: feature
- Source: brainstormer
- Status: carded
- Problem: an angler standing at a spot they've fished 20 times has to scroll the logbook to remember what worked there. The spot page shows the pin, the notes and photos, but nothing from their own catches.
- Why anglers would use it: you open the spot at the water (or the night before) and see "Your 14 catches here: mostly largemouth, best on a green pumpkin senko, 6 to 8 am, May and September. Last catch 12 days ago." That's the "remember what worked" job the strategy is built around.
- Evidence: creative bet. Strategy "Who it's for": repeat anglers who "want to remember what worked (where, when, what bait, what conditions)". Catches already carry `spot_id`, `fish_id`, `bait_used`, `caught_at`, `length`, `weight` with an index on `spot_id`.
- Proposal: Slice 1 (S): a "What works here" panel on `spots#show`, computed only from `current_user`'s own catches at that spot: catch count, top 3 species, top 3 baits (case- and whitespace-folded), best time-of-day bucket and best months, their personal best here, and the last catch date. Show it only when the viewer has 3 or more catches there, with an empty state otherwise ("Log 3 catches here to see your patterns") linking to a new catch with the spot pre-selected. Slice 2 (S): include the I-017 conditions (most common wind and pressure trend, moon phase) once that ships. No migration, no API, no AI. Flag `spot_patterns`.
- Value: high  ·  Effort: S
- Risks: privacy. The panel uses only the viewer's own catches, never other anglers' catches at a shared or public spot (that would show one angler's activity to others). It's one aggregate query on an indexed column, so mind the N+1 guard. Admin metric: views of the panel and catches logged from its "log a catch here" link.

## I-019: Bite mode: a big-button screen for logging catch after catch at the water
- Kind: feature
- Source: brainstormer
- Status: carded
- Problem: when the fish are biting, the full catch form (spot select, species combobox, time field, expander) is too many taps per fish with wet, cold hands. So anglers log the first fish and give up on the rest, and the logbook (and weekly activity) understates every good day.
- Why anglers would use it: you pick the spot once and get a screen with three huge buttons for the species you most often catch there, plus "Other". Each tap logs a catch with the spot, species, your last bait and the time right now, and shows a running count ("4 bass, 1 crappie this session"). Details and photos can wait until you're back at the truck.
- Evidence: creative bet. Strategy theme 2 (fit 5): "fewer taps to log a catch ... works one-handed, with wet hands". The current form (app/views/catches/_form.html.erb) needs at least a spot select, a species search and a save per fish.
- Proposal: Slice 1 (S): `GET /catches/bite?spot_id=` (own spots only) renders full-width `m3-btn--filled` species buttons, ordered by the angler's own catch counts at that spot and then overall, falling back to a few common species. Each button POSTs to the existing `catches#create` with spot, fish, `caught_at: now` and the last `bait_used` at that spot. Catches stay private by default, and a Turbo Stream updates the session tally with an "Undo last" button. Entry points: a "Bite mode" button on the spot page and on the Mark Spot success flash. Slice 2 (S): "Finish session" lists the session's catches for adding a length, photo or public toggle in one place. No migration. Flag `bite_mode`.
- Value: high  ·  Effort: S
- Risks: double taps creating duplicate catches (disable the button until the response, and keep the Undo); `catch_params` must keep refusing a `spot_id` the user doesn't own. No new data leaves the owner. Measurable: catches per active angler per week and the share of catches created from bite mode (admin count).

## I-020: Trip board: friendly competition inside a trip
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: trips group spots and invited anglers, but once the trip starts the app has nothing to say about it. The ribbing over who caught the biggest fish happens in a group text, not in Spot2fish.
- Why anglers would use it: on a weekend trip with three buddies, the trip page shows a live board (biggest fish, most fish, most species), and every catch someone logs moves it. That gives everyone a reason to log each fish right away and to open the app between bites to see if they've been passed.
- Evidence: creative bet. Strategy theme 4 (fit 4) names "friendly comparison inside a crew", and behaviours 1 and 2 (log on the water, come back because the crew did something). `trips` already have `start_date`/`end_date`, `trip_users` and `spot_trips`, so the board needs no new tables.
- Proposal: Slice 1 (S): a "Trip board" card on `trips#show`, visible only to trip members, built from catches by trip members with `caught_at` between the trip's start and end dates at the trip's spots, counting only catches each angler marked public. It shows biggest by length, biggest by weight, most catches and most species, with avatar, species and size, and no spot coordinates (the trip's spots are already visible to its members). It shows an empty state with a "Log a catch" button that pre-selects a trip spot. Slice 2 (S, one additive column `trip_users.board_opt_in`): a per-member "Count my private catches on this trip's board" switch, off by default. Flag `trip_board`.
- Value: medium  ·  Effort: S (slice 1)
- Risks: never show a private catch without its owner's opt-in, and respect blocks (a blocked member's catches drop off the board for the blocker). The board shows only to trip members, never in the feed or public pages. No email or push in these slices: a "you've been passed" push would be a new push type that needs an opt-out, so it would be its own idea later. Admin metric: catches logged during active trips per week.

## I-021: Share a catch outside the app with a public brag link
- Kind: feature
- Source: brainstormer
- Status: picked (Scott 2026-12-19, thread "Grow users with free marketing": build it; skip gate 0)
- Problem: catch pages need a login (`CatchesController#set_viewable_catch`), and every page shares the same logo as its preview image (`SeoHelper#og_image_url`). When an angler texts or posts a big fish, the people who see it get a login wall and no picture, so the best word-of-mouth moment brings in no signups.
- Why anglers would use it: you land a personal best and tap "Share", and your crew chat gets a link that previews the fish photo with "24 in walleye, caught by Dan in Lake County, MN". Non-members who open it see the catch and a "Log your own catches on Spot2fish" sign-up button.
- Evidence: creative bet. Strategy theme 5 (fit 4) growth playbook: "Share loops. Make a catch, trophy or trip worth sharing outside the app: a public share link with a good preview image and an 'open in Spot2Fish / sign up' landing". No signup-source tracking exists today (no `signup_source`/UTM in the schema).
- Proposal: Slice 1 (M): a "Share" button on the owner's public catches that copies a link to `GET /c/:token` (a `signed_id` with purpose `:catch_share`, so no migration and no guessable ids). It's a no-login page showing the photo (only if moderation has screened it and it isn't under review), species, size, date, the angler's display name and avatar, and the place as city/state only when the spot is public (otherwise "a secret spot"). It sets `og:image`, `og:title` and `og:description` from the catch, is `noindex`, and carries a sign-up call to action with `?ref=catch_share`. Slice 2 (S, additive column `users.signup_source`): record `ref` at sign-up and show signups by source on /admin. On iOS the button uses the web share sheet through the existing page (no native work). Flag `catch_share_link`.
- Value: high  ·  Effort: M (slice 1), S (slice 2)
- Risks: privacy is the whole risk. Never a private spot's name, coordinates or map tile, and the photo must be the GPS-scrubbed stored variant. A private catch, a catch that turns private, a reported catch or a deleted catch must answer 404, so check on every request rather than at link creation. Blocks can't apply to logged-out viewers, so only the owner can create the link, and it only works while the catch is public. Rate-limit the route in rack-attack. Run /privacy-audit on the diff.

## I-022: Water level, flow and water temperature on your spot page
- Kind: feature
- Source: market
- Status: new
- Problem: anglers who fish rivers and dammed lakes check the water before they go: is it high, muddy or cold, and are they generating? To find out, they leave Spot2fish for a gauge site or a utility's lake app. Other fishing apps that show this charge for it, and some users of those apps still go to a second app for water temperature.
- Why anglers would use it: the night before or at the ramp, you open your saved spot and see "Gauge 2.1 mi away: 4.3 ft and falling, 820 cfs, water 44°F, updated 25 min ago", next to how your catches here went. Pillar: standout features, theme 2 (useful context at a spot from free sources). It gives a reason to open a spot before every trip, which leads to logging there (behaviour 1).
- Evidence: market: Deep Dive, TroutRoutes, FishAngler, Fishbox, TVA Lake Info, Wired2Fish app roundup. See work/market/2026-12-15.md: water data is paid in TroutRoutes PRO and Deep Dive Pro, a Deep Dive reviewer had no water temperature, Fishbox lacks flow, and the roundup lists separate river and lake-level apps.
- Proposal: Slice 1 (M): on `spots#show`, for the owner only, a "Water" card from the nearest active USGS stream gauge within about 10 km. It shows gauge height, discharge and water temperature (whichever the site reports), a trend arrow over the last 6 hours, and the reading's age. Data comes from the USGS Water Data OGC API (api.waterdata.usgs.gov/ogcapi). It is free and public, but the legacy waterservices API is being decommissioned in Q1 2027, so build only on the new one. The nearest-gauge lookup is cached per rounded cell (Redis, 30 days) and readings for 30 minutes. A spot with no gauge nearby shows nothing. Slice 2 (S): the same card for members who can see a shared or public spot, keyed on the rounded display coordinates. A later idea could add TVA and Alabama Power lake levels and generation schedules (public on their sites; check for a stable feed and its terms first, and never scrape). Flag `spot_water`.
- Value: medium  ·  Effort: M (slice 1), S (slice 2)
- Risks: spot privacy. Query USGS with coordinates rounded to 2 decimals (about 1 km, enough to find a gauge), never the exact pin, and never log coordinates or gauge-to-spot distances. USGS rate limits without a key are not published (an optional free api.data.gov key may raise them; one would need to be added, so name it for Scott if needed). Add the host to `lib/allowed_hosts.rb`. US only. Gauges mostly sit on rivers and big reservoirs, so many pond spots get no card. No migration if the gauge id stays in cache; no AI spend. Admin metric: spot-page views with a water card, and catches logged at those spots.

## I-023: Download your logbook (your catches and spots as a spreadsheet)
- Kind: feature
- Source: market
- Status: new
- Problem: anglers have watched fishing apps stall and take their history with them: reviewers of one logbook app say support and updates stopped and one lost their stored data. Spot2fish has no way to take your own catches and spots out, so an angler deciding whether to trust us with ten years of logs has no exit.
- Why anglers would use it: at the end of the season you download your catches (date, species, length, weight, bait, conditions, spot name) and your spots to keep or chart, and a new signup moving from another app sees "your data is always yours to download" before committing. Pillar: reliability and trust (theme 1). It also supports growth (theme 5) and behaviour 3, as a reason to start logging here.
- Evidence: market: ANGLR (export to spreadsheet wish; app-abandonment and data-loss reviews), Fishbrain (billing and support distrust). See work/market/2026-12-15.md. No app checked advertises an export. Our code has no CSV or export path today (`CatchesController` has none).
- Proposal: Slice 1 (S): a "Download my logbook" button in profile settings that returns a CSV of the current user's own catches. Columns are date/time, species, length, weight, bait, conditions, notes, public yes/no and spot name; it streams with `find_each`, and photos are left out. Slice 2 (S): a second CSV of the user's own spots (name, notes, privacy, city/state and their own exact coordinates, since this is the owner's export). Rate-limit both in rack-attack. Flag `logbook_export`.
- Value: medium  ·  Effort: S
- Risks: privacy. Strictly `current_user`'s own rows: never spots shared with them, never other anglers' catches. Exact coordinates appear only in the owner's own spot export, which the strategy allows (owner only), and the download must never be cached or emailed. CSV injection: escape cells that start with `=`, `+`, `-` or `@`. Add a line to the privacy policy so the download is mentioned (Scott reviews legal text). No migration. Admin metric: downloads per week.

## I-024: "Your spots stay yours" public page: privacy as the reason to switch
- Kind: feature
- Source: market
- Status: new
- Problem: the loudest worry about fishing apps is spot burning: a quiet pond posted on a big app ends up crowded, and reviewers of the biggest app say exact catch locations are shown by default and must be hidden on every post. Spot2fish already fuzzes coordinates for everyone but the owner and keeps catches private by default, but the landing page says almost nothing about it, so anglers searching for a private fishing log never hear it.
- Why anglers would use it: a repeat angler who refuses to post their honey holes finds a clear page explaining that their pin is exact only for them, that crew sharing is opt-in, and that public spots show a rounded location. Then they sign up and save their first spot. Pillar: marketing and SEO (theme 5). It brings in signups who match "who it's for" and lands them on "save your first spot" (behaviour 3).
- Evidence: market: Fishbrain (exact-location-by-default complaints), TroutRoutes (spot-pressure criticism), Outdoor Life "Are fishing apps doing more harm than good", Wired2Fish (mismatched catch locations; app overload). See work/market/2026-12-15.md. Our own invariants (`Spot#display_lat/display_long`, catches private by default) are the substance.
- Proposal: Slice 1 (S): a public `GET /private-fishing-log` page (MarketingController, like the FAQ). It is real content in plain angler language: what is private by default, what crew members see, what public spots show (rounded to about 1 km) and why, how blocking works, and that there is no paywall. It includes a short "Is this for me?" section, an FAQPage structured data block, a sitemap entry, a link from the landing page and the FAQ, and a sign-up call to action with `?ref=privacy_page` that leads to "save your first spot". No competitor names. Slice 2 (S): record `ref` at signup (shared with I-021 slice 2 if that lands first) so /admin shows signups from this page. Flag `privacy_page`.
- Value: medium  ·  Effort: S
- Risks: every claim must match the code (have the privacy-auditor check the copy against `Spot` display rules and catch visibility), or it becomes a trust problem. It needs a refresh whenever those rules change, so add the page to /seo-refresh's list. No user data on the page. Not a paid channel.

## I-025: A catch form that knows your usual fish and lure
- Kind: feature
- Source: market
- Status: carded (S2F-100 smart catch form, S2F-101 admin metric; refiner 2026-12-18). Was: picked (judge 2026-12-18 Friday feature loop, score 4.1; slice 1 only)
- Problem: the regular catch form lists every species in the catalog in alphabetical order, starts with an empty bait field, and has no spot selected. An angler who catches the same three species at the same spot on the same lure re-enters all of it each time. Bite mode solves this for a session at one spot, but most catches are logged through the normal form.
- Why anglers would use it: you land a fish, open "Log a catch", and the spot you were last at is selected, your most-caught species are at the top of the list, and the bait field already holds the lure you last used there. You save in two taps. Pillar: standout features, theme 2 (fewer taps to log a catch). Behaviour 1.
- Evidence: market: ANGLR (wishes to hide species you never catch and to carry the default lure over between catches), Fishbrain (logging friction and weak stats filters), MyCatch (fast logging as its selling point). See work/market/2026-12-15.md. Our code: `CatchesController#load_form_collections` uses `Fish.ordered` and `current_user.spots.ordered` with no defaults; `BiteModeSession#last_bait` already computes the last bait at a spot.
- Proposal: Slice 1 (S): on `catches#new` only, put the angler's own top 5 species (by catch count) in a "Your usual" group above the rest of the combobox. Preselect the spot of their most recent catch if it was in the last 12 hours (or the `spot_id` param when one is given). Prefill `bait_used` with the last bait at that spot (reuse the `BiteModeSession` query), and update it through a small Stimulus fetch when the spot changes. Everything stays editable, and nothing changes on edit. Flag `smart_catch_form`.
- Value: high  ·  Effort: S
- Risks: own data only. Never prefill from other anglers' catches at a shared or public spot. A wrong preselected spot could quietly mis-file a catch, so show the preselection clearly and keep the 12-hour window. `catch_params` keeps refusing unowned spot ids. Mind prosopite on the grouped counts. No migration. Admin metric: median time from form open to save (or catches per active angler per week), and the share of catches saved with the prefilled bait unchanged.

## I-026: Bite mode: snackbars pile up over the Log and Done buttons on phone
- Kind: health
- Source: release
- Status: carded
- Fixes: S2F-039
- Problem: every tap in bite mode prepends a "Logged X." success snackbar into the fixed `#flash` overlay (`app/views/bite_mode/create.turbo_stream.erb`). Each stays 5 seconds and takes taps, so in a hot bite they stack. On phone (390x844), after 3 quick taps plus one "Other species" log and another tap, 5 snackbars sat on top of the Other-species "Log" button and "Done", so the next fish can't be logged for about 5 seconds. On desktop they covered "Done".
- Evidence: flag-rollout anglers review of `bite_mode` admins -> pct:25, 2026-12-14 12:55Z (held). Screenshot 04-other-species-phone.png shows the stack. The admins -> off review raised it too.
- Proposal: replace the single bite-mode snackbar instead of prepending one per tap (or drop it, since the tally already changes in place), and make sure it never covers the Log, Other or Done controls. Add a Playwright check on Pixel 7 that the Log button is clickable right after several fast taps.
- Value: high  ·  Effort: S
- Risks: none (UI only). Blocks bite_mode going to 25%.

## I-027: Bite mode: catches silently copy an old bait
- Kind: health
- Source: release
- Status: carded (S2F-041; judge 2026-12-16, health pick 1 of 3, score 4.3)
- Fixes: S2F-039
- Problem: `BiteModeSession#last_bait` takes the newest bait at the spot with no age limit, and the bite screen never says which bait will be saved. In the review, a single 45-day-old "Crankbait" catch made all 8 bite-mode catches "Crankbait", and the logbook shows it as fact. That writes the wrong "what worked" into the logbook of exactly the repeat angler the strategy targets.
- Evidence: flag-rollout anglers review of `bite_mode` admins -> pct:25, 2026-12-14 12:55Z (held); 06-logbook-phone.png. Also on the previous review's recheck list.
- Proposal: show the bait that will be saved on the bite screen with a way to change it for the session (a small chip/select), and only default to a bait from this session or the same day; otherwise leave it blank. Update the card's criterion-3 specs.
- Value: high  ·  Effort: S
- Risks: none (own private catches). Blocks bite_mode going to 25%.

## I-028: Personal bests and your species list, private-first
- Kind: feature
- Source: market
- Status: carded (S2F-150, S2F-151, S2F-152, S2F-153; judge 2026-12-21, feature 1 of 1; refined round 2 per judge gate-1 fixes)
- Problem: the only reward for logging a size is the Trophy Case, which goes to the single biggest public, photographed fish of a species across the whole app. Most repeat anglers will never hold one, so logging a length or weight feels pointless, and logging tends to tail off by early summer. Nothing tells an angler "that's the biggest crappie you've ever logged" or how many species they've caught.
- Why anglers would use it: you land a 15-inch crappie and tap Save, and the confirmation says "New personal best crappie: 15 in (was 13.5 in, March)". The catch card carries a small "PB" badge. If you made the catch public, your crew sees the badge in the feed and has something to comment on. Your logbook shows a "Your species" list (12 species, the best of each). Pillar: standout features. Behaviour 1 (a reason to log, with a size, every fish on the water) and behaviour 2 (crew reactions to a PB). Versus other apps: Fishbrain's version sits in a social app where most catches are public. Ours counts private catches, so you get the reward without posting your spot. And unlike our own Trophy Case, every angler can win it.
- Evidence: market: Fishbrain (personal-best alert and life list in its logbook), BassResource forums (anglers stop keeping logs when the effort doesn't pay off; a catch-photo thread is one of the busiest), Field & Stream and Outdoor Life (record fish lead the news), ASA/OIA 2026 participation report (fishing is becoming occasional, so the log needs a payoff). See work/market/2026-12-16.md. Our code: there is no personal best or species list anywhere (only the platform-wide `TrophyAwarder`). `catches` has `user_id`, `fish_id`, `length` and `weight`, indexed on `user_id`.
- Proposal: Slice 1 (S): when a catch with a length or weight is created or updated, compare it with the same angler's own earlier catches of that species, counting private ones too, because it's their own record. If it beats them, show the "New personal best" message in the create and update Turbo Stream and a "PB" chip on the catch card. Compute the PB at render time (the max length and weight per species for the owner, batched once per logbook page to satisfy prosopite), so no migration is needed. Slice 2 (S): a "Your species" section on the logbook index: each species you've logged with your best length and weight and the date, for the owner only. The chip is visible to others only on catches that are already public, and it never shows the old record's spot. Flag `personal_bests`.
- Value: high  ·  Effort: S (each slice)
- Risks: privacy is low. Only the owner sees the species list. The PB chip on a public catch reveals only that it's the angler's best of that species, never another catch's spot or date. Ties and edits: editing a catch down must drop its chip, so compute it rather than store it. No email or push in these slices: a "new PB" notice to the crew would be a new notification type needing an opt-out, so it would be a later idea. Admin metric: the share of new catches saved with a length or weight (before and after the flag), and catches per active angler per week.

## I-029: Log a pile of fish in one entry, with the depth they were at
- Kind: feature
- Source: market
- Status: new
- Problem: a catch is always one fish. On a panfish or ice-fishing day an angler catches 25 perch at 18 ft, and the only choices are 25 separate entries or none. Either way the logbook misses the day. There is also nowhere to record depth, one of the first things anglers who keep a log write down, and the key fact through the ice.
- Why anglers would use it: you're on the ice in January, the perch are on, and when you pack up you log one entry: "perch x 22, 18 ft, biggest 11 in". Next time you open the spot, you know the depth they held at. Pillar: standout features, theme 2 (fewer taps to log). Behaviour 1, and it fits the quarter, because Q1 is ice season in the northern states. Versus other apps: the apps checked either force one fish per entry or bury multi-fish logging behind social posts. This keeps the logbook honest for the numbers-heavy fishing (panfish, ice, crappie) our repeat anglers do most of the winter.
- Evidence: market: Fishidy (reviewers ask for multi-species or total-weight entries), Fishbrain (one entry when several fish were caught, and depth tagging in its logbook), BassResource forums (loggers record depth with lure and conditions), In-Fisherman, Field & Stream and Outdoor Life (ice season leads all three). See work/market/2026-12-16.md and 2026-12-15.md. Our code: `catches` has no count or depth column (db/schema.rb).
- Proposal: Slice 1 (S): one additive migration adding `catches.fish_count` (integer, default 1, not null, check >= 1 and <= 500) and `catches.depth_ft` (decimal, nullable, check >= 0 and <= 1000). The catch form gets a "How many?" stepper (default 1) and a "Depth (ft)" field under "Add details", and the catch card shows "x 22" and "18 ft". Length and weight keep meaning one fish, labelled "biggest" when the count is above 1, so trophy rules don't change. Logbook totals sum `fish_count`. Slice 2 (S): bite mode's "Finish session" can collapse a session's same-species taps into one entry. Not needed for slice 1. Flag `catch_count_depth` (the columns stay unused when it's off).
- Value: medium  ·  Effort: S
- Risks: migration. It's additive, with constant defaults (fast in Postgres) and safe for `db/rollback_safety.yml`, since the old code ignores the columns. Weekly-active counts anglers, not fish, so admin metrics stay correct, but any "catches" total on /admin should say whether it counts entries or fish. Trophies must keep ignoring `fish_count`. Turning the flag off hides the fields, and the stored values stay harmless. No privacy change, and depth isn't location. Admin metric: catches logged per active angler per week in Jan to Mar, and the share of entries with a count above 1.

## I-030: Official fishing rules, one tap from your spot and on state pages
- Kind: feature
- Source: market
- Status: new
- Problem: before keeping a fish, anglers have to find the current size and bag limits for the state they're in. They leave the app for a search engine or a separate rules app, and those apps have gaps (missing states and species, and saltwater only in the best-known one). Spot2fish knows each spot's state (geocoded) but never points to the rules.
- Why anglers would use it: at the water, holding a fish you might keep, you open your spot and tap "Minnesota fishing rules (official DNR page)". On the public state page, a new angler researching where to fish finds the official rules link next to the spots. Pillars: standout features (theme 2, useful context at a spot) and marketing and SEO (theme 5: real, useful content on the state hubs). Behaviour 1 (the spot page becomes something you open on the water) and new signups from the state pages. Versus other apps: rules apps try to restate every limit and get blamed for gaps and errors. We link to the source of truth for every state, at the spot you're already looking at, for free, and keep the spot private.
- Evidence: market: Fish Rules (a whole app built on location-based rules; reviewers complain about missing states and species and location resets), Fishing Points (rules for only 5 states), onWater (rules for each water body), state regulation changes noted on 2026-12-15 (Minnesota, Connecticut, Virginia, Wyoming, Vermont), and the starter feed already tells anglers to check limits (`db/data/starter_feed/content.yml`). See work/market/2026-12-16.md. Data: NOAA Fisheries' public list of state recreational fishing websites (https://www.fisheries.noaa.gov/recreational-fishing/state-recreational-fishing-websites) as a starting point. A person builds and verifies the list by hand.
- Proposal: Slice 1 (S): a committed `db/data/state_fishing_rules.yml` with one entry per US state (and DC): agency name, the official freshwater regulations URL and the licence-purchase URL, plus a `checked_on` date, all entered and verified by hand and never fetched or parsed automatically. The spot page (`spots#show`, everyone who can see the spot) shows a "Fishing rules in <State>" link card when `Spot#state` matches. The public state hub (`/fishing-spots/state/:state`) shows the same card with a sentence saying rules change every season and the official page is the source. Links open the agency site (`rel="noopener"`); we never restate limits. Slice 2 (S): add the links to the FAQ licence answer and the species pages ("check <State>'s limits"), and add a `/seo-refresh` step that flags any entry whose `checked_on` is more than 12 months old. Flag `state_rules_links`.
- Value: medium  ·  Effort: S
- Risks: liability and staleness. Never summarise limits; label the link as the official agency page and the information as the agency's. Agencies move their URLs, so a link checker must not crawl. Use a manual yearly review, or at most one request per state in a rake task Scott runs, named here for him. No spot data leaves the app (the link is chosen from `state`, a coarse field already shown as `location_label`). No migration, API, key or AI. Spots outside the US show nothing. Admin metric: clicks on rules links (a simple counter), and signups that start from state hub pages once signup-source tracking (I-021/I-024 slice 2) exists.

## I-031: Spots privacy journey still flakes in CI after the "fixed" select change
- Kind: health
- Source: maintainer
- Status: carded (S2F-043; judge 2026-12-16, health pick 3 of 3, score 4.0)
- Problem: `e2e/journeys.spec.ts:202` "spots: private stays private, public is fuzzed for everyone else, delete" [journeys-desktop] failed 4 times in Actions between 2026-12-12 and 2026-12-14, on unrelated changes: CI runs 49003652515 (PR branch 1353e5d), 49058193450 (274d21e) and 49075063696 (4423900), then Flake detection run 49332199945 (bbb08d9, 2026-12-14), which already had both fixes: `chooseOption` waits for `opened`, and the test waits for value `public_spot` and the menu to be closed. That last run failed with a new symptom: `expected flash Spot was successfully updated. is not on the page ... the page showed: path /spots/9/edit; #flash: none; form errors: none` (journeys.spec.ts:279). So the Save click on `md-filled-button[type=submit]` sometimes never submits the form. `docs/test_reliability.md` still lists this test as "Fixed" (row dated 2026-12-13).
- Evidence: the four runs above (`gh api .../actions/jobs/<id>/logs`); the earlier symptom, `#spot_visibility` still `private_spot`, appears in jobs 150957056010 and 150726115709 (before chooseOption). The CI `e2e` job runs with `retries: 0` (playwright.config.ts:62), so each failure turned CI gate red on a PR that did not touch spots.
- Proposal: reproduce with `--repeat-each 20 --retries=0` under CPU throttling, find why a submit-button click right after the select closes is dropped (focus/blur on the closing md-select, the button not yet upgraded, or a Turbo submission that is still running), and fix the cause in the test or the app: wait on a real signal such as the form's `turbo:submit-start`, never a sleep or a retry. Update the known-flaky row with the new symptom and the fix, and prove it with a green Flake detection run.
- Value: high  ·  Effort: S-M
- Risks: e2e only. This test is the browser-level proof of spot privacy, so it must not be loosened, skipped or retried (docs/test_reliability.md rules 6 and 8). If no test is skipped, it does not touch gate_integrity paths. If the cause turns out to be in the app (a dropped submit on the spot form), that is a user-facing bug: say so in the PR.

## I-032: Nightly flake detection never compares Playwright repetitions
- Kind: health
- Source: maintainer
- Status: fix in PR for Scott to merge (thread "Clear the backlog to grow users", 2026-12-16): the Nth report entry of a test is its Nth repetition; spec reads a real --repeat-each 2 report
- Problem: `bin/flake-detect playwright --repeat-each 2` runs every test twice but reports only one repetition. Nightly run 49457342106 on main (job 152245558918): `Running 326 tests` then `repetition 1 of 2: 163 tests, 0 failed` / `repetition 2 of 2: 0 tests, 0 failed`. `script/test_reliability/flake_detect.rb:202` files each result under `test['repeatEachIndex']`, which Playwright's JSON report does not include here, so every result goes to repetition 1 and the second copy of a test overwrites the first. A test that fails once and passes once is reported as "Broken: failed in 1 of 1 runs" (run 49332199945, the I-031 test) if the failure is stored last. If the pass is stored last, the failure is hidden and the job ends with only "exited 1 with no failed test". `spec/test_reliability/flake_detect_spec.rb:120` passes only because it builds its own JSON with `repeatEachIndex`.
- Evidence: the two job logs above; Flake detection runs listed with `gh api .../actions/workflows/flake-detection.yml/runs`.
- Proposal: tell repetitions apart from data the real report has (for example, the order of a spec's `tests` entries for each project), and build the spec fixture from a real `--repeat-each 2` JSON report so this kind of drift fails the spec. Acceptance: on a real run, both repetitions list 163 tests, and a test that fails once is labelled flaky.
- Value: high (the nightly check that is meant to catch flaky Playwright tests does not compare runs)  ·  Effort: S
- Risks: gate_integrity: edits a test-reliability gate script and its spec (`script/test_reliability/flake_detect.rb`, `bin/flake-detect`, `spec/test_reliability/`), so Scott merges. No app code.

## I-033: The sample.png test fixture is a corrupt PNG
- Kind: health
- Source: maintainer
- Status: carded (S2F-044; judge 2026-12-16 second tech-debt loop, health pick 2 of 2, score 3.7)
- Problem: `spec/fixtures/files/sample.png` (70 bytes) has a valid PNG signature and IHDR, so `file`/`identify` say "PNG 1x1". But its IDAT chunk has a bad CRC and a truncated zlib stream (`inflate err -5: incomplete or truncated stream`), and the IEND chunk is malformed. `convert sample.png x.jpg` fails with `IDAT: CRC error ... no images defined`. It is the default "valid photo" in 13 spec files (37 references): photo_uploads_spec "photos it accepts", azure_storage_flow_spec (avatar/post uploads, ModeratePhotoJob screening), stored_photo_location_scrub_spec ("a photo that never had a position"), trophies/posts request specs, and the feed, catches and profile-edit system specs. It also feeds spec/storage/production_round_trip.rb and the legacy-adapter seed.
- Risk if ignored: these specs check that an image nobody can decode is accepted, stored, screened and left unscrubbed. Content sniffing reads only the header, so they pass. But any spec that resizes, scrubs, re-encodes or makes a variant of "a normal PNG" is testing an error path without anyone knowing, and a regression in real PNG handling (the moderation JPEG pipeline from S2F-030, GPS scrub, thumbnails) could pass CI.
- Proposal: replace it with a real, small, metadata-free PNG (for example 16x16 RGBA, generated once and checked in). If a corrupt file is wanted somewhere, add it as `corrupt.png` and use it on purpose. Then run the 13 files and fix any that change behaviour.
- Value: medium  ·  Effort: S
- Risks: specs only, no app code. Changing the bytes can change the outcome of the moderation and scrub specs (that is the point), so fix any spec that changes, and do not loosen it. Not a gate_integrity path, unless a spec ends up skipped.

## I-034: Sentry intake docs still describe a daily run
- Kind: health
- Source: maintainer
- Status: wording fix in PR for Scott to merge (thread "Clear the backlog to grow users", 2026-12-16); the --limit 5 question stays open for Scott
- Problem: the Sentry hand-off now runs weekly (`config/agentic_flow.yml`: "Sentry auto-fix", Weekly, Wednesdays 9:40 PM ET; docs/agent_workflow.md step 1e "Sentry, weekly"). Three places still describe a daily run: `docs/agent_workflow.md:74` ("Max Sentry issues taken in per day: 5 ... the rest wait for the next day"), `work/README.md:8` ("`<date>-sentry.json` is the day's intake batch") and the template in `work/ideas.md:14` ("triager, daily Sentry intake only"). The grep found no other stale "daily Sentry" text in docs/, CLAUDE.md, .claude/ or config/. CLAUDE.md's "daily" mentions are about monitor.yml and the Skipper cap report, which really are daily.
- Risk if ignored: the limit of 5 issues "per day" is really 5 per week, so a busy week leaves issues waiting a whole week while the playbook says one day. Agents reading the table plan around the wrong cadence.
- Proposal: fix the wording in those three places. Separately, Scott decides whether `bin/sentry-sync intake --limit 5` should go up for a weekly run (a decision, not part of the wording fix).
- Value: low  ·  Effort: S
- Risks: gate_integrity: edits `docs/agent_workflow.md` (the loop playbook), so Scott merges. Docs only.

## I-035: 50 merged branches left on GitHub; delete-on-merge is off
- Kind: health
- Source: maintainer
- Status: needs-scott (judge 2026-12-16: repo settings and branch deletion are Scott-only actions; no agent deletes branches)
- Problem: the repo has 54 branches besides main (15 `card/`, 37 `claude/`, 2 `fix/`). 50 of them belong to merged PRs. The other 4 have no merged PR: card/S2F-001-signup-follows-job, claude/project-thread-4dey1f, fix/trip-invite-email-argument and fix/trip-invites-never-kick-off. `delete_branch_on_merge` is `false`. There are no open PRs.
- Evidence: `gh api repos/{owner}/{repo}/branches?per_page=100` compared with the head refs of merged PRs from `pulls?state=closed`; `gh api repos/{owner}/{repo} --jq .delete_branch_on_merge`.
- Risk if ignored: branch lists and `--history` secret scans keep growing, and old `claude/project-thread-*` branches make it harder for loop agents to tell live work from dead work.
- Proposal: Scott turns on "Automatically delete head branches" and deletes the 50 merged branches. For the 4 unmerged ones, check whether they hold anything not already on main (the two trip-invite fixes look like they were superseded), then delete them or card them.
- Value: low  ·  Effort: S
- Risks: repository settings and branch deletion are Scott's call: no agent deletes branches. Not a gate_integrity path, and branch protection on main is not touched.
## I-036: Keep logging when the signal drops: catches wait on the phone and send themselves later
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: plenty of good water has one bar or none. Today, if an angler taps Save on the catch form or a species button in bite mode while the signal is gone, the request fails, the catch is lost, and nothing tells them. On a weak-signal day the logbook misses exactly the fish they cared about, and a failed save teaches them not to bother at the water.
- Why anglers would use it: you opened the spot at the truck where you had signal, walked down the bank, and the bite turned on. Each tap still says "Saved on this phone, will send when you have signal (2 waiting)". Back at the truck the badge clears and the catches are in your logbook with the times you caught them, not the time they uploaded.
- Evidence: creative bet, backed by the strategy and the market. Strategy theme 2 (fit 5) names "works ... on weak signal" and gives "offline queue" as an example. work/market/2026-12-16.md section 2: Fishing Knots Pro stays installed because it works with no signal, and "Spot2fish has no offline mode (known since 2026-12-15)". The bite-mode card left it out on purpose (work/cards/S2F-039-bite-mode-screen.md, out of scope: "Offline logging"). No app/javascript controller stores anything locally today (only the theme toggle uses localStorage).
- Proposal: Slice 1 (M): a Stimulus `offline-queue` controller on the bite-mode species buttons and the catch form (text fields only, no photo). When the POST fails with a network error, it stores the fields plus a client-made UUID and the tap time as `caught_at` in localStorage, shows the waiting count, and replays the queue on the `online` event and on the next page load. One additive migration adds `catches.client_uuid` (nullable string) with a unique index on `[user_id, client_uuid]`, so a replay that already landed is answered as a success and never makes a duplicate. The server still applies `catch_params` and bite mode's own-spot check on replay, so a queued spot the angler no longer owns is refused and shown as "couldn't send". Slice 2 (M, web only): a service worker that caches the bite-mode page for spots opened in the last day, so the page can load with no signal at all. Flag `offline_catch_queue`.
- Value: high  ·  Effort: M (slice 1)
- Risks: slice 1 only helps when the page loaded while there was signal; say so in the UI rather than promise full offline. The iOS shell's WKWebView keeps localStorage but supports service workers only for app-bound domains, so slice 2 may be web-only and the iOS part is a card for Scott. A queued catch sits in the phone's localStorage until sent: store only species, spot id, bait, size and time (no coordinates) and clear it on sign-out, so a shared phone never shows another angler's queue. Replays must keep `caught_at` from the tap but the server must cap it (not in the future, not older than 7 days). Additive migration, safe for `db/rollback_safety.yml`. No API, no AI. Admin metric: catches created by replay per week (count rows with `client_uuid` whose `created_at` is more than 2 minutes after `caught_at`), next to weekly active anglers.

## I-037: Your season on the water: a private year-in-review from your own logbook
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a season of logging ends with nothing to show for it. The logbook is a list, the Trophy Case belongs to a handful of anglers, and nobody looks back at what the year taught them. The BassResource "do you keep a log" thread in the market report says loggers stop when the effort doesn't pay off.
- Why anglers would use it: in late December or a January cabin-fever evening, you open "Your 2026 on the water": 63 catches, 9 species, best month September, your most-fished spot and what worked there, your top three baits, your biggest fish of each species, your longest run of weeks with a catch, and the first and last fish of the year. At the bottom: "Missing a fish? Log it" and "Start your 2027 log". It turns a year of taps into a story you want to keep adding to.
- Evidence: creative bet, timed to the calendar (today is 2026-12-16, and Q1 is when anglers plan the new season). work/market/2026-12-16.md section 3 (logging motivation fades; the anglers who keep going say it helps them compare seasons) and section 4 (ASA/OIA 2026: fishing is becoming occasional, 68% fish 11 times a year or fewer, so the log needs a payoff and a reason to return between trips). Catches carry everything needed (`caught_at`, `fish_id`, `spot_id`, `bait_used`, `length`, `weight`, indexed on `[user_id, caught_at]`).
- Proposal: Slice 1 (S): `GET /logbook/:year` (owner only, current and last year), a Material 3 page of cards computed from `current_user`'s own catches in that year, private ones included: totals, species count with the best of each, catches by month (a small Chartkick-free bar row in plain HTML/CSS), most-fished spot by name with its catch count, top baits (case- and whitespace-folded), longest weekly streak, first and last catch. An empty or thin year (under 3 catches) shows "Log your next catch to start your 2027 story" instead. Linked from the logbook header and, while the flag is on in December and January, a dismissible card on the feed. Slice 2 (S): a "Share my season" card with numbers and species only (no spot names, no places, no map), using the I-021 share-link pattern if it has shipped. No migration. Flag `season_review`.
- Value: medium  ·  Effort: S (slice 1)
- Risks: privacy: the page is the owner's own data only; spot names appear only to their owner, and slice 2's share card must never carry a spot name, city or coordinate, because a "most-fished spot" is the most sensitive fact in the log. Overlap: I-028's species list and personal bests should share one query object with this page rather than two; whichever ships second reuses it. Query cost: a few grouped aggregates on an indexed column, cached per user per day; mind prosopite. No API, no AI, no email (a recap email would be a new type needing an opt-out, so it would be its own idea). Admin metric: recap page views, and catches logged within 24 hours of a recap view (from its "Log it" links, tagged with a `?from=season_review` param counted on /admin), next to weekly active anglers.

## I-038: Sunrise, sunset and moon at your spot, worked out on the phone
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the spot page shows the pin, notes and photos but no light or moon. Anglers planning the night before still go to another app to see when it gets light at that water, how long the evening bite window is, and what the moon is doing. The public "Best times to fish" page has a 7-day moon outlook, but nothing ties it to a spot.
- Why anglers would use it: the night before, you open the spot and see "Tomorrow: first light 6:52, sunrise 7:21, sunset 4:38, last light 5:07 · Waxing gibbous, 82%". You set the alarm off that, and at the water you know how many minutes of evening bite are left.
- Evidence: creative bet. Strategy theme 2 (fit 5) lists "useful context at a spot (weather, water, sun, moon) from free sources". `MoonPhase` (app/services/moon_phase.rb) already computes the phase offline for the "Best times to fish" page (`MarketingController`, `@outlook`). No sun calculation exists in app/ or lib/.
- Proposal: Slice 1 (S): a "Light and moon" card on `spots#show` for everyone who can see the spot, showing today and tomorrow. Sun times are computed in the browser by a small Stimulus controller using the standard NOAA solar equations (about 60 lines of JS, unit-tested in Vitest against published tables), from the spot's `display_lat/display_long` and shown in the device's own time zone. The moon line comes from the existing `MoonPhase` on the server. The card also renders in bite mode's header as "Sunset in 47 min". Slice 2 (S): a 7-day strip that marks the days with the most catches in the angler's own history by moon phase (own catches only), as a light first step toward theme 7's "best time to fish this spot". No migration, no API, no new host, no gem. Flag `spot_light_times`.
- Value: medium  ·  Effort: S
- Risks: privacy: none leaves the browser, and it uses the same rounded coordinates the page already shows, so a non-owner learns nothing new (sun times at 1 km rounding differ by seconds). Time zone: the device zone is right at the water but wrong when planning a trip in another zone from home; label the zone shown ("times in your phone's time zone") rather than add a time-zone lookup. Polar and high-latitude edge cases (no sunset) must render "no sunset" rather than NaN. Admin metric: none moves directly; measure as share of spot-page views followed by a catch or bite-mode session at that spot the next day (a cheap count on /admin), next to weekly active anglers.

## I-039: Invite a buddy to your trip with a link, and they land in it after signing up
- Kind: feature
- Source: brainstormer
- Status: picked (Scott 2026-12-19, thread "Grow users with free marketing": build it; skip gate 0)
- Problem: trips are the one place a crew plans together, but you can only add people who are already members, and the email field on the trip form does nothing: `Trip::INVITES_ENABLED = false`, the typed addresses are stored in `trip_emails` and nobody is invited (app/models/trip.rb). So the moment an angler most wants a friend on Spot2fish ("you coming Saturday?") brings in no one, and the crew stays in a group text.
- Why anglers would use it: you set up "Opening weekend at Leech", tap "Invite a buddy", and text the link to two friends from your own phone. They open it, see "Dan invited you to Opening weekend, Apr 12-13, 3 spots", sign up, and land on the trip page already a member, following Dan. Next weekend they're logging catches there.
- Evidence: creative bet, matching the strategy's growth playbook exactly: theme 5 (fit 4) "Invite loops. An angler invites their crew from a trip ... and the invitee lands in that crew after signing up. Invites go only to people the angler picks one at a time ... at most one reminder", plus behaviour 3 (a signup who lands in a trip has a spot to log against in week one). No invite or signup-source path exists today (no `signup_source` in db/schema.rb; `AddUserToTrip` is parked).
- Proposal: Slice 1 (M): a "Copy invite link" button on `trips#show` for the trip creator. One additive table `trip_invites` (trip_id, inviter_id, token_digest, expires_at, used_by_id, used_at): each tap mints a single-use link valid 7 days, and the creator sees and can cancel open invites. `GET /i/:token` is a no-login landing showing the trip name, dates, the inviter's display name and avatar and the number of spots, never spot names, places or a map, with Sign up and Log in buttons. The token rides the session through Devise sign-up and confirmation; on first sign-in the angler is added to `trip_users`, follows the inviter, and lands on the trip. We send no email or push to the invitee: the angler shares the link themselves, so there is no new email type, no reminder, and no address book. Slice 2 (S, additive `users.signup_source`, shared with I-021's slice 2 if that ships first): record `trip_invite` at sign-up and show signups and first-week catches by source on /admin. Flag `trip_invite_links`.
- Value: high  ·  Effort: M (slice 1)
- Risks: privacy: a forwarded link gives a stranger trip membership, so keep it single-use, short-lived and cancellable, show the creator who joined with a one-tap remove, and leave spot coordinates exactly as trip members see them today (the `spots/_spot` partial renders `display_lat/display_long`, fuzzed for anyone who doesn't own or share the spot). Respect blocks: a token from someone the invitee has blocked, or who has blocked them, does nothing. Rate-limit `/i/:token` in rack-attack and store only the token digest. Do not switch `Trip::INVITES_ENABLED` on or revive `AddUserToTrip`'s email path. Additive migration. Run /privacy-audit on the diff. Admin metric: invites created, used, and invitees who log a catch or save a spot within 7 days.

## I-040: Your spots list knows when you last fished each one
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: an angler with 30 saved spots can only sort them by newest or oldest saved (`Spot.sorted`). The list doesn't say which spots they actually fish, which they haven't touched in a year, or how each one has produced, so planning means opening spots one by one, and logging a catch from the list takes a detour through the catch form's spot picker.
- Why anglers would use it: the night before, you open Spots, sort by "Last fished", and each card says "Last fished 12 days ago · 14 catches" or "Not fished this year". You spot the creek you forgot about since spring. At the water, the card's "Log a catch here" button opens the form with the spot already picked.
- Evidence: creative bet. Strategy "Who it's for": repeat anglers who fish "the same handful of waters many times a season", and theme 2 (fewer taps to log a catch). `SpotsController#index` sorts only by created date (app/models/spot.rb `self.sorted`); catches are indexed on `spot_id` and `[user_id, caught_at]`, so a per-user `MAX(caught_at), COUNT(*) GROUP BY spot_id` is one cheap query.
- Proposal: Slice 1 (S): on the "Mine" tab of `spots#index`, batch one aggregate of `current_user`'s own catches by spot (like `CommentPreload`, so no N+1) and show "Last fished <time ago> · N catches" or "No catches logged yet" on each of the angler's own spot cards. Add "Last fished" and "Most catches" to the sort select (spots with no catches last), and a "Log a catch here" text button linking to `new_catch_path(spot_id:)` (or bite mode when that flag is on for the angler). Slice 2 (S): a "Not fished in 90 days" filter chip. No migration, no API. Flag `spots_last_fished`.
- Value: medium  ·  Effort: S
- Risks: privacy: counts and dates come only from the viewer's own catches, never other anglers' catches at a shared or public spot (that would show their activity), and the line shows only on the "Mine" tab. Sorting by an aggregate with Kaminari pagination needs a left join with a subquery rather than Ruby sorting, so pages stay correct. Overlap: I-018 puts patterns on the spot page and I-025 preselects a spot on the form; this is the list view and reuses the same `spot_id` param. Admin metric: catches created from the list's "Log a catch here" link (`?from=spots_list`) per week, next to weekly active anglers.

## I-041: Make the e2e `navigate` helper wait for the phone bottom bar before choosing it or "More"
- Kind: health
- Source: maintainer
- Status: fixed directly (thread "Clear the backlog to grow users", 2026-12-16, Scott asked): navigate waits for the bottom bar and its last link before counting
- Problem: the shared Playwright helper `navigate` (e2e/support/journey.ts lines 221-232 on origin/main) decides how to reach a link on phone layouts with a non-waiting check, `await page.locator(`.m3-bottom-nav a[href="${href}"]`).count()` (line 224). Right after sign-in the body may not be parsed yet, so the count can be 0 even for links the bottom bar has. The helper then takes the "More" branch, opens /menu and waits for `.app-menu a[href=...]` (line 230), which /menu never has for bottom-bar destinations, so the test hangs until it times out. `fontsReady` (line 222) only waits for the icon font, not the nav. Evidence: CI run 49789996281, job 153394819536, PR 318 head edfc2f7: `e2e/journeys.spec.ts:796` [journeys-mobile] "skipper: a stubbed answer arrives in the chat, then the daily cap refuses the next prompt" timed out at journey.ts:230 (its `navigate(page, testInfo, '/ai/fishing_guide')` is at journeys.spec.ts:803, straight after `signedInPage`). The same test passed on desktop in that run and on the previous head, which points to a timing race, not a product bug. `/ai/fishing_guide` and `/spots` are both bottom-bar links (app/views/shared/_bottom_nav.html.erb), so `navigate(owner, testInfo, '/spots')` at journeys.spec.ts:318 carries the same risk.
- Why anglers would use it: they don't see it directly. A flaky mobile journey turns `CI gate` red on unrelated PRs, so fixes and features reach anglers later and people learn to re-run red checks instead of reading them.
- Evidence: CI run 49789996281 / job 153394819536 above; code read of e2e/support/journey.ts and e2e/journeys.spec.ts on origin/main.
- Proposal: in the mobile branch of `navigate`, first wait for the bottom bar to be there (`await expect(page.locator('.m3-bottom-nav')).toBeVisible()`, or `page.waitForLoadState('domcontentloaded')`) and only then count the link and choose between the bottom bar and "More". This tightens a wait and loosens no assertion: a link missing from both the bar and /menu still fails. No other test changes. Check it by running `bin/e2e e2e/journeys.spec.ts --project journeys-mobile` several times (for example `--repeat-each 5`).
- Value: medium  ·  Effort: S
- Risks: none for production (test code only). Don't fix this with a longer timeout or a retry around the menu branch, because that hides the race instead of removing it. Touches schema: no. iOS: no.

## I-042: Ruby 3.3 stops getting security fixes on 2027-03-31: move to Ruby 3.4
- Kind: health
- Source: maintainer
- Status: carded (S2F-075; refiner 2026-12-17). Was: picked (Scott 2026-12-17: "ok do those too"; hard-stop parts approved)
- Problem: the app runs Ruby 3.3.14 (`.ruby-version`, `Gemfile` `ruby '3.3.14'`, `Gemfile.lock` RUBY VERSION). endoflife.date/ruby (checked 2026-12-16) lists Ruby 3.3 security support ending 2027-03-31, which is 105 days from today. 3.3.14 (2026-11-19) is its latest patch. Ruby 3.4 (latest 3.4.13) is supported until 2028-03-31 and Ruby 4.0 (latest 4.0.10) until 2029-03-31. Rails 8.1.4.1 is current and supports both. Brakeman's EOLRuby check runs in CI (`Brakeman + bundle-audit` job), so it will start warning as the date gets close.
- Risk if ignored: from April 2027 a Ruby CVE gets no 3.3 release. Patching it would then mean an unplanned upgrade under time pressure, in an app that auto-deploys to Heroku on merge. Heroku also drops EOL Rubies from new builds on its own schedule, which would block deploys.
- Evidence: `cat .ruby-version` = 3.3.14; endoflife.date/ruby; `bundle exec brakeman -q --no-pager` (0 warnings today); `bundle exec bundle-audit check --update` (no advisories today).
- Proposal: one card, Ruby 3.4.x (the smallest step that buys a year of support; going to 4.0 is a later card). Steps: (1) on a branch, set 3.4.x in `.ruby-version` and `Gemfile`, `bundle lock` for the new Ruby, and run `bin/verify` plus the Heroku build, runtime smoke, queue-in-Puma, upgrade-path and rollback-safety workflows. CI reads `.ruby-version` through `ruby/setup-ruby`, so no workflow edit should be needed. (2) Fix the known 3.4 differences. Error messages now quote with `'foo'` instead of `` `foo' `` and `Hash#inspect` prints `{"a" => 1}` / `{a: 1}`, so look for specs or log assertions that match either. csv, base64, bigdecimal, drb, mutex_m and observer are bundled gems now; they are already in `Gemfile.lock` as dependencies (csv/base64 through geocoder), but add `csv` to the Gemfile because `lib/tasks/us_fishing_spots.rake` requires it directly. Run once with `RUBYOPT=-W:deprecated` and fix what it prints. (3) Update the "Ruby 3.3.14" mentions in CLAUDE.md and `docs/test_reliability.md`, and check that the cloud session hook (`.claude/hooks/session-start.sh`) installs the version from `.ruby-version`.
- Value: high (security support for the runtime)  ·  Effort: M
- Risks: a Heroku rollback across the Ruby change brings back the old slug with its own Ruby, so rollback stays safe. Bump `DEPLOYED_SHA`/`db/rollback_safety.yml` as usual after the deploy. Check that Heroku's supported-Ruby list has the exact 3.4.x first. Native gems (pg, nokogiri, google-protobuf, bootsnap) must build on the new Ruby; the Heroku build workflow proves it. Touches schema: no. iOS: no.

## I-043: The trip form says each email "will receive an invite", but nobody is ever invited
- Kind: health
- Source: maintainer
- Status: carded (S2F-070 slice 1, refiner 2026-12-16; S2F-071 dead invite code, S2F-072 stop all trip_emails use and retire flag trip_form_without_emails, S2F-073 upgrade-path accepts the one documented drop, S2F-074 drop trip_emails, refiner 2026-12-17 after Scott's 2026-12-17 approval; DEFERRED: remove Trip#delete_stored_invite_emails after S2F-074 is released). Was: picked (judge 2026-12-16 tech-debt loop, health pick 1 of 1, score 4.0; first slice only: remove the Emails field and its "will receive an invite" text and stop writing trip_emails, no spec files deleted. Deleting the dead jobs/mailer with their spec files and config/mutation.yml is gate_integrity in bin/risk-score and slice 2's drop of trip_emails is user_data_deletion: both need-scott, not carded by the loop)
- Problem: `app/views/trips/_form.html.erb:41-42` shows a "Participants / Emails" field with the text "Add email addresses separated by a comma. Each recipient will receive an invite to the trip." `TripsController#add_emails_to_trip` saves each address to `trip_emails`, but `Trip::INVITES_ENABLED = false` (app/models/trip.rb:34), so nothing reads those rows. No invite, push or email is sent, and nobody is added to the trip. The code behind the switch is dead: `TripSummaryKickoffJob`, `AddUserToTrip` (which, if ever turned back on, would create an account with a random password and `agreed_to_terms = true` for whatever address was typed) and `TripSummaryMailer`. It is still kept working by `spec/jobs/retry_policy_spec.rb`, `spec/queue/solid_queue_end_to_end_spec.rb`, `spec/services/interrupted_job_recovery_spec.rb` and `config/mutation.yml`.
- Risk if ignored: anglers think they invited their buddies and wait for them. The app keeps collecting email addresses of people who never signed up, with no use and no way for them to be told or removed. That is personal data we hold for no reason, and it sits next to I-039, which plans a real, link-based invite. Three jobs and a mailer that must never run are maintained and mutation-tested anyway.
- Evidence: grep of `INVITES_ENABLED|trip_emails|AddUserToTrip` in app/ and spec/; no view reads `trip_emails`.
- Proposal: Slice 1 (S): remove the Emails field and its supporting text from the trip form, stop writing `trip_emails` in `TripsController`, and delete `TripSummaryKickoffJob`, `AddUserToTrip`, `TripSummaryMailer` (and its views), the `INVITES_ENABLED` switch and its mutation entry, with their specs. The `after_create` hook goes too. Update the app map. Slice 2 (needs Scott): a migration that drops the `trip_emails` table and the rows already stored. That deletes stored user-entered data, so it is a hard stop and Scott decides. Until then the table stays, unread.
- Value: medium  ·  Effort: S
- Risks: slice 1 changes no data and no schema. Jobs already sitting in the Solid Queue table for a deleted class would fail to load. None should exist (nothing enqueues them since the switch went off), but check `solid_queue_jobs` for these class names before merging, and keep `InterruptedJobRecovery` and retry-policy specs green. Removing the field makes a trip form submission with `trip[emails]` ignore the param, which is fine. If I-039 ships, it brings its own table (`trip_invites`) and must not reuse `trip_emails`. Touches schema: slice 2 only. iOS: no (web form inside the shell).

## I-044: One rule for "who can see reported content", instead of seven copies in seven controllers
- Kind: health
- Source: maintainer
- Status: new
- Problem: the rule "a reported item is hidden from everyone but its owner and admins until reviewed" (CLAUDE.md, `Reportable`) is written out by hand in seven controllers, each with its own idea of who the owner is. `PostsController#set_viewable_post:75` (`@post.user_id == current_user.id`), `CatchesController#hidden_for_review?:77` (`user_id !=`), `SpotsController#hidden_for_review?:108` (`spot.owned_by?`), `TrophiesController#hidden_for_review?:48` (`@trophy.user !=`), `CommentsController#hidden_for_review?:95` plus `commentable_owners` (spot -> all users, trophy -> `catch.user`), `LikesController#hidden_from_liker?:43` and `parent_hidden_for_review?:61` plus its own `owners_of`, and `RecastsController#find_post:28`, which hides a reported post even from its author. `Reportable#content_author` is yet another owner rule: a spot's first owner only. Blocks (`Block.between?`) and `viewable_by?` are composed differently in each one as well.
- Risk if ignored: this is moderation and privacy logic (App Store UGC rules, spot privacy). Every new reportable type or surface (bite mode, spot patterns, share links in I-021) copies one of the seven versions, and one that gets the owner wrong either leaks a reported item or hides an angler's own content from them. Today the differences are probably deliberate in places (recasting your own reported post), but nothing says which, so a reviewer cannot tell a choice from a bug.
- Evidence: `grep -rn "under_review?" app/controllers` (9 call sites in 7 controllers); code read of the methods above.
- Proposal: add `Reportable#owners` (post/catch/comment -> `[user]`, trophy -> `[catch.user]`, spot -> `users`) and `Reportable#hidden_for_review_from?(user)` (`under_review? && !user.admin? && owners.exclude?(user)`). Point every controller check at it, plus `content_author`, which keeps its "notify one owner" choice but reads `owners.first`. Keep each controller's response (redirect with an alert, 404 or a turbo-stream removal) as it is today. Write the deliberate differences down as named exceptions (for example, recasts never show a reported post), each with a spec. Add one shared example group, run against every reportable type: owner sees it, admin sees it, a stranger does not, a blocked angler does not. Do the refactor with no change in behaviour and prove it with the existing request specs (posts, spots, catches, trophies, comments, likes, recasts, moderation system spec), plus `/privacy-audit` on the diff.
- Value: medium (removes a class of privacy/moderation bugs from future feature work)  ·  Effort: S-M
- Risks: privacy and moderation behaviour must not change. Any spec that has to change is a finding to show Scott, not a test to loosen. Watch prosopite: `owners` on a spot is an association load, so keep it to one query per request. Touches schema: no. iOS: no.

## I-045: AdminMetrics counts "came back after we nudged them" three different ways, and grows with every feature
- Kind: health
- Source: maintainer
- Status: new
- Problem: `app/services/admin_metrics.rb` is 450 lines with `rubocop:disable Metrics/ClassLength`, and almost every feature card adds a stats method plus a per-feature `users.*_at` column. This month that was win-back, welcome-back, trophy notice and bite mode, and open PR #318 (S2F-062) adds 20 more lines for spot patterns and a `users.spot_patterns_seen_at` column. 7 commits since 2026-12-01 touched it, and 9 touched `spec/services/admin_metrics_spec.rb` (656 lines). The same question, "did the angler log a catch or save a spot after we showed or sent them X", is written three ways. `WINBACK_CAME_BACK_SQL` uses raw `catches`/`user_spots` EXISTS with no window. `WELCOME_BACK_CONVERTED_SQL` uses `AnglerActivity.events` with a 7-day window. `events_after_trophy_notice` uses `AnglerActivity.events` with no window, and filters by the string `'user_spots.user_id = users.id'`, which only works because `AnglerActivity.events` happens to alias its UNION as `user_spots`.
- Risk if ignored: the admin numbers that decide whether a feature stays or goes are not comparable across features (different windows, different event sources). Renaming the alias in `AnglerActivity` silently breaks the trophy metric. Parallel card worktrees all edit the same class and the same spec file, so merges keep conflicting (the "Merge ... into ..." commits on admin_metrics.rb in `git log`), and each new card copies whichever version it read last.
- Evidence: `wc -l app/services/admin_metrics.rb spec/services/admin_metrics_spec.rb`; `git log --since=2026-12-01 --name-only` churn counts; `gh api repos/{owner}/{repo}/pulls/318/files`; code read of lines 37-60, 254-300 and 378-427.
- Proposal: (1) add `AnglerActivity.came_back_after(column, within: nil)`, a correlated EXISTS built from `AnglerActivity.events` without reaching into its alias, and rewrite the win-back, welcome-back and trophy counts on top of it. Pin today's numbers in the specs first, so any change in a count is visible and is either kept on purpose or fixed. (2) Move each feature's adoption numbers into a small class under `app/services/admin_metrics/` (`AdminMetrics::WelcomeBack`, `::TrophyNotice`, `::BiteMode`, then spot patterns once #318 merges) with its own spec, and leave `AdminMetrics` as the dashboard's facade. (3) Write the convention in the `admin` skill: a new feature metric is a new file that uses `came_back_after`. Later, separate from this card and needing Scott: whether new features should log to one events table instead of adding a `users.<feature>_seen_at` column each.
- Value: medium (trustworthy feature metrics, fewer merge conflicts on every card)  ·  Effort: M
- Risks: admin-only, read-only queries. The numbers may shift where the three rules differ today: win-back reads `User.real` and has no window, while the others read `AnglerActivity.anglers` (official accounts excluded). Scott or the product judge decides each window and audience on purpose; the refactor must not change them by accident. Keep it to one aggregate query per metric (prosopite, `admin_reports_query_growth_spec`). Do it after #318 merges, to avoid conflicting with it. Touches schema: no. iOS: no.

## I-046: The onboarding tour loads a 2019 Shepherd.js on every page, ahead of the app's own script
- Kind: health
- Source: maintainer
- Status: new
- Problem: the tour runs on `abraham` 2.6.1 (released 2023-10-26, no release since) and `shepherd.js` 6.0.2 (published 2019-11-08). `yarn outdated` shows shepherd.js 6.0.2 -> 16.0.0. `app/views/layouts/application.html.erb:9` loads `abraham.js` without `defer`, on every page and for every visitor, though a user sees the tour once. It blocks parsing before `application.js`, and the bundle budget allows it 19.5 kB (`script/bundle_budget.mjs`; built file 140 kB unminified). We already replaced the gem's runtime with our own bundle (`app/javascript/abraham.js`). The gem now supplies only the step YAML loader, the `abraham_histories` table and the `abraham_tour` helper. Upgrading Shepherd is not a version bump: `npm view shepherd.js@<v> license` gives MIT up to 13.0.0 and AGPL-3.0 from 15.0.0, so the current major needs a licence decision. Dependabot ignores majors (`.github/dependabot.yml`), so nothing will ever propose it.
- Risk if ignored: a seven-year-old, unmaintained library runs, render-blocking, on every page load, including the iOS shell. Any fix it needs (an XSS in step rendering, a break with a future Turbo or browser) has no upstream. The non-deferred script exists only because the gem's partial (`app/views/application/_abraham.html.erb`) writes inline `<script>` that needs the `Shepherd`/`Abraham`/`Cookies` globals, and `config/initializers/content_security_policy.rb` names that Shepherd script as one of the inline scripts that keep `'unsafe-inline'` in script-src.
- Evidence: `yarn outdated`; `npm view shepherd.js time` / `license`; `gem specification -r abraham`; the layout and bundle-budget lines above. `yarn audit` reports 0 vulnerabilities today, so this is maintenance, not an open advisory.
- Proposal: replace the gem and Shepherd with a small in-house tour. A Stimulus `tour` controller shows the existing steps from `config/tours/feed/index.en.yml` in a Material 3 popover anchored to each step's target, skips steps whose target is hidden (today's mobile rule in `_abraham.html.erb`), and records completion in the existing `abraham_histories` table (keep the table and its rows; rename later if wanted). Load it as a deferred, lazily imported module only when `show_onboarding_tour?` is true, and delete `abraham.js`, the `abraham`/`shepherd.js`/`js-cookie` dependencies if nothing else uses them, and the `_tour.scss` Shepherd skin. Keep `config.x.onboarding_tour_enabled` and the `:onboarding` system spec and the first e2e journey as the proof.
- Value: medium (removes an unmaintained dependency and a render-blocking script from every page)  ·  Effort: M
- Risks: the tour is the first thing a new angler sees, so the visual diff (`playwright.visual.config.ts`) and both viewports must pass, and the iOS `:app` variant must still skip or show it as today. No data is lost: completion history stays in `abraham_histories`. Check `js-cookie` and the `Cookies` global for other users before removing them. Touches schema: no. iOS: indirectly (web layout inside the shell), run `bin/ios-test` once.

## I-050: The weekend's weather on the trip page: wind, gusts, temperature and rain at each trip spot
- Kind: feature
- Source: market
- Status: carded
- Problem: an angler planning a trip with their crew opens a separate weather app to check wind, gusts and pressure. Fishing apps either charge for that detail or hide it behind a "bite score" that reviewers say doesn't match the day. A Spot2fish trip already has dates, spots and members, but it says nothing about the weather.
- Why anglers would use it: the evening before, or midweek, a trip member opens the trip to see whether Saturday blows 20 mph at the lake. Every member has a reason to open the app between trips (behaviour 2, crew and comeback), and they're already in the app where they log the catch the next day (behaviour 1). Theme 4, with theme 2's useful context at a spot. It beats the competition by putting the forecast where the crew plans, free, with plain weather and no made-up score.
- Evidence: market: The Weather Channel and Google Earth (sources.yml), BoatTEST weather-apps roundup (wind, gusts and pressure checked in separate apps, detail often paid), onX first-ice guide (the wind forecast decides where and when to go), Fishing Points reviews (forecast didn't match the day, see work/market/2026-12-16.md); see work/market/2026-12-17.md. Own data: `trips` has `start_date`/`end_date` and spots through `spot_trips`.
- Proposal: Slice 1 (M): a "Forecast" card on `trips#show`, for trip members only, when the trip starts within the next 7 days. For each trip spot (at most 5), it shows the National Weather Service 12-hour periods that cover the trip days: temperature, wind speed and direction (the forecast text carries gusts), chance of rain and the short forecast. The card loads in a lazy turbo-frame so the trip page never waits on the API. The server calls `api.weather.gov/points/{lat},{lon}` with the spot's coordinates **rounded to 2 decimals** (about 1 km, finer than the 2.5 km NWS grid, so nothing is lost), caches the gridpoint for 30 days and the forecast for 1 hour in Redis, and shows "Forecast unavailable" for spots outside the US or on any API error. No migration, no key. Slice 2 (S): add the pressure trend from `forecastGridData` and an hourly wind strip for the first trip day. Share the NWS client with I-017 if that ships first. Flag `trip_forecast`.
- Value: medium  ·  Effort: M
- Risks: third-party API: NWS is free and keyless but needs a User-Agent with a generic app name and contact address (never a user's), has unpublished rate limits (back off and retry after about 5 s), covers the US only and forecasts 7 days. Add a per-user rack-attack limit on the frame route. Privacy: only rounded coordinates ever leave our servers, and the card shows no coordinates or map, only the spot names members can already see. Not a bite prediction, so it makes no claim it can't keep. Touches schema: no. iOS: no (web card in the shell).

## I-051: "Want to try" spots: a scouting list you build from home in the off-season
- Kind: feature
- Source: market
- Status: carded
- Problem: in winter most open-water anglers aren't fishing. It's when they scout new water from satellite imagery and mark a short, named list of places to try. In Spot2fish every saved spot looks like a place you've fished, with no way to say "not fished yet". So anglers either don't save scouting pins, or mix them in with proven spots, which also muddies "What works here" and the last-fished view (I-040).
- Why anglers would use it: on a winter evening at home, an angler drops pins on the web spot form's satellite map (already hybrid) and marks them "Want to try". Each one is a saved spot (behaviour 1's "saves a spot", in the quarter when fewer people are on the water). A new signup who isn't fishing yet gets an easy first spot (behaviour 3). The first catch at a listed spot is a small moment worth having. Themes 2 and 6. No app checked separates "proven" from "to try"; onX's guide asks anglers to keep this list in their heads or in waypoint names.
- Evidence: market: onX first-ice scouting guide (mark 5 to 8 ranked, named spots per lake from imagery before the season), Google Earth (sources.yml, scouting from imagery), Wired2Fish (late ice in 2026 leaves a gap of weeks between seasons), ASA/OIA participation (fishing is becoming occasional, see work/market/2026-12-16.md); see work/market/2026-12-17.md. Own code: the web spot form's Google map uses `mapTypeId: 'hybrid'` (`app/javascript/application.js`).
- Proposal: Slice 1 (S): one additive migration, `spots.want_to_try` (boolean, default false, not null). The spot form gets a "Haven't fished it yet (want to try)" switch. The owner's own spot cards show a "Want to try" chip, and the Mine tab gets a "Want to try" filter chip. When the owner logs a catch at the spot, the mark clears and the catch create Turbo Stream says "First catch at a spot from your list". The mark is owner-only: never shown to crew, on public pages or in the feed. Add a "spots saved as want-to-try" count to /admin. Slice 2 (S): "Plan a trip from your list": pick want-to-try spots and land on a new trip with them pre-selected. Flag `want_to_try_spots`.
- Value: medium  ·  Effort: S
- Risks: one additive migration; with the flag off the column is simply unused. A want-to-try spot is a saved spot, so it counts toward the 10,000-spot north star. The split is worth showing separately, which the /admin count covers. No new data source, no AI. The iOS MapKit picker is unchanged and the switch works in the shell. Touches schema: yes (additive). iOS: no.

## I-052: Winter and ice fishing sections on the public species pages, then an ice-fishing hub
- Kind: feature
- Source: market
- Status: carded
- Problem: from December to March the most-read fishing stories are about ice and cold water, but our public species pages, best-times page and state hubs say nothing about winter. Among the species in `db/data/fish_species.yml`, only Yellow Perch mentions ice fishing. A northern angler searching for winter perch, walleye or crappie has no reason to land on Spot2fish.
- Why anglers would use it: brings signups (the second number) from the anglers we want: repeat freshwater anglers in ice states, reading in the season they plan. Each page's call to action leads to saving a first spot (behaviour 3; it pairs with I-051's "want to try"). Theme 5. Our version is short, specific, per-species cold-water advice on pages that already rank for the species, not another gear list.
- Evidence: market: Wired2Fish ("Where is the ice", winter sections), In-Fisherman (ice lures, Montana ice trout, cold-water catfish), Field & Stream and Outdoor Life ice stories (work/market/2026-12-16.md), onX early, mid and late-ice guides, lake.com ice-app roundup; see work/market/2026-12-17.md. Own data: `db/data/fish_species.yml` (no winter content).
- Proposal: Slice 1 (S): a hand-written, committed `db/data/fish_winter.yml` with 3 or 4 plain sentences per ice-relevant freshwater species (yellow perch, bluegill, pumpkinseed, black crappie, walleye, northern pike, lake trout, rainbow and brook trout, and cold-water notes for largemouth and smallmouth bass and channel catfish): where they hold in cold water and under the ice, early versus late ice, common baits. A helper reads the file (no migration), and `/fish/:slug` renders an "In winter and through the ice" section with an anchor, plus a line on the best-times page. The copy makes no safety claims: it says we don't judge ice and points readers to their state agency (I-030's links if shipped). Slice 2 (S): a public `/ice-fishing` hub that links the winter species sections and the northern-state hubs that have `Spot.publicly_listed` spots, with FAQPage structured data, a sitemap entry and a sign-up call to action with `?ref=ice_fishing` landing on "save your first spot". Run `/seo-refresh` over the copy. Flag `winter_species_content`.
- Value: medium  ·  Effort: S
- Risks: thin-content risk: every species entry must be real, specific copy, or the species is left out. Liability: never say ice is safe or give thickness rules; point readers to official sources. Seasonal: the section stays useful year-round as "cold water" content. No AI spend if the copy is written in the card (if Skipper is used to draft it, a person checks every line). Touches schema: no. iOS: no.

## I-053: Crew bite reports on a spot: "fished it today: hot, slow or skunked"
- Kind: feature
- Source: market
- Status: carded
- Problem: anglers value fresh, dated word from someone who was just there. Ice and forum report threads are short and vague about place on purpose, and an ice-report app's reviewers asked for "are they biting" notes. In Spot2fish, a trip that ends with no fish leaves no trace, and the crew only sees catches someone chose to make public. Journal keepers mostly don't record blank days (about 1 of 22 in a BassResource thread does on purpose), so their log only remembers the good days.
- Why anglers would use it: walking off the water, one tap: "Bite: none, slow, good or hot", plus an optional short note, on a spot they can see. Their crew sees "slow bite, 2 days ago" on the spot page and has a reason to come back and to plan (behaviour 2, theme 4). A skunked day still gets recorded, so their own patterns stay honest. It beats crowd-sourced report maps by staying inside the crew: no public map of who was where.
- Evidence: market: Ice Report app (App Store listing, 4 reviews: wish for bite notes, report later when there's no signal; pins fade after 3 days), fishingminnesota forum thread (fresh local reports valued because bait shops stopped sharing), Lake-Link first-ice thread (short, dated, deliberately vague), BassResource journal thread (blank days rarely logged); see work/market/2026-12-17.md.
- Proposal: Slice 1 (M): one additive table `spot_reports` (spot_id, user_id, bite enum none/slow/good/hot, note up to 140 characters, timestamps), `Reportable` so a reported one is hidden until an admin reviews it, and blocks respected both ways. A "How was it?" form on `spots#show` for anyone who can see the spot. The spot page shows the last 3 reports from the last 7 days to the owner and to viewers who follow the reporter (crew), never to strangers, never on public SEO pages, with no coordinates and no map. Older reports drop off the page but stay in the reporter's own list. Slice 2 (S): a crew feed item for a "hot" report, and bite mode's Done offering the report when the session logged no fish. Flag `spot_bite_reports`. An optional ice-thickness field (inches, angler-reported, shown with the date and a plain "not a safety guarantee, check with your state agency" line) is in scope: see work/decisions.md 2026-12-17. Count bite reports in `AnglerActivity` so a report makes the angler active (work/strategy.md definition, 2026-12-17).
- Value: medium  ·  Effort: M
- Risks: a new kind of user content, so moderation load (it reuses `Reportable` and the admin queue; the note is short and optional). A report says when someone was at a spot, so it is crew-only and needs a privacy-auditor pass. A bite report counts toward active anglers (work/strategy.md, 2026-12-17), so `AnglerActivity` and the admin active-angler numbers must include `spot_reports`; the card also adds a bite-reports-per-week count on /admin. Ice thickness is angler-reported and must never be presented as safe or verified. One additive table, unused when the flag is off. Touches schema: yes (additive). iOS: no.

## I-065: Find out why the database dropped for 3 minutes on 12-17 and make the app survive the next one
- Kind: health
- Source: triager
- Status: new
- Problem: on 2026-12-17 from about 17:18 to 17:21 UTC every page and job failed: the daily production monitor was red on `ready` ("not ready: database") and Sentry logged over 400 connection errors plus a failed job enqueue. It is the third database connection outage in 5 months (12-05 earlier this month), so anglers hit error pages and background jobs enqueued then may be lost.
- Evidence: work/triage/2026-12-18.md (Production health), monitor run 50112337821; Sentry connection-error issues 3S, 3T, 3V (claimed by the weekly Sentry run, not repeated here), 444 events/0 users, 12-17.
- Proposal: first get the cause from the platform's database events and connection counts for that window (Scott's access needed; no code change until known). Then check pool size against the connection limit and that the app reconnects after a failover, and whether a job enqueue lost in the window can be recovered or re-run by a recurring sweep.
- Value: high  ·  Effort: S
- Risks: core flows down (sign in, save spot, feed); lost enqueues (welcome email, geocode, photo moderation). Any fix touching `config/database.yml` pool settings is a runtime config change; platform or billing changes (a larger database plan) are a hard stop for Scott.

## I-060: Crew Cup: a weekly scoreboard among your crew, built only from public catches
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the crew feed shows each public catch on its own, but nothing adds up a week. The "who caught the most this weekend" ribbing happens in a group text, so a crew member who saw a buddy's catch has no reason to open the app again and no nudge to log their own fish. I-020 (trip board) covers only a trip with dates and members; most weeks there's no trip.
- Why anglers would use it: Sunday night, you open the app and the Crew Cup card says "This week: Dan 7 fish, Mike 4 species, longest is your 19 in walleye". Mike is one species behind you, so Saturday morning on the ice he logs every perch. Pillar: standout features, theme 4 (friendly comparison inside a crew). Behaviour 2 (come back because your crew did something) and behaviour 1 (a reason to log every fish, with a length). Bold: fishing apps run public, platform-wide leaderboards and tournaments; a scoreboard only among anglers who follow each other, fed only by catches they already chose to make public, is the small-crew version the strategy is built around.
- Evidence: creative bet. Strategy theme 4 names "friendly comparison inside a crew". work/market/2026-12-15.md rejected public tournaments and leaderboards as out of strategy; this is crew-only and is not a tournament (no entry, no prizes, no public ranking). Data exists: `catches` (`public`, `caught_at`, `created_at`, `length`, `fish_id`, indexed on `user_id`), `follows`, `blocks`, `users.official`/`smoke_test`.
- Proposal: Slice 1 (S): a `CrewCup` service and a compact card at the top of the crew feed plus `GET /crew-cup` (this week and last week). Players are the viewer and the anglers they follow who follow them back, minus `official` house accounts, smoke accounts and anyone blocked in either direction. It counts only public catches that aren't hidden by a report, with both `caught_at` and `created_at` inside the week (Monday to Sunday, app time zone), so back-dated logs can't stack a week. Three lines: most fish, most species, longest single fish (species and length). It shows no spot, place or map, only names, avatars, counts and sizes. The card hides itself until a second player has a public catch that week; until then it says "Nobody in your crew has logged a public catch this week". One additive column `users.crew_cup_opt_out` (boolean, default false, not null) with a switch on /me/edit drops an angler from every cup. Slice 2 (S): Monday's card shows last week's results ("Dan took most species") and the empty state links to bite mode or a new catch. Flag `crew_cup`.
- Value: high  ·  Effort: S (each slice)
- Risks: privacy is low but real. Only mutual follows see you, they already see these public catches in the feed, private catches never count, and no location appears; the opt-out covers anglers who don't want ranking. Excluding house personas is essential (they follow every new signup), or every cup is won by a persona. One grouped query per page (mind prosopite). No email or push in these slices ("you've been passed" would be a new push type needing an opt-out: a later idea). Admin metric: public catches per week by anglers with at least one mutual follow, and anglers shown a cup with 2 or more players.

## I-061: Spot alarms: "remind me when it's time to fish here", set from your own history
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: anglers know their waters run on a calendar (the crappie move shallow the third week of April, first safe ice on the back bay in early January), but the knowledge sits in their head or an old notebook, and the window slips by. Spot2fish holds the history that shows the window (SpotPatterns already finds an angler's best months at a spot) and does nothing with it before the window opens.
- Why anglers would use it: in January, on the couch, you open your crappie spot and see "Your best month here is April (11 catches). Remind me April 10?" You add a note ("north bank, small jigs, 6 ft"). On April 10 you get one email: "It's crappie time at Miller's Pond. Last April here: 11 catches, best on a 1/16 oz jig", with a button to the spot. You go, and you log. Pillar: standout features (theme 2 and 7: smarter suggestions from your own history) and theme 4 (a reason to come back between trips). Behaviour 1, and it lets winter planning, when anglers aren't on the water, set up spring catches. Bold: fishing apps tell you about the weather today; none remembers your own seasonal windows for you and calls you back for them.
- Evidence: creative bet. work/market/2026-12-17.md: anglers scout and plan in the off-season gap and keep journals to remember what worked; strategy "Who it's for": repeat anglers who "want to remember what worked (where, when ...)". Code: `SpotPatterns#best_months` and `#top_baits` already compute the suggestion; `EmailPreferences::TYPES` takes a new email type with no migration; `Catch::LOGGED_VIA` can record catches that came from the email link.
- Proposal: Slice 1 (M): one additive table `spot_alarms` (user_id, spot_id, month, day, note up to 140 characters, last_sent_on, timestamps; unique on user, spot, month, day; at most 20 per angler). On `spots#show`, for the owner of the spot only, a "Remind me" card offers the SpotPatterns best month as a one-tap suggestion when the angler has 3 or more catches there, or a free month-and-day pick. A daily recurring job finds alarms due today and sends each angler at most one email bundling all their alarms for that day (new type `spot_alarm` in `EmailPreferences::TYPES`, with its switch on /me/edit and the existing signed one-click unsubscribe). The email names the owner's own spot and their own stats there, links to the spot and to a new catch with the spot preselected (`logged_via = spot_alarm`), and has no coordinates or map. Alarms repeat yearly until deleted. Slice 2 (S): a push through `PushNotifier` for anglers with a device token, behind its own settings switch. Flag `spot_alarms`.
- Value: medium  ·  Effort: M (slice 1), S (slice 2)
- Risks: a new email type: opt-out in settings, one send per angler per day, and per the flag-rollout rules the first production send waits for Scott. Privacy: the owner's own spot name goes only to the owner's own inbox, never coordinates, and only for spots they own (not shared or public spots in slice 1). Additive migration, safe for rollback. No outside API, no AI. Admin metric: alarms set, alarm emails sent, and catches logged with `logged_via = spot_alarm` within 14 days of a send.

## I-062: "Join my crew" link: a buddy signs up from your link and you follow each other
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: an angler who likes Spot2fish has no good way to bring their fishing buddies in. They can say "download Spot2fish and search for me", and the buddy has to sign up, find them in the Anglers directory and follow, while the new account's feed is full of house personas instead of the friend who invited them. I-039 covers inviting someone to one trip; there's no invite from the angler's own profile, the most common case ("you should log your fish here too").
- Why anglers would use it: in the group chat, you tap "Invite my crew" and paste the link. Your buddy opens it and sees your name and avatar and "Dan keeps his fishing log on Spot2fish and wants you in his crew. Your spots stay private." They sign up, and their first feed already has your public catches; you get the existing "new follower" email. Pillar: marketing (theme 5 invite loops) and theme 4. New signups (second number), arriving with a crew already, so behaviour 2 works from day one.
- Evidence: creative bet. Strategy growth playbook: "An angler invites their crew from a trip, a spot share or their profile, and the invitee lands in that crew after signing up". `ConnectNewAnglerJob` shows new accounts start following only house accounts, and there's no signup-source field in `users` (db/schema.rb), so today no admin can see where signups come from.
- Proposal: Slice 1 (M): an "Invite my crew" button on the angler's own profile and in the Anglers directory. It mints a link to `GET /join/:token` from one additive table `crew_invites` (inviter_id, token_digest, expires_at at 30 days, uses_count, max 10 sign-ups per link), and the angler can see and cancel open links. Web Share is used where the browser offers it, otherwise copy. The no-login, `noindex` landing shows only the inviter's display name and avatar, what a crew member sees (public catches and posts) and what stays private (spots), plus Sign up and Log in buttons. The token rides the session through Devise sign-up and confirmation (the same mechanism I-039 needs; build it once), and on first sign-in the two follow each other through the existing follow path. A logged-in member opening the link gets a plain "Follow Dan" button instead, one-way, their choice. One additive column `users.signup_source` (string, nullable; shared with I-021 and I-024 slice 2, whichever lands first adds it) records `crew_invite`, and /admin shows signups by source and how many reached a first spot or catch within 7 days. Slice 2 (S): after the invite sign-up, land the new angler on the I-063 "Start your logbook" card. Flag `crew_invite_link`.
- Value: high  ·  Effort: M (slice 1), S (slice 2)
- Risks: never-list. The app sends nothing: no email or SMS to the invitee, no address-book access, no reminders; the angler shares the link themselves. A link posted publicly could pull strangers into a mutual follow, which is why each link caps at 10 sign-ups, expires, can be cancelled, and a follow grants only public content (spots are shared one person at a time via `SpotShare`, never by following). Blocks still apply through the follow path. Rate-limit `/join/:token` in rack-attack; sign-up keeps Turnstile. The landing shows no spot, place, home water or catch. Additive migrations.

## I-063: "Start your logbook": a first-week card that ends in a saved spot and a first catch, even in winter
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a new angler signs up, lands on a feed of house-persona videos and the Shepherd tour, and nothing asks them to save a spot or log a fish. The "First spot saved" nudge (`shared/_next_step`) appears only after their first one. In December to March most new signups aren't on the water, so "log a catch" feels like it has to wait until spring, and by then they've forgotten the app.
- Why anglers would use it: you sign up on a January evening. At the top of the feed is a three-step card: "Save the water you fish most" (the spot form opens with your profile's home water as the name and the map near you), "Log the last good fish you remember" (the catch form opens with that spot picked and the date left for you to set, "last September is fine"), and "Bring your crew". Two minutes later you have a private spot and last season's best walleye in your logbook, and the app is yours. Pillar: marketing, theme 6 (first week). Behaviour 3 directly, and the quarter's goal (each step is a counted weekly action).
- Evidence: creative bet, with market support: work/market/2026-12-17.md notes late, patchy ice and a gap of weeks when nobody fishes, which is when this quarter's signups arrive. Code: `users.home_water` is collected on the profile but never used to create anything; `AdminMetrics#activation_funnel` (signed up, saved a spot, used Skipper, posted) already measures the step this card moves; `shared/_next_step` covers only the moment after the first create.
- Proposal: Slice 1 (S): a "Start your logbook" card at the top of the crew feed and in the spots and catches empty states, for anglers in their first 14 days who have no own spot or no catch. Step 1 links to the new spot form with the name prefilled from `home_water` when set and visibility private. Step 2 links to the new catch form with their newest spot preselected and the date and time field open and empty, so an old fish is easy to log. Step 3 links to the Anglers directory, or to I-062's invite when that flag is on. Each step shows a check once done (from existing counts, one query), and the card disappears when all three are done or the angler taps "Hide" (one additive column `users.getting_started_hidden_at`). It must not cover the onboarding tour's feed targets. Slice 2 (S): add "spots and catches within 7 days" for signups since the flag went on to the existing activation funnel on /admin, split by whether the card was shown. Flag `start_logbook_card`.
- Value: high  ·  Effort: S
- Risks: low. Own data only; the prefilled spot is private by default and the map centring uses the existing spot form behaviour, never storing the browser's location beyond the pin the angler places. Back-dated catches are real history but could skew "this week" counts: I-060 already counts only catches created and caught in the week. The card must not show for house accounts or smoke accounts. Additive migration. No email, no push, no AI.

## I-064: Weeks on the water: a private streak of weeks you logged a catch, saved a spot or posted a report
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: an angler's activity comes in bursts: a great week of logging, then nothing for a month, and nothing in the app notices either. The quarter's goal is weekly activity, yet the angler can't see their own weeks, so there's no gentle pull to log the one fish they caught on Tuesday evening or to save the spot they scouted from the truck.
- Why anglers would use it: you save a catch and the confirmation says "6 weeks on the water in a row". The logbook header shows the streak and your best one. In a slow January week you remember to save the bay you scouted, because it keeps the run alive, and when the ice is bad the streak pauses for a week instead of resetting. Pillar: standout features, theme 2 (each counted action feels worth a tap) and theme 4. Behaviour 1, measured the same way the quarter's goal is.
- Evidence: creative bet. The streak's rule is word for word the strategy's weekly-active definition (catch, spot, or bite report from I-053 once it ships). The BassResource journal thread in work/market/2026-12-17.md says anglers stop logging when it feels like effort with no payoff ("keep it simple or you'll stop"). `AdminMetrics#weekly_active_anglers` already computes the platform version; I-037's year-in-review mentions a longest weekly streak after the fact, not a live one.
- Proposal: Slice 1 (S): a `WeekStreak` service that, from one grouped query each over the angler's own catches and own spots (`user_spots`) by `created_at` week (Monday to Sunday, app time zone) for the last 52 weeks, works out the current streak and the best one. One empty week pauses the streak (shown as "paused, log this week to keep it"); two in a row end it. Show it in the logbook header and in the catch and spot create Turbo Streams, owner only, cached per angler until their next create. Slice 2 (S): count I-053 bite reports once that ships, and add the share of weekly active anglers with a streak of 3 or more to /admin. No migration. Flag `week_streak`.
- Value: medium  ·  Effort: S
- Risks: a streak can push fake activity (junk spots saved to keep it alive), which would pollute the 10,000-spots number. Keep it private (never on profiles, feed or crew views), give no reward beyond the number, send no email or push about it, and have the admin panel show spots deleted within 7 days of creation for anglers with a streak, so Scott can kill it if it breeds junk. Deleted spots and catches drop out of the count because it's computed, not stored. No privacy exposure; no outside API or AI.

## I-070: crass 1.0.9 has a published CSS-sanitizer bypass, and the next CI run's bundle-audit step will turn the CI gate red
- Kind: health
- Source: maintainer
- Status: carded (S2F-110)
- Problem: `bundle exec bundle-audit check --update` (run 2026-12-19, ruby-advisory-db updated 2026-12-18 16:38 UTC) reports one advisory: crass 1.0.9, GHSA-r354-rvfx-wqvc "Incorrect serialization of adjacent tokens enables CSS sanitizer bypass", CVSS v4 5.3 (medium), fixed in crass >= 1.0.10 (1.0.10 is on rubygems.org). crass is not in the Gemfile: it comes in through `rails-html-sanitizer 1.7.2 -> loofah 2.25.3 -> crass (~> 1.0.2)` (Gemfile.lock:132, :227-228, :342-343), so `bundle update --conservative crass` moves only that line. Brakeman reports 0 warnings and `yarn audit` 0 vulnerabilities, so this is the only open advisory. The `Brakeman + bundle-audit` job (`.github/workflows/ci.yml:85-103`) runs `bin/bundle-audit check --update`; the last CI run (2026-12-18 13:50 UTC, PR #350) finished before the advisory reached the database, so every CI run from now on fails that job, and with it `CI gate`, until the lockfile moves. That includes the four open card PRs (#347-#350) on their next push. No Dependabot security PR has been opened for it (none in the PR list; the alerts API is not readable from here).
- Risk if ignored: real exposure is low. The advisory says Loofah and rails-html-sanitizer can emit fused `url()` tokens but the reporter found no way to make a browser load them, and our one `sanitize` call (`app/helpers/ai_helper.rb:12`, Skipper replies) allows no attributes, so no `style` reaches the CSS path. The delivery risk is high: every PR stays red until this is fixed, which stops the whole loop, and the temptation is to ignore the advisory in CI instead of fixing it.
- Proposal: one lockfile-only change: `bundle update --conservative crass` (1.0.9 -> 1.0.10, nothing else moves), then `bundle exec bundle-audit check --update` shows no vulnerabilities and `bin/verify` passes. No Gemfile, code or CI edit, and no ignore entry. Merge it before the open card PRs are rebased, so they pick it up.
- Value: high (unblocks CI for every PR; closes the only open advisory)  ·  Effort: S
- Risks: crass 1.0.10 changes output only for trees whose tokens would fuse ("Unmodified trees serialize exactly as before", per its notes), so sanitizer output for ordinary HTML is unchanged. The Skipper helper specs and the full suite cover the sanitize path. Touches schema: no. iOS: no. Not a hard stop and not gate_integrity (Gemfile.lock is the `dependencies` area in bin/risk-score).

## I-071: Get ready for json 3.0, which turns today's one duplicate-key warning into an error and is already allowed by the lockfile
- Kind: health
- Source: maintainer
- Status: new
- Problem: `bundle outdated --strict` lists json 2.21.2 -> 3.3.1, and nothing in Gemfile.lock caps it (only `rubocop: json (>= 2.3)` and an unconstrained `json` under a Rails gem, Gemfile.lock:77, :211, :400), so the next broad `bundle update` takes a new major. json 3.0.0 (changelog in the 3.3.1 gem) rejects duplicate keys by default "for both parsing and generating", removes `create_additions`, `JSON.load_default_options`, `JSON.fast_generate`/`unparse` and `Kernel#j`, and raises `ArgumentError` on unknown options. A run of every non-system spec with `RUBYOPT=-W:deprecated bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (5192 examples, 0 failures, 2026-12-19) prints exactly one warning of ours, twice: `activesupport-8.1.4.1/lib/active_support/json/encoding.rb:198: warning: detected duplicate key "priority" in {"job_class" => "ActionMailer::MailDeliveryJob", ... "priority" => nil, ..., priority: nil}. This will raise an error in json 3.0 unless enabled via allow_duplicate_key: true`. A Warning hook traced it to `spec/jobs/trophy_beaten_notice_job_spec.rb:129`, which calls `mail_job.to_json` on an ActiveJob test-adapter hash that has both `"priority"` and `:priority`. `spec/support/ruby_deprecation_guard.rb` does not catch it because it only raises when the warning's location is inside the app, and this one is reported from inside activesupport. App code only uses `JSON.parse` (for example `lib/azure_service.rb:68`) and no removed API (grep of app/, lib/, config/, script/).
- Risk if ignored: Dependabot ignores majors, so json 3 arrives either through a hand `bundle update` or as a requirement of a Rails or Sentry patch release; the spec then fails in someone else's card, and any production code path that serialises a hash with mixed string and symbol keys (job payloads, structured logs, Sentry context) starts raising instead of warning. Today the suite says nothing about the second kind because the guard ignores gem-located warnings.
- Proposal: one card, json 3 as its own upgrade. (1) Fix the spec: serialise `mail_job['arguments']` (already done on line 122) and `mail_job.except(:job, :args, :queue, :priority)` instead of the whole mixed-key hash, so the secret check still covers the full payload. (2) Run the whole suite, including system specs, with `JSON` duplicate keys made fatal (a temporary `Warning` hook or json 3 itself) to find any production path that generates mixed keys, and fix each. (3) `bundle update --conservative json` to 3.x, run `bin/verify`, runtime smoke and the queue-in-Puma workflow (job payloads go through JSON), and check that sentry-ruby, solid_queue and rubocop accept json 3.
- Value: medium (removes a known break before it lands in an unrelated card)  ·  Effort: S
- Risks: json is used by every job payload, log line and API response, so the suite plus runtime smoke must pass on 3.x before merge; if a gem pins json < 3, stop after step 1 and record which. Widening `ruby_deprecation_guard.rb` to gem-located warnings triggered from our specs is a useful follow-up but a separate change. Touches schema: no. iOS: no. Not a hard stop; not gate_integrity.

## I-072: Two JS packages left behind by an old advisory fix are direct dependencies that nothing uses
- Kind: health
- Source: maintainer
- Status: new
- Problem: `package.json:19` `"immutable": "^4.3.8"` and `package.json:23` `"picomatch": "^2.3.2"` are runtime `dependencies`, but no file in `app/javascript`, `esbuild.config.mjs`, `script/*.mjs`, `e2e/` or the stylesheets imports them, and no package in `yarn.lock` asks for those majors any more: sass now pulls `immutable "^5.1.5"` (yarn.lock:1864) and every picomatch user asks for `^4` (yarn.lock:475, :1964, :2051, :2076). History: commit 5dbfb8cf (2026-07-05) added them as yarn `resolutions` to force patched sass-toolchain transitives (ReDoS, prototype pollution); dd5a8ce1 (2026-12-10) also copied them into `dependencies`; the resolutions have since gone, leaving the two direct entries. `yarn outdated` lists both as majors (immutable 4.3.9 -> 5.2.1, picomatch 2.3.2 -> 4.0.7), and `yarn audit` (0 vulnerabilities, 327 packages today) keeps auditing two copies.
- Risk if ignored: small but steady. They look like real runtime dependencies, so a maintainer reading `yarn outdated` plans two needless major upgrades, and a future advisory in immutable 4 or picomatch 2 (both old majors) would flag the app for code it never runs. Two copies of each package sit in node_modules and CI installs.
- Proposal: remove both lines from `package.json`, run `yarn install` so `yarn.lock` drops `immutable@^4.3.8` and `picomatch@^2.3.2`, then `yarn build`, `yarn build:css`, `yarn test`, `yarn lint`, `yarn budget` and `bin/verify`. Nothing else changes. Lockfile-only bumps that `yarn outdated` already shows as wanted (`@playwright/test` 1.65.2 -> 1.66.1, `typescript-eslint` 8.75.0 -> 8.76.0, `sass` 1.108.2 -> 1.109.0) can ride in the same PR if Dependabot's weekly group has not taken them by then; `@material/web` stays pinned at 2.4.1 on purpose.
- Value: low-medium (removes dead dependencies and false upgrade work)  ·  Effort: S
- Risks: if the sass CLI still resolved one of them through hoisting, `yarn build:css` fails at once, which is the check. A Playwright bump changes the cached browser key in CI (ci.yml:482-492), which is expected. Touches schema: no. iOS: no. Not a hard stop; not gate_integrity (package.json/yarn.lock are the `dependencies` area).

## I-073: Three User methods nothing in the app calls, one of them a per-item query waiting to become an N+1
- Kind: health
- Source: maintainer
- Status: carded (S2F-111; Scott approved deleting the tests 2026-12-19)
- Problem: a scan of every `def` in app/models, app/services and app/helpers for names with no caller in app/, lib/, config/ or script/ finds three in `app/models/user.rb`: `User.official_accounts` (:100, `official.order(:id)`; the only official-account code, `FollowGraph#follow_official_accounts` in app/models/concerns/follow_graph.rb:38, uses `User.official` directly), `User#liked?(likeable)` (:108, `likes.exists?(likeable:)`, one query per call; card lists batch like state elsewhere), and `User#angler_details?` (:129, its comment says it decides whether the "About this angler" block renders, but no view contains that block any more). Only specs call them: `spec/models/user_profile_spec.rb:34-46`, and `spec/system/feed_spec.rb:295` and `:351` use `me.liked?` as an assertion helper.
- Risk if ignored: `User` is the auth area in bin/risk-score (20 points), so every card that touches it carries dead lines that reviewers and the mutation tester still have to reason about. `liked?` is the dangerous one: it reads like the right helper for a card's like button, and calling it per card is exactly the N+1 that prosopite then has to catch in review.
- Proposal: delete the three methods and their unit examples in `spec/models/user_profile_spec.rb`; in `spec/system/feed_spec.rb` replace `me.liked?(x)` with `Like.exists?(user: me, likeable: x)` (or `me.likes.exists?(likeable: x)`), so the system assertions stay identical. Run `bin/spec-for app/models/user.rb`, the feed system spec and `bin/rubocop`. No behaviour change.
- Value: low-medium (smaller auth-area model, one N+1 trap removed)  ·  Effort: S
- Risks: none for users. Before deleting, grep `ios/` and `docs/` once more for a caller outside Ruby (none found in app/, lib/, config/, script/, db/). Touches schema: no. iOS: no. Not a hard stop; not gate_integrity (user.rb is scored as auth, so expect the higher risk tier and its required tests).

## I-074: Runtime smoke fails when the 10-minute OperationsCheck cron check-in lands in its Sentry window
- Kind: health
- Source: orchestrator (tech-debt loop thread, 2026-12-17)
- Status: new
- Problem: `script/runtime_smoke/sentry_stage.rb` fails "only events, transactions, sessions and client reports were sent (check_in, event, transaction)" whenever the `OperationsCheck` recurring task (every 10 minutes, Sentry cron `operations-check`) fires during the Sentry stage. Seen three times: S2F-036 (8eafcc7), S2F-038 (3c4a113, 14:40Z) and main 7f84162d (21:30:05Z, 2026-12-17, run 50161497713), which left `CI gate` red on main although the same code passed on 0aaf07f5 a minute earlier.
- Risk if ignored: about one push in ten gets a red `CI gate` for nothing; on main that blocks the releaser's CI check and invites re-runs.
- Evidence: the three logs above; `ALLOWED_ITEM_TYPES` in sentry_stage.rb lacks `check_in`; the failures line up with :x0 minutes.
- Proposal: either allow `check_in` items in that check (cron check-ins carry a monitor slug and status, no user data; the "no secret leaked" check still covers them) or stop the recurring-task scheduler for the smoke run. Prefer allowing check_in, with a spec that a check_in envelope passes and an unknown type still fails.
- Value: medium · Effort: S
- Risks: `script/runtime_smoke/` is a CI check, so this may be gate_integrity (Scott merges).

## I-075: Know where each signup came from, on /admin
- Kind: feature
- Source: scott
- Status: picked (Scott 2026-12-19, thread "Grow users with free marketing": build it; skip gate 0)
- Problem: nothing records how a new angler found Spot2Fish (no `signup_source`, UTM or referrer in the schema), so we can't tell whether SEO pages, share links, invites or the App Store bring signups, and the judge can't cite growth results (strategy theme 5, "Measure it").
- Why anglers would use it: they don't see it; it tells us which free marketing works so we spend effort there.
- Evidence: Scott asked for it 2026-12-19. Q1 metric is new signups per week (work/strategy.md).
- Proposal: an additive `users.signup_source` (plus landing path) captured at sign-up from, in order: a `ref` param carried from share/invite links (`catch_share`, `trip_invite`), `utm_source`, the first public landing page in the session (`/fishing-spots/*`, `/fish/*`, FAQ and other marketing pages = `seo`), the Turbo Native UA (`ios_app`), else `direct`. Store only a short source word and the path without query string; never a full referrer URL or an email. Show signups per week by source on /admin growth. Coordinate with I-021 slice 2 and I-039, which pass `ref`.
- Value: high  ·  Effort: S
- Risks: additive migration only. Don't keep third-party referrer URLs (privacy); cap the stored path length.


## I-076: Bite mode: species buttons jump down after the first tap on phone
- Kind: health
- Source: release
- Status: new
- Fixes: S2F-039
- Problem: on a phone, the first tap adds the Undo button and the "Logged ..." line above the species buttons, pushing them down about 100px, more than one button's height (Largemouth went from y=290 to y=390 at 390px wide). A quick second tap in the same place logs the species above the one meant. The tally and Undo let the angler see and fix it, but on the water with wet hands this is exactly the mis-tap bite mode is meant to avoid.
- Evidence: flag-rollout anglers review of `bite_mode` admins -> pct:25, 2026-12-16 ~03:55Z (approved, follow-up not a hold); 02-bite-open-phone.png vs 03-after-taps-phone.png.
- Proposal: reserve the space for the tally line, the "Logged ..." line and Undo from the first render (fixed-height area, Undo shown disabled before the first catch), so the species buttons never move. Add a system/visual spec that the first species button's position is the same before and after a tap. Minor, same card if cheap: the floating "Mark Spot" button overlaps "Change bait"/"Done" on phone until you scroll.
- Value: medium  ·  Effort: S
- Risks: none (layout only).

## I-077: What works here panel: give it Material 3 styles before it reaches members
- Kind: health
- Source: release
- Status: new
- Problem: the `spot_patterns` flag review (off -> admins, 2026-12-16, flag-reviewer-anglers) found that `.m3-spot-patterns` has no styles in any stylesheet. The panel's list shows the browser's default indented layout instead of the Material 3 card style used elsewhere, and on phones it wraps into a long column. The "Last catch" label has no colon while the others do. In the empty state, the tonal "Log a catch here" button inherits the large empty-state icon size, so it shows a big plus inside an oversized pill.
- Why anglers would use it: the panel is meant to be glanced at on the water; a tidy, compact layout on a phone is the point of it.
- Evidence: screenshots in /mnt/project-files/flag-reviews/spot_patterns/admins-2026-12-16/ (01-patterns-ready-phone.png, 02-patterns-empty-phone.png and their desktop/dark versions); `app/views/spots/_patterns.html.erb`; no `spot-patterns` selector under `app/assets/stylesheets`.
- Proposal: add a `components/_spot_patterns.scss` (or extend the spot card styles) with an M3 list layout that stays compact at 390 px, light and dark; make the labels consistent ("Last catch:"); size the empty-state button's icon like other tonal buttons. Visual diff of spots#show on phone and desktop. Must ship before `spot_patterns` goes past admins (with S2F-061 and the I-018 admin metric card).
- Value: medium  ·  Effort: S
- Risks: view/CSS only; no data, privacy or flag-registry change.

## I-047: Retire flag lapsed_anglers_admin
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `lapsed_anglers_admin` (the lapsed-angler counts on /admin) has been on for everyone since 2026-12-14T01:43:42Z, more than 3 days, and `bin/flag cleanup` (run 2026-12-17 09:56Z) lists it as `retire`. A flag that never changes again is dead code and one more branch to read. (Replaces PR 329, whose I-042 number collided with the Ruby 3.4 idea.)
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main 5b85a23: stage on, cleanup "on for everyone for 3 days".
- Proposal: remove the `FeatureFlag.enabled?(:lapsed_anglers_admin, current_user)` check in app/views/admin/dashboard/index.html.erb (always render the win-back section) and the off path, update the comment in app/views/admin/dashboard/_winback.html.erb, delete the flag-off spec in spec/requests/admin_spec.rb and keep the "shown" specs green, delete its `docs/feature_flags.yml` entry. Keep the feature.
- Value: low  ·  Effort: S
- Risks: none for anglers (admin-only panel already on). Touches schema: no. iOS: no.

## I-054: Retire flag welcome_back
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `welcome_back` (the welcome-back card on the feed for anglers returning after 30+ days) has been on for everyone since 2026-12-15T04:33:42Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-18 06:44Z) lists it as `retire`. A flag that never changes again is dead code and one more branch to read.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main e5dd546: stage on, cleanup "on for everyone for 3 days".
- Proposal: remove the `FeatureFlag.enabled?(:welcome_back, current_user)` check in app/controllers/concerns/welcome_back_card.rb (and its comment) and in app/views/admin/analytics/engagement.html.erb (always render the welcome-back stats), delete the flag-off examples and `FeatureFlag` stubs in spec/controllers/concerns/welcome_back_card_spec.rb and spec/requests/feed_welcome_back_spec.rb and keep the "shown" specs green, delete its `docs/feature_flags.yml` entry. Keep the feature.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone). Touches schema: no. iOS: no.

## I-055: Trip forecast card: style it and keep it short on phone before it reaches members
- Kind: health
- Source: release
- Status: carded (S2F-155)
- Problem: the flag-rollout anglers review of `trip_forecast` (off -> admins, 2026-12-18) found the card unstyled: no stylesheet defines the `trip-forecast__*` classes, so spot names render as small h6 text and periods as plain browser bullets. On a 390px phone, 2 spots over 3 days already make the card about 770px tall and push the trip's spot cards off screen; 5 spots over 7 days would be up to 70 lines. The forecast also lists spots in a different order (by name) from the spot cards below it.
- Why anglers would use it: the forecast is the thing they check the night before; it has to be scannable at a glance on a phone without burying the spots.
- Evidence: anglers reviewer screenshots in work/flag-reviews/trip_forecast/ (02-soon-phone.png, 03-soon-dark-phone.png), run against the e2e NWS stub. Break reviewer note: one slow NWS success near the 8s call budget can hold a request about 20s (budget is checked only before each call); check real timings before pct:25.
- Proposal: add Material 3 styles for the card in a `components/_trip_forecast.scss` partial (light and dark), lay it out as one compact row per day per spot (or the first spot open and the rest collapsed), and order spots the same way as the trip's spot cards. Keep the NWS credit line. Visual diff on phone and desktop.
- Value: medium (gate for pct:25)  ·  Effort: S
- Risks: view and CSS only. Touches schema: no. iOS: indirectly (web layout in the shell).

## I-056: Retire flag signed_unsubscribe
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `signed_unsubscribe` (the signed one-click /unsubscribe link in every email footer) has been on for everyone since 2026-12-15T07:58:32Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-18 09:44Z) lists it as `retire`. A flag that never changes again is dead code, and here it keeps the old /email_enroll footer path alive in every mailer.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main adc57ba: stage on, cleanup "on for everyone for 3 days".
- Proposal: in app/mailers/application_mailer.rb drop the `FeatureFlag.enabled?(:signed_unsubscribe, user)` check (and its comment) so the footer always carries the signed /unsubscribe link; remove the flag-off ("/email_enroll form") examples and the `FeatureFlag` stubs for it in the mailer specs (ai, engagement, feature_announcement, photo_moderation, report, trophy_beaten, unsubscribe_headers, welcome_emailer, winback) and keep the "on" examples green; delete its `docs/feature_flags.yml` entry. Keep the feature.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone). Touches schema: no. iOS: no.

## I-081: Trips journey on the phone viewport sometimes never gets its second spot row after "Add Spot"
- Kind: health
- Source: developer
- Status: new
- Problem: `e2e/journeys.spec.ts:468` "trips: create with spots, only the creator can delete, invites send nothing" [journeys-mobile] hit the 2-minute test timeout on PR #337 (head e36d44d, card S2F-089), which touches no trip, form, view or JavaScript code. The run stalled at `chooseSpot(1, ...)` (journeys.spec.ts:502 -> 498 -> `chooseOption`, e2e/support/journey.ts:134/137) "waiting for locator('.nested-form-wrapper md-outlined-select').nth(1)". So the first row's spot was chosen and the "Add Spot" click (journeys.spec.ts:501, `nested-form#add`) returned without error, but no second `.nested-form-wrapper` row ever appeared. The same test passed on [journeys-desktop] in that run, at the PR's previous head 801c465 and on other PRs; the head commit only changed spec/models and spec/requests.
- Evidence: CI run 50182449540, job 154758616413 (`gh api repos/scottmascio2115/spot2fish_v7/actions/jobs/154758616413/logs`), 2026-12-17; 1 failed, 176 passed. The playwright-report artifact (screenshots, trace) could not be downloaded from the developer sandbox (blob host refused by the proxy), so the page state at the stall is unseen. Locally on e36d44d, `bin/e2e --no-build e2e/journeys.spec.ts -g "trips: create with spots" --project=journeys-mobile --project=journeys-desktop --repeat-each=5`: 10 of 10 passed (caveat: the local Chromium is build 1243, CI uses 1255).
- Likely cause (unproven): the same family as I-031 and the "Save straight after choosing a visibility" journey. `chooseOption` returns as soon as the option is clicked, while the select's menu is still animating closed; on the phone viewport the menu can sit over the "Add Spot" button just below the first row, so Playwright's click lands on (or is swallowed by) the closing menu or the select's focus restore and `nested-form#add` never runs. A test that waits for no signal after the click then waits two minutes for a row that will never come.
- Proposal: reproduce with `--repeat-each 20 --retries=0` on journeys-mobile under CPU throttling (as done for I-031); if confirmed, make `chooseOption` also wait for the select's `closed` event before returning, and have the test wait for the row count to reach 2 right after "Add Spot" with a short expect timeout so a lost click fails fast and names itself. If the click is lost for real users too (a tap on "Add Spot" while the menu closes does nothing), fix the form and say so. Add a row to docs/test_reliability.md.
- Evidence (2): 2026-12-19 on desktop too: [journeys-desktop] e2e/journeys.spec.ts:585, PR 354 head 71761a2 (S2F-084, no trips code), job 155720748907; same stall at the second `.nested-form-wrapper md-outlined-select`.
- Value: medium  ·  Effort: S
- Risks: e2e only unless the app drops the tap. Must not be loosened, skipped or retried (docs/test_reliability.md rules 6 and 8). Each occurrence turns CI gate red on an unrelated PR.

## I-082: An angler can always delete their own bite report
- Kind: health
- Source: reviewer (S2F-090, PR 348)
- Status: new
- Problem: `SpotReportsController#destroy` first loads the spot through `viewable_by?`, the block check and the under-review check, so an author who has lost sight of the spot (share removed, blocked either way, spot under review) gets 404 and cannot delete their own report, while the spot's owners may still see it for 7 days.
- Proposal: let destroy find the report from `current_user.spot_reports` alone (author always may delete), keep create's checks as they are; request specs for each lost-access case.
- Value: medium (privacy: the author controls their own words)  ·  Effort: S
- Risks: must not let anyone but the author delete; the ownership sweep spec rule for destroy changes with it.

## I-083: Mutation testing for SpotReportsController
- Kind: health
- Source: reviewer (S2F-090, PR 348)
- Status: new
- Problem: the new controller decides who may post or delete a bite report, but has no `config/mutation.yml` subject (left out of S2F-090 so that PR had only one gate_integrity stop). A 100/100 coverage floor holds it meanwhile.
- Proposal: add a subject for `SpotReportsController#set_viewable_spot`, `#spot_report_params`, `#destroy`, checked by spot_reports_spec and ownership_sweep_spec, plus the path in .github/workflows/mutation.yml.
- Value: medium  ·  Effort: S
- Risks: gate_integrity paths: needs Scott's OK to merge.

## I-057: Fixed "Mark Spot" button covers the end of the bite-report ice disclaimer on phones
- Kind: polish
- Source: qa (S2F-090, PR 348)
- Status: carded (S2F-112, PR 364, released v245 2026-12-20; Scott asked for it before spot_bite_reports went to admins)
- Problem: on Pixel 7 at the bottom of a spot page, the fixed "Mark Spot" button (715-763px) covers the end of the state-agency ice line (683-722px). Same family as the /trophies "Mark Spot" overlap noted in flag rollout.
- Proposal: bottom padding on pages with the fixed button (or on the bite-reports section) equal to the button's height; e2e check that the disclaimer's last line is not under the button at 390px.
- Value: medium (safety copy must be readable)  ·  Effort: S. Fix before spot_bite_reports widens past admins.

## I-058: spot_patterns "renders no coordinates in the panel" spec flakes on random coordinates
- Kind: health
- Source: developer (S2F-091)
- Status: new
- Problem: `spec/requests/spot_patterns_spec.rb` "renders no coordinates in the panel" failed once locally (seed 44066): the factory's random coordinates rounded to "2.5", which matched a "12.5" catch length in the panel. Passes on rerun.
- Proposal: give the spec fixed coordinates with digits that can't appear elsewhere in the panel, or match coordinates as whole tokens (word boundaries / full lat,long pair).
- Value: medium (unrelated PRs go red)  ·  Effort: S. Must not loosen the privacy check.

## I-059: Runtime smoke fails when OperationsCheck logs "no Scheduler process is registered" after the hot restart
- Kind: health
- Source: reviewer (S2F-092, PR 347)
- Status: new
- Problem: Runtime smoke run 50447198141 on PR 347 head ae58b8c failed only on the "no error logged while serving" rule: right after the SIGUSR2 hot restart in single mode, the OperationsCheck recurring job logged `[operations] queue unhealthy: no Scheduler process is registered`. Every Puma assertion passed; same workflow green on main 17a6323 and the card's earlier heads. The diff touches no job, Puma or queue code. Agents cannot re-run a failed job here (rerun-failed-jobs answers 403), so one flake costs a whole catch-up cycle.
- Proposal: reproduce with script/runtime_smoke.rb in a loop; most likely OperationsCheck runs before the restarted Solid Queue supervisor registers its scheduler. Either give OperationsCheck a short grace period after boot/restart before it calls the queue unhealthy, or have the smoke wait for the scheduler's registration before the serving window. Do not loosen the "no error logged" rule.
- Value: high (unrelated PRs go red, no re-run)  ·  Effort: S

## I-066: "New Spot" button on the empty Want to try filter looks broken
- Kind: polish
- Source: qa (S2F-084, PR 354)
- Status: new
- Problem: on /spots?filter=want_to_try with no marked spots (S2F-083 empty state), the "New Spot" button renders as a large faded icon inside a tonal pill. Screenshot taken in QA at desktop width.
- Proposal: use the same m3-btn markup as the main My Spots empty state; visual check at phone and desktop width.
- Value: low  ·  Effort: XS. Fix before want_to_try_spots widens past admins.

## I-121: Personal best notice contradicts itself on a heavier tie, and any length beats a weight-only fish
- Kind: health
- Source: release
- Status: new
- Problem: the flag-rollout anglers review of `personal_bests` (off -> admins, 2026-12-22) approved admins but would hold pct:25 on two cases. (1) Same length, heavier fish: logging 22 in / 7 lb after 22 in / 6 lb says "New personal best Largemouth Bass: 22 in (was 22 in, December 2026)", so the notice hides the weight that improved. (2) Any length outranks a weight-only catch: a 9 in smallmouth logged after a 5 lb one says "New personal best Smallmouth Bass: 9 in (was 5 lb, December 2026)" and takes the PB chip from the 5 lb fish.
- Why anglers would use it: a personal best is only worth celebrating if it is right; anglers who only weigh their fish would see a small fish crowned over their real best.
- Evidence: reviewer screenshots same-length-heavier-phone.png and small-measured-beats-weight-only-phone.png (project files, flag-reviews/personal_bests/admins-2026-12-22/). `PersonalBests.announcement_for`, `ORDER_SQL` and `sort_key` in app/services/personal_bests.rb; spec/services/personal_bests_spec.rb pins both messages, so the specs change with the fix.
- Proposal: name the measure that improved when the lengths are equal (for example "22 in, 7 lb (was 22 in, 6 lb, ...)"). Decide a rule for species with mixed measures, for example: a catch with only a length never announces over, or takes the chip from, a weight-only best it cannot be compared with. Keep `ORDER_SQL` and `sort_key` in step (SpotPatterns ranks with the same rule).
- Value: medium (gate for pct:25)  ·  Effort: S
- Risks: SpotPatterns shares the ranking, so check its panel too. Touches schema: no. iOS: no.

## I-122: Retire flag winter_species_content
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `winter_species_content` (winter section on species pages and the winter line on the best-times page) has been on for everyone since 2026-12-19T07:23:47Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-22 07:24Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main d3538ca: stage on, cleanup "on for everyone for 3 days".
- Proposal: drop `winter_species_content?` (helper and method) from app/controllers/base_public_controller.rb and its uses in app/controllers/fish_controller.rb (including the cache key part), app/controllers/marketing_controller.rb (drop `winter_line_for_this_visitor_only?` too, so the best-times page is always publicly cached) and app/views/fish/show.html.erb; update the comment in app/views/fish/_winter.html.erb; remove flag-off examples and stubs for it in the specs (marketing, fish, public_pages_http_cache) and in e2e/pages.spec.ts, and keep the "on" examples green; delete its `docs/feature_flags.yml` entry. Keep the feature and the ice safety notice.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone); public pages must keep their HTTP caching. Touches schema: no. iOS: no.

## I-087: After posting a bite report the phone lands at the top of the spot page
- Kind: polish
- Source: flag-review (spot_bite_reports off -> admins, 2026-12-20)
- Status: new
- Problem: the create redirect points at `#bite_reports`, but Turbo follows it by fetch and drops the fragment, so on a phone the angler lands at the top of the spot page and has to scroll back down to see "Your bite reports here". Shots: /mnt/project-files/flag-reviews/spot_bite_reports/admins-2026-12-20/08-posted-phone.png.
- Proposal: after a successful post, scroll the own-list section into view (turbo_stream replace of the card + list, or a small Stimulus scroll on the flash), e2e on journeys-mobile.
- Value: medium  ·  Effort: S. Not a hold for admins; worth fixing before pct:25.

## I-123: Retire flag smart_catch_form
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `smart_catch_form` ("Log a catch" opens with your usual species on top, the spot of your catch from the last 12 hours and its recent bait) has been on for everyone since 2026-12-19T12:57:14Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-22 15:44Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main 95300df: stage on, cleanup "on for everyone for 3 days".
- Proposal: drop `smart_catch_form?` and its three uses in app/controllers/catches_controller.rb (`new`, `create`, the usual-species list; keep the new/create action check there); drop the flag wording in the comments of app/services/smart_catch_defaults.rb, app/javascript/controllers/catch_prefill_controller.js and app/views/admin/dashboard/_smart_catch_form.html.erb, and in docs/app_map.yml; remove flag-off examples and `FeatureFlag` stubs for it in spec/requests/catches_spec.rb and spec/requests/admin_spec.rb and keep the "on" examples and the e2e journey green; delete its `docs/feature_flags.yml` entry. Keep the feature, the `logged_via` prefill markers and the /admin panel (`smart_catch_form_stats`), which are not flags.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone); the form must still read only the angler's own catches and spots. Touches schema: no. iOS: no.

## I-088: A refused bite report re-renders the spot page without Mark Spot and the Spots tab highlight
- Kind: polish
- Source: flag-review (spot_bite_reports off -> admins, 2026-12-20)
- Status: new
- Problem: when a post is refused ("Choose how the bite was.", or a repeat within 6 hours), the re-rendered spot page has no Mark Spot button and the bottom nav no longer highlights Spots, likely because the page renders under the create action (`show_mark_spot_fab?` and the nav key off action/controller). Shots: .../admins-2026-12-20/06-no-bite-error-phone.png, 12-repeat-error-phone.png.
- Proposal: treat the spot_reports create re-render like spots#show for the FAB and the nav highlight; request spec for the body class and the active tab.
- Value: low  ·  Effort: S

## I-084: Retire flag trophy_beaten_notice
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `trophy_beaten_notice` (email + push to an angler whose trophy was beaten) has been on for everyone since 2026-12-17T01:03:20Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (runs 2026-12-20 03:44Z and 06:44Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main 1f082db and 0368bee: stage on, cleanup "on for everyone for 3 days".
- Proposal: drop the flag check in app/services/trophy_beaten_notice.rb (`FLAG` and rule 6 of its header) and the matching comment in app/jobs/trophy_beaten_notice_job.rb; drop the `FeatureFlag.enabled?(:trophy_beaten_notice, ...)` wrapper in app/views/admin/dashboard/index.html.erb so the trophy-notices panel always shows; remove `'trophy_beaten' => :trophy_beaten_notice` from `EmailPreferences::SWITCH_FLAGS` so its settings switch always shows; remove flag-off examples and `FeatureFlag` stubs for it in the specs (trophy_beaten_notice service/job, email_preferences, admin dashboard, profile edit, one-click unsubscribe, email preferences QA) and keep the "on" examples green; delete its `docs/feature_flags.yml` entry. Keep the feature.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone). Touches schema: no. iOS: no.

## I-085: Retire flag winback_email
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `winback_email` (the one-time recap email to lapsed anglers) has been on for everyone since 2026-12-17T01:59:19Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (runs 2026-12-20 03:44Z and 06:44Z) lists it as `retire`.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main 1f082db and 0368bee: stage on, cleanup "on for everyone for 3 days".
- Proposal: drop `FLAG` and the per-recipient flag check in app/jobs/winback_email_job.rb (and the `ANY_ADMIN` probe if nothing else uses it), the flag comments in app/mailers/winback_mailer.rb and config/recurring.yml; drop the `winback_email` checks in app/controllers/admin/dashboard_controller.rb (preview), app/views/admin/dashboard/index.html.erb and app/views/admin/analytics/engagement.html.erb; remove `'winback' => :winback_email` from `EmailPreferences::SWITCH_FLAGS`; delete spec/config/winback_flag_default_spec.rb and the flag-off examples/stubs in the job, mailer, admin and email-preference specs, keeping the "on" examples green; delete its `docs/feature_flags.yml` entry. Keep the feature, its 90-day cap, opt-out and the `winback_email_sent_at` column (not a flag). The 1,500/day email budget check stays.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone); the job's send volume must not change. Touches schema: no. iOS: no.

## I-086: Retire flag bite_mode
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `bite_mode` (the big-button screen on an own spot that logs a private catch per tap) has been on for everyone since 2026-12-17T04:14:05Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-20 06:44Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main 0368bee: stage on, cleanup "on for everyone for 3 days".
- Proposal: drop the `FeatureFlag.enabled?(:bite_mode, current_user)` guard in app/controllers/bite_mode_controller.rb and the flag wording in its header comment and in config/routes.rb; drop the `FeatureFlag.enabled?(:bite_mode, ...)` wrapper in app/views/spots/show.html.erb so the Bite mode entry always shows on an own spot; update the comment in app/views/admin/dashboard/_bite_mode.html.erb; remove flag-off examples and `FeatureFlag` stubs for it in the specs (bite_mode, bite_mode_qa, catches, spot_patterns, admin, smart_catch_defaults and any other spec that stubs it) and keep the "on" examples green; delete its `docs/feature_flags.yml` entry. Keep the feature and the owner-only check.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone). Touches schema: no. iOS: no.

## I-089: Retire flag spot_patterns
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `spot_patterns` (the "What works here" panel on an own spot, plus the panel's "Log a catch here" link) has been on for everyone since 2026-12-18T04:47:32Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-21 06:44Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main c112038: stage on, cleanup "on for everyone for 3 days".
- Proposal: drop the `FeatureFlag.enabled?(:spot_patterns, ...)` checks in app/services/spot_patterns.rb (`visible_to?` keeps only the owner/co-owner rule) and in app/controllers/catches_controller.rb (`from_spot_patterns?` and the spot preselect guard), and the flag wording in comments there and in app/views/spots/_patterns.html.erb and app/views/admin/dashboard/_spot_patterns.html.erb; remove flag-off examples and `FeatureFlag` stubs for it in the specs (spot_patterns, catches, admin and any other spec that stubs it) and keep the "on" examples green; delete its `docs/feature_flags.yml` entry. Keep the feature, the owner-only rule, `logged_via: 'spot_patterns'`, `users.spot_patterns_seen_at` and the /admin panel (not flags).
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone); non-owners must still never see the panel. Touches schema: no. iOS: no.

## I-110: 2027 fishing goals: set a few New Year goals and watch your own logbook fill them in
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: in late December anglers make resolutions ("catch a musky", "10 species this year", "fish 30 days", "a 25-inch walleye"), but they live in their heads or a notebook. Spot2fish already holds the catches that would prove them, and nothing connects the two, so January (the slowest logging month) gives no reason to open the app.
- Why anglers would use it: New Year's week on the couch, picking 3 goals for the season; then every time they log a fish the goal bar moves ("7 of 10 species", "walleye PB 23.5 of 25 in"). On a slow ice day, "one more day on the water this month keeps you on pace" is a reason to log the perch they did catch.
- Evidence: creative bet, seasonal. The Q1 goal is weekly logging, and January is the quietest open-water month. Market 2026-12-17 section 4 notes record stories keep drawing readers, and the BassResource journal thread (about 17 of 22 keep a record) shows anglers already track themselves. No fishing app we've read (market 2026-12-15 to 12-17) offers personal season goals.
- Proposal: Slice 1 (S): one additive table `angler_goals` (user_id, year, kind enum species_count/catch_count/days_fished/species_size, fish_id nullable, target decimal, timestamps; at most 5 per angler per year). A "2027 goals" card on the angler's own logbook (catches index) with 4 goal templates and a progress bar each, computed at render time from the angler's own catches in that year, private ones included (one grouped query, no N+1): distinct species, catch count, distinct `caught_at` dates, max length of a species. Owner-only; never shown on profiles or the feed. Behind flag `fishing_goals`. Admin metric: anglers with a goal and their share active this week (AdminMetrics, counts only). Slice 2 (S, later): a one-line "Goal reached" note in the catch create Turbo Stream when a catch completes a goal.
- Value: medium  ·  Effort: S
- Risks: one additive migration. Private by design (a goal can hint at a target water only through a species, no spot field). Undo: flag off hides the card; rows are inert. Must not double as a public leaderboard (that's I-060's job, public catches only).

## I-111: Lend a spot: share a spot with one buddy for a few days, then it closes again
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: an angler wants to put a buddy on their honey hole for this weekend's ice trip, but sharing today (`SpotShare`, picked in the spot form from people they follow) is forever until they remember to undo it. So they either don't share, or text a screenshot, which is permanent and leaves the app.
- Why anglers would use it: Friday night, a buddy asks "where were you getting those crappies?" The owner taps "Lend for 3 days", the buddy sees the spot with its exact pin through Sunday, and Monday it quietly goes back to private. Generous without giving the spot away for good.
- Evidence: creative bet. Strategy "who it's for" is anglers who share "with a small crew of people they know, without broadcasting their best spots"; Fishbrain complaints about unclear spot visibility (market 2026-12-17 section 3) show anglers care who can see a spot. No app in the market reports offers time-limited sharing.
- Proposal: Slice 1 (S): an additive nullable `spot_shares.expires_at`. On `spots#show` for the owner, a "Lend this spot" action picks one angler they follow (the same `current_user.following` rule as `shared_user_ids`) and 1, 3 or 7 days; it creates the share with `expires_at` and, if the spot is private, the spot's existing visibility rules treat an unexpired share like a share. Every read of shares (`Spot` visibility scope, policy checks) filters `expires_at IS NULL OR expires_at > now`, so expiry needs no job; a daily recurring task only deletes expired rows. The owner sees "Lent to X until Sun" with an "End now" button; the borrower sees "Lent to you until Sun". Behind flag `lend_a_spot`. Admin metric: lends created in 7 days and borrowers who logged a catch at a lent spot (counts only).
- Value: medium  ·  Effort: S
- Risks: spot privacy is the whole point: the `spot-privacy` skill and `/privacy-audit` must check that every path that grants exact coordinates (show, map JSON, trips, feed cards, iOS bridge) honours expiry, with specs for "expired share = fuzzed/forbidden". Be honest in the UI that a borrower can still write the pin down. Private spots currently changing visibility to `shared` must not stay `shared` after expiry (store the lend separately from the owner's own visibility choice). One additive migration. Blocks must end a lend at once.

## I-112: Who's bringing what: a shared gear list on the trip page
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: an ice trip needs an auger, a shanty, a heater, flashers, tip-ups, minnows, and someone always forgets the propane. Crews sort this out in a group text that's buried by Saturday. The trip page has dates, spots and a forecast (S2F-081) but nothing about the gear.
- Why anglers would use it: the night before, the crew opens the trip, sees "Auger: Mike, Minnows: (nobody)", claims the minnows, and checks it off at the bait shop. It's a reason for every member to open the app before the trip (theme 4), and it brings them to the trip page where the spots and forecast already are.
- Evidence: creative bet. Market 2026-12-17 section 2 shows ice anglers planning around wind and gear; the trip forecast card (S2F-081) already makes the trip page the place crews plan.
- Proposal: Slice 1 (S): one additive table `trip_items` (trip_id, name up to 60 characters, claimed_by_id nullable, packed boolean, position, timestamps; at most 40 per trip). A "Gear" card on `trips#show` for trip members only: add an item, "I'll bring it" claims it, a checkbox marks it packed, the adder or the trip creator removes it. Turbo Stream updates, no Action Cable. A "Start from ice list" / "Start from open-water list" button fills a short committed template from `db/data/trip_gear_templates.yml`. Behind flag `trip_gear_list`. Admin metric: trips with a gear list and the share of their members who claimed an item.
- Value: medium  ·  Effort: S
- Risks: one additive migration. Most valuable once trips have more than one member, so it should ship after I-039 (trip invite link, picked by Scott); until then it is a personal packing list, still useful. Item names are user text visible only to trip members: no feed exposure, no moderation surface beyond members. Undo: flag off hides the card.

## I-113: My baits: what each lure has caught for you, and a way to tidy up the spellings
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: `catches.bait_used` is free text, so one angler's logbook holds "jig", "Jig & minnow", "jig n minnow" and "pink jig" for the same thing, and the stats built on it (What works here, smart catch form, bite mode bait) split. There's no place that answers "which of my baits actually catches fish, of what, and when?"
- Why anglers would use it: winter is when anglers reorganize the tackle box and restock for spring. Opening "My baits" shows "Pink tungsten jig: 41 fish, 4 species, best Jan-Feb" and "Crankbait: 3 fish in 2 years", which is what to buy more of and what to stop carrying. On the water, the cleaner bait names make the smart catch form's suggestions right more often.
- Evidence: market 2026-12-17 section 3 (BassResource journal thread: anglers keep logs to learn what works; "keep it simple or you'll stop"). I-018 (What works here) and I-025 (smart catch form, S2F-100) already fold bait names per spot; this gives the same folding a home across all spots.
- Proposal: Slice 1 (S): `GET /logbook/baits`, owner only, from the angler's own catches (private included) grouped by the same case- and space-folded bait key `SpotPatterns#top_baits` uses (extract it into one shared helper first): catch count, species count with the top 3, best months, biggest fish, and the number of different spots (a count, never names or locations). Slice 2 (S): "Merge into..." on a bait row renames `bait_used` on that angler's own catches only (one `update_all` scoped to `current_user.catches`, confirm dialog with the count). Behind flag `my_baits`. Admin metric: anglers who opened the page and merges done in 7 days.
- Value: medium  ·  Effort: S
- Risks: no migration for slice 1. The merge in slice 2 rewrites the angler's own data in bulk: scope strictly to the owner, show the count before confirming, and note it in the card's ownership specs. No spot names in the bait rows, so nothing about where is exposed even if the page is screenshotted.

## I-114: Fishing now: a one-tap trip timer that logs hours fished and blank days, and shows fish per hour
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a logbook made of catches only remembers good days. When an angler sits on the ice for 4 hours and gets two bites, nothing is recorded, so their own history says the spot is great when it isn't, and "2 fish" reads the same whether it took 30 minutes or 6 hours.
- Why anglers would use it: arriving at the lake, tap "Fishing now" on the spot page; leave, tap "Done" (or it stops itself after 12 hours). The outing records hours fished at that spot, and catches logged during it attach to it. Later, the spot's What works here panel can say "1.8 fish per hour in January, 0.3 in March" and "skunked 2 of 9 trips", which is the honest answer to "is this spot worth the drive this weekend?".
- Evidence: market 2026-12-17 section 3: in the BassResource journal thread about 6 of 22 log start and end times or hours fished, only 1 tracks failed outings on purpose, and "blank days mostly go unrecorded, so a log only remembers good days". Bite reports (I-053) cover blank days for the crew; this covers them for the angler's own record. No app in the market reports shows catch rate per hour from your own log.
- Proposal: Slice 1 (M): one additive table `outings` (user_id, spot_id, started_at, ended_at nullable, timestamps; one open outing per angler, partial unique index). A "Fishing now" button on `spots#show` for spots the angler owns or can see, and a "Done" chip in the app bar while an outing is open (also on the bite mode screen). An outing still open after 12 hours is closed at started_at + 12h by the next read, no job needed. Catches don't get a foreign key in slice 1: an outing's catches are the angler's catches at that spot with `caught_at` in its window, computed in one query. Owner-only "Last outings" list on the spot page: date, hours, catches, fish per hour, "skunked" when zero. Behind flag `fishing_now`. Admin metric: outings started in 7 days and the share that ended with at least one catch. Slice 2 (S): fish per hour and skunk rate in the What works here panel.
- Value: high  ·  Effort: M
- Risks: one additive migration. Outings store only spot id and times, owner-only, never in the feed or on profiles (they would reveal when someone is at a spot, which is a stalking risk: never show "fishing now" to others without a separate, Scott-approved idea). Whether an outing counts as "active" is Scott's call in work/strategy.md, not the card's. iOS shell renders the web button, no native work.
