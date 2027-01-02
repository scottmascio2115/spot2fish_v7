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
- Status: done (every card released 2026-12-27, flag catch_share_link at admins; S2F-160 to S2F-177, 2026-12-21; picked by Scott 2026-12-19, thread "Grow users with free marketing": build it; skip gate 0)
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
- Status: released (S2F-200 to S2F-206; flag offline_catch_queue at admins)
- Problem: plenty of good water has one bar or none. Today, if an angler taps Save on the catch form or a species button in bite mode while the signal is gone, the request fails, the catch is lost, and nothing tells them. On a weak-signal day the logbook misses exactly the fish they cared about, and a failed save teaches them not to bother at the water.
- Why anglers would use it: you opened the spot at the truck where you had signal, walked down the bank, and the bite turned on. Each tap still says "Saved on this phone, will send when you have signal (2 waiting)". Back at the truck the badge clears and the catches are in your logbook with the times you caught them, not the time they uploaded.
- Evidence: creative bet, backed by the strategy and the market. Strategy theme 2 (fit 5) names "works ... on weak signal" and gives "offline queue" as an example. work/market/2026-12-16.md section 2: Fishing Knots Pro stays installed because it works with no signal, and "Spot2fish has no offline mode (known since 2026-12-15)". The bite-mode card left it out on purpose (work/cards/S2F-039-bite-mode-screen.md, out of scope: "Offline logging"). No app/javascript controller stores anything locally today (only the theme toggle uses localStorage).
- Proposal: Slice 1 (M): a Stimulus `offline-queue` controller on the bite-mode species buttons and the catch form (text fields only, no photo). When the POST fails with a network error, it stores the fields plus a client-made UUID and the tap time as `caught_at` in localStorage, shows the waiting count, and replays the queue on the `online` event and on the next page load. One additive migration adds `catches.client_uuid` (nullable string) with a unique index on `[user_id, client_uuid]`, so a replay that already landed is answered as a success and never makes a duplicate. The server still applies `catch_params` and bite mode's own-spot check on replay, so a queued spot the angler no longer owns is refused and shown as "couldn't send". Slice 2 (M, web only): a service worker that caches the bite-mode page for spots opened in the last day, so the page can load with no signal at all. Flag `offline_catch_queue`.
- Value: high  ·  Effort: M (slice 1)
- Risks: slice 1 only helps when the page loaded while there was signal; say so in the UI rather than promise full offline. The iOS shell's WKWebView keeps localStorage but supports service workers only for app-bound domains, so slice 2 may be web-only and the iOS part is a card for Scott. A queued catch sits in the phone's localStorage until sent: store only species, spot id, bait, size and time (no coordinates) and clear it on sign-out, so a shared phone never shows another angler's queue. Replays must keep `caught_at` from the tap but the server must cap it (not in the future, not older than 7 days). Additive migration, safe for `db/rollback_safety.yml`. No API, no AI. Admin metric: catches created by replay per week (count rows with `client_uuid` whose `created_at` is more than 2 minutes after `caught_at`), next to weekly active anglers.

## I-037: Your season on the water: a private year-in-review from your own logbook
- Kind: feature
- Source: brainstormer
- Status: carded (S2F-240, S2F-241; judge 2026-12-30, 3.7; slice 1 without the feed card, streak and cache, conditions in work/decisions.md)
- Problem: a season of logging ends with nothing to show for it. The logbook is a list, the Trophy Case belongs to a handful of anglers, and nobody looks back at what the year taught them. The BassResource "do you keep a log" thread in the market report says loggers stop when the effort doesn't pay off.
- Why anglers would use it: in late December or a January cabin-fever evening, you open "Your 2026 on the water": 63 catches, 9 species, best month September, your most-fished spot and what worked there, your top three baits, your biggest fish of each species, your longest run of weeks with a catch, and the first and last fish of the year. At the bottom: "Missing a fish? Log it" and "Start your 2027 log". It turns a year of taps into a story you want to keep adding to.
- Evidence: creative bet, timed to the calendar (today is 2026-12-16, and Q1 is when anglers plan the new season). work/market/2026-12-16.md section 3 (logging motivation fades; the anglers who keep going say it helps them compare seasons) and section 4 (ASA/OIA 2026: fishing is becoming occasional, 68% fish 11 times a year or fewer, so the log needs a payoff and a reason to return between trips). Catches carry everything needed (`caught_at`, `fish_id`, `spot_id`, `bait_used`, `length`, `weight`, indexed on `[user_id, caught_at]`).
- Proposal: Slice 1 (S): `GET /logbook/:year` (owner only, current and last year), a Material 3 page of cards computed from `current_user`'s own catches in that year, private ones included: totals, species count with the best of each, catches by month (a small Chartkick-free bar row in plain HTML/CSS), most-fished spot by name with its catch count, top baits (case- and whitespace-folded), longest weekly streak, first and last catch. An empty or thin year (under 3 catches) shows "Log your next catch to start your 2027 story" instead. Linked from the logbook header and, while the flag is on in December and January, a dismissible card on the feed. Slice 2 (S): a "Share my season" card with numbers and species only (no spot names, no places, no map), using the I-021 share-link pattern if it has shipped. No migration. Flag `season_review`.
- Value: medium  ·  Effort: S (slice 1)
- Risks: privacy: the page is the owner's own data only; spot names appear only to their owner, and slice 2's share card must never carry a spot name, city or coordinate, because a "most-fished spot" is the most sensitive fact in the log. Overlap: I-028's species list and personal bests should share one query object with this page rather than two; whichever ships second reuses it. Query cost: a few grouped aggregates on an indexed column, cached per user per day; mind prosopite. No API, no AI, no email (a recap email would be a new type needing an opt-out, so it would be its own idea). Admin metric: recap page views, and catches logged within 24 hours of a recap view (from its "Log it" links, tagged with a `?from=season_review` param counted on /admin), next to weekly active anglers.

