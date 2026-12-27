---
id: S2F-128
title: Unit specs for ReportQueuePreload, AnglerStats, HomeHelper and the starter-feed helpers
status: released 
idea: I-091
branch: card/S2F-128-preloads-constraints-starter-feed-specs
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-123, S2F-126, S2F-127, S2F-132, S2F-135]   # judge 2026-12-21: docs/app_map.yml; S2F-135 split from this card
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, admin, starter-feed]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low
pr: 378
---

## Why
I-091 lists the remaining code that no spec names:
- `ReportQueuePreload`, the admin mod queue's batch loader. A wrong author or suspended flag in it misleads the
  moderator.
- `AnglerStats`, the counts on angler cards. A private catch or spot counted here leaks that it exists.
- `HomeHelper`.
- `StarterFeed::AvatarFetcher`, `SpotSeeder` and `VideoResults`.

All of these are reached only through request or rake specs, so a regression in one shows up as
something that looks slightly wrong, not as a named failure. This card adds tests only and pins how the code
behaves today. `DbIntegrity::SafeConstraints`, also on I-091's list, is its own card (S2F-135).

## Acceptance criteria
This code has no UI of its own, so only the unit level applies. The request specs that cover it already exist:
`spec/requests/admin_reports_query_growth_spec.rb`, `spec/requests/discover_spec.rb`,
`spec/system/anglers_directory_spec.rb`, `spec/lib/starter_feed/backfill_spec.rb`.

1. ReportQueuePreload names authors, preloads in a constant number of queries, and agrees on suspension:
   - Author: given reports on a Post, a Comment, a Catch, a Trophy, a SpotReport and a Spot with two owners,
     `author_of` returns the record's `user` for the single-author types, and the lowest-id owner for the Spot. A
     report whose reportable was deleted is skipped without an error.
   - Preloads: after `new(reports)`, reading every report's reporter, every authored record's `user`, the Catch's
     and the Trophy's `fish`, and the Trophy's `catch` runs no further SQL queries. Count them with
     `ActiveSupport::Notifications` on `sql.active_record`, ignoring `SCHEMA` and `TRANSACTION` names. Building the
     preload takes the same number of queries for 1 report and for 6 reports of mixed types.
   - Suspension: `suspended?(user)` is true exactly when `user.posting_suspended?` is true. Check one author at
     `User::POSTING_SUSPENSION_THRESHOLD` pending reported items, one at the threshold minus one, and one with no
     reports.
   Verify: unit: `spec/services/report_queue_preload_spec.rb` "author_of names each reportable's author and a spot's first owner" · "preloads authors, reporters, fish and trophy catches in a constant number of queries" · "suspended? agrees with User#posting_suspended? at and below the threshold"
2. AnglerStats: `AnglerStats.for(users)` returns `{ followers:, following:, public_spots:, public_catches: }`, each
   a hash keyed by user id. It counts only public spots and public catches: a private spot, a private catch and a
   spot shared with the user (but not owned by them) are not counted. A user with nothing has no key, so callers
   read a missing key as 0. Users outside the list are never counted. An empty list returns four empty hashes.
   Verify: unit: `spec/services/angler_stats_spec.rb` "counts followers, following and only public spots and catches per user"
3. HomeHelper: `landing_stats` returns what `LandingStats.fetch` returns, and calls it once per helper instance
   however many times it is read.
   Verify: unit: `spec/helpers/home_helper_spec.rb` "landing_stats fetches once per render"
4. StarterFeed::AvatarFetcher: `seed_for` gives the part of the email before the `@`. `attach_to` attaches the
   committed PNG with `skip_photo_moderation` set, and does nothing if the user already has an avatar or no file
   exists. `run` keeps an existing file unless `force: true`. On a non-2xx response from the avatar host it skips
   that persona and writes no file. All HTTP is stubbed with WebMock, and files go to a temp dir via `stub_const`
   of `AVATARS_DIR`.
   Verify: unit: `spec/lib/starter_feed/avatar_fetcher_spec.rb` "seeds from the email, attaches only when missing, keeps files unless forced, skips failed downloads"
5. StarterFeed::SpotSeeder: `run` creates one public, verified spot per row of `db/data/starter_feed/spots.yml`,
   owned by the persona named in `owner_email` (or the first account if that persona is not found). A second run
   creates no new spots or `user_spots` rows. `created_at` comes out the same on both runs, because it is drawn
   from `Random.new(1_000 + index)`.
   Verify: unit: `spec/lib/starter_feed/spot_seeder_spec.rb` "seeds public verified spots idempotently with deterministic timestamps"
