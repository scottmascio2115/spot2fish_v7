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
- Status: needs-scott (judge 2026-12-14: bin/untrusted-scan listed it, and the fix edits bin/ci-queue-in-puma, a gate_integrity path)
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
- Status: new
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
- Status: new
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
- Status: new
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
- Status: new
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
- Status: needs-scott (judge 2026-12-16: the idea names its fix gate_integrity (flake-detect gate script and spec), so Scott merges or reclassifies; score 3.7, a strong pick if he does)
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
- Status: needs-scott (judge 2026-12-16: the fix edits docs/agent_workflow.md, a gate_integrity path, and the --limit question is his call)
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