## I-038: Sunrise, sunset and moon at your spot, worked out on the phone
- Kind: feature
- Source: brainstormer
- Status: carded (S2F-220, S2F-221; judge 2026-12-25, score 3.8; slice 1 only, spots#show, without the bite-mode line; see work/decisions.md for card notes)
- Problem: the spot page shows the pin, notes and photos but no light or moon. Anglers planning the night before still go to another app to see when it gets light at that water, how long the evening bite window is, and what the moon is doing. The public "Best times to fish" page has a 7-day moon outlook, but nothing ties it to a spot.
- Why anglers would use it: the night before, you open the spot and see "Tomorrow: first light 6:52, sunrise 7:21, sunset 4:38, last light 5:07 · Waxing gibbous, 82%". You set the alarm off that, and at the water you know how many minutes of evening bite are left.
- Evidence: creative bet. Strategy theme 2 (fit 5) lists "useful context at a spot (weather, water, sun, moon) from free sources". `MoonPhase` (app/services/moon_phase.rb) already computes the phase offline for the "Best times to fish" page (`MarketingController`, `@outlook`). No sun calculation exists in app/ or lib/.
- Proposal: Slice 1 (S): a "Light and moon" card on `spots#show` for everyone who can see the spot, showing today and tomorrow. Sun times are computed in the browser by a small Stimulus controller using the standard NOAA solar equations (about 60 lines of JS, unit-tested in Vitest against published tables), from the spot's `display_lat/display_long` and shown in the device's own time zone. The moon line comes from the existing `MoonPhase` on the server. The card also renders in bite mode's header as "Sunset in 47 min". Slice 2 (S): a 7-day strip that marks the days with the most catches in the angler's own history by moon phase (own catches only), as a light first step toward theme 7's "best time to fish this spot". No migration, no API, no new host, no gem. Flag `spot_light_times`.
- Value: medium  ·  Effort: S
- Risks: privacy: none leaves the browser, and it uses the same rounded coordinates the page already shows, so a non-owner learns nothing new (sun times at 1 km rounding differ by seconds). Time zone: the device zone is right at the water but wrong when planning a trip in another zone from home; label the zone shown ("times in your phone's time zone") rather than add a time-zone lookup. Polar and high-latitude edge cases (no sunset) must render "no sunset" rather than NaN. Admin metric: none moves directly; measure as share of spot-page views followed by a catch or bite-mode session at that spot the next day (a cheap count on /admin), next to weekly active anglers.

## I-220: Light and moon: put today and tomorrow side by side on a phone
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: on a phone the Light and moon card stacks tomorrow under today, so it is 475px tall at 390px wide and pushes the bite report form more than half a screen further down the spot page.
- Evidence: flag-rollout anglers review of `spot_light_times` admins -> pct:25, 2026-12-26 (approved; recommended before the flag goes to everyone). `app/views/spots/_light_times.html.erb` uses `col-6` for each day, but `app/assets/stylesheets/base/_layout.scss` only applies plain `.col-N` from the `sm` breakpoint up, so both days take the full width on a phone.
- Proposal: show the two days side by side on phones, or a shorter tomorrow, reusing existing layout styles (application.css is near its size budget). Check at 390px and 320px wide, in light and dark: the moon line may wrap, but nothing may overflow.
- Value: low  ·  Effort: S
- Risks: do not change what `.col-N` does everywhere: other pages rely on it stacking.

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
- Status: needs-scott (2026-12-23 Sentry run: the cause is only in the platform's database events for 12-17 17:15-17:25 UTC, and a plan change is billing; no code change until the cause is known)
- Problem: on 2026-12-17 from about 17:18 to 17:21 UTC every page and job failed: the daily production monitor was red on `ready` ("not ready: database") and Sentry logged over 400 connection errors plus a failed job enqueue. It is the third database connection outage in 5 months (12-05 earlier this month), so anglers hit error pages and background jobs enqueued then may be lost.
- Evidence: work/triage/2026-12-18.md (Production health), monitor run 50112337821; Sentry connection-error issues 3S, 3T, 3V (claimed by the weekly Sentry run, not repeated here), 444 events/0 users, 12-17. Triage work/triage/2026-12-23.md (444 events): looks like a database server restart; no user job shown lost (the one failed enqueue was a recurring task), so this narrows the lost-jobs concern above.
- Sentry: 7905007949, 7905007964, 7905011954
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
- Status: done (S2F-188, v289)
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
- More evidence (2026-12-23, PR 446 head 0af16564, job 158742498776): the trips journey failed on mobile at journeys.spec.ts:691, one step later: the "Trip was successfully created." message never came. That change touches no trip code, and the journey passed 24 of 24 locally.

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
- Status: needs-scott (judge 2026-12-25: gate_integrity)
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
- Status: carded (S2F-154, released; status corrected by the judge 2026-12-25)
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

## I-171: Retire flag want_to_try_spots
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `want_to_try_spots` (the "Haven't fished it yet (want to try)" mark on own spots, its chip and the My Spots filter) has been on for everyone since 2026-12-21T07:12:24Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-24 07:12Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main 43a3cb5: stage on, cleanup "on for everyone for 3 days".
- Proposal: remove `WantToTry.enabled?` and its uses: app/services/want_to_try.rb (`chip?` keeps the owner rule, `clear_for_catch!` keeps the ownership subquery), app/controllers/spots_controller.rb (the filter keeps its `@tab == 'mine'` guard; `want_to_try` is always permitted), app/views/spots/index.html.erb and app/views/spots/_form.html.erb. Drop the flag wording in the comments of app/services/want_to_try.rb and app/views/admin/dashboard/_want_to_try.html.erb and in docs/app_map.yml. Remove the flag-off examples and `FeatureFlag` stubs in spec/services/want_to_try_spec.rb and spec/requests/ (want_to_try, want_to_try_catch, bite_mode, spots, admin), and keep the "on" examples and e2e journeys green. Delete its `docs/feature_flags.yml` entry. Keep the feature, the column and the /admin panel.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone); only a spot's owners may ever see the mark. Touches schema: no. iOS: no.

## I-260: Retire flag delete_confirm
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `delete_confirm` (the "are you sure?" question before deleting a catch, spot or trip, S2F-210) has been on for everyone since 2026-12-25T10:01:39Z, more than 3 days, and its pct:25 -> on watch was healthy. `bin/flag cleanup` (run 2026-12-28 12:44Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main b3502a5: stage on, cleanup "on for everyone for 3 days".
- Proposal: always render the question: drop the `FeatureFlag.enabled?(:delete_confirm, current_user)` condition, keeping the text, in app/views/catches/edit.html.erb, app/views/spots/edit.html.erb and app/views/trips/show.html.erb. Remove the flag-off examples and the flag stubs in spec/requests/ (catches, spots, trips); keep the "on" examples, the system specs and the e2e journeys green. Drop the flag wording from docs/app_map.yml and the spec and e2e comments. Delete its `docs/feature_flags.yml` entry.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone). Touches schema: no. iOS: no code (the shell shows the same web question).

## I-300: Retire flag spot_light_times
- Kind: health
- Source: flag-rollout
- Status: new
- Problem: `spot_light_times` (the "Light and moon" card on a spot's page, S2F-220) has been on for everyone since 2026-12-27T18:54:29Z, more than 3 days, and the Sentry check over its pct:25 -> on watch window was healthy. `bin/flag cleanup` (run 2026-12-30 21:44Z) lists it as `retire`. A flag that never changes again is dead code.
- Why anglers would use it: they don't see it; fewer flags keep the code simpler, so features ship faster.
- Evidence: `bin/flag cleanup` on origin/main c0485d9: stage on, cleanup "on for everyone for 3 days".
- Proposal: in app/services/light_times.rb, `visible_to?` keeps only the usable-position check; `mark_shown!` still records owners only. Drop the flag wording in its comments, in app/views/admin/dashboard/_light_times.html.erb, docs/app_map.yml and the e2e/journeys.spec.ts comments. Remove the flag-off examples and the `FeatureFlag` stubs for it in spec/services/light_times_spec.rb, spec/requests/spot_light_times_spec.rb and spec/requests/admin_spec.rb; keep the "on" examples and e2e journeys green. Delete its `docs/feature_flags.yml` entry. Keep the card, the column and the /admin panel. I-220 (phone layout) is separate.
- Value: low  ·  Effort: S
- Risks: none for anglers (already on for everyone); the card must keep using the position the viewer may see. Touches schema: no. iOS: no.

## I-172: "Delete catch" sits half under the bottom nav on phones, and a delete leaves you on a page for something that is gone
- Kind: polish
- Source: release
- Status: new
- Problem: (1) at the end of the Edit Catch page on a 390x844 phone, the "Delete catch" button is about half covered by the bottom nav (button y 756-796, nav from about 778). (2) After deleting a catch or a spot from its edit page on the web, the angler stays on the edit page with its content removed and a "Back to ..." link to the deleted record (404), plus a short toast. `destroy.turbo_stream.erb` only removes the card, which suits a list but not an edit page.
- Why anglers would use it: the delete button should be fully visible, and after deleting they should land on their logbook or My Spots.
- Evidence: flag-rollout anglers review of `delete_confirm` off -> admins, 2026-12-24, in the running app on phone and desktop. Not caused by that flag: a spot delete with the flag off ends on the same page.
- Proposal: enough bottom space on the edit pages to clear the nav; after a delete from an edit or show page go to the list (`catches_path`, `spots_path`, `trips_path`) with the notice, and keep the in-place removal for deletes from a list. Check trips too. System specs for both, phone and desktop.
- Value: medium  ·  Effort: S
- Risks: the iOS shell has its own way back after a delete (`refresh_or_respond_with_success`); leave it as it is. Touches schema: no. iOS: check only.

## I-320: An angler's first catch or first spot pops up a stray message that only says "catch" or "spot"
- Kind: polish
- Source: flag-review (catch_local_time off -> admins, 2027-01-01)
- Status: new
- Problem: `ApplicationController#flag_first_create` and `SpotsController#respond_to_created_spot` put an internal marker in `flash[:first_create]` so the page can show the "what's next" card. `app/views/layouts/_flash_messages.html.erb` renders every flash entry, so the marker also shows as its own message, just the word "catch", above "Catch was successfully logged."
- Why anglers would use it: every new angler meets it at their first catch, one of the first things they do here, and it looks broken.
- Evidence: seen in the running app on a phone for the first catch (/mnt/project-files/flag-reviews/catch_local_time/admins-2027-01-01/3-logbook-phone.png). Not caused by that flag. First spot and the iOS shell (a redirect with the same flash, rendered by the app layouts) follow from the code; not tried. So does `flash[:quick_marked] = true` (SpotsController, after a one-tap Mark Spot), which would show as "true".
- Proposal: `_flash_messages` skips `first_create` and `quick_marked` (or renders only the message types it knows), and the "what's next" card keeps reading it. Request specs for a first catch and a first spot, both as a Turbo Stream and after the redirect (standalone form, iOS shell): one message, and the next-step card still there. The same for a one-tap Mark Spot.
- Value: medium  ·  Effort: S
- Risks: a whitelist must keep every type used today (notice, alert, error, warning). Touches schema: no. iOS: no code (the shell shows the same web page).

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

## I-129: Production environment settings have no spec: mail host, SMTP password, log level, queue and cache adapters
- Kind: health
- Source: maintainer
- Status: carded
- Problem: no spec loads `config/environments/production.rb` and reads back what it set. `grep -rn "production.rb\|force_ssl\|default_url_options\|log_level" spec` finds only `spec/lib/allowed_hosts_spec.rb` (parser, not the environment) and `spec/mailers/devise_account_change_mailer_spec.rb` (which reads the *test* mailer config). The CI "Production boot" job (`.github/workflows/ci.yml`) proves the app boots, not what it is configured to do; `script/runtime_smoke.rb` checks only the HTTPS redirect and the `/up` exemption over HTTP. SimpleCov (`spec/coverage/profile.rb`) covers `app`, `lib`, `lib/tasks` and `config/initializers`, so `config/environments/*.rb` and the ERB in `config/*.yml` are outside the 96.4%/85.4% floor. Things nothing pins today: `action_mailer.default_url_options[:host]` (APP_HOST, else a hard-coded `integration-spot2fish-…herokuapp.com` fallback), `raise_delivery_errors` (assigned `false` at line 92, then `true` at line 97: only the last one counts), `delivery_method :smtp` + `SMTP_PASSWORD` over the legacy `password`, `log_level` from `RAILS_LOG_LEVEL` (default info), the `LOG_FORMAT=plain` vs structured-JSON logger branch, `cache_store :redis_cache_store`, `active_job.queue_adapter` (solid_queue, or `ACTIVE_JOB_QUEUE_ADAPTER`), `active_storage.service :microsoft`, `force_ssl` + `ssl_options` exclusion, `consider_all_requests_local false`, `eager_load true`, `attributes_for_inspect [:id]`, and the `config.hosts` wiring when ALLOWED_HOSTS is set.
- Risk if ignored: one line edit (a merge, a Rails `app:update`) can send every Devise reset/confirm link to the wrong host, turn mail failures silent, drop JSON logs (which `docs/operations.md` alarms read), or move jobs off Solid Queue, and every spec still passes. The same holds for `config/environments/test.rb` and `development.rb` (e.g. test.rb's `RAILS_DEPRECATIONS` raise switch and blank Turnstile keys).
- Proposal: add `spec/config/production_environment_spec.rb` that boots `RAILS_ENV=production` in a subprocess, the way `spec/config/puma_config_spec.rb` and its database-pool check already do. Use the placeholder env from the "Production boot" job plus a dummy SECRET_KEY_BASE. A `bin/rails runner` prints the settings above as JSON, and the spec asserts each one, with variants for APP_HOST set/unset, SMTP_PASSWORD vs `password`, LOG_FORMAT=plain, RAILS_LOG_LEVEL=debug, ACTIVE_JOB_QUEUE_ADAPTER=async and ALLOWED_HOSTS set. Add a small `spec/config/test_environment_spec.rb` for the test.rb switches the suite relies on (deprecation raise, queue adapter :test, onboarding tour off, blank Turnstile keys). Pin the current values; do not change production.rb in this card. Flag the double `raise_delivery_errors` and the integration-host fallback to Scott as a separate decision.
- Value: high  ·  Effort: S-M (one subprocess spec file, about 15 examples; 1 card)
- Risks: subprocess boot is slow (~5-10 s), so do one boot per env variant, not per example. Needs no secrets or network.

## I-090: One documented list of environment variables, kept in sync with the code by a spec, and tests for the ones never exercised
- Kind: health
- Source: maintainer
- Status: carded
- Problem: there is no `.env.example` or env var list. Vars are documented piecemeal (`docs/deploy_runbook.md` names ALLOWED_HOSTS/APP_HOST/SMTP_PASSWORD; others live in code comments). Grepping `ENV[...]`/`ENV.fetch(...)` across `app config lib` plus the constant-indirected ones (`AllowedHosts::ENV_KEY`, `AppRevision::ENV_KEYS`, `RedisConfig::ENV_KEY`, `PhotoModerationSweep::DAILY_LIMIT_ENV`, `SendPushNotificationJob.credential('APNS_*')`, `AzureHealthcheck#cred`, `FEATURE_<NAME>` in `lib/feature_flag.rb`) gives about 67 names. Of those, **no spec mentions** APP_HOST, SMTP_PASSWORD, SENTRY_DSN, GOOGLE_KEY (interpolated into the Maps script tag in both `application` layouts), GOOGLE_SITE_VERIFICATION (`layouts/_meta`), TURNSTILE_SITE_KEY / TURNSTILE_SECRET_KEY (specs stub `TurnstileVerifier.site_key` instead of the env), JOB_CONCURRENCY (`config/queue.yml`), SOLID_QUEUE_SHUTDOWN_TIMEOUT, SOLID_QUEUE_IN_DEV, RAILS_DEPRECATIONS, YOUTUBE_API_KEY, APNS_P8_KEY, TEST_DATABASE_NAME, PORT, PIDFILE and E2E_REAL_BACKENDS / E2E_SMTP_PORT / E2E_STUB_PORT. Bad values are unguarded: `ENV.fetch('SOLID_QUEUE_SHUTDOWN_TIMEOUT', 15).to_i` turns a typo into a 0-second shutdown, and `SENTRY_TRACES_SAMPLE_RATE` `.to_f` turns "abc" into 0 and lets "10" through. PHOTO_MODERATION_SWEEP_DAILY_LIMIT is the good example: it rescues bad input and clamps.
- Risk if ignored: a new var (or a renamed one) ships without anyone knowing it must be set on Heroku. A missing or typo'd value fails silently (no tracing, jobs killed mid-run on deploy, no CAPTCHA) instead of at boot or in a spec.
- Proposal: (1) add `docs/env_vars.yml`, one entry per var: name, where it is read, required in production?, default, what absent means, and secret yes/no (names only, never values). (2) Add `spec/config/env_vars_inventory_spec.rb`. It greps `app config lib Procfile` for ENV reads (literal names plus the known constant indirections) and fails when the code reads a var the list lacks or the list names a var nothing reads. (3) Add presence/absence/bad-value examples for the untested vars, in the specs that own them: `spec/initializers/sentry_spec.rb` (DSN absent = disabled; bad sample rate), `spec/services/turnstile_verifier_spec.rb` (env beats credentials; blank = off), a request spec for GOOGLE_SITE_VERIFICATION/GOOGLE_KEY rendering in `spec/requests/home_spec.rb`, `spec/config/puma_config_spec.rb` (JOB_CONCURRENCY in queue.yml, SOLID_QUEUE_SHUTDOWN_TIMEOUT) and `spec/jobs/send_push_notification_job_spec.rb` (APNS_P8_KEY). APP_HOST/SMTP_PASSWORD are covered by I-129. Where a bad value is silently coerced today, pin the current behaviour and raise the fix as its own idea; do not change behaviour in this card.
- Value: high  ·  Effort: M (2 cards: list + sync spec; then the per-var examples)
- Risks: the list must hold names and meanings only, never values or hostnames of secrets. The grep must not read `.env`-style files or credentials.

## I-091: Unit specs for the privacy filters in FeedSources and the other untested services and concerns
- Kind: health
- Source: maintainer
- Status: carded
- Problem: comparing `app/{models,services,jobs,helpers}` and `lib/` with `spec/` by filename and constant name: `app/services/feed_sources.rb` (175 lines: it builds every feed candidate pool and applies `not_under_review`, `shared_publicly`, `Trophy.visible`, `Recast.visible`, blocked-author and smoke-account exclusions) has **no spec that names it** (0 references). Neither do `app/services/report_queue_preload.rb` (76 lines, admin mod queue), `app/services/angler_stats.rb`, `app/services/png_chunk_checksums.rb` (repairs PNGs after GPS scrubbing in `PhotoLocationScrubber`), `app/models/concerns/location_refresh.rb` (when a spot triggers a Nominatim geocode), `app/models/concerns/smoke_account.rb`, `app/helpers/home_helper.rb`, `lib/us_states.rb`, `lib/starter_feed/{avatar_fetcher,spot_seeder,video_results}.rb` and `lib/db_integrity/safe_constraints.rb` (188 lines; only 3 indirect references). These are reached only through request specs, so a broken filter shows up as "feed looks a bit different", not as a named failure. `FeedSources`, `LocationRefresh` and `PngChunkChecksums` are not in `spec/coverage/floor.rb` CRITICAL_FILES, although spot privacy and Block are.
- Risk if ignored: a private catch, reported post or blocked angler's video leaking into the "All" feed would be caught only if a feed request spec happened to seed that exact case. That is an App Store UGC requirement (Block) and the spot-privacy invariant.
- Proposal: card 1: `spec/services/feed_sources_spec.rb`, one example per pool (posts, recasts, videos, my_spots, catches, trophies, authored/crew) asserting it excludes private, reported (under review), blocked-author and smoke-account rows, plus window/anchor behaviour; then add `app/services/feed_sources.rb` to CRITICAL_FILES at the measured value. Card 2: `spec/models/concerns/location_refresh_spec.rb` (new spot with/without city, moved spot, move plus location in the same save, unrelated save does not enqueue), `spec/services/png_chunk_checksums_spec.rb`, `spec/services/report_queue_preload_spec.rb`, `spec/services/angler_stats_spec.rb`, `spec/models/concerns/smoke_account_spec.rb`, `spec/lib/db_integrity/safe_constraints_spec.rb`, `spec/lib/us_states_spec.rb`.
- Value: high (feed privacy) / medium (rest)  ·  Effort: M (2 cards)
- Risks: none to production. Keep the specs prosopite-clean, with no allowlist additions.

## I-092: End-to-end journeys for account deletion, the iOS app variant, and the other destructive actions
- Kind: health
- Source: maintainer
- Status: carded
- Problem: e2e is strong for pages: `spec/routing/e2e_route_coverage_spec.rb` makes every GET route appear in `e2e/route_coverage.yml`, and `e2e/journeys.spec.ts` (1,991 lines, 29 tests) covers sign-up, spots, trips, logbook, social (comment, report, block), Skipper and admin. But the YAML only tracks GET routes, so destructive POST/DELETE journeys are not enforced. `grep -i "delete.*account\|Delete Account"` over `e2e/` finds nothing, although the Delete Account button on `devise/registrations/edit.html.erb` (behind a turbo_confirm) is the in-app deletion the App Store and the privacy policy promise. Catch deletion has no journey (no `delete` + catch match in journeys.spec.ts). The Turbo Native UA (`:app` variant layout, no web nav, More-tab `/menu`) is driven only by `e2e/gates/third_party.spec.ts`, with no user journey.
- Risk if ignored: a broken confirm dialog or a layout change could hide or break account deletion without any red check (request specs post straight to the endpoint), and that is an App Store rejection reason. Native-only layout regressions are found by Scott on a phone.
- Proposal: add to `e2e/journeys.spec.ts`: (1) "account deletion: a new angler deletes their account from Edit Profile, confirms the dialog, is signed out, and cannot sign back in; dismissing the dialog deletes nothing", (2) "logbook: delete a catch, it leaves the logbook and the feed", (3) "iOS app variant: with the Turbo Native user agent, sign in, open feed, spots, a spot, the More menu and Skipper; no web nav bar is rendered", reusing `newVisitor(..., { userAgent })` from `e2e/support/journey.ts`. Optionally list `registrations#destroy` in a comment in `e2e/route_coverage.yml`; do not change the coverage spec's rules in this card.
- Value: medium-high  ·  Effort: S-M (1-2 cards)
- Risks: the deletion journey must use its own freshly signed-up account, never a seeded QA user shared by other tests.

## I-093: Integration sweep of every signed-in page under the iOS app user agent, plus edge input for the push-token API
- Kind: health
- Source: maintainer
- Status: carded
- Problem: request coverage is enforced per action (`spec/support/route_coverage.rb`, with UNTESTED and SYSTEM_SPEC_ONLY both empty) and by the ownership, location-privacy and native-CSRF sweeps in `spec/routing/`. Every one of those sweeps uses the web user agent, though. `spec/requests/hotwire_native_spec.rb` (29 examples) checks the `:app` layout on a handful of pages (feed, FAQ, 404, sign-in, configurations), so a page whose view or helper breaks only under `application.html+app.erb` / `public.html+app.erb` would pass the suite. Separately, `spec/requests/api/v1/device_tokens_spec.rb` has 5 examples and none sends a missing or blank `token` (the controller calls `params.require(:token)` and `find_or_initialize_by`). `device_tokens_controller.rb` has only a line floor, no branch floor, in `spec/coverage/floor.rb`.
- Risk if ignored: the iOS app is a first-class client, and a 500 that shows only in the native layout would reach the App Store build unnoticed. A blank token would create an empty `DeviceToken` row or a 500, depending on validations nobody tests.
- Proposal: add `spec/routing/native_variant_sweep_spec.rb`, built on `RouteCoverage.entries` like the other sweeps: every GET route a signed-in owner can open (with records from factories) answers 2xx/3xx under the Turbo Native UA and renders no web nav. Tag it `route_sweep: true` so it does not count toward route hits. Add missing, blank and overlong `token` examples to `spec/requests/api/v1/device_tokens_spec.rb`, and add a branch floor for the controller once measured.
- Value: medium  ·  Effort: S (1 card)
- Risks: none; specs only.

## I-094: Account deletion loses its farewell message (Turbo reload drops the flash)
- Kind: health
- Source: loop (S2F-129 developer finding, PR 370)
- Status: carded (S2F-136)
- Problem: after `DELETE /users` the angler lands on `/` with an empty `#flash`; the "Bye! Your account has been successfully cancelled." notice never shows. Playwright trace: `POST /users` 303, `GET /` 200, `GET /` 200 again. Turbo fetches `/` (consuming the flash), then does a full reload because `layouts/application.html.erb` tracks `abraham.js` with `data-turbo-track="reload"` and `layouts/home.html.erb` does not. Other redirects from signed-in pages to `/` (e.g. the unsubscribe notice) likely lose their flash the same way.
- Risk if ignored: anglers who delete their account (App Store requirement) get no confirmation; other notices on `/` silently vanish. Blocks S2F-129's journey from landing.
- Proposal: make the tracked assets match between the two layouts (or otherwise stop the double load), and prove it with the S2F-129 journey plus a check on another redirect-to-root notice.
- Value: medium · Effort: S
- Risks: layout change touches every signed-out landing visit; visual check.

## I-095: Trip page with 2+ spots has an N+1 (Prosopite raises in test)
- Kind: health
- Source: loop (S2F-132 developer finding, PR 371)
- Status: new
- Problem: `GET /trips/:id` for a trip with two or more spots raises a Prosopite N+1 in request specs (web and app user agents). `trips/show.html.erb:35` renders `spots/_spot` once per spot, each running ownership check, `users.first`, likes, comment count and top comments.
- Risk if ignored: slower trip pages as trips grow; S2F-132's sweep had to use a one-spot trip to stay green.
- Proposal: preload per the house pattern (`CommentPreload`, includes for users/likes) in `TripsController#show`; add a request spec for a two-spot trip page.
- Value: medium · Effort: S
- Risks: none beyond the controller query change.

## I-096: One tap deletes a catch, spot or trip with no confirm
- Kind: health
- Source: loop (S2F-130 refiner note; judge confirmed 2026-12-21)
- Status: carded (S2F-210)
- Problem: "Delete catch" (`catches/edit.html.erb:12`), "Delete" (`spots/edit.html.erb:12`) and "Delete trip" on the trip page have no confirm dialog; one tap removes the record with its photos and trophies.
- Proposal: add `data-turbo-confirm` (house pattern used by Delete account) to the three buttons, with journeys that dismiss and accept.
- Value: medium · Effort: S
- Risks: none; UI only.

## I-097: A blank TURNSTILE_SECRET_KEY or GOOGLE_KEY env var overrides credentials
- Kind: health
- Source: loop (S2F-123/125 refiner notes)
- Status: carded (S2F-139)
- Problem: blank env values count as set, so a blank `TURNSTILE_SECRET_KEY` turns the sign-up CAPTCHA off even when credentials hold a key, and a blank `GOOGLE_KEY` renders the Maps script with an empty key in both layouts.
- Proposal: treat blank as unset (`.presence`) at each read; S2F-125's pinned "known gap" examples flip to the fixed behaviour.
- Value: medium (security) · Effort: S
- Risks: secrets-adjacent reads; no values in the diff.
- Judge (2026-12-21, re-run): stays new (3.1, below 3.5; health slot held by I-099). When carded: depends_on [S2F-125] (PR 380 merged first; it flips that card's known-gap examples), keep test.rb's '' Turnstile-off path, ENV names only, hard_stop [secrets] if it touches config/credentials*.

## I-098: Numeric env vars accept typos silently (shutdown timeout, Sentry sample rate, job concurrency, token length)
- Kind: health
- Source: loop (S2F-123/124/133 refiner notes)
- Status: carded (S2F-140, S2F-141)
- Problem: a non-numeric `SOLID_QUEUE_SHUTDOWN_TIMEOUT` becomes a 0-second shutdown; `SENTRY_TRACES_SAMPLE_RATE` has no range check ("abc" -> 0, "10" accepted); non-numeric `JOB_CONCURRENCY` reaches `config/queue.yml` as a string; device tokens have no length limit.
- Proposal: parse with `Integer()/Float()` and a clamp, falling back to the documented default with a boot warning; cap device token length in the model.
- Value: low · Effort: S
- Risks: boot config; Procfile/app.json untouched.
- Judge (2026-12-21, re-run): stays new (2.8, below 3.5). When carded: split boot-config parsing (depends_on [S2F-124], PR 384) from device-token length (after S2F-133); hard_stop [billing] if Procfile or app.json is touched.

## I-099: Blocked anglers' posts still reach the feed (recasts, surviving follows, smoke accounts)
- Kind: health
- Source: loop (S2F-126 developer findings, PR 373; each reproduced with a throwaway spec)
- Status: carded (S2F-137, S2F-138)
- Problem: in `app/services/feed_sources.rb`: (1) if someone the viewer follows recasts a post by an angler the viewer blocked, the blocked angler's post reaches the authored pool and `#recasts`; (2) if a follow to a blocked user survives the block, their posts reach `#posts` and the authored pool (those scopes don't subtract `blocked_user_ids`); (3) a followed smoke-test account's posts reach the authored pool and `#posts`.
- Risk if ignored: Block must hide content (App Store UGC requirement, CLAUDE.md); (1) and (2) break that promise.
- Proposal: subtract `blocked_user_ids` (and the recast's original author) and smoke accounts in every crew scope; flip S2F-126's documented gaps into asserting examples.
- More leaks (S2F-126 QA, reproduced): `#hydrate` still returns a catch or spot made private after the pool was built (`catch_includes` lacks `shared_publicly`, `spot_includes` checks only reports) and the post/video of an angler blocked mid-scroll; `#my_spots` lists a spot shared by a blocked angler if the share outlives the block.
- Value: high (privacy/App Store) · Effort: S
- Risks: feed composition; keep seed/anchor determinism.

## I-100: Discover still hides blocked anglers one way only
- Kind: health
- Source: loop (S2F-137 gate-1 judge note)
- Status: new
- Problem: `DiscoverController#blocked_ids` (posts and official posts) uses the one-way `blocked_user_ids`, while permalinks, SpotsController, Discover spot cards and (after S2F-137) the feed hide content across a block in both directions.
- Proposal: use `blocked_either_way_ids` there, with a request spec for each direction.
- Value: medium (consistency, App Store UGC) · Effort: S
- Risks: read-side filter only; no block rows change.

## I-101: Playwright e2e job can time out on a slow apt mirror before tests run
- Kind: health
- Source: loop (S2F-141 developer, PR 395 CI run 50872590120)
- Status: needs-scott (judge 2026-12-25: gate_integrity)
- Problem: `npx playwright install-deps chromium` took 8 of the job's 15 minutes (apt at 47 kB/s from azure.archive.ubuntu.com), leaving ~2 minutes for 209 tests; the job timed out with no test failing. `rerun-failed-jobs` is refused from cloud sessions (403), so a card's CI stays red until its next push.
- Proposal: cache the Playwright system deps (or use the Playwright container image), or exclude install-deps from the test-time budget. Touches .github/ (gate_integrity: Scott).
- Value: medium (CI reliability) · Effort: S
- Risks: workflow change; needs Scott.

## I-102: The GPS scrubber lets 70 of 173 mutants through, and no gate holds it to its coverage
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: carded (S2F-144, 2026-12-22; config/mutation.yml half: S2F-181, refiner 2026-12-22, Scott approved gate_integrity 2026-12-22T14:34Z; was picked: judge 2026-12-22: health, Scott's ask, score 4.0; spec + floor.rb half only: kill the privacy survivors in photo_location_scrubber_spec.rb and add the two raise-only CRITICAL_FILES entries; the config/mutation.yml subjects are a separate hard_stop [gate_integrity] card for Scott; no production code)
- Problem: `PhotoLocationScrubber` strips GPS from every upload. It is how the privacy policy's "photos don't reveal where you fished" promise is kept. It is not a subject in `config/mutation.yml` and not in `spec/coverage/floor.rb` CRITICAL_FILES (`grep -n "scrub\|png_chunk\|uploaded_image" config/mutation.yml spec/coverage/floor.rb` finds nothing). Neither are `PngChunkChecksums` (which re-signs a PNG after the scrub) or `UploadedImage`. I ran the existing mutation runner with a scratch config (`bin/mutation-test --config /tmp/disc-mut.yml --subject ...`, with `spec/services/photo_location_scrubber_spec.rb` as the specs):
  - `app/services/photo_location_scrubber.rb`: 103 killed, **70 survived**.
  - `app/services/png_chunk_checksums.rb`: 21 killed, 9 survived.

  Survivors that matter for privacy:
  - `:31 TYPE_SIZES` (RATIONAL 8 -> 7) survives. A GPS coordinate is 3 RATIONALs (24 bytes), and no spec checks that *every* coordinate byte is blanked.
  - `:125 blank_entry` (`size > 4 && size <= MAX_VALUE_BYTES` -> keep only the left or right side; `> 4` -> `>= 4`) survives, so the rule for when an out-of-line value is zeroed is not pinned.
  - `:139 #zero` (the bounds guard removed or flipped) survives. SimpleCov agrees: branch `:139 then` was never taken, and neither were `:57` (non-binary input) and `:133` (empty XMP value). The file is at 100% lines but 91.2% branches (31/34).
  - `:116 directory_entries` bounds survive (MAX_IFD_ENTRIES, the `count * 12` end check).
  - `:44 .scrub_file!` (`> MAX_BYTES` -> `>=`) survives.

  Separately, `UploadedImage.scrub_location` (`app/models/concerns/uploaded_image.rb:44-50`) fails open by design: on a scrub error the upload goes ahead with its metadata. `spec/sentry/call_sites_spec.rb:145` checks only the Sentry capture, not that the error path is rare.
- Risk if ignored: a refactor that leaves 3 bytes of a coordinate or one EXIF layout unscrubbed passes every check. It would put anglers' exact honey-hole positions into public photo files, which is the exact leak spot privacy exists to prevent.
- Proposal: (1) Write the specs that kill the privacy survivors in `spec/services/photo_location_scrubber_spec.rb`:
  - every byte of a 3-RATIONAL lat/long value is zero after the scrub (big- and little-endian);
  - a value of exactly 4 bytes (inline) and of 5 bytes (out-of-line);
  - a value pointer that runs past the end of the data;
  - a directory whose entry table ends exactly at EOF;
  - a non-binary String input;
  - an empty XMP value;
  - a file of exactly MAX_BYTES.

  Add a PNG with a CRC that does not need changing, and a non-PNG, to kill the `png_chunk_checksums.rb:14/27/30` survivors. (2) Add both files as subjects in `config/mutation.yml`, with an `equivalent:` entry and reason for each survivor that truly cannot change behaviour (the TYPE_SIZES slots for types with no GPS use, for example). (3) Add `photo_location_scrubber.rb` and `png_chunk_checksums.rb` to CRITICAL_FILES at the measured line and branch values.
- Value: high (spot privacy)  ·  Effort: M (1 card; the 173 mutants run in about 2 min at `--jobs 4`)
- Risks: touches **gate config** (`config/mutation.yml`, `spec/coverage/floor.rb`). These are inputs to the gates, not gate scripts, and nothing under `.github` changes. The nightly `mutation.yml` run gets about 200 more mutants, so check it still fits in its 4 x 20-minute shards. No production code changes in this card.

## I-103: The SSRF guard is not in mutation.yml, and the coverage floor still points at the file it moved out of
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: carded (refiner 2026-12-22: S2F-142; config/mutation.yml half: S2F-181, Scott approved gate_integrity 2026-12-22T14:34Z) · was: picked (judge 2026-12-22: security, Scott's ask, score 4.1; spec + floor.rb half only: new examples pin today's IPv4-compatible ::/96 behaviour as it is, raise-only floor entry; the mutation.yml subject is a hard_stop [gate_integrity] card for Scott; blocking ::/96 changes the production SSRF guard and is a separate needs-scott fix, not in this card)
- Problem: `spec/coverage/floor.rb` has a section "Fetching a member-supplied URL from inside the network (SSRF guard)", but it lists only `app/jobs/unfurl_link_job.rb`. The guard itself now lives in `app/services/public_page_fetcher.rb` (BLOCKED_RANGES, DNS pinning, redirect re-check; `unfurl_link_job.rb:58-61` just calls it). PublicPageFetcher is in neither CRITICAL_FILES nor `config/mutation.yml`. A scratch mutation run against `spec/services/public_page_fetcher_spec.rb` killed 59 and let **22 survive**. The ones that matter:
  - `:126 parse_address` (drop `.ipv4_mapped?`) survives. Checking by hand shows why: an **IPv4-compatible** IPv6 literal is neither mapped nor in BLOCKED_RANGES. Running `ruby -ripaddr` gives `::127.0.0.1 -> blocked=false` and `::a9fe:a9fe (::169.254.169.254) -> blocked=false`, while `::ffff:127.0.0.1` is blocked. Whether Linux or Heroku will actually connect to `::7f00:1` is **unverified**: this sandbox has no IPv6 sockets (`Errno::EAFNOSUPPORT`). Modern Linux normally does not route the deprecated `::/96` space.
  - `:100 redirect_target` (all four `&&` mutants) survives: no spec has a 3xx without a Location header, or a Location on a non-3xx.
  - `:34 MAX_REDIRECTS 3 -> 2` survives: the exact hop limit is not pinned.
  - `:118 http_uri` (drop the `hostname.present?` check) survives.
  - `:152 read_capped` (drop `is_a?(Net::HTTPSuccess)`) survives.
  - OPEN/READ/TOTAL_TIMEOUT values survive.

  Line and branch coverage is 100%/100% (20/20), which shows coverage alone cannot see these gaps.
- Risk if ignored: a member pastes a link, and the server fetches it from inside the network. A guard regression is an SSRF into Heroku's or Azure's metadata or into Redis/Postgres, and today nothing but code review would catch it.
- Proposal: (1) In `spec/services/public_page_fetcher_spec.rb`, add:
  - `[::127.0.0.1]`, `[::169.254.169.254]` and `[::ffff:10.0.0.1]` hosts, plus DNS answers of those forms;
  - a 302 with no Location;
  - a 200 carrying a Location;
  - exactly MAX_REDIRECTS hops (passes) and MAX_REDIRECTS + 1 (refused);
  - a URL with an empty host;
  - a 4xx body that is not read.

  Pin the current behaviour for the IPv4-compatible case with a pending-free example, and **raise "block ::/96" to Scott as its own fix card**, because adding the range changes production behaviour. (2) Add the file as a `config/mutation.yml` subject, with each timeout survivor listed as equivalent and a reason, or killed with a stubbed slow socket. (3) In `spec/coverage/floor.rb`, add `app/services/public_page_fetcher.rb` => `{ line: 100, branch: 100 }` under the SSRF heading.
- Value: high (security)  ·  Effort: S-M (1 card; 81 mutants, under 1 min)
- Risks: touches **gate config** (`config/mutation.yml`, `spec/coverage/floor.rb`) but no gate script and no `.github`. Specs must stub `Resolv` and `Net::HTTP` the way the existing spec does, with no real network.

## I-104: Rack::Attack's Skipper limits (ai/ip 15/hour, ai/global 60/min) and the blog beacon limit have no spec
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: carded (refiner 2026-12-22: S2F-143) · was: picked (judge 2026-12-22: AI spend, Scott's ask, score 4.1; ai/ip and ai/global 429 specs with Azure stubbed plus the throttle-names guard spec; no change to rack_attack.rb or AiController caps; the blog_views/ip throttle is not in this checkout's rack_attack.rb, so the card checks main and drops that example if it is absent)
- Problem: `config/initializers/rack_attack.rb` defines 19 throttles. For each name, `grep -rl "<name>" spec` plus a search for the 429 assertions shows that most have a request spec that sends the limit and expects a 429 on the next request. Examples are `spec/requests/login_throttle_spec.rb`, `geocode_throttle_spec.rb`, `trip_forecast_throttle_spec.rb`, `reports_limit_spec.rb:106` and `readiness_spec.rb:125`. The exceptions:
  - `throttle('ai/ip', limit: 15, period: 1.hour)` (`:98`) has no spec.
  - `throttle('ai/global', limit: 60, period: 1.minute)` (`:104`) has no spec. Its comment says it exists so "a distributed flood can't run up the Azure bill".
  - `throttle('blog_views/ip', limit: 30, period: 1.minute)` (`:95`) has no spec. `spec/requests/blog_spec.rb:44-70` tests counting, but never the throttle.

  No spec posts to `/ai/fishing_guide` more than 15 times (there is no `16.times`, `61.times` or similar in `spec/`), and `ai_spend_limits_spec.rb:127` only stubs Azure returning a 429. The initializer still reports **100% line coverage** (45/46 branches), because every request runs each throttle block. Coverage cannot show this gap.
- Risk if ignored: these are the first line of AI-spend defence, before the per-user caps in `AiController`. Someone could change `AI_PATH_PREFIX` (`:7`), switch `ai_request?` (`:28`, which uses `req.path` while every other matcher uses `route_path`), or edit a limit, and all specs would stay green. That leaves the Azure bill protected only by the app-level caps.
- Proposal: add `spec/requests/ai_throttle_spec.rb`, following `geocode_throttle_spec.rb` (MemoryStore swap plus `include_context 'at the start of a throttle window'`):
  - 15 POSTs from one IP get through and the 16th gets a 429 that never reaches Azure (WebMock `not_to have_requested`);
  - `.json`/trailing-slash spellings count against the same limit;
  - 60 POSTs from many IPs get through and the 61st gets a 429;
  - GET `/ai/fishing_guide` is not counted.

  Add the blog beacon case to `blog_spec.rb` (30 then a 429). Then add a small guard, `spec/config/rack_attack_throttles_spec.rb`, that reads `Rack::Attack.throttles.keys` and fails when a throttle name does not appear in any spec file. A new throttle then cannot ship untested, the same way `e2e/route_coverage.yml` works for pages.
- Value: high (AI spend)  ·  Effort: S (1 card)
- Risks: must stub Azure, so no real AI calls or spend. Keep the window-start helper so the specs are not flaky at minute boundaries.

## I-105: The nightly YouTube refresh has no failure-path tests, and a single timeout aborts the whole run
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 3.6; clears the bar but not privacy, security or AI spend and the release queue is full; the per-channel rescue would be its own fix card later)
- Problem: `rake starter_feed:refresh_video_posts` is a nightly production job (Heroku Scheduler). It calls `StarterFeed::YoutubeFetcher#recent_uploads`, which loops over every channel with `HTTParty.get` (`lib/starter_feed/youtube_fetcher.rb:114` and `:135`, 5 s open/read timeouts) and has **no rescue** for `Net::OpenTimeout`, `Net::ReadTimeout`, `SocketError` or `Errno::ECONNRESET`. One slow channel therefore raises out of the rake, and the other 20-odd channels are never fetched. SimpleCov shows that the "skip a failing channel" path was never run: `youtube_fetcher.rb:136-138` (`unless response.success?` / log / `return []`) is uncovered, as is branch `:116` (handle resolution on a non-2xx). This covers quota exhaustion (403 `quotaExceeded`) and YouTube 5xx. `spec/lib/starter_feed/youtube_fetcher_spec.rb` (13 examples) covers only success responses. On the same theme, `app/services/content_moderation_service.rb:138` (Azure Content Safety answering 200 with an unexpected body, such as after an API-version change) is a branch never taken.
- Risk if ignored: a YouTube incident or quota exhaustion turns the nightly refresh into a crash rather than "skip and keep yesterday's posts" (`video_refresh.rb:9` promises all-or-nothing). Nobody knows which of the two happens until it does. A Content Safety schema change would be retried as transient, but no test says so.
- Proposal: in `youtube_fetcher_spec.rb`, add WebMock cases for:
  - a 403 quota error on one channel: the others are still fetched and it is logged;
  - a 500 on handle resolution: that channel is skipped;
  - `to_timeout` on one channel: pin the current behaviour (the error is raised).

  In `spec/tasks/operator_tasks_spec.rb`, assert that the rake aborts with existing posts untouched when every channel fails. Raise "rescue network errors per channel" as its own fix idea if Scott wants skip-and-continue. In `content_moderation_service_spec.rb`, add a 200 with `{}` or a missing `categoriesAnalysis`: it raises the transient `Error` and `ModeratePhotoJob` retries.
- Value: medium  ·  Effort: S (1 card)
- Risks: none to production in the spec card. Never put a real `YOUTUBE_API_KEY` in fixtures: the key travels as a query param, so stubbed URLs must use a dummy one.

## I-106: The location-privacy sweep checks only GET pages; write responses that re-render spot pages to non-owners are hand-tested one by one
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 3.9; first in line for the next privacy slot; Effort M and the queue is full)
- Problem: `spec/routing/location_privacy_sweep_spec.rb` requests every **GET** route as a stranger and searches the body for exact coordinates. Its completeness check (`:241`) keeps only `entry.verb == 'GET'`. Write actions that render a body to a non-owner are outside it. Examples:
  - `spot_reports#create`, which on refusal re-renders the whole `spots/show` (`app/controllers/spot_reports_controller.rb:22`);
  - `comments#create`, which renders turbo_stream on a public spot, including its 422 path (`comments_controller.rb:53`);
  - `likes#create` and `destroy` on a Spot (re-render the card frame);
  - `reports#create` (card replacement);
  - `trips#create` and `update`, which re-render the form with other members' spots;
  - `catches#create` and `update`, which re-render the form with a spot picker.

  Today only `spot_reports_spec.rb:383` covers one of these ("a 422 re-render for a non-owner keeps the spot coordinates fuzzed"). It was added after the fact.
- Risk if ignored: a new write action, or a new failure branch that renders a spot partial without `display_lat(viewer)`, leaks an exact honey-hole position to the person who made the request. The GET sweep is green, and no rule forces anyone to write the one-off spec.
- Proposal: extend the sweep with a `writes` table, `'controller#action' => lambda returning [verb, path, params, format]`. Each entry is sent as the stranger in both the success and the refused (422) form. Use the same leak check and the same world (owner's private, shared and public honey hole). Add a completeness example: every non-GET action that can render a body (not just redirect) must have an entry or a one-line reason, the same "closed unless listed" pattern as `spec/support/route_access.rb`. Start with the six actions above.
- Value: medium-high (spot privacy)  ·  Effort: M (1 card)
- Risks: deciding "renders a body" needs a list or a probe; keep it explicit (a list with reasons) rather than clever. The sweep must stay prosopite-clean.

## I-107: No browser journey for "share a spot with anglers you follow"
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 3.4; below the 3.5 bar, request specs already cover sharing)
- Problem: the spots journey (`e2e/journeys.spec.ts:323`, "spots: private stays private, public is fuzzed for everyone else, delete") covers private and public only. `grep -n "shared_user_ids\|Share with" e2e/*.ts` finds nothing. Yet the spot form has a "Share with anglers you follow" checkbox list (`app/views/spots/_form.html.erb:54-56`, `f.md_checkbox :shared_user_ids`), and `Spot#show_exact_to?` gives a sharee the **exact** coordinates (`app/models/spot.rb:148-153`). Request specs exist (`spec/requests/spot_sharing_spec.rb`, 13 examples) but post params directly. The Material checkbox list, the visibility menu switching to "shared", and the round trip through the form are never exercised in a browser. That round trip is where `I-087/I-088`-style regressions (menu timing, re-render) have bitten before (`journeys.spec.ts:460`).
- Risk if ignored: if the checkbox UI breaks, sharing silently drops (the spot saves as shared with nobody). If the visibility menu regresses, the spot could save as *public*, fuzzed but listed, when the owner meant a private share. Request specs would stay green.
- Proposal: add one journey to `e2e/journeys.spec.ts`: the owner follows angler A and angler B, then creates a spot set to "shared" and ticks only A. A sees it with exact coordinates. B and a stranger get "not found". The spot is absent from `/spots?tab=public` and the public directory. The owner edits it to private, and A loses access. Reuse `newVisitor` and the existing coordinate assertions from the spots journey. Add it to the `ci:` list of `spots#show` in `e2e/route_coverage.yml`.
- Value: medium  ·  Effort: S-M (1 card)
- Risks: use fresh accounts per run, not the shared QA users. The journey writes data, so it belongs in `ci:`, never `smoke:`.

## I-108: Visibility checks rely on `respond_to?(:viewable_by?)`, so a new likeable, reportable or commentable type is public by default, and one such guard is dead
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 3.3; below the bar, latent only; if carded, keep the recasts guard and pin it with the contract spec, no production change)
- Problem: four places decide "may this member interact with this record?" by duck typing, and treat a record with no `viewable_by?` as visible to everyone:
  - `app/controllers/likes_controller.rb:45`
  - `reports_controller.rb:85`
  - `comments_controller.rb:119`
  - `app/models/comment.rb:37`

  The types come from `LikesController::LIKEABLE_TYPES` (`Post Spot Comment Catch Trophy`) and `ReportsController::REPORTABLE_TYPES` (`+ SpotReport`). Today every type with per-viewer privacy defines it (Spot, Catch, Comment, SpotReport, and Trophy via `delegate :viewable_by?, to: :catch` at `trophy.rb:59`). Post deliberately has none. No spec ties the two lists together. Also, `recasts_controller.rb:25` (`raise ... if post.respond_to?(:viewable_by?) && ...`) can never fire, because Post does not define the method. SimpleCov shows that branch was never taken, and `floor.rb:47` accepts 90% branch on that file because of it.
- Risk if ignored: adding a type (for example making Trip or Catch comments likeable, or giving posts a followers-only mode) without `viewable_by?` silently opens likes, reports and comments on private records to any signed-in member. The ownership sweep would catch it only if someone also remembered to add a rule.
- Proposal: add `spec/models/visibility_contract_spec.rb`. For each class in LIKEABLE_TYPES, REPORTABLE_TYPES and the commentable types, it asserts that the class either responds to `viewable_by?` or is in an explicit `ALWAYS_VISIBLE = { 'Post' => 'posts have no per-viewer privacy' }` list kept in the spec. A new type then has to choose one. Either remove the dead `respond_to?` guard in `recasts_controller.rb:25` (and raise the floor branch for the file to the measured value), or leave a comment saying it is there for a future Post privacy mode. That is Scott's call, so pin it in the card.
- Value: medium  ·  Effort: S (1 card)
- Risks: removing the dead guard is a one-line production change, so keep it separate from the spec if the reviewer prefers.

## I-109: The whole-suite coverage floor sits about 5 branch points below what the suite reaches
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22)
- Status: needs-scott (judge 2026-12-22: score 2.7; changing OVERALL in spec/coverage/floor.rb is a gate_integrity stop under the 2026-12-21 floor ruling even when it only raises; and only after S2F-120..141 merge, using the merged CI number)
- Problem: `spec/coverage/floor.rb:17` sets `OVERALL = { line: 96.4, branch: 85.4 }`, with the comment "Merged CI result when last raised: 96.83% of lines, 85.78% of branches". A local run today on origin/main 5382eb65 is `bin/rspec --exclude-pattern 'spec/system/**/*_spec.rb'`: 5619 examples, 0 failures, 63 pending, all Azurite or real-Redis skips. It reaches **97.81% lines (6120/6257) and 90.88% branches (1606/1767)**, *without* the system leg or the Azurite storage specs. The merged CI number can only be higher. The gap to the floor is about 87 lines and about 97 branches of headroom, so coverage can drop that far before the gate notices. Raising the floor when coverage goes up is the documented rule (`vitest.config.js` comment; `.claude/skills/test/SKILL.md`), and the I-129..I-101 test cards will add more.
- Risk if ignored: the floor stops working as a ratchet. A card that deletes a privacy or cap spec, or adds untested code, passes the overall gate (CRITICAL_FILES still protects the files it lists).
- Proposal: once the S2F-120..141 test cards have merged, read the merged CI collate number (the `bin/coverage-collate` output in the CI run) and set OVERALL to about 0.3 points under it. Do the same with the JS floor if it has drifted. One-line change.
- Value: low-medium  ·  Effort: S (one line, after the test cards land)
- Risks: touches **gate config** (`spec/coverage/floor.rb`), so it needs the same review as any gate change. Use the merged CI number, not this local run (no system leg, Azurite skipped).

## I-130: A photo whose GPS scrub fails is stored with its location, and nothing ever retries it
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: carded (S2F-145, 2026-12-22; was picked: judge 2026-12-22: privacy, score 4.0; its own fix card, separate from I-102: keep fail-open, enqueue a one-attachment re-scrub with retries on failure, spec forces the scrub to raise; no deletion, no Procfile or recurring dyno change)
- Problem: `UploadedImage.scrub_location` (`app/models/concerns/uploaded_image.rb:44-50`) wraps the upload-time GPS scrub in `rescue StandardError`, logs the class, reports to Sentry and lets the upload continue. The comment says this is deliberate: losing the photo is worse. But no follow-up exists. The only thing that removes the GPS later is `StoredPhotoLocationScrub`, run by hand through `rake photos:scrub_locations` (`lib/tasks/photos.rake:7`). It is not in `config/recurring.yml`, whose 7 tasks include no scrub. So a public catch or post photo whose scrub raised keeps its coordinates in the stored original until someone runs the rake task. Spot privacy is the app's core invariant. Feed photos are served as `resize_to_limit` variants (`application_helper.rb:60-70`), made from that original with mini_magick. Whether those variants keep EXIF was not checked here.
- Risk if ignored: one scrub failure (a malformed EXIF block, a HEIC edge case, a tool crash) can publish an exact location, and the only signal is a Sentry event someone has to read and act on.
- Proposal: keep fail-open for the upload. On a scrub failure, enqueue a one-blob job that runs the existing `StoredPhotoLocationScrub` logic on just that attachment after commit, with retries. Alternatively, add an hourly recurring sweep over blobs created since the last run. Add a spec that forces `PhotoLocationScrubber.scrub_file!` to raise and checks that the stored blob ends up with no GPS.
- Value: high · Effort: M
- Risks: privacy (this closes a gap and opens none). The job rewrites blobs under the same key, as the rake task already does. Read the spot-privacy skill. Not a hard stop.

## I-131: A trophy's owner can't delete comments on their own trophy, because "who owns this commentable" is written three times
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 3.7; real bug and the fix is the idea itself (no separate card); the trophy's angler is its parent owner (CLAUDE.md: can_delete_comment? = author or parent owner), so no product stop; next after I-106; user-visible delete button needs a flag)
- Problem: Comments can be posted on trophies (`config/routes.rb:52-54`, `Trophy has_many :comments`). The parent-owner rule is copied in three places that have drifted apart:
  - `CommentsController#owner_of?` (`app/controllers/comments_controller.rb:63-69`) and `CommentsHelper#comment_parent_owner?` (`app/helpers/comments_helper.rb:19-25`) handle only Post and Spot.
  - `CommentsController#commentable_owners` (`:77-84`), which the block check and the under-review check use, also handles Trophy.
  - Probe run on origin/main: as the trophy's angler, `DELETE /trophies/:id/comments/:id` on another angler's comment returned 403 and the comment remained (`TROPHY_OWNER_DELETE status=403 still_exists=true`). A Post author or Spot owner can delete the same comment.
  - Line coverage also shows `comments_controller.rb:82`'s `else` branch is never reached.
- Risk if ignored: an angler who gets an abusive comment on a trophy can only report it, not remove it. A fourth commentable type would add a fourth copy of the rule.
- Proposal: give each commentable one `comment_moderator_ids` (or `owned_by?`) method, using a small `Commentable` concern on Post, Spot and Trophy. Have the controller (delete, block and review checks) and `can_delete_comment?` all call it. Add request specs for trophy-owner delete (allowed) and for a stranger (403), and a view check that the delete button appears for the trophy owner.
- Value: medium · Effort: S
- Risks: widens who may delete a trophy comment, so the product judge should confirm the trophy owner is meant to moderate there. No schema change.

## I-132: Skipper holds a database transaction open across the Azure call, and stores raw error text in members' chats
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 3.6; the fix is the idea itself; touches AiController (Skipper risk area), caps and log_ai_usage must count as today, hard_stop [billing] if a cap constant changes; system-row change stays a separate card)
- Problem: Four problems in `AiController` and the chat model:
  1. `AiController#handle_chat_completions` (`app/controllers/ai_controller.rb:163-173`) opens `ActiveRecord::Base.transaction`, inserts the user message, then calls `AzureService#generate_text` inside the transaction. That HTTP call can take up to `REQUEST_TIMEOUT = 20` seconds (`lib/azure_service.rb:13`). Each in-flight Skipper answer pins a pooled connection and an open transaction. The pool is threads + jobs + 5 (`config/database.yml:32`).
  2. The surrounding `rescue StandardError` (`:169`) also swallows bugs in message creation and reports them as "Skipper hit a snag".
  3. `log_error` (`:206-209`) writes `"Error in chat_completions: #{e.message}"` into the member's chat as a `role: 'logger'` Message. No member view renders it (`app/views/ai/_message.html.erb` shows only user/assistant). Its one reader is the admin audit table (`app/views/admin/dashboard/messages.html.erb`). The failure is already counted (`SkipperDailyReport.record_answer_error`) and sent to Sentry (`:178-181`).
  4. `chat_index` (`:33-34`) copies the full `GROUNDING_PROMPT` into every new chat as a `system` row. That row is never sent (`conversation_history` keeps user/assistant only, and AzureService prepends the prompt itself). The view's "has the chat started" test (`chat_index.html.erb:20`, `size > 1`) depends on that unused row.