6. StarterFeed::VideoResults: in a test class that includes the module and records `log` calls, a snippet whose
   title or description reads like fishing gives a `url`/`title`/`channel`/`link_image_url` hash, with nil values
   dropped. An off-topic snippet gives nil and logs "Dropped off-topic result". A blank video id gives nil.
   Verify: unit: `spec/lib/starter_feed/video_results_spec.rb` "keeps fishing snippets, drops off-topic ones and blank ids"

## Design decisions
- Tests only. Do not change any file under `app/`, `lib/` or `db/`. Write no example for `DbIntegrity::SafeConstraints` (S2F-135). If an example shows a bug, do not assert the
  wrong behaviour and do not fix it. Record it under `## Dev` in this card as a finding.
- ReportQueuePreload spec: build `Report` rows with the `:report` factory, setting `reportable:` to each type.
  Count queries with a small local subscriber; do not add a gem. Build the suspension cases with pending reports,
  following `AdminMetrics#suspended_users`.
- StarterFeed specs read the real committed `spots.yml` and `accounts.yml` (do not stub them), so they also check
  that the data loads. Create the persona users the seeder needs with the `:official` user factory trait, using the
  emails in `accounts.yml`.
- AvatarFetcher's real host is `StarterFeed::AvatarFetcher::BASE_URL`. Stub it with WebMock through that constant;
  do not write the URL into the spec.
- New spec files and their features in `docs/app_map.yml`:
  - `spec/services/report_queue_preload_spec.rb` goes in `moderation`.
  - `spec/services/angler_stats_spec.rb` goes in `discover`.
  - `spec/helpers/home_helper_spec.rb` goes in `public_seo`.
  - The three starter-feed specs are already covered by `spec/lib/starter_feed/**`.
- No coverage-floor change. None of these files is in a critical area as the test skill defines it.

## Out of scope
- Any change to the classes under test or the starter-feed data files.
- `DbIntegrity::SafeConstraints` and its scratch-schema spec (S2F-135).
- Running `rake starter_feed:fetch_avatars` or any real network call.
- `spec/coverage/floor.rb`, `config/mutation.yml`, `.github/`, `bin/verify`, gate scripts, `.claude/`.

## Notes for the developer
- Code: `app/services/report_queue_preload.rb` (caller `Admin::ReportsController#index`, read by
  `ReportsHelper`), `app/services/angler_stats.rb` (callers `DiscoverController`, `ProfilesController`),
  `app/helpers/home_helper.rb` + `app/services/landing_stats.rb`,
  `lib/starter_feed/{avatar_fetcher,spot_seeder,video_results}.rb` (VideoResults is mixed into
  `lib/starter_feed/youtube_fetcher.rb`).
- Invariants:
  - Spot privacy. AnglerStats must never count a private spot or catch, and no spec output may include
    coordinates.
  - Starter-feed determinism: the seeded timestamps are fixed per row index.
- QA step before handing over (moved here from the criteria by the judge): all new files pass `bin/spec-for` and
  `bin/flake-detect rspec --runs 5 -- <new files>`, and need no prosopite allowlist change.
- `LandingStats.fetch` goes through `Rails.cache`. In the helper spec, stub `LandingStats.fetch` and count the
  calls; do not depend on the test cache store.
- SpotSeeder runs inside `Spot.transaction` and `Spot` includes LocationRefresh. Seeded rows carry a city, so no
  geocode should be enqueued. You may assert that, and it is a cheap extra check.