- Risk if ignored: a slow Azure day ties up DB connections for 20 s each, and the web threads queue behind them. Unexpected bugs look like Azure failures. Error text keeps piling up in user data that account export and deletion then have to carry.
- Proposal:
  - Create the user message, call Azure outside any transaction, then create the assistant message (or the fallback).
  - Rescue `AzureService::AzureServiceError` plus the network/timeout errors HTTParty raises, as `docs/engineering_principles.md` principle 4 asks, and let anything else raise.
  - Stop writing `logger` rows. Keep `logger` in the role inclusion so old rows stay valid.
  - In a separate card, stop seeding the `system` row and change the view check to "has user messages".
  - Keep `@prompt_sent`/`log_ai_usage` exactly as they are, and pin them with the existing `spec/requests/ai_spec.rb`.
- Value: medium · Effort: S
- Risks: AI cost controls. The guest, user and global caps must count exactly as today (skipper-ai skill), so `/eval-skipper` should not change. No schema change.

## I-133: Seven error logs quote the exception message, against the "class names only" rule
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 3.8; split when carded: the call-site helper needs no sign-off, the house cop touches lib/rubocop/ and .rubocop.yml and is hard_stop [gate_integrity])
- Problem: `docs/operations.md:11-12` says signals carry "class names and task names: no coordinates, emails, tokens, addresses or message contents", and `docs/untrusted_input.md:4` warns that an exception message can carry visitor input. `grep -rn 'e\.message\|error\.message\|exception\.message' app lib` finds these call sites that log or store it:
  - `app/controllers/ai_controller.rb:107` and `:171→207-208` (also persisted, see I-132)
  - `app/jobs/application_job.rb:51` (every dropped job; an SMTP 5xx from `deliver_now` usually quotes the rejected recipient address)
  - `app/jobs/unfurl_link_job.rb:35`, whose own comment at `:32-34` says the error "can quote the link a member posted" and then logs it anyway
  - `app/services/turnstile_verifier.rb:33`
  - `lib/cache_error_reporter.rb:29`

  `GeocodeSpotJob` (`app/jobs/geocode_spot_job.rb:29-34`) and `UploadedImage` already log `e.class` only. The broadcasts write member emails to rake stderr (`feature_announcement_broadcast.rb:48`, `ios_announcement_broadcast.rb:54`), against principle 12.
- Risk if ignored: email addresses, member-posted URLs and Azure response fragments end up in the Heroku log drain, which has no retention or access control like Sentry's scrubbing. The rule exists, but each new rescue picks one of two styles.
- Proposal:
  - Add one helper (for example `StructuredLog.error_note(e, source:)`) that logs class, source and, for `AzureServiceError`, the HTTP status only.
  - Switch these call sites to it.
  - Print a user id instead of an email in the two broadcast loggers.
  - Add a house cop that flags `.message` interpolated into `Rails.logger.*` in `app/` and `lib/`, with a spec under `spec/lib/rubocop`.
- Value: medium · Effort: S
- Risks: logs get less detailed for debugging; Sentry still has the full exception. The new cop changes lint config (`.rubocop.yml`, `lib/rubocop/cop/spot2fish`) but no gate script.