## Log
- 2026-12-21 refiner: created from I-091 (card 3 of 3)
- 2026-12-21 judge: revise (gate 1 round 1): (1) 15 criteria, cap is 6, too much for one PR: split. This card keeps ReportQueuePreload (merge 1+2+3), AnglerStats (4), HomeHelper (11), AvatarFetcher (12), SpotSeeder (13) and VideoResults (14), with 15 moved into Notes as a QA step (6 criteria). DbIntegrity::SafeConstraints (criteria 5-10, its scratch-schema isolation, the :without_transaction rules and its app_map line) becomes its own card with its own id and overlaps [S2F-128], since it is the riskiest spec here (non-transactional, schema DDL). (2) Keep every example name as a Verify. Judge filled overlaps [S2F-123, S2F-126, S2F-127, S2F-132]. Otherwise sound: tests only, WebMock through BASE_URL, real committed starter-feed data, counts-only logs, no floor change; flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): split DbIntegrity::SafeConstraints (old criteria 5-10, its isolation rules and app_map line) into S2F-135; merged ReportQueuePreload 1+2+3; kept AnglerStats, HomeHelper, AvatarFetcher, SpotSeeder, VideoResults; moved 15 into Notes as a QA step; dropped the `migration` skill; overlaps + S2F-135. Now 6 criteria, every remaining example name kept as a Verify.
- 2026-12-21 judge: approve (gate 1 round 2): 6 observable criteria after the split (SafeConstraints moved to S2F-135); WebMock through BASE_URL, real committed starter-feed data, query counting with a local subscriber, no floor change. Title no longer mentions constraints; the branch name keeps 'constraints' and need not change. flag none, hard_stop [].

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/378 (branch `card/S2F-128-preloads-constraints-starter-feed-specs`, head aafa25a4, assignee scottmascio2115)
- Review round 1 fix (head aafa25a4, 2026-12-21): quick checks re-run and passed (`bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/rubocop` on the spec). `report_queue_preload_spec.rb` is green under every `SPEC_CLOCK` (utc-midnight, month-end, year-end, leap-day) and `bin/flake-detect rspec --runs 5` gave 3/3 on every run. CI gate on aafa25a4: **green** (the I-012 buildpacks flake did not recur).
- Quick checks passed 2026-12-21 (round 0, d2f7b5e2): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/app-map --check`, `bin/rubocop` on the new files. The new files also pass with `SPEC_CLOCK` set to utc-midnight, month-end, year-end and leap-day. `bin/flake-detect rspec --runs 5` gave 13/13 on every run, with the same result each time. No network: YouTube is not called, and DiceBear is stubbed by WebMock through `BASE_URL`. The prosopite allowlist is unchanged.
- CI gate on d2f7b5e2: **red, only because of the known flake I-012.** "Heroku buildpacks build, release and web" failed with `FAILED: before the request no job has ever been stored`. The job ran at about 03:10Z, when a recurring task fires. Every other check is green: RSpec (both legs plus the aggregate), Playwright, RuboCop, Lint, Brakeman, the runtime smoke, Storage, Tests accompany code, and Changed JS lines. I did not re-run it, per rule 9.
- Red first: does not apply as written. The card adds tests only and the code already exists, so every spec was green when first run. Instead, I injected one fault at a time into the code by hand, ran the spec, and reverted the fault. Each of these 18 faults turned the named spec red:
  - `angler_stats.rb`: removed `public_spots`, which turned "counts followers, following and only public spots..." red; removed `shared_publicly`, which turned it red too.
  - `report_queue_preload.rb`: changed `.minimum(:user_id)` to `.maximum`, which turned "author_of names..." red. Removed `attach_fish`, which turned "preloads ... constant number of queries" red. Dropped `@reports` from `authored` (so reporters are no longer preloaded), which turned "preloads..." red. Negated `suspended?`, which turned "suspended? agrees..." red.
  - `home_helper.rb`: changed `||=` to `=`, which turned "landing_stats fetches once per render" red.
  - `avatar_fetcher.rb`: removed `&& !@force`, removed the `response.success?` guard, removed `skip_photo_moderation = true`, and removed the `avatar.attached?` guard. Each one turned "seeds from the email, attaches only when missing..." red.
  - `spot_seeder.rb`: replaced the seeded `Random.new(1_000 + index)` with an unseeded `Random.new`, set `city: nil` (so a geocode job is queued), and set `verified: false`. Each turned "seeds public verified spots idempotently..." red. Removing `|| @default_owner` turned "gives a spot to the first account..." red.
  - Review round 1: `report_queue_preload.rb`, rewrote `spot_owner_ids` as one `UserSpot...minimum(:user_id)` query per spot. `bin/rspec spec/services/report_queue_preload_spec.rb` printed `Failure/Error: expect(twelve_cost).to eq(six_cost)  expected: 4  got: 5` for "preloads ... constant number of queries". Rewrote `attach_trophy_catches` as one `Catch.find_by` per trophy: same example red with the same `expected: 4 got: 5`. Both stayed green on the previous spec (d2f7b5e2), as the reviewer found.
  - `video_results.rb`: removed `.compact`, the blank-id guard, and the relevance match. Each turned "keeps fishing snippets, drops off-topic ones and blank ids" red.
- bin/e2e: not applicable (no UI; the card is unit level only).
- Files added: `spec/services/report_queue_preload_spec.rb`, `spec/services/angler_stats_spec.rb`, `spec/helpers/home_helper_spec.rb`, `spec/lib/starter_feed/{avatar_fetcher,spot_seeder,video_results}_spec.rb`. Changed: `docs/app_map.yml` (the three new top-level spec files added to moderation, discover and public_seo).
- Finding (criterion wording, not a code bug): criterion 1 says building the preload takes "the same number of queries for 1 report and for 6 reports of mixed types". That cannot hold with today's correct code. A lone Post report costs 2 queries and the 6-type mix costs 4, because Active Record runs no SQL for the empty `where(id: [])` catch, fish and spot-owner lookups. I did not assert something false. The spec pins the bound the criterion is after instead: exactly 4 queries for 6 mixed reports, the same 4 for 12 reports on twelve distinct records, and 1 to 4 for a lone report of each type. (Correction from review: the spot-owner `MIN ... WHERE 1=0` query does run; only the empty catch and fish lookups are skipped.) Reviewer: please confirm this reading.
- No code bugs found.
- Reviewer notes: queries are counted with a local `sql.active_record` subscriber that ignores `SCHEMA` and `TRANSACTION`. Reports are loaded with `includes(:reportable)` outside the measured block, as `Admin::ReportsController#index` does. The SpotSeeder spec includes `ActiveSupport::Testing::TimeHelpers`, because lib specs do not get it automatically. The AvatarFetcher spec turns WebMock on and off in its own `around` hook, following `content_safety_stub`, because the global WebMock hook only covers request and system specs. That spec never touches the committed avatar PNGs: `AVATARS_DIR` is a temp dir.

## Review
History: round 1 (d2f7b5e2): changes, 1 finding (the 12-report case reused the same six records, so it could not catch a per-record N+1). Round 2: this one.

Reviewed main 0bb0e761 .. head aafa25a4 (merge-base = main). Diff: 6 new spec files + 3 lines in `docs/app_map.yml`; no `app/`, `lib/`, `db/`, `.github/`, `script/ci/`, `bin/ci-*`, floor or mutation-config change. The 13 examples pass locally (detached worktree, own test DB).

Verdict: approve

No findings.

Round-1 finding 1 is fixed. `another_of_each_type` (spec/services/report_queue_preload_spec.rb:52-58) builds a second, distinct record of every type (a spot with its own two owners, a trophy with its own winning catch), the spec asserts the 12 reportables are distinct, and `twelve_cost == six_cost == 4`. Reviewer check: I rewrote `spot_owner_ids` as one `UserSpot...minimum(:user_id)` query per spot, and separately `attach_trophy_catches` as one `Catch.find_by` per trophy. Each turned "preloads authors, reporters, fish and trophy catches in a constant number of queries" red (`expected: 4, got: 5`). I reverted both. Both optional items are done too: the lone-report check now loops over all six types, and the comment matches what the spec builds.

CI: `CI gate` on aafa25a4 is `success`.

Checks: criteria 1-6 are implemented and asserted (criterion 1 read as a constant ceiling, as confirmed in round 1). Tests only. The app_map entries match the card. WebMock goes through `BASE_URL`, and `AVATARS_DIR` is a temp dir. No coordinates in any spec output. The prosopite allowlist is unchanged. Red first: the card is tests only, so the fault injection recorded in `## Dev` stands in for it, including the two round-2 mutants. No user-visible criterion, so no e2e test is needed. The idea's source is not triager, feedback or release, and the diff adds no new host, env var or route.

Review-only principles: 1 ok · 2 n/a · 3 ok (no disables) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (the round-1 gap is closed and both N+1 mutants go red) · 10 n/a · 11 n/a · 12 ok

### Answers to Review round 1
1. Fixed in aafa25a4. The larger case now reports on a second, distinct record of every type, built by `another_of_each_type` (a new post, comment, catch, trophy with its own winning catch, bite report, and a spot with its own two owners). It asserts the 12 reportables are distinct and that the build still costs the same 4 queries as the six-report mix. The reviewer's per-spot owner query mutant and a per-trophy catch lookup mutant each turn the example red (4 vs 5), and both are recorded under `Red first:`. The comment now describes what the spec builds.
   Optional 1, done: the one-report check now loops over a lone report of each of the six types and asserts each costs between 1 and the mix's cost.
   Optional 2, done: comment rewritten. The `## Dev` finding and the PR body now carry the correction about the spot-owner query.

## QA
History: round 1 (aafa25a4 -> 57a0ec1f, 2026-12-21): pass.