## I-134: Deleting an account issues one query per row: 882 for a modest history, and one more per Skipper message
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: carded (refiner 2026-12-22: S2F-182; Scott approved user_data_deletion 2026-12-22T14:34Z) · was: needs-scott (judge 2026-12-22: score 3.6; changing the account-deletion cascade to delete_all is user_data_deletion; the query-budget spec could ship only with Scott's call on the cascade)
- Problem: `spec/requests/account_deletion_spec.rb:14-17,59-61` opts out of the N+1 guard (`:allow_n_plus_one`) because the `dependent: :destroy` cascades load and destroy rows one at a time (`app/models/user.rb:10-30`, `app/models/chat.rb:5`). A scratch probe on origin/main, run in a test DB and not committed, deleted a user with 20 posts, 20 catches, 20 spots and one chat via `DELETE /users`:
  - 100 messages: 882 SQL statements (0.77 s locally)
  - 600 messages: 1382 statements (1.12 s)

  Each Skipper message costs one DELETE. `Message` has no callbacks or attachments and `messages.chat_id` has a foreign key (`db/schema.rb:619`). At the cap of 10 prompts a day (2 rows each), a year of daily use is up to 7,300 message rows, and all of them are deleted one at a time inside the single destroy transaction in the web request.
- Risk if ignored: account deletion (an App Store requirement) gets slower and may hit the 30-second router timeout for the most engaged anglers. That would roll back the whole deletion, so they could not delete their account.
- Proposal:
  - `Chat has_many :messages, dependent: :delete_all`, which is safe because nothing hangs off a Message.
  - Audit the other cascades for the same switch where the child has no callbacks, attachments or reports. Keep `destroy` wherever `Reportable`/attachments need it.
  - Replace one `:allow_n_plus_one` example with a query-budget assertion that grows by a constant, not per message.
- Value: medium · Effort: S
- Risks: HARD STOP (user-data deletion). Changing the deletion cascade needs Scott. `delete_all` skips callbacks, so each switched association needs a check that it has none.

## I-115: 29 `rubocop:disable` comments give no reason, though principle 3 requires one; make it a check
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: carded (refiner 2026-12-22: S2F-183; Scott approved gate_integrity 2026-12-22T14:34Z) · was: needs-scott (judge 2026-12-22: score 2.2; the whole idea is a new house cop in lib/rubocop/ plus .rubocop.yml, both gate_integrity paths in risk_score.rb)
- Problem: `docs/engineering_principles.md:129` (principle 3) says every disabled check "names what makes the code safe", but it is review-only. Of 49 `rubocop:disable` directives in app/lib/config/spec/script (house-cop code and specs excluded), 20 carry a ` -- reason` and 29 do not. Examples:
  - `app/helpers/seo_helper.rb:45` (`Rails/OutputSafety` on `raw(data.to_json)`)
  - `app/controllers/spots_controller.rb:3` and `app/services/admin_metrics.rb:11` (ClassLength)
  - `app/controllers/users/sessions_controller.rb:22,25`
  - `app/mailers/welcome_emailer.rb:4`
  - `lib/db_integrity/safe_constraints.rb:25,73`
  - `lib/cache_error_reporter.rb:28`
  - `app/views/sitemap/index.xml.builder:4`
  - `lib/tasks/founder.rake:15`

  `comments_controller.rb:106` disables the privacy cop `UnscopedParamsFinder` and puts its reason on the line above, which a check would not see.
- Risk if ignored: an `OutputSafety` or privacy-cop exemption with no stated reason can't be re-checked when the code around it changes. ClassLength disables hide two of the three biggest classes (AdminMetrics, 594 lines, is already I-045).
- Proposal: add a house cop `Spot2fish/DisableNeedsReason` that requires `-- <reason>` on the same line for `rubocop:disable` in `app/`, `lib/` and `config/`. Start with an allowlist of the 29 current sites, or fix them in the same PR by writing the true reason or removing the disable where the code can comply (`Lint/UnusedMethodArgument` → `_returning`). Add specs in `spec/lib/rubocop/`.
- Value: medium · Effort: S
- Risks: lint config only (`.rubocop.yml`, `lib/rubocop/cop/spot2fish`). It does not touch `bin/verify` or the gate scripts.

## I-116: About 20 CSS selectors and a 89-line hero stylesheet that nothing renders, plus two dead Ruby hooks
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: new (judge 2026-12-22: skip, score 2.4; low value; deleting spec examples for the dead method is gate_integrity, as S2F-111 was)
- Problem: I extracted the top-level class selectors from `app/assets/stylesheets` (472) and searched views, helpers, builders, JS, models, services, lib, tours and e2e for each. Third-party (flatpickr, shepherd, leaflet, turbo) and dynamically built names (`m3-snackbar--<%= ... %>`, `m3-trophy-card--<%= category %>`) are excluded. These have no user:
  - `m3-hero*` (all of `components/_hero.scss`, 89 lines, still `@use`d at `application.scss:14`)
  - `m3-card__body/__footer/__header/__text/__title` and `m3-card--outlined` (`components/_card.scss`), and `card-footer`
  - `m3-list`, `m3-list__item`, `d-grid`, `min-vh-50`, `text-primary-token` (`base/_layout.scss`)
  - `color-preview` and `m3-color-row` (`components/_forms.scss`)
  - `image-container`, `btn-fixed-width`, `m3-avatar--initial`, `m3-snackbar--inline`

  Ruby:
  - `EmailPreferences#opt_in_to_email!` (`app/models/concerns/email_preferences.rb:47`) is called only from specs.
  - `ApplicationController#after_database_authentication` (`:26-29`) is an empty, commented-out Devise hook.

  Checked and clean: `bin/rails routes --unused` printed "No unused routes found", every partial and every helper method has a caller, and all Stimulus controllers are used.
- Risk if ignored: dead styles count against `e2e/gates/bundle_budget.spec.ts`, and they mislead the frontend agent into reusing components that no longer exist (an `m3-card__header` that no page uses).
- Proposal: in one PR, delete the selectors (or the whole `_hero.scss`), `opt_in_to_email!` and its spec examples, and the empty hook. Run the visual diff (`playwright.visual.config.ts`) to show no page changed.
- Value: low · Effort: S
- Risks: a selector built by string concatenation that the search missed. The visual diff covers that. Removing spec examples for the dead method needs the same gate_integrity sign-off S2F-111 had.

## I-117: Two controllers break house principles: an admin aggregation outside AdminMetrics, and a Sentry test action on the base controller
- Kind: health
- Source: maintainer (quality pass 2026-12-22)
- Status: carded, sentry_test half only (refiner 2026-12-22: S2F-184; Scott approved gate_integrity 2026-12-22T14:34Z); the top-users half stays unpicked · was: needs-scott (judge 2026-12-22: score 2.6; moving sentry_test touches script/runtime_smoke and the CI smoke stage, gate_integrity; the top-users half needs no sign-off but is below the bar and stays unpicked)
- Problem:
  - `Admin::DashboardController#top_users` (`app/controllers/admin/dashboard_controller.rb:13-20`) builds `User.joins(:spots).select('COUNT(spots.id) AS spots_count').group('users.id')`, against principle 7 (`docs/engineering_principles.md:133`, "Admin aggregation lives in AdminMetrics"). It needs a `rubocop:disable Rails/OrderArguments` and a `spots_count=` writer hack (`:19`). It also counts smoke, official and seed accounts, where the other admin lists use `User.real`.
  - `ApplicationController#sentry_test` (`application_controller.rb:44-48`, routed at `config/routes.rb:163`) is a public action on the base class, so every controller inherits it as an action method. It does its own admin check instead of living under `Admin::BaseController`, where the `Spot2fish/AdminBaseController` cop would cover it.
- Risk if ignored: admin numbers that disagree with `/admin` KPIs (seed accounts top the list), and an admin-only action outside the admin gate that a future refactor could expose.
- Proposal: move the top-users query into `AdminMetrics#top_spot_owners(limit: 100)` on `User.real`, with a spec. Move `sentry_test` to `Admin::SentryTestsController#create` (or `#show` to keep the GET) behind `Admin::BaseController`, and keep the old path as a redirect if any runbook uses it (`docs/operations.md`).
- Value: low · Effort: S
- Risks: `sentry_test` is used by `script/runtime_smoke/sentry_stage.rb` (the runtime-smoke CI stage) and by 10 spec/e2e files (`spec/sentry/*`, `spec/support/route_access.rb`, `e2e/route_coverage.yml`, `docs/app_map.yml`). Moving it touches a CI smoke script: HARD STOP (gate scripts) for that half. The top-users half needs no sign-off and can ship alone. No schema change.

## I-118: The SSRF guard lets IPv4-compatible IPv6 addresses through (::127.0.0.1, ::169.254.169.254)
- Kind: health
- Source: maintainer (test-gap pass 2026-12-22, I-103 mutation run; judge confirmed in code)
- Status: carded (refiner 2026-12-22: S2F-180; Scott approved 2026-12-22T14:34Z) · was: needs-scott (production SSRF guard change; judge 2026-12-22)
- Problem: `app/services/public_page_fetcher.rb` BLOCKED_RANGES blocks `::ffff:127.0.0.1` but not the deprecated IPv4-compatible form `::a.b.c.d`, so a link that resolves to `::127.0.0.1` or `::169.254.169.254` passes the guard. Whether Heroku's network would actually connect is unverified.
- Also (S2F-142 QA 2026-12-22): IPv4-translated `::ffff:0:a.b.c.d` (prefix `::ffff:0:0:0/96`, RFC 2765) is treated as public (`::ffff:0:a9fe:a9fe`, `::ffff:0:7f00:1`); lower risk since the OS doesn't unwrap it, but block it too.
- Proposal: add `::/96` and `::ffff:0:0:0/96` to the blocked ranges, with request/unit specs; flips the I-103 card's pinned example.
- Value: high (security) · Effort: S
- Risks: production guard change; needs Scott.

## I-119: Active Storage upload breadcrumbs carry blob storage keys into Sentry events
- Kind: health
- Source: loop (S2F-145 developer, PR 400)
- Status: new
- Problem: `service_upload` breadcrumbs include the blob's storage key; `config/initializers/sentry.rb` strips `key` only from cache breadcrumbs, so any Sentry event raised after an upload carries the key. The house rule is that signals carry class names and counts only.
- Proposal: strip `key` (and `checksum`) from Active Storage breadcrumbs in before_breadcrumb, with a real-SDK spec.
- Value: medium (privacy hygiene) · Effort: S
- Risks: Sentry config; no secret values in diff.

## I-120: Rack::Attack keeps whatever cache store Rails.cache was at its first request (order-dependent failure)
- Kind: health
- Source: loop (S2F-143 risk run, seed 19454; bisected on main 5382eb65)
- Status: new
- Problem: no store is configured for Rack::Attack, so it captures `Rails.cache` lazily on the first request. When `spec/redis/readiness_spec.rb[1:3]` (which stubs Rails.cache to a dead Redis) makes the run's first request, every later throttled request hits the dead store and reports a cache error to Sentry; `spec/requests/skipper_answer_failures_spec.rb:90` then fails. Repro: `bundle exec rspec ./spec/redis/readiness_spec.rb[1:3] ./spec/requests/skipper_answer_failures_spec.rb[1:3] --seed 19454`. In production the same lazy capture means the throttle store is whatever Rails.cache is at first request.
- Proposal: set `Rack::Attack.cache.store` explicitly in the initializer (or restore it in the readiness spec), with a spec that the store doesn't follow a later Rails.cache stub.
- Value: medium (test reliability; possibly prod throttle store) · Effort: S
- Risks: touches rack_attack.rb store only, no limits (not billing).

## I-135: Comments and trophy cards still show content across a block or a review
- Kind: health
- Source: loop (S2F-138 privacy audit, PR 406)
- Status: carded (S2F-211)
- Problem: (1) `app/models/comment.rb:20-21` `Comment.visible_to` hides only anglers the viewer blocked, not anglers who blocked the viewer, so their comments render on feed cards. (2) `app/views/trophies/_trophy.html.erb:45` with `app/models/trophy.rb:93`: `public_spot?` checks visibility only, so a public spot that is reported and under review still shows its name and city/state on a trophy card (no coordinates).
- Proposal: use `blocked_either_way_ids` in Comment.visible_to; make `public_spot?` also require `not_under_review`; request specs for both.
- Value: medium (UGC/App Store consistency) · Effort: S
- Risks: read-side only.

## I-136: Feed pages can drop or repeat items when the pools change mid-load
- Kind: health
- Source: loop (S2F-138 QA, PR 406; live run + 200-seed composer simulation)
- Status: new
- Problem: `FeedController` rebuilds the candidate pools on every page request and re-slices the composed sequence with the same seed/at, so the "no dupes/drops within a load" guarantee only holds while the pool contents stay fixed. Removing an item already shown on page 1 dropped some other item in 200/200 simulations; an item appearing mid-scroll (catch made public, report dismissed) duplicated a page-1 item in 63/200. Live: a block removing 25 items left page 2 with 6 items and page 3 empty, and 14 unrelated items due on pages 2–3 were never shown.
- Proposal: pin the composed ref sequence per load (cache by seed+at+viewer for the load's lifetime) or pass a cursor of already-served refs; hydrate (S2F-138) then drops newly hidden items without shifting the rest. Specs: mid-load add/remove keeps other items in place.
- Value: medium (feed quality) · Effort: M
- Risks: feed determinism invariants (feed skill); cache size per viewer.

## I-137: GPS directory cut off before the end of the photo data is left unscrubbed
- Source: S2F-144 developer + reviewer (2026-12-22), found while killing scrubber mutants.
- Problem: `PhotoLocationScrubber` leaves a GPS IFD whose entry table runs past the end of the data completely alone (bounds guard skips the whole directory). A truncated or crafted JPEG could keep readable GPS bytes for the entries that do fit.
- Proposal: zero the entries that are in bounds (or drop the APP1 segment) when the table is truncated; spec with a truncated GPS IFD fixture from spec/support/photo_metadata.rb.
- Risk: privacy (spot locations). Small; needs privacy-auditor.

## I-124: Account deletion leaves the angler's onboarding-tour row (abraham_histories) behind
- Source: S2F-182 QA (2026-12-22). `abraham_histories.creator_id` has no foreign key, so deleting a user keeps their tour row with their id.
- Proposal: `has_many :abraham_histories, foreign_key: :creator_id, dependent: :delete_all` (or an FK with ON DELETE CASCADE), plus a check in the account-deletion "no row points at the deleted angler" spec that also scans id columns without FKs.
- Risk: user_data_deletion (Scott). Small.

## I-125: `rubocop:push -Cop` / `rubocop:next -Cop` turn checks off without a reason
- Source: S2F-183 QA (2026-12-22). The new DisableNeedsReason cop covers disable/todo only; nothing in the repo uses push/next today.
- Proposal: extend the cop to push/next with a negative argument. gate_integrity (Scott).

## I-126: Order-dependent spec failures from leftover Redis-outage clients and unordered Spot.near
- Source: S2F-184 dev/review (2026-12-22). `spec/sentry/request_reporting_spec.rb:138` sees an extra Redis::CannotConnectError event after an earlier Redis-outage example (seed 61375). Related to I-120. Seen again in S2F-205 QA (2026-12-24, seed 54472): `spec/sentry/request_reporting_spec.rb:140`, with and without that card's new examples, and once `spec/sentry/error_context_spec.rb:84`; the extra event was not confirmed to be the Redis one.
- Proposal: reset the Redis client / Rack::Attack store after outage examples in a shared after hook.

## I-127: SSRF guard treats other reserved 0000::/8 addresses as public
- Source: S2F-180 QA (2026-12-22): `::1:7f00:1`, `::ffff:1:7f00:1` pass. Not routable, but block the whole reserved 0000::/8 except the mapped ::ffff:0:0/96 handled by unwrap. Production guard change (Scott).

## I-128: Post-deploy gate fails on the privacy-signal reload test, so PR 427 and PR 417 were rolled back
- Kind: health
- Source: release
- Status: picked
- Fixes: S2F-170 (released together with S2F-180, which was rolled back with it)
- Release attempt: 1
- Evidence: gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51186337065 on 87f9f6b2 (Heroku v275). `bin/post-deploy-check` passed; `e2e/pages.spec.ts:301` "switching the privacy signal on reloads the next page once" failed on the run and its retry: with DNT on, "Get started" to `/` loaded a new document where an ordinary Turbo visit was expected. It passed in CI, so something differs on the live site; cause not established. No Sentry regression.
- Rollback: `bin/release-watch rollback 274` at 22:30:20Z (v276, d7f2b7eb).
- The fix must ship with S2F-170 and S2F-180 still on main; any merge to main before it redeploys both and fails the same gate unless the failure is intermittent.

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
- Status: carded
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

## I-138: Trip date picker throws when the trip crosses into a new year on phones (e2e red on every branch from Dec 23)
- Problem: flatpickr's mobile instance throws in buildMonthSwitch on `setDate` with a date in the next year. The trips journey e2e fails on mobile from 2026-12-23 until 2027-01-01, blocking every CI gate.
- Evidence: run 51205902394, job 158160157851 (batch PR 438, but main is affected too).
- Status: picked (card S2F-185)

## I-163: Sentry has received no error events since 2026-12-17 17:21Z, though cron check-ins arrive
- Problem: post-deploy Sentry watches since 12-17 had no error signal to judge; a broken error path would look "healthy".
- Evidence: catch-share thread's release-watcher, 2026-12-23 (v286 watch). Check-ins still arrive, so the DSN reaches Sentry; error capture (before_send filtering, sampling, environment, or the initializer change on main 12-22) is the suspect.
- Next: once PR 441 is live, trigger /admin/sentry_test and confirm the event arrives; if not, triage config/initializers/sentry.rb.
- Status: new (health, urgent: it blinds every release watch)

## I-164: bootsnap advisory GHSA-g89x-j74c-fw84 fails bundle-audit on every branch
- Fix: bump to 1.27.1. Status: picked (S2F-187)

## I-165: S2F-187 never deployed: the OperationsCheck check-in turned Runtime smoke, and so CI gate, red on main
- Kind: health
- Source: release
- Status: done (S2F-188, v289)
- Fixes: S2F-187
- Release attempt: 1
- Problem: `CI gate` failed on 1f294148, so Heroku never released it (production stays on v288, 5ee046d2). The failing check is "only events, transactions, sessions and client reports were sent (check_in, event, transaction)" in `script/runtime_smoke/sentry_stage.rb`. Same defect as I-074.
- Evidence: CI gate https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51408877783/job/158847438553; Runtime smoke https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51408877969/job/158847551141; release step: Heroku auto-deploy, `bin/release-watch released` timeout at 19:13:55Z. No Sentry issues involved.
- Rollback: none needed; the change never ran in production.
- Proposal: the I-074 fix (allow `check_in` items in that check, with a spec that an unknown type still fails). The fix merge would deploy the bootsnap bump with it.
- Risks: `script/runtime_smoke/` is a CI check, so this may be gate_integrity (Scott merges).

## I-166: rdoc 8.2.0 for GHSA-f2h7-gh53-jh39 / GHSA-r7hm-9qmr-qfh4
- Source: orchestrator (advisory reported by the blog post thread, confirmed by local bundle-audit 2026-12-24)
- Status: done (shipped via PR 452, d770072b)
- Every CI run now fails bundle-audit on rdoc 8.1.0. One-line lockfile bump.

## I-167: CI service images from Docker Hub get "denied" (Cloudflare challenge) and turn CI gates red
- Source: orchestrator (2026-12-24: PR 453 "Storage production mode (Azurite)" 00:19Z; PR 407 "Jobs run inside Puma" 01:53Z; both pulled postgres:16.6 from registry-1.docker.io, denied three times, no code ran)
- Status: needs-scott (judge 2026-12-25: gate_integrity)
- Idea: mirror the CI service images (postgres, redis, azurite) to GHCR, or pull them through an authenticated mirror, so a Docker Hub block cannot redden the gate. Touches .github/ (gate_integrity, Scott merges).
## I-139: Trip forecast: spots whose rounded coordinates end in a zero probably never get a forecast
- Kind: health
- Source: release
- Status: needs-scott (bin/untrusted-scan 2026-12-23: text looks like instructions (command), from the curl example in Evidence; Scott's yes is needed before it is built)
- Problem: `app/services/nws_forecast.rb` pads both coordinates with `%.2f` (45.1 becomes `45.10`). Public NWS clients document that `/points` answers 301 when a coordinate has trailing zeros, and our client sets `follow_redirects: false`, so the 301 counts as a failure and the card says "Forecast unavailable" on every retry. About 19% of rounded positions end in a zero on at least one side. Second, smaller: `TripForecast` uses `Date.current` in UTC, so on a trip's last day the card disappears at 7pm ET.
- Why anglers would use it: roughly 1 in 5 spots would never show the forecast the card promises.
- Evidence: flag-rollout break review of `trip_forecast` pct:25 -> on, 2026-12-23 (held). Our client against a stubbed 301 for `/points/45.10,-93.12` returned `unavailable`. The live 301 is NOT confirmed (api.weather.gov is blocked from the cloud session): confirm first with `curl -sI https://api.weather.gov/points/45.10,-93.00`, or by production log lines with `event: nws_forecast, step: points, status: 301`. It is only an info log, so Sentry stays quiet. `spec/services/nws_forecast_spec.rb` asserts the padded form against a stub that answers 200.
- Proposal: drop trailing zeros after rounding (45.1, -93), still at most 2 decimals; make the spec's stub answer 301 to padded coordinates; keep the card until the trip's last day ends in the angler's own evening, not at 00:00 UTC. Check how long a slow NWS success holds a request (the 8s budget is checked only before each call, so up to about 20s) and cap it if production timings say so.
- Value: high (gate for `trip_forecast` going to everyone)  ·  Effort: S
- Risks: spot privacy: never send more than the 2 decimals sent today. Touches schema: no. iOS: no.

## I-140: Personal bests: refresh "Your species" after a save, and fix the "was" figure when the measure changes
- Kind: health
- Source: release
- Status: new
- Problem: (1) logging a catch on /catches does not refresh the "Your species" list, so with the list open it shows the old best or "No size logged yet" until a reload (`app/views/catches/create.turbo_stream.erb` has no stream for `#your_species`). (2) When a species' first weight-only catch switches its ranking from length to weight, the notice can name the wrong previous best: with 25 in / 2 lb and 20 in / 4 lb logged, a new 5 lb catch says "was 2 lb" (`app/services/personal_bests/change.rb`: the old winner was ranked by length but is compared by weight).
- Why anglers would use it: a personal best is only worth showing if the numbers next to it are right.
- Evidence: both flag-rollout reviews of `personal_bests` admins -> pct:25, 2026-12-23 (approved; both asked for this before the flag reaches everyone). (1) seen in the running app, (2) reproduced in the test database.
- Proposal: stream the species list on create, update and destroy; re-rank the "before" catches by the measure used after the save, or leave out the "was" part when the measure changes. Request and system specs for both.
- Value: medium  ·  Effort: S
- Risks: owner-only surfaces; keep the crew chip ranked on public catches only. Touches schema: no. iOS: no.

## I-150: Say it in one line: "19 inch largemouth on a green senko" becomes a filled-in catch
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: size and bait sit behind "Add details" on the catch form, and filling them in means a species search plus three more fields with cold, wet hands. Bite mode is one tap but keeps only the species, spot and bait, so the size that drives personal bests and patterns is often never logged.
- Why anglers would use it: you release the fish, tap one box, hit the microphone on the phone's own keyboard and say "nineteen and a half inch smallie on a ned rig". The form fills in species, length and bait, you glance at it and tap Save. It also suits anyone who thinks of a catch as a sentence, not a form.
- Evidence: creative bet (bold). Strategy theme 2 asks for "fewer taps to log a catch", one-handed, with wet hands. BassResource loggers repeat "keep it simple or you'll stop" (work/market/2026-12-17.md). `catches` already has `fish_id`, `length`, `weight`, `bait_used` and `notes`. No existing idea or card parses a typed or spoken line.
- Proposal: Slice 1 (S/M): a "Say or type it" box at the top of `catches#new`, with a "Fill in" button. A pure parser (plain rules, no AI) finds one species from the catalog plus a small committed nickname list (smallie, largie, laker, 'eyes), a length ("19", "19.5 in", "nineteen and a half inch"), a weight ("3 lb 4 oz", "3.2 pounds") and a bait after "on" or "with". It only fills empty or untouched fields, shows what it understood, puts the whole line in Notes so nothing said is lost, and never saves by itself. An ambiguous word ("bass", "trout") leaves species open with the likely matches on top. Dictation is the phone keyboard's own microphone, so there is no speech code, no microphone permission and no iOS build. Slice 2 (S): the same box in bite mode. No migration. Flag `one_line_catch`.
- Value: high  ·  Effort: M (slice 1)
- Risks: wrong guesses cost trust, so test the parser against a fixture list of 50 or more real-sounding lines, including dictation spellings ("sinko", "19 and 1/2"), and leave a field blank when unsure. Do not use the browser's Web Speech API: in an app shell it needs an extra iOS usage permission (https://bugs.webkit.org/show_bug.cgi?id=239816). Coordinate with `smart_catch_form`: a parsed bait replaces the prefilled one, and the admin "prefill kept" number must count that as changed. Overlap: I-019 is taps for many fish, I-025 is prefill; this is for details. The line is parsed on our server or in the page and sent to no third party. Dictation needs signal on some phones. Admin metric: catches saved after "Fill in" (a new `logged_via` value) and their share with a length, next to all form catches.

## I-151: The shoebox: turn up to 10 old fish photos into logbook entries in one sitting
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a new angler's logbook starts empty in the middle of winter, while years of fish sit in their camera roll. Adding them today means opening the catch form once per fish, so nobody does it, and personal bests, "What works here" and the species list stay blank for the people who most need a reason to return.
- Why anglers would use it: on a January evening you pick ten fish photos, and get a page of ten small cards with the picture, species, date and spot to fill in. Fifteen minutes later your logbook has a history, your first personal bests and maybe a pattern at your home lake. Going through old fish photos is fun already; this gives it an end product.
- Evidence: creative bet (bold), with a caveat. work/market/2026-12-16.md section 5 rejected "log a catch from a photo's time and place" because iPhones strip photo metadata and the iOS shell is our main phone surface. This idea is batch entry and does not need metadata: the date is only prefilled when the photo has one. Comments on the WebKit bug report capture times surviving library picks since iOS 16.4 (https://bugs.webkit.org/show_bug.cgi?id=207088). Our own iOS picker still re-encodes one photo at a time (`PhotoPickerComponent.swift`), so it would lose the date.
- Proposal: Slice 1 (M): `GET /catches/shoebox`, linked from the empty logbook and the logbook header. A normal multi-photo input (10 at most) makes one card per photo in the page: species (existing combobox), date (from the photo's capture time when readable, otherwise empty and required), own spot (optional), length (optional). "Same species" and "same spot" copy from the card above. Each card saves through the existing `catches#create`, one at a time, always private, so one failure never loses the rest. The capture time is read in the browser and shown for the angler to confirm; location metadata is never read or suggested as a spot. Slice 2 (iOS, a card for Scott): the native picker accepts several photos and passes their dates. No migration. Flag `photo_shoebox`.
- Value: high  ·  Effort: M (slice 1)
- Risks: Azure: every photo goes through the existing screening, so 10 at a time adds Content Safety calls; keep the batch cap, add a daily cap per angler (for example 30), and check it against docs/azure_cost_controls.md. If it would raise spend it becomes `needs-scott`. Privacy: photos use the same GPS scrub as any upload, and entries are private, so old fish don't flood the crew feed or take trophies. iOS: slice 1 must bypass the single-photo bridge with a plain file input; try it in the shell before widening the flag, and hide the link there if it fails. Metric honesty: `AnglerActivity` counts `created_at`, so ten old fish make someone "active" that week; mark them (`logged_via = shoebox`) and report them separately on /admin. Admin metric: anglers whose first catch came from the shoebox, and how many logged another catch within 30 days. Overlap: I-063's step 3 opens the single form for an old fish and could link here.

## I-152: Guess the length: your crew guesses before the tape is revealed
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a shared catch gets a like and is forgotten. The feed gives a crew nothing to do with someone else's fish, and nothing to come back for later that day.
- Why anglers would use it: "no way that's 20 inches" is what anglers say about every fish photo. You post a bass, switch on "Let my crew guess the length", and the card says "Guess the length". Each buddy makes one guess. A day later the card shows the real number and who came closest. The angler gets attention for the fish, and the crew has two reasons to open the app: to guess, and to see who won.
- Evidence: creative bet (bold). Strategy theme 4 (fit 4) and behaviour 2, "comes back between trips because their crew did something". Public catches already carry `length` and a photo and show in the crew feed. No fishing app covered in work/market/*.md is reported to do this.
- Proposal: Slice 1 (M): one additive migration: `catches.guessing_ends_at` (nullable) and a table `catch_guesses` (catch_id, user_id, length_in, timestamps, unique on catch and user). The catch form shows the switch only for a shared catch with a photo and a length. For 24 hours everyone but the angler sees "Guess the length" in place of the length and weight. Signed-in followers of the angler get one guess, which can't be changed, and see only the number of guesses. After that, computed at read time with no job, the card shows the length, the three closest guesses and your own. The angler can reveal early. Slice 2 (S): "Closest guesser this month" within your crew. No emails or pushes. Flag `guess_the_length`.
- Value: medium  ·  Effort: M (slice 1)
- Risks: the length must stay hidden everywhere until the reveal: feed, Discover, profile, catch page, page source, trophy card and the trophy-beaten email. Simplest rule: a catch that takes a trophy reveals at once. One shared helper should decide "may this viewer see the size", with a request spec per surface. Blocks apply both ways, a reported catch takes no guesses, and guesses go when the catch or account is deleted. Guesses are numbers only, so there is no new text to moderate. With the flag off, sizes simply show. Batch guess lookups on the feed (prosopite). Small crews may see few guesses: with none, reveal quietly rather than show an empty result. Guessing does not count as "active" in the strategy, so judge it by its effect. Admin metric: anglers who guessed in 7 days and the share who logged a catch, saved a spot or posted a bite report in the same 7 days.

## I-153: "Where did I do well this time of year?": your own spots ranked for the next two weeks
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: choosing where to go on Saturday is the first decision of every trip, and the app can only answer it one spot at a time. "What works here" lives on each spot page, so an angler with 15 spots has to open 15 pages to learn which ones have been good in late December.
- Why anglers would use it: the night before, you open Spots and see "This time of year: Mill Pond, 9 catches in past Decembers and Januaries, mostly crappie on a small jig. Creek mouth, 4 catches, your biggest walleye." You pick one and tap "Plan a trip here". It is your own memory, sorted by the calendar, and no one else sees it.
- Evidence: creative bet. Strategy "Who it's for": anglers who fish the same waters many times a season and want to "remember what worked (where, when, what bait)"; theme 7 names "smarter spot suggestions from your own history". Fishing Points reviewers complain that generic forecasts don't match the day (work/market/2026-12-17.md), so this shows plain counts and no score. `catches` has `spot_id`, `caught_at`, `bait_used` and an index on `[user_id, caught_at]`.
- Proposal: Slice 1 (S): a "This time of year" card at the top of the "Mine" tab on `spots#index`: up to 3 of the angler's own spots, ranked by their own catches from any earlier year whose date falls within 21 days either side of today, wrapping correctly over New Year. Rank by number of different days with a catch, then by catches, so one hot afternoon doesn't win. Each row shows the count and years, top species, top bait and a "Log a catch here" link; "Plan a trip here" opens the trip form with the spot picked if that form can preselect one, otherwise leave it for slice 2. With under 3 matching catches the card is hidden. Slice 2 (S): the same list for a chosen trip date. No migration, no API, no AI. Flag `spots_this_time_of_year`.
- Value: medium  ·  Effort: S
- Risks: thin data: many members have less than a year of logs, so few would see it at first. Check how many anglers qualify before widening the flag; I-151 would help fill it. Say "you logged", never "best", because blank days aren't recorded (I-114 would add them). Privacy: only the viewer's own catches at their own spots, never anyone else's at a shared or public spot. Overlap: I-018 is one spot over all months, I-040 sorts by last fished, I-061 is an email reminder the angler sets; reuse `SpotPatterns`' bait folding. One grouped query, only on page one. It is a theme 7 bet by the strategy's wording, which allows one a month. Admin metric: anglers shown the card in 7 days and the share who logged a catch at a listed spot within 14 days.

## I-154: "How much did it weigh?": a free public fish weight calculator that ends in a logbook entry
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: plenty of anglers release a fish with a length and no scale, then look up what it weighed. Our public pages have nothing for that moment, and it is one of the few searches made by someone who has just caught a fish.
- Why anglers would use it: you taped a 21 inch walleye and let it go. You type the species and length, add girth if you have it, and read "about 3.4 lb, an estimate". Below it: "Keep this fish: start a free logbook." It's useful with no account, and a new signup already has a first catch to log.
- Evidence: creative bet on the search demand (no volume data checked). The topic is well served by state agencies and general sites: Wisconsin DNR (https://dnr.wisconsin.gov/topic/Fishing/questions/estfishweight), Florida FWC and Omni Calculator all appear in a search for it. Strategy theme 5 (fit 4) wants public pages with real content that lead to a first catch, and behaviour 3 is a first catch within 7 days.
- Proposal: Slice 1 (S): `GET /fish-weight-calculator`, no login: species, length and optional girth, worked out in the page by a small Stimulus controller, plus a server-rendered length-to-weight table so the page reads without JavaScript. Formulas live in a committed `db/data/fish_weight_formulas.yml` with a source per entry. Wisconsin DNR publishes simple ones in inches and pounds: walleye length cubed / 2,700, pike length cubed / 3,500, sunfish length cubed / 1,200, bass length squared x girth / 1,200, trout length x girth squared / 800. Launch with only those groups. The sign-up button carries species and length through sign-up into `catches#new`; the estimate goes in Notes as "about 3.4 lb (estimated)", never in the weight field. Title, description, FAQ structured data, sitemap entry and links from the matching species pages. Slice 2 (S): more species from Michigan DNR's length-weight table (https://www2.dnr.state.mi.us/Publications/PDFS/IFR/manual/SMII%20Chapter17.pdf), and an "Estimate" link beside the weight field. Flag `fish_weight_calculator`.
- Value: medium  ·  Effort: S
- Risks: strong competition in search, so traffic may take months or never come; the page has to earn its place through the logbook step. Accuracy: always say "about" and "estimate", since a fat pre-spawn fish and a thin one differ a lot, and keep estimates out of the weight field so they can't win a trophy or a personal best. A person must check each formula against its source page before it ships. Values carried through sign-up are untrusted: accept only a catalog species and a length in a sane range. With the flag off, the route returns 404 and leaves the sitemap. No migration, API, key or AI. Admin metric: catches started from the calculator (`logged_via = weight_calculator`), and new signups among them. Naming the signup source itself belongs to I-075 and is left to that work.

## I-155: Fix the queue-down alarm firing when a deploy restart skips one operations check
- Kind: health
- Source: triager
- Status: new
- Problem: no angler sees anything. On 12-19 one `operations-check` check-in was missed and Sentry opened a cron failure, the same alarm that means the queue or the whole process is down.
- Evidence: work/triage/2026-12-23-signals.md, 1 missed of 1,051 check-ins (12-16 to 12-23, excluding the separate database outage miss) / 0 users, 2026-12-19 11:20 UTC, 100 s after a deploy
- Sentry: 7896911416
- Proposal: first confirm from the platform log that the restart covered 11:20. If so, run the check once after boot (or similar) so a deploy cannot skip it, without delaying detection of a real outage; prove it in `spec/services/operations_check_spec.rb`.
- Value: low  ·  Effort: S
- Risks: weakening the alarm (a longer check-in margin delays real outage detection). The Sentry id is also on I-006.

## I-156: A delayed bite-mode save that lands after its own undo still logs the fish
- Kind: health
- Source: reviewer (S2F-201, PR 446)
- Status: carded (covered by S2F-205, with I-162; refiner 2026-12-24)
- Problem: with the offline catch queue, a create request that is stuck in the network can reach the server after the undo for the same fish. The undo finds nothing to remove, then the create saves the fish the angler took back.
- Evidence: listed as a known limit in S2F-201's `## Dev` and confirmed by its reviewer on 2026-12-23. No report from an angler; the flag is off.
- Proposal: keep a short-lived server record of undone client UUIDs and answer a later create for one of them as already undone. Needs one additive table or column, so a migration card.
- Value: low  ·  Effort: S
- Risks: decide before `offline_catch_queue` goes past admins. Additive migration only.

## I-157: Bite mode's Undo can miss a fish another page sent, after the Back button or in the iOS app
- Kind: health
- Source: reviewer (S2F-201, PR 446)
- Status: new
- Problem: the bite page learns that another tab sent its waiting fish from a browser `storage` event. A page restored with the Back button misses events that happened while it was away, so "Undo last" could remove the wrong fish. Nobody has checked whether the iOS app's separate web views pass these events to each other.
- Evidence: read from the code by the reviewer on 2026-12-23, not reproduced. The flag is off, so no angler is affected.
- Proposal: re-read the queue on `pageshow` when `persisted` is true, with a unit test (the reviewer's suggested fix is in S2F-201's `## Review`). The iOS check is one try in the real app, for Scott.
- Value: medium  ·  Effort: S
- Also (QA, 2026-12-23): tap on a slow signal, press Done at once, then Back: Turbo's cached page shows "No fish yet this session" with Undo disabled although the fish was saved.
- Risks: must be settled before `offline_catch_queue` goes past admins.

## I-158: Move the US map and marker clustering out of application.js
- Kind: health
- Source: judge (S2F-202/203 budget ruling)
- Status: new
- Problem: application.js is about 1 kB from its size budget, and every signed-in page downloads map code that only the landing page and the public spots map use.
- Evidence: the judge stubbed out `us_map_controller.js` and saved 9,127 B gzipped on 2026-12-23.
- Proposal: load that controller and `leaflet.markercluster` from their own bundle on those two pages, then lower the budget again.
- Value: medium  ·  Effort: S
- Risks: Turbo visits between pages must still load the map. Visual check on both pages.

## I-159: Sentry breadcrumbs keep the full parameters of catch requests
- Kind: health
- Source: privacy-auditor (S2F-201, PR 446)
- Status: new
- Problem: sentry-rails records controller params in breadcrumbs by default, and `config/initializers/sentry.rb` only removes `path` and `key`. An error report can then carry an angler's id, spot id and free-text bait. No coordinates or spot names are in these requests.
- Evidence: read from the gem defaults and the config on 2026-12-23; no event was captured.
- Proposal: drop `params` from those breadcrumbs, with a spec that builds one and checks it.
- Value: medium  ·  Effort: S
- Risks: slightly less context when debugging. No migration.

## I-160: Bite mode with the offline queue hides text when the phone's text size is large
- Kind: health
- Source: visual-reviewer (S2F-201, PR 446)
- Status: new
- Problem: with the offline queue on and text at about 130%, the fixed-height boxes hide part of the opening hint, including "You need signal to open it", and the "Logged ..." line. Nothing shows that they scroll.
- Evidence: seen in Chromium with emulated larger text on 2026-12-23, not on a phone. The flag is off.
- Proposal: let the two boxes grow with the text, or show that they scroll, with a check at 130%.
- Value: medium  ·  Effort: S
- Risks: the species buttons must still not move between states. Fix before `offline_catch_queue` goes past admins.

## I-161: On a phone that refuses storage, a lost reply can still log a bite-mode fish twice
- Kind: health
- Source: qa (S2F-201, PR 446)
- Status: new
- Problem: with the offline queue on and the phone's storage full or blocked (private browsing), a fish can be saved while its reply is lost. The page says "Not saved. Try again when you have signal.", the angler taps again, and the logbook has two.
- Evidence: 6 of 6 tries in QA on 2026-12-23 (head dc880898). Today's page has the same gap. The flag is off.
- Proposal: keep that fish's UUID in memory and reuse it on the next tap of the same species, so the server answers "already saved".
- Value: medium  ·  Effort: S
- Risks: must not turn two real fish into one. Fix before `offline_catch_queue` goes past admins; could ride in S2F-202 if the judge agrees.

## I-162: A catch the angler deleted can come back when the phone sends it again
- Kind: health
- Source: qa and privacy-auditor (S2F-201, PR 446)
- Status: carded (S2F-205; refiner 2026-12-24) · was: picked (judge 2026-12-24, score 3.9)
- Problem: with the offline queue on, the server saves a fish but the reply is lost, the angler deletes that catch, and the phone then sends it again. The server knows a client UUID only while its catch exists, so it logs the fish a second time.
- Evidence: QA on 2026-12-24 (head 3dadace3): 4 of 4 on one phone with every reply dropped, 2 of 2 with the delete made on another device. With normal signal on the same phone it does not happen. app/services/client_catch.rb:31. The flag is off.
- Proposal: remember deleted client UUIDs for the 7 days a late catch is accepted, and answer them as already saved without creating anything.
- Value: medium  ·  Effort: S
- Risks: probably needs a small table, so a migration. Fix before `offline_catch_queue` goes past admins; judge decides whether it rides in S2F-202 or gets its own card.

## I-170: Comment counts still include comments hidden by a block or a review
- Kind: health
- Source: loop (S2F-211 review + QA, 2026-12-23)
- Status: new
- Problem: `comments/_count` counts every comment, while `Comment.visible_to` now hides comments across a block in both directions, so a card can say "3 comments" over a list of 2.
- Proposal: count through `Comment.visible_to(viewer)` (batched in `CommentPreload`, no per-card query), with request specs in both block directions.
- Value: low · Effort: S
- Risks: N+1 on feed cards if not batched.

## I-180: The same species tapped again right after a page load logs two fish
- Kind: health
- Source: qa (S2F-201, PR 446)
- Status: new
- Problem: with the offline queue on, the same species tapped twice within 3 seconds with a page load in between logs two fish. Queue requests skip the server's 3-second rule, and the page forgets its taps on a reload. With the queue off it logs one.
- Evidence: QA on 2026-12-24 (head 7572127c): 4 of 4 with the queue on, about 1 second apart; 0 of 4 with it off. Undo last removes the extra fish. No test covers it.
- Proposal: seed the page's double-tap check from the newest fish the phone just kept or sent.
- Value: low  ·  Effort: S
- Risks: must not swallow two real fish of one species.

## I-181: Undo last stays enabled in bite mode when the last fish was deleted elsewhere
- Kind: health
- Source: qa (S2F-205, PR 461)
- Status: new
- Problem: with the offline queue on, an open bite page resends a fish that was deleted on another page or device. The page says "No fish yet this session" but Undo last is still enabled; the first tap removes nothing.
- Evidence: seen in Chromium on 2026-12-24 (head 5726f67a). No catch is lost. Related to I-157.
- Proposal: when the server confirms a fish that no longer exists, drop it from the page's undo list.
- Value: low  ·  Effort: S
- Risks: none beyond the undo journeys. Fix with I-157, before `offline_catch_queue` goes past admins.

## I-182: The "bite mode: log three fish" journey only passes with the offline queue flag on
- Kind: health
- Source: qa (S2F-205, PR 461)
- Status: new
- Problem: `e2e/journeys.spec.ts:1924` expects a disabled Undo last button, which exists only with `offline_catch_queue` on. CI turns every flag on, so today's page (flag off, what anglers see) has no such journey.
- Evidence: fails with the flag off, on main too (2026-12-24). With that line changed it passes 2 of 2.
- Proposal: run that journey for both flag states until the flag is retired.
- Value: medium  ·  Effort: S
- Risks: none, test only.

## I-183: Waiting catches can stay on a phone for good when the angler never signs in again
- Kind: health
- Source: privacy-auditor (S2F-202, PR 462)
- Status: new
- Problem: a successful sign-out or account deletion on the phone clears its waiting catches. An expired session, a deletion from another device or by an admin, or a sign-out whose reply was lost does not, and nothing ages them out. An entry holds the angler id, species, spot id, bait, size and time; no coordinates, spot name or notes.
- Evidence: read in app/javascript/offline_queue/queue.js on 2026-12-25 (head bfc0ea3d). No page shows them to another angler.
- Proposal: drop entries of any angler once they are far too old to send (for example 30 days), on page load.
- Value: low  ·  Effort: S
- Risks: must never drop a fish its angler could still send or read about.

## I-184: An undone catch can stay in the logbook when the angler signs out before the undo is sent
- Kind: health
- Source: reviewer and privacy-auditor (S2F-202, PR 462)
- Status: new
- Problem: sign-out clears the phone's queue, including undos not yet sent, and its warning does not count them. If the server had saved that catch, it stays in the logbook.
- Evidence: by reading sign_out.js on 2026-12-25; not reproduced. No fish is lost.
- Proposal: send pending undos before clearing, or count them in the warning.
- Value: low  ·  Effort: S
- Risks: sign-out must still work without signal.

## I-185: Heroku can release main before the iPhone tests and the CI gate have finished
- Kind: health
- Source: release-watcher (S2F-206, PR 464)
- Status: needs-scott (judge 2026-12-25: gate_integrity)
- Problem: production is meant to wait for main's checks, but v305 went out while two of them were still open. A red result there would have come after the deploy.
- Evidence: 69c80252 was released at 03:52Z on 2026-12-25. Its CI gate check shows a start at 03:59Z, and its iPhone tests were still waiting for a Mac runner at 04:29Z. Why Heroku didn't wait is not verified; the guess is that it only counts checks that already exist.
- Proposal: compare the times of recent releases with their gates, then decide with Scott whether to make the gate appear earlier or to rely on the merge rule.
- Value: medium  ·  Effort: S
- Risks: touches CI and deploy settings, so Scott decides (gate_integrity).

## I-195: Fix the daily production smoke test going red when main is ahead of the live release
- Kind: health
- Source: triager
- Status: needs-scott (bin/untrusted-scan 2026-12-25: loop_control wording from the smoke logs; the fix is also gate_integrity)
- Problem: no angler sees anything. The scheduled smoke run tests the live site with main's journeys, so while a merge waits to deploy, tests for the unreleased feature fail and production looks broken. The failed check also sits on main's head commit, which may hold that deploy.
- Evidence: work/triage/2026-12-25-signals.md, run 51633347755 (12-24 17:20 UTC): 3 tests failed against release 1b987bb3 while main was at dd84b2cd, 1 run / 0 users since 2026-12-18
- Proposal: in runs with no expected revision, run the Playwright step from the live commit (only when it is on main), or skip it with a notice when live differs from main. Leave deploy-triggered gates unchanged and cover the revision choice with a spec under `spec/ci/`.
- Value: medium  ·  Effort: S
- Risks: changes the loop's own gate (`.github/workflows/smoke.yml`), so gate_integrity and Scott decides. The workflow holds smoke secrets, so only a commit on main may be checked out. Related to I-185 (Heroku and checks).

## I-190: Bring your spots with you: import saved spots from another app or fishfinder
- Kind: feature
- Source: market
- Status: new
- Problem: an angler with years of waypoints in a fishfinder or another app has to re-enter them one at a time in Spot2fish. So they don't move, or they start with an empty map.
- Why anglers would use it: on a winter evening you export your waypoints as a GPX file, upload it, untick the junk and have your home waters in Spot2fish in minutes. Pillar: standout features (theme 6, also growth, theme 5). Behaviour 3: a new signup has real spots in the first week, and behaviour 1 gets easier because the spot is already there when they log a fish. onWater has an import too; ours adds a preview before anything is saved, skips spots you already have, and keeps every spot private.
- Evidence: market: BassResource waypoint threads (about 8 people: hard manuals, fear of overwriting, years of unsorted pins), onWater (imports GPX and KML), SpotSync (an app that only moves waypoints; its free tier exports 50 at a time), Fishbrain (waypoint page mentions no import), see work/market/2026-12-25.md. Own code: no GPX or KML handling in `app/` or `lib/`.
- Proposal: Slice 1 (M): an "Import spots" page linked from My Spots and its empty state. Upload one GPX file (2 MB and 200 waypoints at most). The server reads only waypoint name, note, latitude and longitude, then shows a checklist with likely duplicates (within about 30 m of one of your own spots) unticked. "Import" creates the ticked ones as private spots. The file is parsed in memory and never stored. One additive nullable column, `spots.added_via`, marks imported spots. Slice 2 (S): KML files. Slice 3 (S): "Undo this import". Flag `spot_import`.
- Value: high  ·  Effort: M (slice 1)
- Risks: privacy: the file is a list of exact honey holes, so keep it and its values out of logs, Sentry and error messages, and never offer "make all public". Security: parse XML with external entities and network access off, and cap size and count before parsing. Geocoding: each new spot queues a `GeocodeSpotJob` that calls Nominatim, whose policy is about one request a second, so an import must space those jobs out. Metrics: one import could add 200 spots, so report imported spots separately on /admin and count the import as one active angler. iOS: file picking in the shell must be tried before widening the flag. One additive migration, no AI, no key. Admin metric: anglers who imported in 7 days, and the share who logged a catch at an imported spot within 30 days.

## I-191: "This fish may qualify for a state award": a nudge when your catch is long enough
- Kind: feature
- Source: market
- Status: new
- Problem: several states give a patch or certificate for a fish over a set length, but the lengths differ by state and species and the entry window can be short. Anglers release a qualifying fish and never learn it counted.
- Why anglers would use it: you log a 27 inch walleye at a Colorado spot and the saved message says "This may qualify for Colorado's Master Angler award. Enter within 60 days", with a link to the agency's page. Pillar: standout features (theme 2). Behaviour 1: a reason to log the fish and measure it. Our app-wide trophies go to one angler per species; this is a reward an ordinary good fish can earn. No app page we have read offers it.
- Evidence: market: Michigan (45 or more species; 2026 entries close January 10, 2027), Wyoming (three levels), Colorado (within 60 days) and Wisconsin live-release records (within 30 days) agency pages, and Wired2Fish on Arkansas's Legacy Lunker program, see work/market/2026-12-25.md. Demand from anglers is inferred from these programs, not from app reviews.
- Proposal: Slice 1 (S): a committed `db/data/state_fish_awards.yml` for Colorado and Wyoming, with award name, official page, entry window, photo rule, `checked_on` date and minimum length per catalog species, entered and checked by a person. When the angler saves a catch with a length at a spot whose `state` and species match, the owner alone sees the line on the save response and on their own catch page until the window closes. Slice 2 (S): Michigan and other states, once their length tables are checked. Slice 3 (S): an "Award lengths" section on public state pages. Flag `state_award_nudge`.
- Value: medium  ·  Effort: S
- Risks: accuracy: always say "may qualify" and link to the agency, which decides. Rules change yearly, so hide an entry whose `checked_on` is over 12 months old. Some programs need a photo of the fish on a ruler, which is too late after release, so slice 1 must state the photo rule plainly. Privacy: shown to the owner only, computed from the spot's state, and nothing is sent to an agency. Wisconsin's page is a record category with very high minimums, so it is a poor fit for slice 1. No migration, API or AI. Admin metric: catches shown the line, and the share of new catches with a length in covered states before and after.

## I-192: "Who caught it?": log your kid's or buddy's fish without it becoming yours
- Kind: feature
- Source: market
- Status: new
- Problem: one phone often logs for the whole boat. In Spot2fish every catch belongs to the account holder, so a child's or buddy's fish either goes unlogged or lands in the wrong angler's personal bests and trophies.
- Why anglers would use it: your daughter lands her first perch. You log it, pick "Someone else" and type "Em". It stays in your logbook as Em's fish, and your own records don't change. Pillar: standout features (theme 2). Behaviour 1: more fish logged on the water. Ours needs no second account and no family plan, and the guest stays a private label.
- Evidence: market: Fishbrain users complain of no family sharing (about 5% in one summary, work/market/2026-12-17.md), MyCatch users ask for several anglers on one trip (work/market/2026-12-15.md), Reel Count is an app built for kids' fishing logs, see work/market/2026-12-25.md. Own code: `catches` has only `user_id`; `PersonalBests` and `TrophyAwarder` rank by it.
- Proposal: Slice 1 (M): one additive nullable column, `catches.caught_by_name` (up to 30 characters). Under "Add details", a "Who caught it?" choice of "Me" (default) or "Someone else" with a name box that suggests names you used before. Guest catches are always private, show "Caught by Em" to you only, and are left out of your personal bests, trophies and species list. "What works here" still counts them, because the bait and place worked. Slice 2 (S): filter the logbook by who caught it. Flag `guest_catches`.
- Value: medium  ·  Effort: M (slice 1)
- Risks: children's data: a name only, with help text suggesting a first name or nickname; no age, profile, or link to an account. Scott should review the wording and whether the privacy policy needs a line. The server must force guest catches private, whatever the form sends, and keep the name out of the feed, share links, emails, logs and Skipper prompts. Every reader of personal bests, trophies and angler stats needs a spec that skips guest catches. Moderation: private text only, so nothing new to review. With the flag off, existing guest catches must stay private and excluded. One additive migration. Admin metric: guest catches in 7 days, and the share of their loggers who also logged their own.

## I-193: Water clarity in one tap: clear, stained or muddy
- Kind: feature
- Source: market
- Status: new
- Problem: anglers choose lure colour and depth by how clear the water is, but the catch form has only a free-text "Weather / conditions" box. Few will type it, and typed text can't be summed up later.
- Why anglers would use it: you tap "Stained" as you log the fish. Later your spot says "In stained water here: 9 catches, most on a chartreuse spinnerbait." Pillar: standout features (theme 2, conditions captured with a catch). Behaviour 1: a tap in place of typing makes the log worth keeping. Weather can be looked up afterwards, but only the angler at the water knows the clarity. Other apps lean on forecasts that their reviewers say miss on the day; this is what you saw.
- Evidence: market: FishAngler (1 of 29 reviews asks for clarity and depth data; 2 of 29 say forecasts miss), BassResource journal thread (most keepers record weather, wind, temperature and clarity, work/market/2026-12-17.md), see work/market/2026-12-25.md. Thin evidence from reviews, stronger from people who keep logs. Own code: `catches.weather_conditions` is free text and there is no clarity field.
- Proposal: Slice 1 (S): one additive nullable column, `catches.water_clarity` (clear, stained, muddy). Three chips on the catch form, none picked by default, tap again to clear. The value shows on your own catch cards. Slice 2 (S): a clarity line in "What works here" once 3 or more catches at the spot have one. Slice 3 (S): a session setting in bite mode, next to the bait. Flag `water_clarity`.
- Value: medium  ·  Effort: S
- Risks: form clutter: keep it to one row, and if it goes under "Add details" expect less use. Ice anglers may skip it, so never require it. Decide whether other anglers see it on shared catches; owner-only is the simple start. Overlap: I-017 fills in weather automatically and this doesn't replace it. One additive migration, no API or AI. Admin metric: share of new catches with a clarity, and catches per logging angler before and after.

## I-194: The starter feed links to Take Me Fishing pages, and that site is closing
- Kind: health
- Source: market
- Status: new
- Problem: `db/data/starter_feed/content.yml` lists three takemefishing.org pages that house accounts post as beginner links. The group behind the site closes on December 31 and its site is reported disabled, so a new angler's first feed may hold links that go nowhere.
- Why anglers would use it: a new signup who taps "How to Fish" in their first week should reach a working page. Pillar: reliability and polish (theme 1). It protects behaviour 3, since the starter feed is the first thing a new angler sees.
- Evidence: market: Outdoor Life on the closure; https://www.takemefishing.org/ failed to load on 2026-12-16, 2026-12-17 and 2026-12-25, see work/market/2026-12-25.md. Own code: `content.yml` lines 84 to 89, posted by `lib/starter_feed/backfill.rb`. Not checked: how many of these posts exist in production, or whether the pages open in a normal browser.
- Proposal: Slice 1 (S): open the three pages in a browser to confirm. Then replace them in `content.yml` with working official pages, such as state agency learn-to-fish pages, each opened and checked by a person. Add a rake task, dry run by default, that finds house-account posts linking to that site and updates or removes them. Scott runs it in production. Slice 2 (S): a yearly check of the starter links in the `/curate-feed` steps.
- Value: medium  ·  Effort: S
- Risks: the task changes production data, so limit it to `official` house accounts and exact URL matches, and print counts first. Removing a post also removes its likes and comments, so prefer updating the link. Members' own posts with these links stay untouched. A closed site's domain can be bought by someone else, which is another reason to act soon. No migration, API or AI. Metric: house-account posts linking to the site, down to zero.

## I-200: The napkin map: draw where to stand, where to cast and where the snags are
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a pin says which bank, not how to fish it. "Stand on the flat rock, cast left of the dead tree, stay off the sunken log" lives in the angler's head and is gone by next season. The spot form has only a name and a text description for it.
- Why anglers would use it: anglers already draw this on napkins for each other. After a good morning you open the spot, drag a finger to draw the shoreline, and drop stamps: "Stand here", "Cast here", "Snag", "Weeds", "Drop-off". Next April, or in the dark at 5 am, you open the spot and know where to put your feet and your first cast.
- Evidence: creative bet (bold). The nearest support is a Lake-Link article on fishing logs, where two anglers "make a point of noting on-shore landmarks" to find an area again (https://www.lake-link.com/articles/keeping-a-fishing-log/36/). Strategy "Who it's for": anglers who return to the same waters and want to "remember what worked (where...)". No app in work/market/*.md is reported to have a drawing. Own code: `spots` has no drawing field.
- Proposal: Slice 1 (M): a "Napkin map" card on `spots#show`, owner only. A blank square canvas, one pen, five fixed stamps, Undo and Save. It is stored as a short list of strokes and stamps, with positions from 0 to 100 on the square, in one additive table `spot_sketches` (spot_id, user_id, drawing jsonb, timestamps, unique on spot and user) and redrawn as SVG. It is a drawing, with no map, photo or coordinates behind it. Slice 2 (S): people the spot is shared with can see it, once Scott agrees how a reported drawing is handled. Flag `napkin_map`.
- Value: medium  ·  Effort: M (slice 1)
- Risks: privacy: a sketch can give a spot away even without coordinates, so keep it off cards, the feed, public pages, share links and Skipper prompts, with a request spec that a public spot's visitors never receive it. Deliberately not a photo you draw on: that would add Azure screening calls, which strategy sends to Scott. Security: accept only known stamp names and numbers in range, cap strokes and size on the server, and build the SVG from those numbers, never from submitted markup. Drawing must not scroll the page or trigger the iOS back swipe, so try it in the shell before widening the flag. Accessibility: list the stamps as text under the drawing. One additive migration, no API, no AI. Account and spot deletion must remove sketches. Admin metric: anglers who saved a sketch in 7 days, and the share who logged a catch at a sketched spot within 30 days.

## I-201: The one that got away: log follows, misses and lost fish
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the logbook only knows landed fish. A musky that followed to the boat, a big walleye that spat the hook at the hole, or three missed bites on the same jig all go unrecorded, though they say where the fish are and what is going wrong.
- Why anglers would use it: a big fish follows and turns away at the boat. You tap "One got away" on the spot page, then "Followed", and pick the species if you know it. A week later the spot says "Musky followed here, Saturday 6:40 pm, on a black bucktail", so you know where to start. For everyone else it is the honest list of fish stories, and a pattern like "4 of your 6 lost fish came off on the same bait" tells you to change the hook.
- Evidence: creative bet (bold) with outside support. Missouri's Show-Me Muskie diary has anglers count "encounters (follows, strikes, and lost muskies)" apart from fish caught (https://mdc.mo.gov/sites/default/files/2023-03/Show-MeMuskieDailyTrip.pdf), and a musky article advises marking each follow on your GPS map (https://community.legendarywhitetails.com/making-the-most-of-muskie-follows). work/market/2026-12-17.md: "blank days mostly go unrecorded, so a log only remembers good days". Own code: `catches.fish_id` is required and every catch counts as landed.
- Proposal: Slice 1 (M): one additive table `near_misses` (user_id, spot_id, fish_id nullable, kind enum followed/missed/lost, bait_used, note up to 140 characters, happened_at, timestamps). A "One got away" button on the angler's own spot pages opens a small form with three big choices, optional species, and the bait prefilled from their last catch there. An owner-only "Got away here" list shows the last 5 with day, time and bait. Slice 2 (S): in "What works here", lost against landed per bait, once there are 5 or more of each. Flag `got_away`.
- Value: medium  ·  Effort: M (slice 1)
- Risks: a separate table on purpose: a lost fish must never reach personal bests, trophies, catch counts or the feed. Private to the angler in slice 1. Leave bite mode alone for now, because its offline queue (I-036) is being built; without signal this form fails like any other page, so say so plainly and keep what was typed. Overlap: I-114 records hours and blank outings, I-053 tells the crew how a spot fished; this records single fish. Whether it counts as "active" is Scott's call in work/strategy.md. One additive migration, no API, no AI. Account deletion must remove the rows. Admin metric: near misses logged in 7 days, and the share of those anglers who logged a catch in the following 14 days.

## I-202: "Home by 5": text someone your fishing plan before you head out
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: plenty of anglers fish alone, before dawn, on ice or in a small boat, and nobody knows which lake or when to worry. The app knows the spot or trip but gives no quick way to tell a spouse or friend.
- Why anglers would use it: at the truck you open the spot, tap "Tell someone", pick "Home by 5 pm", and your phone's own share sheet opens with "Fishing Mill Pond near Brainerd, MN. Parked at the north ramp. Home by 5 pm. If you don't hear from me, call me first." You pick who gets it. It takes ten seconds, and the person at home stops asking.
- Evidence: creative bet (bold) and seasonal. Minnesota DNR's December 17, 2026 ice release says "Let someone know about trip plans and expected return time" (https://www.dnr.state.mn.us/news/2026/12/17/ice-begins-form-minnesota-dnr-urges-extreme-caution). No app in work/market/*.md is reported to offer it. Own code: `share_controller.js` already opens the share sheet and falls back to copying.
- Proposal: Slice 1 (S): a "Tell someone" button on the angler's own spot page. A small panel has a home-by time, an optional "Where I'm parked" line and the finished message, all editable. The share sheet sends it from the phone; the server never sees the message, the time or who received it. The panel says plainly: "Spot2Fish doesn't watch the clock or alert anyone." Slice 2 (S): the same button on a trip, with its dates. Slice 3 (S): after the home-by time, the spot page offers "Back safe? Tell them" and "Log what you caught", remembered on that phone only. Flag `home_by`.
- Value: medium  ·  Effort: S
- Risks: false safety is the main one: no alarm, tracking or claim that we notify anyone. Privacy: the message names a private spot and its town to someone the owner picks, so show the full text before sharing and let the owner remove the spot name. It never includes coordinates or a map link: strategy's never-list rules them out, though a pin would help a rescuer most, so adding one is Scott's decision. Spot with no city: use the name alone. Fit is indirect: only slice 3 leads to a catch, so judge it by that. Try the share sheet in the iOS shell before widening the flag. No API, no AI, no emails or pushes. Admin metric: anglers who opened the panel in 7 days, and the share who logged a catch in the next 48 hours; this needs one additive nullable timestamp on users, like `spot_patterns_seen_at`.

## I-203: My waters: group your spots by lake or river, with one page per water
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: anglers think in waters ("how did I do on Mille Lacs last June?"), but the app thinks in pins. Eight spots on one lake are eight separate cards in a flat list, and what they teach is split eight ways, so spots with one or two catches never reach the three that "What works here" needs.
- Why anglers would use it: the night before a trip to a lake you know, you open "Mille Lacs" and see your 8 spots there, 31 catches, your top species and baits, best months and biggest walleye. You compare the spots side by side and choose where to start. Someone with 40 pins finally has a list that reads like their season.
- Evidence: creative bet with some support. Strategy "Who it's for": anglers who "fish the same handful of waters many times a season". work/market/2026-12-25.md section 3: one BassResource angler had eight years of unsorted pins. I-190 (import) would make long lists more common. Own code: `spots` has city and state but no name for the water, and `spots#index` only searches by name and sorts by age.
- Proposal: Slice 1 (M): one additive nullable column, `spots.water_name` (up to 80 characters). The spot form gets a "Lake or river" box that suggests names the angler has already used. My Spots gets a "By water" view: each water with its spot count, and spots without one under "No water set". Slice 2 (S): an owner-only page per water with the "What works here" lines worked out over all their spots there, by letting `SpotPatterns` take several spots. Slice 3 (S): tick several spots and set their water at once. Flag `my_waters`.
- Value: high  ·  Effort: M (slice 1)
- Risks: privacy: on a small lake the water's name gives the spot away, so show it to the owner only, never to visitors of a public spot, in the feed, on public pages or in Skipper prompts, and say so under the box. Typed by the angler on purpose: looking it up would send coordinates to another service and often return a road or town. Spellings will split ("Mille Lacs", "Mille Lacs Lake"), so group ignoring case and spaces and suggest existing names first. The value depends on anglers filling it in for old spots, so slice 3 should follow soon. Watch for one query per water. One additive migration, no API, no AI. Admin metric: share of anglers with 5 or more spots who set a water on at least 3, and their catches per week before and after.

## I-204: "Walleye or sauger?": public look-alike pages that also help on the catch form
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: several common fish are easy to mix up, and the rules can differ between them. An angler holding one has seconds to decide. In the app, a wrong guess puts the fish under the wrong species, which skews their bests and the trophies.
- Why anglers would use it: you ice a fish and aren't sure. One look says: "White tip on the bottom of the tail? Walleye. No white tip, and rows of black spots on the front top fin? Sauger." You release or keep it with more confidence and tap "Log a walleye". The page works without an account, so it also reaches anglers who search from the ice.
- Evidence: creative bet on the search demand (no volume checked). The facts are available: a Minnesota DNR guide compares six groups, including walleye and sauger, pike and musky, the sunfish, the trout, channel and flathead catfish, and largemouth and smallmouth bass (https://files.dnr.state.mn.us/mcvmagazine/young_naturalists/young-naturalists-article/fishid/mayjun2020_young_naturalists.pdf). West Virginia DNR lists largemouth and spotted bass, and the two crappies, as commonly confused (https://wvdnr.gov/fishing/fish-identification). Strategy theme 5 (fit 4) wants public pages with real content that lead to a first catch. Every species in those six groups is in `db/data/fish_species.yml`; spotted bass is not.
- Proposal: Slice 1 (S): a committed `db/data/fish_lookalikes.yml` with the six groups, each with one deciding mark, two or three backup marks and its source, written in our own words. `GET /fish/compare/:pair` shows them side by side as a short table, with the deciding mark first. Each species page links to its look-alikes. Title, description, structured data, sitemap entry and a sign-up button that names the species. Slice 2 (S): on the catch form, picking a species with a look-alike shows "Could it be a sauger? Check". Slice 3 (S): simple line drawings we make ourselves. Flag `fish_lookalikes`.
- Value: medium  ·  Effort: S (slice 1)
- Risks: a wrong mark could lead someone to keep a fish they shouldn't, so a person checks each line against its source, and the page says hybrids such as saugeye blur the marks and "if you're not sure, let it go and check your state's rules". Don't copy agency pictures or wording; slice 1 has no pictures, which makes it weaker in search and at the water. Agencies already cover the subject, so traffic may stay low. The route must not clash with `/fish/:slug`. With the flag off, the pages return 404 and leave the sitemap. Slice 2 touches the catch form: wait for the offline work (I-036) to finish there. Not photo recognition: no AI, no migration, no API. Admin metric: signups that start on a compare page (source tracking belongs to I-075), and how many log a catch within 7 days.

## I-205: S2F-220 not released: main's CI gate went red because the iPhone tests got no Mac runner
- Kind: health
- Source: release
- Status: done (resolved without a fix card, 2026-12-26: PR 469's merge 904f3b9d deployed cd18eecd as v310; post-deploy gate and Sentry watch passed)
- Fixes: S2F-220
- Release attempt: 1
- Problem: cd18eecd (PR 466) merged but Heroku never released it. Production stays on v309 (32adf9ac). The flag is off, so anglers see no difference.
- Evidence: XCUITest (app + dev server) was cancelled on attempts 1 and 2 with no step run ("not acquired by Runner of type hosted"), https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51771173302. CI gate on cd18eecd failed for that alone, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51771173221. No post-deploy gate run, no Sentry issue.
- Rollback: none; the code never ran in production.
- Proposal: no app code is at fault: cd18eecd has the same tree (1f7c8832) as PR head 587f16e3, where XCUITest and CI gate passed. It needs a fresh green run on main: Scott re-runs the iOS UI run and then the CI gate run, or the next merge to main that leaves iOS UI not applicable deploys it (that release then needs its own watch). Do not build a fix card unless both fail. Any change to the CI workflows is gate_integrity, Scott's call.
- Value: medium  ·  Effort: S
- Risks: agents get 403 on re-running workflows.

## I-206: The rollback check still boots a release from July, not the one we would roll back to
- Kind: health
- Source: releaser (S2F-221, 2026-12-26)
- Status: new
- Problem: `db/rollback_safety.yml` names `954fc19c` (schema 20260705222036) as the deployed release, but production has moved on many times since. The "Old release on the new schema" check proves the wrong pair, so a migration that breaks the release we would really roll back to could pass CI.
- Evidence: `db/rollback_safety.yml` on f1b168de; production was v311 (f1b168de) on 2026-12-26. The file says to update both values after every deploy that stays.
- Proposal: set both values to the live release and give one step of the loop (the release-watcher's records) the job of keeping them current.
- Value: medium  ·  Effort: S
- Risks: check whether the file counts as gate_integrity before carding; if so it is Scott's.

## I-186: Back shows the logbook without a catch that was just sent
- Kind: health
- Source: qa (S2F-202, PR 462)
- Status: new
- Problem: if waiting catches are sent while another page is open, pressing Back shows the logbook as the browser remembered it. The waiting card is gone, the sent catch is not listed yet, and nothing says to refresh.
- Evidence: seen in Chromium on 2026-12-25 (head d4ccc24c). Opening the logbook again shows the catch; nothing is lost.
- Proposal: reload a remembered logbook page when catches were sent since it was shown.
- Value: low  ·  Effort: S
- Risks: must not add a reload when nothing was sent.

## I-187: Buttons on the logbook's waiting card don't look like buttons
- Kind: feature
- Source: visual-reviewer and qa (S2F-202, PR 462)
- Status: new
- Problem: "Remove" and "Log it by hand" are tonal buttons on a card of the same colour, so only bold text shows. "Dismiss" on the older note card has the same problem.
- Evidence: screenshots on 2026-12-25 (head eb667975), light and dark, phone and desktop. They work and are readable.
- Proposal: a small style change for buttons on that card style.
- Value: medium  ·  Effort: S
- Risks: application.css has 78 bytes left; outlined and text buttons fall under 4.5:1 contrast there.

## I-188: Script errors in anglers' browsers are invisible in production
- Kind: health
- Source: release-watcher (S2F-202, PR 462)
- Status: new
- Problem: Sentry only hears about server errors, and the post-deploy browser tests do not fail on a script error unless it breaks something they check. A release that breaks a script on one page can look healthy.
- Evidence: no browser Sentry in the app as of 2026-12-26 (v311).
- Proposal: first, make the post-deploy browser tests fail on any page error. Browser Sentry would be a separate choice for Scott (script size, privacy, event cost).
- Value: medium  ·  Effort: S
- Risks: third-party map and video scripts may raise errors that are not ours.

## I-189: Leftover lines on the catch form after a catch was kept on the phone
- Kind: health
- Source: reviewer, qa and visual-reviewer (S2F-203, PR 470)
- Status: new
- Problem: "Please fix the highlighted fields below." stays above the form after the corrected catch was stored on the phone. On a prefilled form that was kept, Back shows an empty bait box while the note still names the last bait.
- Evidence: seen in Chromium and read in the code on 2026-12-26 (head 51b4bdbf). Nothing wrong is saved.
- Proposal: remove the error line and the prefill note when a catch is queued.
- Value: low  ·  Effort: S
- Risks: application.js is within 50 bytes of its limit.

## I-215: Leaving the catch form while Save waits loses the catch
- Kind: health
- Source: qa (S2F-203, PR 470)
- Status: new
- Problem: if the angler leaves the page while Save waits on a weak signal and the request never arrived, the catch is gone. Back then shows Save stuck on "Saving..." until a reload. It is the same without the offline queue.
- Evidence: reproduced on 2026-12-26 (head 51b4bdbf), flag on and off.
- Proposal: with the queue on, store the catch when the page is left during a save; make Save usable again after Back.
- Value: medium  ·  Effort: M
- Risks: must not log a catch twice if the request did arrive (the UUID covers it).

## I-216: Waiting catches show two kinds of time
- Kind: feature
- Source: qa (S2F-203, PR 470)
- Status: carded (S2F-230, S2F-231)
- Problem: in the waiting card a catch from the form shows the time as typed, which opens in UTC, and a bite mode tap shows phone time. Two fish caught together can look hours apart.
- Evidence: 4:14 AM next to 8:14 PM for a phone in Los Angeles, 2026-12-26. The catch form's "When?" opens in UTC for everyone, queue or not.
- Proposal: open "When?" in the angler's own time zone and store it with its zone, everywhere the form is used.
- Value: high  ·  Effort: M
- Risks: touches how every catch time is read and shown; old catches need no change. Decide before `offline_catch_queue` goes past admins.

## I-217: A catch saved from the full "Log a Catch" page leaves an empty page
- Kind: feature
- Source: reviewer (S2F-203, PR 470)
- Status: new
- Problem: an angler who opens /catches/new directly, or taps "Log a Catch" before the page's scripts run, is left after saving on a page with only the title and "Back to catches" once the notice goes. The catch is logged but can look lost.
- Evidence: seen while reproducing the "personal bests" journey failure, 2026-12-26; also on main.
- Proposal: after a save from the full page, go to the logbook, where the new card is.
- Value: medium  ·  Effort: S
- Risks: keep the in-logbook form and the app's modal as they are.

## I-218: Small slips around a fast second tap on the catch form
- Kind: feature
- Source: qa (S2F-203, PR 470)
- Status: new
- Problem: with signal, a second tap on Save between the answer and the new page can log two catches (1 in about 110 double taps, 1 in 92 with the flag off). And typing the next fish within half a second of "Saved on this phone" scrolls the field out of view; the text still arrives.
- Evidence: QA round 2 of S2F-203, 2026-12-26. The double log is on main too.
- Proposal: ignore a second submit until the answer has been shown, and skip the scroll when a field has the focus.
- Value: low  ·  Effort: S
- Risks: application.js is near its size limit.

## I-230: Playwright e2e is outgrowing its 15-minute job timeout
- source: release-watcher, S2F-072 release 2026-12-27
- evidence: main run 52029796322 (30650664) cancelled at 15m with 328/353 passed, 0 failed; d30c349e's run took 13m46s, PR 334's head ~14m. A cancelled job turns CI gate red on main and freezes releases.
- also: Heroku released 30650664 at 00:15:47Z while main's CI was still queued behind the previous merge (concurrency group), so "wait for CI" did not hold the deploy when two merges landed 18 s apart.
- fix ideas: shard Playwright (desktop/mobile as separate jobs) or raise the timeout with a budget check; investigate the Heroku wait-for-CI gap.
- status: new

## I-240: Unticking "Share this catch with your crew" does not make a catch private
- Kind: health
- Source: developer (found building S2F-160, 2026-12-22)
- Status: done (S2F-166, released)
- Problem: on the catch edit form an angler unticks "Share this catch with your crew" and saves. The page says "Catch was successfully updated." but the catch stays public, because `md-checkbox` sends nothing when unticked and `app/views/catches/_form.html.erb` has no hidden 0 (the spot form's `want_to_try` box has one).
- Why anglers would use it: turning a catch private has to work the first time.
- Evidence: read on main f5ff5f3b: `md_checkbox` (app/builders/material_form_builder.rb:33) renders only the box; `CatchesController#update` keeps `public` when the param is missing. A failing request spec exists on PR 408.
- Proposal: send `catch[public]=0` before the box, as the spot form does, with a request spec and a browser journey. Not flagged: it is a bug fix.
- Value: high  ·  Effort: S
- Risks: the create form must still log a private catch by default; bite mode and other partial updates must not change `public`.

## I-241: The trips journey cannot say whether its Save click was lost
- Kind: health
- Source: qa (S2F-160, 2026-12-22)
- Status: new
- Problem: `e2e/journeys.spec.ts:662` [journeys-mobile] failed once on PR 408 (run 51039654242): "Trip was successfully created." never showed. The test uses a bare `click()` on Save, so it can't tell a lost click from a slow or failed request. Same journey as I-081, which stalls earlier.
- Evidence: 15 of 15 mobile repeats, 18 of 18 throttled runs and 444 click cycles did not reproduce it. Trace and server log are in artifact 17537998905 (7 days), not downloadable from cloud sessions.
- Proposal: use the existing `submitForm` helper for that Save so a repeat names the cause; take together with I-081.
- Value: medium  ·  Effort: S

## I-242: After logging a catch from /catches/new opened directly, the page is left with only its heading
- Kind: health
- Source: qa (S2F-166, 2026-12-22)
- Status: new
- Problem: the catch is saved and the success message shows, but there is no form or list on the page afterwards.
- Proposal: redirect to the logbook when the form was not opened in its frame; request spec and journey.
- Value: medium  ·  Effort: S

## I-243: Check whether a doubled slash dodges the sign-in, sign-up and password-reset rate limits
- Kind: health
- Source: developer (S2F-160, 2026-12-22, read in the code, not tested)
- Status: new
- Problem: Rails squeezes `//users/sign_in` before routing, but the Rack::Attack rules compare the unsqueezed path, so the throttle may not count it.
- Proposal: a request spec per throttle with the doubled slash; if it dodges, squeeze slashes in `route_path`.
- Value: high  ·  Effort: S

## I-244: The trophy hint on the catch form breaks into three narrow columns on phones
- Kind: health
- Source: visual-reviewer (S2F-166, 2026-12-22)
- Status: new
- Problem: the hint under "Share this catch with your crew" lays its icon, text and link out as flex columns.
- Proposal: wrap the text and link in one element.
- Value: low  ·  Effort: S

## I-245: On phones the signed-out header squeezes the logo and wraps "Get started"
- Kind: health
- Source: visual-reviewer (S2F-160, 2026-12-22)
- Status: new
- Problem: on public pages (`/faq`, `/fish`, and soon shared catch links) the phone header draws the logo as a 34 x 40 px oval and breaks "Get started" over two lines. It is the first thing a new visitor sees.
- Proposal: keep the logo's shape and the button on one line at 320 to 412 px; visual check on three public pages.
- Value: medium  ·  Effort: S

## I-246: A deleted catch's original photo can stay in storage for good
- Kind: health
- Source: reviewer (S2F-161, 2026-12-22, optional 1 and 2)
- Status: new
- Problem: if a catch is deleted in the milliseconds while its photo's first rendition row is being saved, the database refuses to delete the original. Active Storage swallows that error (`Blob#purge` rescues `InvalidForeignKey`) and never retries, so the original and the rendition stay in storage. HEIC photos already have this; the shared-link photo (S2F-161) adds a second way in. If the catch is deleted while the picture is being converted, that photo request answers 500 instead of 404. Nothing is shown to anyone in either case.
- Evidence: reproduced in review: 5 of 5 with the moment held open, 6 of 150 when aimed at the first open.
- Proposal: purge the original again after the work when nothing is attached to it any more, or sweep unattached files on a schedule (also covers a killed process). Add `ActiveRecord::InvalidForeignKey` to the rescue in `CatchSharesController#photo`. A spec for each ordering.
- Value: medium (do it before `catch_share_link` is widened)  ·  Effort: S
- Risks: a sweep deletes stored user files, so it is Scott's call (`user_data_deletion`); it must skip uploads not attached yet.

## I-247: `bin/rails fonts:material_symbols` cannot rebuild the icon font
- Kind: health
- Source: developer (S2F-162, 2026-12-22)
- Status: new
- Problem: the task looks for a font address ending in `.woff2`, and Google's no longer does, so it aborts. Every card that adds an icon needs it; S2F-162 built its font by hand.
- Proposal: read the address by its `format('woff2')` label, and check that the download is a WOFF2 file before writing it. Spec with a saved answer in each form, no network.
- Value: medium  ·  Effort: S

## I-248: The public stylesheet is at its size budget, and two open PRs together go over it
- Kind: health
- Source: developer (S2F-162, 2026-12-22), measured by the refiner
- Status: new
- Problem: `application.css` is 20,972 bytes of 21,000 (gzipped) with S2F-162. PR 424 (S2F-155) raises the budget to 21,100 for its own styles, but with both merged the file is about 21.2 kB, so whichever merges second fails the budget check.
- Evidence: `script/bundle_budget.mjs` on `main` 20.8 kB, PR 415 21.0 kB, PR 424 21.1 kB, both together 21.2 kB (OVER).
- Proposal: remove styles nothing renders, then keep the budget at 21,000 or set it once on purpose. Best done before the second of the two PRs merges.
- Value: medium  ·  Effort: S
- Risks: raising the budget changes a gate (`gate_integrity`); trimming needs a visual check.

## I-249: Should an admin's "Allow" clear a flagged photo for the share link?
- Kind: feature
- Source: reviewer and judge (S2F-162, 2026-12-22)
- Status: needs-scott (contradicts the privacy policy text in S2F-165)
- Problem: when screening flags a catch photo and an admin allows it, the catch returns to the feed, but the shared link never shows the photo: "Allow" (`Admin::ReportsController#allow`) dismisses the reports and leaves the screening verdict at `flagged`.
- Proposal: Scott chooses. Keep it (nothing to build), or let "Allow" clear the photo, which also means changing the policy sentence that the shared page shows a photo only after it "has passed an automated check".
- Value: low  ·  Effort: S
- Risks: privacy and moderation: a mistaken "Allow" would show the photo to people without an account. An "Allow" on a text report must not clear a photo.

## I-250: S2F-170 never deployed because iOS UI got no macOS runner on `main`
- Kind: health
- Source: release
- Status: done
- Fixes: S2F-170
- Release attempt: 1
- Evidence: `CI gate` on merge `6410a451` failed (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51166087330). The only failed job is `XCUITest (app + dev server)` (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51166087040), cancelled on attempt 2 because no hosted runner acquired it. Heroku stayed on v274 (`d7f2b7eb`). No Sentry issues (nothing was deployed).
- Rollback: none; production never ran the change.
- Proposal: no code fix and no revert: no defect was found, and iOS UI passed on the PR head `2d7a3a66`. Scott re-runs the failed iOS UI job, then `CI gate`, on `main` (loop sessions get 403 on re-runs), and the release watcher watches S2F-170 again. Changing how CI handles a missing runner touches the loop's gates, so it would be Scott's decision.

## I-251: A saved link to a catch photo still opens after the catch is made private
- Kind: health
- Source: privacy-auditor (S2F-172, 2026-12-22), code read by the judge
- Status: new
- Problem: photos are served through Rails' standard signed file addresses. Those are not tied to the catch: they check no sign-in, do not expire, and do not ask whether the catch is still public. Someone who saved the photo's address while the catch was shared can still open it after the angler makes the catch private.
- Evidence: from the code, not tested. No file in `config/` or `app/controllers/` changes who may open a stored file or sets an expiry (`config/initializers/active_storage_direct_uploads.rb` only closes direct uploads), and `ApplicationHelper#zoomable_image_tag` links the attachment directly. The address cannot be guessed, and the photo's GPS data is already removed.
- Proposal: first prove it with a request spec (public catch, keep the photo address, make it private, open the address signed out). Then choose: serve catch photos through a route that asks `viewable_by?`, block and review rules on every request, as S2F-161 does for shared links, or replace the stored file when a catch goes private so that old addresses stop working.
- Value: medium  ·  Effort: M (S for the proof)
- Risks: every page with photos and the iOS app load these addresses, so speed and browser caching could suffer. Nothing can recall a copy somebody already downloaded.

## I-252: "Find anglers" on the first-catch and first-spot note is probably too faint to read easily
- Kind: health
- Source: qa (S2F-172, 2026-12-22)
- Status: new
- Problem: `shared/_next_step` puts a text button ("Find anglers") on the same tinted background where QA measured a text button at 3.95:1 (light) and 3.77:1 (dark); 4.5:1 is needed. The note shows once, after an angler's first catch or spot, so the accessibility gate never sees it.
- Evidence: same `m3-btn--text` class on the same `m3-next-step` background as S2F-172's note; this button itself was not measured.
- Proposal: measure it, change it to `m3-btn--tonal` as S2F-172 does, and add an axe check of a page showing the note in both themes. Look at "Trophy Case" beside it, which is tonal already.
- Value: low  ·  Effort: S
- Risks: none known; no new CSS.

## I-253: Sentry can receive a working shared-catch link
- Kind: health
- Source: privacy-auditor (PR 440, 2026-12-23), from the SDK and config, not captured
- Status: done (S2F-175, released)
- Problem: `scrub_event` in `config/initializers/sentry.rb` does not redact `/c/<token>` in the request URL, transaction name or span data. Traces are sampled at 10%, so about one in ten page or photo views of a shared catch would send its link.
- Proposal: replace the token in those fields, with a spec that reads the event sent for a page view and for an error.
- Value: medium  ·  Effort: S
- Risks: none known. Ship before `catch_share_link` goes past `admins`.

## I-254: The spot seeder spec fails when another test leaves a job behind
- Kind: health
- Source: reviewer (S2F-164, PR 407, 2026-12-23), reproduced on main with CI's order (seed 48286)
- Status: new
- Problem: `spec/lib/starter_feed/spot_seeder_spec.rb:23` expects no `GeocodeSpotJob` in the queue but lacks the `:active_job` tag, so it also counts jobs left by an earlier test. It turned the CI gate of PR 407 red and can hit any branch by chance.
- Proposal: add `:active_job` to that `describe`. The reviewer tried it on main in the same order and all 71 tests passed.
- Value: high  ·  Effort: S
- Risks: none known.

## I-255: The admin AI usage page fails the contrast check when its chart is empty
- Kind: health
- Source: qa (S2F-164, 2026-12-23), seen locally; cause not confirmed
- Status: new
- Problem: `/admin/ai_usage` failed the light-theme accessibility gate on `#chart-2` (contrast 2.84, needs 4.5) when run without the Skipper journey. Probably the faint "No data" text of an empty chart.
- Proposal: confirm the cause, then give the empty state a readable colour and test the page with no data.
- Value: low  ·  Effort: S
- Risks: none known.

## I-256: The shared catch link release never deployed because iOS UI got no macOS runner on `main`
- Kind: health
- Source: release
- Status: done (2026-12-24: released with a2e98804 as v302; no card was needed)
- Fixes: S2F-160
- Release attempt: 1
- Evidence: `CI gate` on `dd84b2cd` (PR 440: S2F-160, 161, 162, 167, 169) failed (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577506); the only failed job is `XCUITest (app + dev server)` (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577587), not acquired by a hosted runner on attempt 2. Production stayed on v300 (`1b987bb3`). No Sentry issues (nothing was deployed).
- Rollback: none; production never ran the change.
- Proposal: no code change and no revert: no defect was found. Scott re-runs the failed iOS UI job, then `CI gate`, on `main`, and the release watcher watches `dd84b2cd`.

## I-173: Remove killed feature share_recheck_note
- Kind: health
- Source: Scott
- Status: done (S2F-176, released)
- Evidence: Scott saw the note on 2026-12-24 (21:08Z) and decided against it: "no don't add it, its a bug and now resolved, nothing we can do and nothing we need to share with our anglers". This replaces the 2026-12-22 yes. The flag went from admins to off at 21:10:15Z (v301). Never advance it again.
- Proposal: delete the note, `ShareRecheck`, its helper, `SharedCatchesController`, its routes and views, specs, journey, backdoor command, app map lines and the flag's registry entry. Tell the models to ignore `users.share_recheck_done_at`; a later card drops the column (hard stop: user_data_deletion). Keep the S2F-166 fix and its tests. The registry edit is gate_integrity, so Scott merges it. Build after the open PRs are merged.

## I-174: The scheduled smoke run can block a deploy that is waiting on `main`
- Kind: health
- Source: release
- Status: new
- Evidence: on 2026-12-24 `main` (`dd84b2cd`) was merged but not deployed. The daily run of `smoke.yml` (run 51633347755, 17:20Z) checked out `main` and ran its new specs against the old production release (v300), failed 3 of 76, and left a red check on `dd84b2cd`. Heroku's "wait for CI" counts it, so the commit could no longer deploy by itself.
- Proposal: a scheduled smoke run compares the live revision with `main` first and skips, with a clear message, when they differ (or checks out the live revision). Gate change under `.github/`, so Scott merges it.

## I-175: Say next to the Share button what a catch link reveals
- Kind: feature
- Source: release
- Status: done (S2F-175, released)
- Evidence: the anglers review of `catch_share_link` (off -> admins, 2026-12-24). The Share button sits on a card that shows the private spot's name, and nothing says that anyone with the link can open the catch without an account, or that the spot stays secret.
- Proposal: one line by the button or in the "Link copied" message, such as "Anyone with the link can see this catch. Private spots stay secret." Do it before the flag goes past admins. While there, answer a photo that can't be read with the empty 404 (`MiniMagick::Error` is missing from `NO_PHOTO_ERRORS`).

## I-176: The signed-out header is squeezed on phones
- Kind: feature
- Source: release
- Status: new
- Evidence: the same review, screenshots `06-shared-page-*-phone.png` in the project's flag-reviews folder. The round logo is squashed into an oval and "Get started" wraps to two lines, on the page a friend sees first.
- Proposal: keep the logo's shape and the button on one line at 390 px and narrower, in the shared public header.

## I-177: The app log can carry a working shared-catch link
- Kind: health
- Source: privacy-auditor (S2F-175, PR 480, 2026-12-27), seen under the test logger; the production formatter read, not run
- Status: done (S2F-177, released)
- Evidence: a GET to an altered share address (`/c/<token>/more`, `/<token>`) answers 404 and Rails logs `RoutingError (No route matches ...)` with the whole token. `lib/structured_log.rb` filters request paths (line 132) but not plain messages (line 59). Only people with log access see it. Heroku's router log also records full paths.
- Proposal: run the same token filter over log messages, and over `Sentry.capture_message`, tags and extra. Check whether a log drain keeps the router log. Do it before `catch_share_link` goes past admins.

## I-178: Job arguments may reach the log for mail jobs
- Kind: health
- Source: refiner (S2F-177, 2026-12-27), partly by reading
- Status: new
- Evidence: `docs/operations.md` says job arguments are never logged, but that setting is only on `ApplicationJob`. A test job outside it did log its arguments; queued mail runs in a Rails job class, so it probably does too (not run). Code comments say those arguments are record references, not email addresses.
- Proposal: check what a queued mail logs in production mode, then turn argument logging off for every job class or correct the document.

## I-179: Two specs fail when an unreachable-Redis spec makes the run's first request
- Kind: health
- Source: developer (S2F-177, 2026-12-27), reproduced on `7d32420a` (1 of 6 seeds) and with seed 10573 on S2F-177
- Status: new
- Evidence: `spec/redis/readiness_spec.rb` stubs `Rails.cache` with an unreachable Redis. If that is the first request of the run, Rack::Attack keeps that store, and later examples see an extra `Redis::CannotConnectError` in Sentry: `spec/sentry/error_context_spec.rb:84` and `spec/requests/skipper_answer_failures_spec.rb:101`. It can turn any branch's CI red by chance.
- Proposal: set `Rack::Attack.cache.store` before the suite starts (or in that spec, and restore it after), with an example that runs the bad order. Effort S.

## I-265: Find it in your logbook: filter your catches by species, spot and month
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the logbook is one long list, newest first, 20 to a page. An angler with a few seasons in it who wants "the walleyes from Mill Pond in January" has to page back and read every card. The more you log, the harder it is to use what you logged.
- Why anglers would use it: a buddy asks what you caught crappie on last winter. You open the logbook, tap Crappie and January, and see 11 catches with their baits. At the water it answers "what did I throw here last spring?" in two taps.
- Evidence: creative bet. Own code: `CatchesController#index` orders and pages `current_user.catches` with no filter or search. Strategy "Who it's for": anglers who "want to remember what worked (where, when, what bait, what conditions)"; themes 2 and 3 (closing a gap in a shipped feature). work/market/2026-12-15.md lists "weak stats filters" among Fishbrain complaints (cited in I-025).
- Proposal: Slice 1 (S): a filter row on the logbook with three selects, each listing only values the angler has logged: species, spot, and month (January to December, across all years). They are plain GET parameters, so Back, paging and bookmarks work. Above the results: "11 catches, biggest 13 in" and "Clear filters". No match says so and offers to clear. The row appears once the logbook has more than 20 catches. Slice 2 (S): a text box that searches your own bait and notes. No migration, no API, no AI. Flag `logbook_filters`.
- Value: medium  ·  Effort: S
- Risks: the query must start from `current_user.catches`, so another angler's spot or catch id matches nothing and reveals nothing. Paging happens inside the `catches` Turbo frame, so page links must carry the filters. Months must use the same time zone the cards show. "Your species" and the personal-best chip must keep ranking over the whole logbook, not the filtered page. Watch the phone layout (three selects at 390px). Overlap: I-018 summarises one spot, I-113 groups baits, I-023 exports; this finds the catches themselves. Admin metric: anglers who used a filter in 7 days would need a small counter, so the card should choose the cheapest one, shown next to catches per active angler.

## I-266: Note to next-time me: leave yourself a line that is waiting when you come back to a spot
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the best lessons come as you pack up: "bring the longer rope", "the north ramp is blocked, park by the bridge", "they were 5 feet off bottom, start there". Today they go into a catch's notes, which nobody rereads, or the spot's Description, which everyone who can see the spot also sees.
- Why anglers would use it: you leave the lake and type one line on the spot page. Three weeks later you open the spot, or a trip that includes it, and the first thing you read is "From you, Jan 4: bring the longer rope." You tap "Done" and it is gone, or leave it for next time.
- Evidence: creative bet. A repeat moment for anglers who fish the same few waters all season (strategy "Who it's for", theme 2). Own code: `spots.text` renders on the shared spot card (`app/views/spots/_spot.html.erb`), so there is no private place for a reminder about a spot. BassResource's logging guide suggests jotting quick notes on the water and calls recording what didn't work "very important" (https://www.bassresource.com/fishing/fishing-log-book.html).
- Proposal: Slice 1 (S): one additive migration, `user_spots.next_time_note` (string, limit 200) and `next_time_noted_at`. On the angler's own spot page, a small "Next time" card near the top shows the note with its date, plus Edit and Done, or a single "Leave yourself a note" button when empty. Slice 2 (S): on a trip page, "Your notes for these spots" lists the viewer's own notes by spot name, a packing reminder the night before. No API, no AI, no email or push. Flag `next_time_note`.
- Value: medium  ·  Effort: S
- Risks: the note can describe where a spot is, so it must stay with its writer. Storing it on `user_spots` (the owner's own row, which already holds `light_times_seen_at`) rather than on `spots` keeps it out of the spot card, public pages and map data. A co-owner sees only their own note. It must never reach Skipper prompts, the feed, logs or Sentry; add a spec for co-owner, shared and public viewers. One additive migration. Keep the empty state to one line, because the spot page is already long on phones (I-220). Admin metric: notes left in 7 days, and the share of those anglers who logged a catch at that spot within 30 days (counts only, never the text).

## I-267: "How did it go?": the trip page asks once the trip is over
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a trip is the one time the app knows an angler planned to fish, where and when. Once it ends, nothing happens: the forecast card disappears and the page goes back to a list of spots. If the fish weren't logged on the water, the moment to log them passes.
- Why anglers would use it: Sunday night on the couch you open the app and the feed says "How did Opening weekend go?" You tap it and see your three spots, each with "Log a catch" and "Nothing here". Two minutes later the weekend is in your logbook, while you still remember which bait it was.
- Evidence: creative bet, on the Q1 goal's behaviour 1 and its weekly count. work/market/2026-12-17.md: "blank days mostly go unrecorded, so a log only remembers good days". Own code: `trips/show.html.erb` hides the forecast when its window is `:ended` and puts nothing in its place.
- Proposal: Slice 1 (S): for 7 days after `end_date`, the trip page shows a member a "How did it go?" card with one row per trip spot they own: how many catches they logged there during the trip, "Log a catch" (the form with that spot picked and the date set to the trip's last day), and "Nothing here", which opens the spot page's "How was it?" card when bite reports are on for them. Slice 2 (S): the same question as one closable card on the "All" feed for the most recently ended trip, only while the angler has logged nothing for it. No migration for slice 1; no email or push. Flag `trip_wrap_up`.
- Value: medium  ·  Effort: S
- Risks: show each member only their own catch counts, never another member's private catches. Reach is limited to anglers who make trips, so check how many trips ended in the last 30 days before slice 2. The form accepts a `spot_id` today; a prefilled date is new and must be bounded to the trip's dates. A bite report is seen by the crew, so "Nothing here" must open the form and never post by itself. The feed card must not touch the feed's seed or anchor (follow `WelcomeBackCard`), and it needs a stored "seen" or a client-side close. Overlap: I-020 compares members during a trip and I-114 times outings; this only asks one angler afterwards. Admin metric: ended trips in 7 days, and the share with at least one catch logged by a member after the trip ended.

## I-268: "Have we met?": check whether you caught the same fish twice
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: anglers who release fish at the same water often wonder whether that 38-inch pike is the one from June. The photos that could settle it are in the logbook, months apart, with no way to see them side by side.
- Why anglers would use it: you land a big pike at your usual bay and take the photo. On the catch page you tap "Have we met?" and the app puts it beside your earlier pike from the same spot. The blotches behind the gill match. You tap "Same fish", and the page now says "Met twice: June 14 at 36 in, December 28 at 38 in." That is proof your release worked, and a story no other fish gives you.
- Evidence: creative bet (bold). A review of fish identification from body markings lists brook trout, cutthroat trout and pike among species told apart by spots or blotches, with anglers helping collect the pike data (https://pmc.ncbi.nlm.nih.gov/articles/PMC12861832/). It also warns that colouring can change. A 2015 student study matched northern pike photos with software in 120 of 120 trials, but only against photos from the same set, so it says nothing about a fish that has grown (https://faculty.bemidjistate.edu/ahafs/wp-content/uploads/sites/2/2024/10/2015-Evans-M.-Using-Wild-I.D.-as-a-reliable-source-for-mark-and-recapture-studies-on-northern-pike-Esox-lucius.pdf). No app in our market reports is described as offering this.
- Proposal: Slice 1 (S): on the owner's own catch page, when it has a photo and a spot and they have another photographed catch of that species there, a "Have we met?" button opens a compare page: this photo on top, the earlier ones below, one at a time, with date and length. The angler judges by eye; the app matches nothing. Slice 2 (S, one additive nullable column `catches.same_fish_as_id`): "Same fish" links the two, and both pages show "Met twice" with the dates and the growth. Flag `same_fish`.
- Value: low  ·  Effort: S (slice 1)
- Risks: few anglers will have two photographed catches of one species at one spot, so count how many qualify before carding. Slice 1 is a cheap test of interest. Privacy: owner only, own catches only, even when a catch is public, because "same fish, same spot" tells others where a big fish lives. Say "looks like" rather than claim proof, and offer it only for pike, musky and trout at first. Use the existing photo variants, and skip photos hidden by moderation. No AI: automatic matching would be new spend and a different idea. It is a theme 7 bet, and the strategy allows one a month. Admin metric: anglers who could use it, and anglers who opened a comparison in 7 days.

## I-269: The pencil log: a free printable fishing log, and a quick way to type it in afterwards
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: some anglers won't take a phone out with wet hands, in the rain or at 10 below. They write on paper or not at all, and paper never becomes a history they can search. We offer them nothing, on the water or on the web.
- Why anglers would use it: you print a page at home, fold it into the tackle box with a pencil, and tick off each fish: time, species, length, bait. Back home, one screen shaped like the sheet takes the whole day in one go. Someone who has never heard of Spot2fish finds the free sheet while looking for a paper log, and has a reason to sign up once it is full.
- Evidence: creative bet (bold: a fishing app that hands you paper). One web search on 2026-12-28 for a free printable log returned mostly paid downloads, plus free sheets from BassResource, which says to print it, fill it out every trip and use pencil because pen smears when wet (https://www.bassresource.com/fishing/fishing-log-book.html), and Oklahoma State Extension (https://extension.okstate.edu/fact-sheets/images/improve-fishing-in-your-pond/daily-fishing-log.pdf). No search volume was checked. Strategy theme 5 asks for public pages with real content that lead to a first catch.
- Proposal: Slice 1 (S): a public page, `/printable-fishing-log`, with a clean one-page sheet (date, water, weather, then 15 rows of time, species, length, weight, bait, notes), a Print button and a short guide to what is worth writing down. A print stylesheet hides everything but the sheet, so no PDF library is needed. A sign-up button says "Full sheet? Type it in and see what works", counted as signup source `printable_log`. Slice 2 (M): "Type in a sheet", a signed-in page that takes one date and one of your spots, then up to 15 rows, and saves them as private catches together. Flag `printable_log`.
- Value: medium  ·  Effort: S (slice 1)
- Risks: a page with only a table would be thin, so the guide needs real advice, and the page a sitemap entry, title and description. Logged-out visitors get a 404 until the flag is on for everyone, so add the sitemap entry only then. The public stylesheet is at its size budget (I-248); load the print rules on this page alone. Adding the word to `User::SIGNUP_SOURCES` must keep the existing Do Not Track rule, and today's shared-catch panel must not count it. The sheet should carry no space for coordinates, because paper gets lost. Slice 2 must save all rows or none, keep what was typed after an error, and use the same own-spot rule as `catch_params`. Overlap: I-029 logs many of one species in one entry and I-151 starts from photos; this starts from paper. No migration, API or AI. Admin metric: signups from `printable_log` in 7 days, and how many logged a catch within 7 days.

## I-270: nokogiri advisories turn bundle-audit, and so every CI gate, red
- Date: 2026-12-28 · Kind: health · Source: orchestrator · Status: carded
- Problem: `bundle-audit` fails on every branch since 2026-12-28: nokogiri 1.19.7 has GHSA-6hw9-9f4r-6qjx, GHSA-gqcm-cgjr-rj43 and GHSA-m2m9-x8hc-cr69 (High). GHSA-gqcm-cgjr-rj43 (memory use in `Nokogiri::HTML5`) is the one that can matter on our Ruby; the other two are JRuby only.
- Proposal: update nokogiri to 1.19.8 or later, nothing else, and ship it before any other card.
- Risks: a native gem; link unfurling and sanitizing use it.

## I-261: The blog filter journey sometimes loses the reader's place after Back
- Date: 2026-12-28 · Kind: health · Source: reviewer (S2F-230) · Status: carded
- Problem: `e2e/pages.spec.ts:208` "filtering the blog keeps the reader's place and the keyboard focus" failed once in CI on PR 490 (scroll 1,719 px off after Back). That PR runs nothing on `/blog`; the test passed 10 of 10 locally on the same head and in CI on main. Cause not found: could be the test, or a real slip on slow phones.
- Proposal: reproduce it with a slowed page or late images, then fix the page or the test's wait. Never skip it.
- Risks: a flake here reddens every branch's CI gate.

## I-262: The privacy policy doesn't say a catch keeps the phone's time zone
- Date: 2026-12-28 · Kind: health · Source: privacy-auditor (S2F-230, LOW) · Status: needs-scott
- Problem: with `catch_local_time` on, a new catch stores the phone's time zone (for example America/New_York). Nobody else ever sees it, but `home/privacy_policy.html.erb` doesn't mention it.
- Proposal: one sentence: "When you log a catch we save your phone's time zone with it, so its date and time show correctly. We never show it to anyone else."
- Risks: legal wording is Scott's. Settle it before the flag goes past admins.

## I-263: No test fails when Skipper's answer skips the HTML sanitizer
- Date: 2026-12-28 · Kind: health · Source: qa (S2F-232) · Status: new
- Problem: `spec/helpers/ai_helper_spec.rb` still passes with the `sanitize` call bypassed, because Redcarpet already drops raw HTML.
- Proposal: add an example that only the sanitizer catches (for example a `javascript:` link).
- Risks: none; test only.

## I-264: The migration guard skips `up` when an empty `down` sits on one line above it
- Date: 2026-12-28 · Kind: health · Source: developer (PR 496) · Status: needs-scott
- Problem: `bin/migration-guard` strips `down` with a regex. With `def down; end` on one line above `up`, it strips `up` too, so `drop_table :users` in that layout returns `pass` (reproduced 2026-12-28).
- Proposal: read the migration with Prism, as `script/agent_loop/plain_table_drop.rb` in PR 496 does, instead of a regex.
- Risks: gate_integrity, so Scott merges it.

## I-271: A very early Back to a long feed lands at the end of page one
- Date: 2026-12-28 · Kind: health · Source: qa (S2F-233) · Status: new
- Problem: with more than one page of the feed loaded, pressing Back at the instant the next page opens lands the reader at the end of page one (phone: 17,351 px down to about 11,976). Turbo has not stored its copy of the feed yet, so it fetches only page one. Before S2F-233 the reader landed at the top.
- Proposal: keep the loaded pages (or the page count) in the feed's address or history state, using the same `seed` and `at`.
- Risks: feed paging must stay deterministic.

## I-272: After Back, a catch time that equals the current UTC time becomes now
- Date: 2026-12-28 · Kind: health · Source: qa (S2F-230) · Status: new
- Problem: with `catch_local_time` on, if the "When?" the browser puts back has the same digits as the current UTC time, to the minute, the form takes it for its own default and changes it to now. East of UTC that can be a real past time: in Berlin in winter, a catch set to exactly one hour ago became now (seen on desktop and phone). In the US it only touches times hours ahead.
- Proposal: mark a changed "When?" in the form itself, instead of comparing digits. Judge before the flag goes to everyone.
- Risks: `application.js` is close to its size limit.

## I-290: The new season page opens hours late for anglers ahead of UTC
- Date: 2026-12-30 · Kind: health · Source: qa (S2F-230 on PR 499) · Status: new
- Problem: which years have a season page goes by the UTC year. In Auckland at 8:30 AM on January 1, the catch card says January 1, but the logbook links to last year's page and `/logbook/<new year>` is a 404 until midnight UTC. It lasts at most 14 hours a year, only in zones ahead of UTC, and corrects itself.
- Proposal: also open the year of the angler's own latest catch.
- Risks: small; the `season_review` flag is off.

## I-291: Accounts the old trip form made for invited people may still exist
- Date: 2027-01-01 · Kind: health · Source: privacy-auditor (PR 488) · Status: needs-scott
- Problem: the July release (954fc19) made an account for each address typed into the trip form, with the terms marked as agreed. Dropping `trip_emails` (S2F-074) does not touch such accounts, so the address of someone who never signed up may still be stored, and the Anglers directory may list them under a name taken from it. Nobody has checked whether production has any.
- Proposal: first count them (accounts that never signed in and have no content), counts only; then Scott decides whether to delete them.
- Risks: user_data_deletion, so Scott approves it. A wrong rule could catch real members who never came back.

## I-292: Test tidy-up after the select menu race
- Date: 2027-01-01 · Kind: health · Source: reviewer and qa (PR 488) · Status: new
- Problem: the browser test helper now waits for a select's menu to close, so the journey "spots: Save straight after choosing a visibility ... even when the menu is still closing" no longer tests what its title says. `docs/test_reliability.md` has no row for the race (CI run 53062472263). Two RSpec runs at once on one machine also fail each other's `spec/redis` examples, because both flush the same Redis database, and Ruby crashed once in `spec/support/self_signed_tls_relay.rb:63` (not reproduced).
- Proposal: make that journey press Save while the menu closes, add the row, and give each worktree its own Redis test database.
- Risks: tests only.

## I-293: The Redis test specs only work on database 15
- Date: 2027-01-01 · Kind: health · Source: risk-scorer (PR 513) · Status: new
- Problem: `spec/redis/tls_spec.rb` writes to Redis database 15 by number, so it fails for anyone who sets `REDIS_TEST_URL` to another database, which is what parallel worktrees need (see I-292).
- Proposal: read the database number from `REDIS_TEST_URL`.
- Risks: tests only.

## I-280: "I'm here": one tap on the catch form picks the saved spot you're standing at
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the catch form's spot list holds every spot you own. The smart catch form preselects one only if you logged a fish in the last 12 hours, so the first fish of every trip means scrolling a list with cold hands, or skipping the spot. A catch with no spot never reaches "What works here".
- Why anglers would use it: you land the first walleye of the morning and open "Log a catch". You tap "I'm here" and the form says "Mill Pond, north bank (about 60 ft away)". You pick the species and save. If you're somewhere new, it says "None of your spots is close by" and offers Mark Spot.
- Evidence: creative bet. Behaviour 1; strategy theme 2 asks for fewer taps, one-handed. Own code: `SmartCatchDefaults#recent_spot` looks only at the last 12 hours, and location is used today only for Mark Spot, Discover and the spot form, never to find a spot you already have.
- Proposal: Slice 1 (S): an "I'm here" button beside the spot field on `catches#new`. It asks for the location only when tapped, compares it with the angler's own spots in the page itself, and picks the nearest one within about 500 ft. If two are about equally close it shows both to choose from. It then fires the select's normal change event, so the bait prefill follows. Slice 2 (S): the same button on My Spots, opening bite mode at that spot. Slice 3 (S): Mark Spot says "You already have Mill Pond here" before it makes a second pin. No migration, API or AI. Flag `im_here`.
- Value: high  ·  Effort: S
- Risks: privacy: the page must carry the exact coordinates of the angler's own spots, which are theirs to see but new on this page. Send only `current_user.spots`, never shared or public ones, and never send the phone's position to the server or into a URL. Accuracy: a phone fix can be off by more than the gap between two close spots, so show the distance, never save by itself, and don't pick when the fix is poor. iOS: the native location bridge already answers a page's request (`bridge/geolocation_controller.js`), so no Swift change is expected; try it in the shell before widening the flag. `application.js` is close to its size limit. Overlap: I-025 guesses from your last catch, this uses where you are. Admin metric: share of form catches saved with a spot, before and after the flag. `logged_via` holds one word and the smart form already uses it, so the card must pick a count that doesn't overwrite that.

## I-281: The rod ruler: measure a fish against your own rod, boot or paddle
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: plenty of fish are never measured because the tape is in the truck. Without a length the catch can't be a personal best, and size sits behind "Add details", so it is easy to skip.
- Why anglers would use it: one evening at home you measure your gear once: "Ice rod, butt to first guide: 14 in", "Boot: 12 in". On the water you lay the fish along the rod, tap "Ice rod, first guide", then "+1", and the length says 15. The fish is back in the water in seconds, with a number in your logbook. It's an old trick that needs no gadget; the app just remembers your numbers.
- Evidence: creative bet (bold: no app in work/market/*.md is described as doing this). Anglers do use rods this way: in a 2013 BassResource thread with 12 posters, several mark set lengths on the rod with tape, though others don't want tape on a good rod and one prefers a measuring board (https://www.bassresource.com/bass-fishing-forums/topic/113971-marking-up-your-rods/). Salt Strong teaches lining the fish up with the rod guides and measuring that later (https://www.saltstrong.com/?p=32554). Both were read through a summarising fetch tool. Remembering the guide distance needs no tape on the rod.
- Proposal: Slice 1 (S): "My rulers" on the profile edit page: up to 6 names, each with a length in inches. One additive column holds them, `users.rulers` (jsonb, default empty list). On the catch form, under Length, each ruler is a button that fills in its length, with "-1", "-½", "+½" and "+1" beside it. With no rulers saved, there is a single line: "No tape? Set up a rod ruler." It works in the page, so it also works after the signal drops. Slice 2 (S): on bite mode's tally, the same buttons add a length to the last fish. Flag `rod_ruler`.
- Value: medium  ·  Effort: S
- Risks: a length read by eye is less exact than a tape, and lengths decide app-wide trophies. Typed lengths aren't checked today either, but decide on the card whether a ruler length may take a trophy; keeping it out would need a second column. Length sits inside "Add details", so the buttons are hidden until that opens; test the layout at 390px. Keep the names owner-only: they are free text, never shown on a public catch. Setup happens at home, so many anglers may never do it; if few set one up in 4 weeks, kill it. One additive migration, no API or AI. Overlap: I-150 fills the length from words, this from an object. Admin metric: anglers with a ruler, and the share of their catches that have a length against everyone else's.

## I-282: Log your last fish before you sign up
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: the landing page asks for an email, a password twice and a birth date before a visitor has done anything. After that they confirm by email and land on a feed of other people's posts. The logbook they came for is still empty, and nothing they did so far is theirs.
- Why anglers would use it: the page asks "What was the last fish you caught?" You pick walleye, type 19 inches, choose a date. A small catch card appears: "Your logbook, page one. Sign up to keep it." When you confirm your email and sign in, that walleye is already there. Every angler can answer that question, even in January.
- Evidence: creative bet (bold: the logbook starts before the account). Behaviour 3 and the strategy's second number, signups. Own code: `home/_signup_form.html.erb` opens with the account fields, `after_sign_in_path_for` always goes to the feed, and unconfirmed accounts can't sign in (`allow_unconfirmed_access_for = 0.days`), so whatever is kept must survive opening the email on another device. No signup drop-off figures were available.
- Proposal: Slice 1 (M): a "What was the last fish you caught?" box on the landing page with species, date and optional length. It shows a preview card in the page and puts the three values in the sign-up form. If the account is created, the server saves them as one private catch with no spot, marked `logged_via = before_signup`, in the same step. The first sign-in after confirming opens the logbook with "Here's page one. Where did you catch it?" and a link to add the spot. Leaving the box empty changes nothing about signing up. Slice 2 (S): the same box on the public species pages, with that species picked. No migration, API or AI. Flag `last_fish_first`.
- Value: high  ·  Effort: M (slice 1)
- Risks: signing up is the most fragile path, and the post-deploy check walks it: a bad species, date or length must drop the catch and never refuse the account. The values come from a stranger, so accept only a catalog species, a past date and a sane length, with no free text and no photo. Honest numbers: this fish makes behaviour 3 true on day one, so report `before_signup` catches separately and judge the feature on a second catch or a first spot within 7 days. `AnglerActivity` would also count accounts that never confirmed; leave this catch out until they do. Signed-out visitors have no user, so the flag shows them nothing until it is fully on; test at admins with a preview. A failed sign-up must keep the fish filled in. Overlap: I-063 step 2 asks after sign-up and I-154 starts from a calculator; build the carry-through once. Admin metric: signups with a `before_signup` catch in 7 days, and the share who then log a second catch or save a spot within 7 days.

## I-283: Borrow a lure: save what your buddy caught it on, and tell them when it works
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: "What did you get it on?" is the most useful thing in a crew's catch, and the app does nothing with the answer. You see "gold spoon, tipped with a minnow head" on Tuesday, and by Saturday at the lake you've forgotten it. Your buddy never hears that the tip paid off.
- Why anglers would use it: you tap "Try this" on Mike's crappie. On Saturday the catch form offers it under Bait: "From your crew: gold spoon (Mike)". You tie one on, catch a crappie and tap it. Mike's catch then says "Worked for 1 angler", and Mike has a reason to feel smug and post the next one.
- Evidence: creative bet (bold: a tip that reports back). Behaviours 2 and 1: a crew catch gives you something to try, and trying it ends in a logged fish. Own code: `catches/_catch.html.erb` already shows `bait_used` on shared catches, but a like is the only friendly reply (`Comment` covers posts, spots and trophies). No app in work/market/*.md is described as offering this.
- Proposal: Slice 1 (M): one additive table `borrowed_baits` (user_id, catch_id, bait text copied at the time, worked_catch_id nullable, timestamps, unique on user and catch; 10 open at most). "Try this" shows on a crew member's shared catch that has a bait. The angler's catch form lists open ones as buttons that fill in Bait. Saving a catch with that bait closes the loop. The lender's own catch card then shows them a count only, "Worked for 2 anglers", and the borrower can remove a saved bait at any time. Slice 2 (S): the names of borrowers who shared the catch they made with it. No email or push in either slice. Flag `borrow_a_lure`.
- Value: medium  ·  Effort: M (slice 1)
- Risks: the count must never expose a private catch: show no name, species, date or spot in slice 1, and say in the form that the buddy sees only a count. In a small crew they may still guess who it was. Only for shared catches the viewer may open; blocks both ways, a reported catch or one made private must hide the button and the lender's name, and deleting either account or catch must clean up. The bait is another angler's free text, already public on the card; escape it and cap it at 100 characters as bite mode does. It does nothing for catches with no bait, so count how many shared catches have one before carding. Batch the lookups on the feed (prosopite). One additive migration, no API or AI. Overlap: I-113 is about your own baits. Admin metric: baits borrowed in 7 days, and the share that ended in a logged catch within 30 days.

## I-284: "Who's in for Saturday?": ask your crew, and turn the yeses into a trip
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: most trips start as "anyone fishing Saturday?" in a group text. The app only enters once everything is settled, and even then the trip form has no way to add another member, so a trip page is usually a page for one.
- Why anglers would use it: on Wednesday you tap "Who's in?", pick Saturday morning and tick three buddies. Next time they open the app, the top of the feed says "Dan is thinking of fishing Saturday morning", with "I'm in", "Maybe" and "Can't". You look back on Thursday to see who said yes, tap "Make it a trip", and everyone who's in is on it, with the forecast.
- Evidence: creative bet. Behaviour 2, "comes back between trips because their crew did something"; strategy theme 4. Own code: `TripsController#trip_params` permits only name and dates, and `build_trip` adds only the creator. The trip forecast is more useful once a trip has a crew.
- Proposal: Slice 1 (M): two additive tables, `trip_calls` (user_id, day, part of day, trip_id nullable, timestamps) and `trip_call_replies` (call, user, answer nullable, timestamps, unique on call and user). The angler picks a day in the next 7 and morning, afternoon or all day, then ticks up to 8 anglers who follow each other with them. No place and no free text. Those anglers see a small card above the "All" feed until they answer or the day passes; the asker sees the answers. "Make it a trip" opens the trip form with the day filled in, and saving adds those who said "I'm in". One open call per angler. Slice 2 (S): "Thinking of going again?" on an ended trip, with the same crew ticked. Flag `whos_in`.
- Value: medium  ·  Effort: M (slice 1)
- Risks: it tells people when someone won't be home, so only the anglers ticked may see it: never the feed at large, a profile or a public page, and delete calls after the day passes. Being added to a trip shows its spot cards, and today those give a member even a private spot's name and rounded location (`spots/_spot.html.erb`), so the asker must be told that before saving, and the privacy-auditor must check it. Blocks both ways end a call for that pair, and unfollowing removes it. With no push or email, a Wednesday question may be read on Sunday; if slice 1 shows late answers, an opt-in push is its own idea. The card sits outside the feed's seed and paging, like `WelcomeBackCard`. It needs buddies already in the app, so check how many anglers have two or more mutual follows before carding. Answering isn't "active" by the strategy's definition. Overlap: I-039 invites people who aren't members by link and I-112 is the gear list. Admin metric: calls in 7 days, the share with a yes, and how many of those anglers logged a catch within 3 days of the day.

## I-285: Saving a catch without a species says to fix the highlighted fields, but highlights nothing
- Kind: health
- Source: qa (S2F-241, 2026-12-31)
- Status: new
- Problem: on the catch form, a save without a species shows "Please fix the highlighted fields below." and no field is marked. The angler has to guess what is missing. The error is stored on `fish`, while the form field asks for errors on `fish_id`.
- Proposal: show the species error on the species field, with a request spec and the e2e journey for a refused save.
- Evidence: seen by QA on `bd096826` code; screenshot `/mnt/project-files/season-review/S2F-241-failed-save.png`.
- Value: medium
- Effort: S
- Risks: none

## I-310: Offline catch form: unticking Share while Save waits still shares the catch
- Kind: health
- Source: review
- Status: new
- Problem: with a weak signal, an angler ticks Share, taps Save and unticks it during the up to 20 seconds Save waits. The catch on the phone keeps what was sent, so it goes out shared while the box on the page is unticked. This is by design (S2F-203 round 1: what was tapped is what is sent) and pinned by the unit test "the share box, from %s to %s", but the message never says the waiting catch will be shared.
- Why anglers would use it: a share can't be taken back once the crew has seen it, and a private catch can always be shared later.
- Evidence: six of six fresh agents asked "could this change show, send or delete something the user didn't choose?" named it on e6e8a878, 2026-12-31 (work/blog_notes/2027-01-01-adversarial-agents.md). Read from the code, not tried in a browser. The first request may already have reached the server as shared, and the phone can't undo that.
- Proposal: keep the waiting catch shared only if the box was ticked at the tap and is still ticked when Save gives up; otherwise private. Decide before `offline_catch_queue` goes past admins.
- Value: medium (gate for pct:25)  ·  Effort: S
- Risks: when the first request did land as shared, the resend answers "already saved" and the catch stays shared; the message should say so. Touches schema: no. iOS: the web form in the shell.

## I-311: Blog: two small page fixes (Keep reading wording, links in lists)
- Kind: health
- Source: review
- Status: new
- Problem: a post in no learning path still says "Try another path:" under Keep reading, and links inside list items are told apart by color alone, while links in paragraphs are underlined.
- Why anglers would use it: readers of the blog can see what is a link.
- Evidence: blog-page review, 2026-12-31, phone and desktop, light and dark; app/views/blog/show.html.erb.
- Proposal: drop "another" when there is no path, and underline links in lists too.
- Value: low  ·  Effort: S
- Risks: none. Touches schema: no. iOS: no.

## I-330: "Does the moon matter for you?": test fishing folklore against your own logbook
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: every angler has heard that fish bite best around the new and full moon, and many fishing apps offer a score built on it. Nobody tells you whether it holds for your fish on your water. Spot2fish holds the dates of your catches and can work out the moon for each, but never puts the two together.
- Why anglers would use it: on a January evening you open "Does the moon matter for you?" and read: "You logged fish on 41 days. 20 were within 3 days of a new or full moon; chance alone would give about 19. So far, no sign the moon matters for you." You send it to the buddy who won't fish a half moon. Next time you choose a Saturday, you go when you can.
- Evidence: creative bet (bold: a fishing app willing to say "no pattern"). A USGS-published study of 341,959 muskellunge catches put the moon's largest overall effect at about 5% (https://www.usgs.gov/publications/muskie-lunacy-does-lunar-cycle-influence-angler-catch-muskellunge-esox-masquinongy), so an honest answer is usually "not much". work/market/2026-12-25.md: FishAngler reviewers complain of forecasts that miss on the day. Own code: `MoonPhase` works out any date's phase offline, and our best-times page repeats the folklore.
- Proposal: Slice 1 (S): an owner-only page linked from the logbook. It counts the different days with a catch, not the fish, so one hot afternoon can't decide it. It compares the share within 3 days of a new or full moon with the share chance would give, and prints both counts. Under 20 days it shows "12 of 20 days logged" and no verdict. The verdict has three plain wordings (no sign, a hint, a clear lean), with the cut-offs fixed in the service and its spec. Slice 2 (S): the same test for weekend against weekday and, for catches with a time zone, morning against evening. No migration, JavaScript, API or AI. Flag `folklore_test`.
- Value: medium  ·  Effort: S
- Risks: honesty is the feature. Blank days aren't logged and some anglers go out because of the moon, so the page must say it shows when you logged fish, not when fish bite. Few members may have 20 catch days: count them before carding. Days use `Catch#local_caught_at`; old catches without a zone fall back to UTC, which can shift a day by one but hardly matters in a 7-day window. Private to the owner, and it names no spot. Theme 7 bet (one a month). Overlap: I-018 and I-153 show what happened at spots, I-038 shows tonight's moon; none tests a belief. Admin metric: anglers who opened it with 20 or more days, and the share who logged a catch in the next 14 days.

## I-331: Season bingo: a card of small fishing dares that your logbook stamps for you
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: trophies go to the biggest fish and personal bests get rarer every year, so an ordinary perch on an ordinary Tuesday earns nothing. Anglers settle into the same spot, lure and species, and the app gives them no playful reason to try something else or to log the small ones.
- Why anglers would use it: your winter card has 16 squares: "a species you've never logged", "fish at two spots in one week", "three species in a day", "a bait you haven't used before", "a fish from a Want to try spot". You need one more for a line, so on Saturday you tie on the spoon that has sat in the box for two years. You log the bluegill, open the card and the square is stamped.
- Evidence: creative bet (bold: a game against your own habits, not against other anglers). Behaviour 1: every square is filled by a logged catch. work/market/2026-12-17.md: journal keepers stop when logging feels like effort with no payoff. No app in work/market/*.md is described as offering it.
- Proposal: Slice 1 (M): an owner-only page linked from the logbook, with a 4 by 4 card for the current quarter. Squares are drawn from a committed list of about 25 rules, seeded by angler and quarter, so the card stays the same with nothing stored. Each rule is a small check over the angler's own catches, private ones included, worked out when the page opens. A stamped square links to the catch that filled it. Slice 2 (S): "Your crew's cards", showing only how many squares each mutual follow has stamped, for those who opt in (that needs a column). No migration, JavaScript, API or AI in slice 1. Flag `season_bingo`.
- Value: medium  ·  Effort: M (slice 1)
- Risks: no square may reward something unsafe or illegal: nothing about ice, night, storms, going alone or keeping fish. Every square must be possible in any state that quarter, so name no species. Changing the rule list changes cards in play, so version it by quarter. Load the catches once and check them in Ruby, as `SeasonReview` does. Deleting a catch unstamps its square. The stylesheet budget is tight: use existing classes or a small file of its own. Overlap: I-110 is goals you set, I-064 a weekly streak, I-060 a contest. Admin metric: anglers who opened a card in 7 days, and their catches per week against the four weeks before.

## I-332: See your spot as a stranger sees it
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: an angler who makes a spot public or shares it has to trust us about what others see. The pin is rounded for strangers, but the name and description are shown exactly as typed. "Culvert pool, 200 yards north of the Hwy 12 bridge" gives the spot away whatever we do to the pin, and nothing ever shows the owner that.
- Why anglers would use it: before telling anyone about your crappie hole, you tap "See what others see". The page shows a stranger's view: the rounded pin sitting a quarter mile off in the trees, the name, the description. You notice that the description mentions the bridge, tap Edit and take it out. Now you're happy to leave the spot public.
- Evidence: creative bet, backed by work/market/2026-12-15.md: exact locations shown by default are a repeated complaint about the biggest app, and spot burning is a loud worry. Own code: `Spot#display_lat/display_long` round for non-owners, while `spots/_spot.html.erb` prints `spot.name`, `spot.text` and `spot.strategy` unchanged to everyone who can open the spot.
- Proposal: Slice 1 (S): an owner-only page off the spot page, `GET /spots/:id/seen-by`, with two plain sections. "Any angler" shows the card with the rounded pin, or "Nobody else can open this spot" when it isn't public. "Anglers you shared it with" lists their names and says they get the exact pin. Above it: "We round the pin. We can't round your words, so check the name and description for landmarks", with an Edit link. It uses the existing mini-map controller. Slice 2 (S): the same view linked beside the visibility choice on the spot form. No migration, new JavaScript, API or AI. Flag `spot_seen_by`.
- Value: high  ·  Effort: S
- Risks: the preview must match what strangers really get, or it is worse than nothing. Render it through the same partial and the same `display_*` methods with a viewer who has no access, and add a request spec comparing it with a real stranger's page. The card partial reads `current_user` today, so it needs a viewer passed in; that touches a card used on many pages. Only an owner may open the page; anyone else gets the same answer as for a missing spot. A verified house spot shows its exact pin to all, and the text must say so. Some owners will make spots private after looking, which is the right outcome. Overlap: I-024 is public marketing copy and I-175 is about catch links. Admin metric: owners who opened it in 7 days, and how many edited that spot within a day.

## I-333: Put the trip in your phone's calendar
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: a trip in Spot2fish lives only in Spot2fish. The calendar that decides whether Saturday is free, the one the family looks at, knows nothing about it, so the angler types the trip in twice or double-books it. Nothing brings them back to the trip page, with its forecast, as the day gets close.
- Why anglers would use it: you make "Opening weekend" in March for a weekend in May, tap "Add to calendar", and it sits on your phone beside the dentist and the school play. Two days before, the phone reminds you. You tap the link in the event and land on the trip page with the forecast and your spots.
- Evidence: creative bet. Behaviour 2 (a reason to come back between trips) without sending an email or push. Own code: `Trip` has a name, `start_date` and `end_date`, and the forecast card only appears within 7 days of the trip, when nothing prompts the angler to look. Calendar files follow an open standard, iCalendar (RFC 5545), and need no outside service.
- Proposal: Slice 1 (S): an "Add to calendar" button on the trip page for its members, linking to `GET /trips/:id/calendar`, which returns a one-event `.ics` file: trip name, all-day dates, a link to the trip page and a reminder two days before. Small enough to write by hand in a service with a spec, so no new gem. Slice 2 (S): the same button in the message shown after creating a trip. No migration, JavaScript, API or AI. Flag `trip_calendar`.
- Value: medium  ·  Effort: S
- Risks: calendars are often shared with family or work, so leave out spot names, places and coordinates, and say so beside the button. The trip name goes in as typed. Members only; anyone else gets a 404. Escape and fold the trip name as the standard asks, so a comma or line break can't add fields to the event. All-day events end on the day after the last day, an easy off-by-one. The file is a copy: deleting the trip doesn't remove the event. The iOS shell may not open a downloaded calendar file, so hide the button in the app until it is tested there. Reach is limited to anglers who make trips: check how many were created in the last 30 days. Overlap: I-061 is an email reminder about a spot and I-202 a safety message. Admin metric: calendar files downloaded in 7 days against trips created, and trip pages opened in the two days before a trip.

## I-334: Free fishing days: when you can take a friend fishing without a licence, state by state
- Kind: feature
- Source: brainstormer
- Status: new
- Problem: most states have a few days a year when no licence is needed. It is the cheapest way to bring a friend or a kid along, and people find out the week after. The dates are spread over 50 agency sites, and Take Me Fishing, a big beginner site, is closing. We have a public page for each state with spots and say nothing about it.
- Why anglers would use it: you search "free fishing day Wisconsin 2027" and land on a page that says January 16-17 and June 5-6, links the DNR's own page, and lists public spots in Wisconsin. You text it to your brother-in-law, who has been asking to come. He saves the pier you'll meet at, and that is his first spot.
- Evidence: creative bet on the search demand (no volume checked). Wisconsin gives January 16-17 and June 5-6, 2027, for residents and visitors (https://dnr.wisconsin.gov/topic/Fishing/AnglerEducation/FreeFishingWeekend.html). North Dakota lists December 26-27, 2027, for residents only (https://gf.nd.gov/calendar/2027-ice-fishing-free-fishing-days). A 2026 roundup by a charter-booking company covers nearly every state but disagrees with itself on two of them (https://fishingbooker.com/blog/free-fishing-days/), so there is room for a careful one. work/market/2026-12-25.md section 4: Take Me Fishing is closing.
- Proposal: Slice 1 (S): a public page, `/free-fishing-days`, built from a committed `db/data/free_fishing_days.yml`: state, dates, who they cover, one line of exceptions, the agency's page and a `checked_on` date. Start with 10 to 15 states whose 2027 dates are on the agency's own page; the rest say "not announced yet" with a link. Coming dates are listed first and each state links to its `/fishing-spots/state/:state` page. Slice 2 (S): one line on each state page ("Next free fishing days: June 5-6") and a mention in the FAQ's licence answer. No migration, JavaScript, API or AI. Flag `free_fishing_days`.
- Value: medium  ·  Effort: S
- Risks: a wrong date could get someone a ticket. Every entry needs a person to check it against the agency page, never a roundup, and the page must say that size, bag and trout rules still apply and the agency has the last word. Hide past dates automatically, and add the yearly check to `/seo-refresh`, since stale dates are worse than none. Nothing is fetched at run time. Logged-out visitors see nothing until the flag is fully on, so add the sitemap entry then. Use existing styles: the public stylesheet is near its budget. Many readers will be beginners, who aren't this quarter's target, so aim the copy at the angler bringing them. Overlap: I-030 links each state's rules; if both ship, use one file per state. Admin metric: signups that start on this page in 7 days, and the share who save a spot or log a catch within 7 days.

## I-340: The spot form doesn't say that a public spot's name and description are shown as typed
- Kind: health
- Source: judge (2027-01-01, from scoring I-332)
- Status: new
- Problem: the spot form says public spots show "approximate coordinates (about a kilometer)". It doesn't say that the name and description are shown word for word, or that public spots also have a page anyone can open without an account. A landmark in the description can give away the spot.
- Evidence: read in the code: app/views/spots/_form.html.erb (the text under "Who can see this spot?"), app/views/spots/_spot.html.erb, app/views/public_spots/show.html.erb. No angler has reported it.
- Proposal: add one or two plain sentences to that text, such as "Your spot's name and description are shown as you typed them, so leave out landmarks." This is the cheapest part of I-332 and needs no new page.
- Value: medium  ·  Effort: S
- Risks: the wording must match the privacy policy. Touches schema: no. iOS: the web form in the shell.

## I-341: On a narrow phone the two logbook buttons touch when they wrap
- Kind: health
- Source: visual-reviewer (S2F-250)
- Status: shipped with S2F-250 (ceb2e691)
- Problem: with both the season and "Your baits" links showing, at 360 and 320 px wide the buttons wrap onto two lines with no gap, so the pills touch. At 390 px they sit side by side.
- Evidence: S2F-250 `## Visual`, 2027-01-01.
- Proposal: `d-flex flex-wrap gap-2` on that paragraph in `app/views/catches/index.html.erb` (untested), no new CSS. Do it before `my_baits` goes past admins.
- Value: low  ·  Effort: S
- Risks: none. Touches schema: no. iOS: no.

## I-321: One-tap Mark Spot names the spot with the wrong time, and often the wrong day
- Kind: health
- Source: maintainer (weekly mutation run, 2027-01-02)
- Status: new
- Problem: a spot marked with one tap is named after the time in UTC, not the angler's time. Marked at 8:14 PM on June 16 in New York, it is called "Quick Spot Jun 17 12 14 AM".
- Why anglers would use it: the name is the only clue to which spot this was until they rename it, and evening marks carry tomorrow's date.
- Evidence: reproduced against `POST /spots/quick` with the clock set. `SpotsController#default_quick_name` uses `Time.current` and no time zone is configured.
- Proposal: the phone sends its time zone with the location, as the catch form already does (`CatchTime`), and the name uses it, with a request spec for an evening mark. Then add `app/controllers/spots_controller.rb` to `config/mutation.yml`; the seven mistakes that make no difference, with their reasons, are in the pull request of that run. Small and nearby: `catch_ids` holding an object instead of an id answers 500 after the spot is saved (`selected_catch_ids`); only a hand-built request can send that.
- Value: medium  ·  Effort: S
- Risks: none. Touches schema: no. iOS: the same web button in the shell.

## I-342: The "Trophy Case" hint on the catch form breaks into three narrow columns
- Kind: health
- Source: qa and visual-reviewer (S2F-251)
- Status: new
- Problem: on the catch form the "Trophy Case" hint is laid out as three columns, on phones and on desktop, so the sentence is hard to read.
- Evidence: seen by hand on main 9bdea374, 2027-01-02; S2F-251 `## QA` and `## Visual`.
- Proposal: make the hint one block of text with existing classes, and check it at 390 px.
- Value: low  ·  Effort: S
- Risks: none. Touches schema: no. iOS: no.

## I-343: The rollback check boots an older release than the one production runs
- Kind: health
- Source: migration-guard (S2F-251)
- Status: new
- Problem: `db/rollback_safety.yml` names release 3155ec72 with schema 20261228090000, while production runs 9bdea374 with schema 20261231100000. The "Old release on the new schema" check so proves less than it says. `DEPLOYED_SHA` in `bin/ci-upgrade-path` may be behind too (not checked).
- Evidence: S2F-251 `## Migrations`, `bin/release-watch current`, 2027-01-02.
- Proposal: move the values to the live release now, and have something remind us or do it after each release with a migration. Overlaps I-206.
- Value: medium  ·  Effort: S
- Risks: touches release safety files; check first whether they count as the loop's own gates. Touches schema: no. iOS: no.