Tested in the detached worktree `/home/user/wt/qa-S2F-128`, with its own test DB `spot2fish_test_qa128`, truncated after `db:prepare` seeded it. I wrote down how I would prove each criterion before reading `app/` and `lib/`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | ReportQueuePreload: author, preloads, suspension | pass | `spec/services/report_queue_preload_spec.rb` "author_of names each reportable's author and a spot's first owner", "preloads authors, reporters, fish and trophy catches in a constant number of queries", "suspended? agrees with User#posting_suspended? at and below the threshold". The criterion's "same count for 1 and 6 reports" is read as a constant ceiling (Dev finding, confirmed in review). The spec pins 6 mixed = 12 distinct = 4 queries, and each lone type costs 1 to 4. QA added "suspended? still agrees when reports are dismissed, repeated, on other types or on a co-owned spot". It killed 3 hand mutants, each reverted: no `status: :pending` filter in `AdminMetrics#pending_post_counts`, `.count` instead of `.distinct.count`, and a reported co-owned spot counted for only its first owner. |
| 2 | AnglerStats counts only public spots and catches, per user | pass | `spec/services/angler_stats_spec.rb` "counts followers, following and only public spots and catches per user" and "returns four empty hashes for an empty list". QA added "counts a co-owned public spot once for each listed owner, and never a private co-owned one". |
| 3 | HomeHelper landing_stats fetches once per render | pass | `spec/helpers/home_helper_spec.rb` "landing_stats fetches once per render". Changing `||=` to `=` turns it red (Dev fault list). |
| 4 | AvatarFetcher: seed, attach, force, non-2xx | pass | `spec/lib/starter_feed/avatar_fetcher_spec.rb` "seeds from the email, attaches only when missing, keeps files unless forced, skips failed downloads". WebMock is used through `BASE_URL`, `AVATARS_DIR` is a temp dir, and the committed PNGs are untouched. |
| 5 | SpotSeeder: idempotent, deterministic created_at | pass | `spec/lib/starter_feed/spot_seeder_spec.rb` "seeds public verified spots idempotently with deterministic timestamps" (clock frozen, real `spots.yml`/`accounts.yml`, no geocode job), plus "gives a spot to the first account when its owner persona is missing". |
| 6 | VideoResults: keep fishing, drop off-topic and blank ids | pass | `spec/lib/starter_feed/video_results_spec.rb` "keeps fishing snippets, drops off-topic ones and blank ids" and "matches whole words only". |

- Time: all 15 examples are green under `SPEC_CLOCK` = utc-midnight, month-end, year-end and leap-day. `bin/flake-detect rspec --runs 5` over the 6 files gave 15/15 on every run, with no prosopite allowlist change.
- Flag: none. UI: none (unit-level card), so there was no app run and no screenshots. iOS: n/a. Mutation: the diff touches no file in `config/mutation.yml` (specs only).
- Observation, not a defect: `SpotSeeder#run` re-stamps `created_at` from the current `now` on every run. The offset per row is fixed, but re-running the manual backfill a day later moves every seeded spot forward a day. The spec proves "same on both runs" with the clock frozen, which matches the criterion's wording. The backfill is operator-run only (it is not in the Procfile).
- Observation: AnglerStats and the `ProfilesHelper#angler_stat` fallback both count soft-deleted and under-review public spots and public catches. They agree with each other, it is not a private-spot leak, and no criterion covers it. It could be an idea for a later card.
- Ran: `bin/verify --fast` (passed); `bin/spec-for --no-system <card files>` (531 examples, 0 failures). Plain `bin/spec-for` also ran the mapped system specs. Those failed only because Chrome cannot be downloaded in this sandbox (proxy 403 on googlechromelabs.github.io), so that is an environment issue. CI covers them.
- Pushed test-only commit 57a0ec1f (2 spec files, +48 lines). The orchestrator should re-score risk on the new head. `CI gate` on aafa25a4: success. On 57a0ec1f it was in progress when I wrote this. `Tests accompany code` and `Changed JS lines are tested` are already green there.

Verdict: pass

## Risk
History: round 1 (57a0ec1f, 2026-12-21): auto_merge/low.

Verdict: auto_merge
- Tier: low. Structural points: 12 (size only; 7 files, 478 lines). No hard stops, no flag, no schema.
- Changed-line coverage: 100.0% (0/0 executable lines; the diff is 6 spec files plus the `docs/app_map.yml` spec lists, nothing under `app/`, `lib/` or `db/`). The tier needs 80%.
- Specs: the card's 48 mapped examples (report_queue_preload, angler_stats, home_helper, spec/lib/starter_feed) pass in the detached worktree (own test DB). I did not run the full suite or system specs; `CI gate` is the full run.
- CI: `CI gate` on 57a0ec1f is `success` (completed).
- Sanity check: no new route, page, host, env var or coordinate output; AnglerStats specs assert private spots and catches are not counted. No raise.
- Gaps: none.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 378), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
