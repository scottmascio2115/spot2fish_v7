---
id: S2F-023
title: The app can count the public catches and spots a returning angler's real crew logged while they were away (no UI yet)
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-008             # the work/ideas.md entry this came from
branch: card/S2F-023-welcome-back-crew-counts
depends_on: [S2F-020]   # adds methods to WelcomeBack and uses its #since
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # invisible: nothing calls the counts until S2F-021
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-020]     # both edit app/services/welcome_back.rb and spec/services/welcome_back_spec.rb (sequential via depends_on)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [feed, spot-privacy, test, check]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: auto_merge/low    # last bin/risk-score verdict/tier, set by the risk scorer
pr: 268
---

## Why
Idea I-008 (Scott, win-back plan, 2026-12-12): the welcome-back card (S2F-021) tells a returning angler what their
crew logged while they were away. This card adds those two counts to `WelcomeBack` (S2F-020), with no caller.
Split from S2F-020 at gate 1. The crew must be real anglers only: every new angler auto-follows the house
personas (`FollowGraph#follow_official_accounts`), so counting their seeded content would show "your crew logged
..." for activity no real person did, which the strategy's never-list forbids.

## Acceptance criteria

1. Given a viewer who follows anglers A and B, `#crew_catch_count` counts only A's and B's catches that are public
   (`shared_publicly`), not under review, and logged after `#since`; private catches, the viewer's own catches,
   catches by anglers the viewer doesn't follow, and catches logged before `#since` are not counted.
   Verify: spec/services/welcome_back_spec.rb "counts only public, unreported crew catches logged since the viewer was last active"
2. `#crew_spot_count` counts distinct spots that a followed angler saved after `#since` (`user_spots.created_at`)
   and that are `public_spot`, not under review and not soft-deleted; private and shared spots, and spots saved
   before `#since`, are not counted; a spot saved by two crew members counts once.
   Verify: spec/services/welcome_back_spec.rb "counts only public, listed crew spots saved since the viewer was last active"
3. Given a viewer who follows an official account (`official: true`, as every new angler does on sign-up) that
   logged public catches and saved public spots after `#since`, neither count includes them; a viewer who
   follows only official accounts gets 0 and 0.
   Verify: spec/services/welcome_back_spec.rb "leaves official house accounts out of the crew"
4. Content from an angler the viewer blocked, or who blocked the viewer, is in neither count, even if a follow
   row still exists.
   Verify: spec/services/welcome_back_spec.rb "leaves blocked anglers out of both counts"
5. `#eligible?`, `#crew_catch_count` and `#crew_spot_count` together run a fixed number of queries (at most 6),
   the same with 2 or 20 followed anglers.
   Verify: spec/services/welcome_back_spec.rb "runs a constant number of queries regardless of crew size"

## Design decisions

- Add to `app/services/welcome_back.rb`: public `crew_catch_count`, `crew_spot_count`; private `crew_ids`.
- **Crew** = `user.following.where(official: false).ids - user.blocked_either_way_ids` (computed once, memoized).
  Official accounts are excluded whatever their content, the founder included (same rule as S2F-002's
  `winback_anglers`). Empty crew means both counts are 0 without querying content tables.
- Window for both counts: strictly after `since`, up to and including `now`.
- `crew_catch_count` = `Catch.where(user_id: crew_ids).shared_publicly.not_under_review
  .where('catches.created_at > ? AND catches.created_at <= ?', since, now).count`.
- `crew_spot_count` = `Spot.public_spots.not_under_review.where(deleted_at: nil).joins(:user_spots)
  .where(user_spots: { user_id: crew_ids }).where('user_spots.created_at > ? AND user_spots.created_at <= ?', since, now)
  .distinct.count(:id)`.
- Memoize both counts; the service never loads content records, only counts. It never reads or returns
  coordinates, spot names, catch details or angler names.

## Out of scope
- Any UI, controller wiring or flag check: S2F-021.
- Changes to `WelcomeBack#eligible?`, `#since`, `#mark_seen!` or the schema (S2F-020).
- Changing who new anglers auto-follow on sign-up.
- Counting comments, likes or posts; catches and spots only.

## Notes for the developer
- Files: `app/services/welcome_back.rb`, `spec/services/welcome_back_spec.rb` (both mapped to `feed` by S2F-020).
- Invariants: spot privacy (counts only; `public_spot` + `not_under_review` + not soft-deleted, which is
  `publicly_listed` minus the smoke-owner filter); blocks either way (`Blocking#blocked_either_way_ids`);
  N+1 (aggregates only; assert query count with the helper used in existing query-growth specs).
- Use `travel_to` and explicit `created_at` on catches/user_spots in specs; FactoryBot traits for public catches,
  public spots and official users already exist in `spec/factories` (check before adding one).

## Log
- 2026-12-12 refiner: created (split from S2F-020 per judge fix 1; official-account exclusion per judge fix 2)
- 2026-12-12 judge: approve (round 2, new card from the S2F-020 split). 5 criteria with specs; official accounts and blocks either way left out of the crew; counts only from public, not-under-review items.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/268 (head 4423900)
- bin/verify: not run as a whole (2026-12-13). Chrome cannot start in this environment, so I ran each part by hand and all are green: non-system RSpec (4165 examples, 0 failures, 62 pending), bin/rubocop, bin/lint, brakeman (0 warnings), yarn test (292), bin/app-map --check, bin/tests-accompany-code, bin/changed-lines-coverage --only ruby (11/11 lines, 4/4 branches). System specs are left to CI. welcome_back_spec also passes with SPEC_CLOCK=utc-midnight and SPEC_CLOCK=2030-02-28T23:59:00Z, and every record in it is created under travel_to(now).
- Files: app/services/welcome_back.rb, spec/services/welcome_back_spec.rb, docs/app_map.yml (feed notes).
- For the reviewer:
  - The query budget is following ids (1) + blocked_either_way_ids (2) + since (1) + 2 counts = 6. An empty crew returns 0 before touching catches or spots, and the official-accounts spec asserts that no catches/spots SQL is sent.
  - The crew specs build the service from `User.find` rather than `reload`, because `Blocking#blocked_user_ids` stays memoized on the instance across `reload`. S2F-021 should build WelcomeBack from current_user once per request, which is fine.
  - In the blocks spec, `Block.insert_all!` skips `sever_followships`, so the follow rows survive (this is the case criterion 4 describes).
  - I also mutated each guard by hand (11 mutants: not_under_review x2, official, blocks, distinct, both window edges, deleted_at, public_spots, shared_publicly, the empty-crew guard). Every one was killed. welcome_back.rb is not in config/mutation.yml.
- CI gate on 4423900: **red**. The only failing workflow is Playwright e2e (156 passed, 1 failed): `e2e/journeys.spec.ts:123` "spots: private stays private, public is fuzzed for everyone else, delete" [journeys-desktop]. It timed out at line 198 waiting for `#spot_visibility` (md-outlined-select) to read `public_spot`; it still read `private_spot`. This PR changes no view, JS or controller, only a service with no caller and its spec, and Playwright is green on main at 9533772. So this looks like a timing flake in the select menu, not I-012. My attempt to re-run the job was refused (403, the integration lacks permission), so someone with Actions rights needs to re-run it.
- 2026-12-13 privacy fix (head 92e0e96): `crew_spot_count` now starts from `Spot.publicly_listed` (adds `not_smoke_owned`), per the privacy-auditor LOW; this deliberately goes past the design decision's "publicly_listed minus the smoke-owner filter". New spec "leaves spots owned by smoke-test accounts out of the spot count" (a smoke crew member's spot, and a real crew member's save of a smoke-owned spot): failed first, now passes. The smoke filter is a subquery inside the same COUNT, so the query-count spec is unchanged (<= 6, same for 2 and 20). `crew_catch_count` is unchanged because no criterion asks to filter smoke accounts. Green: welcome_back_spec under default, utc-midnight, month-end, year-end and leap-day clocks; non-system bin/rspec (4172 examples, 0 failures, 62 pending); bin/rubocop on the changed files; bin/app-map --check (feed notes updated); bin/tests-accompany-code; changed-lines coverage 11/11 lines, 4/4 branches. Full bin/verify not run; CI gate covers system specs.

## Review
History: round 1, 2026-12-13, 4423900: changes (1 finding: red CI gate, Playwright e2e flake; no code findings). Round 2 (this one), 2026-12-13, f7c37b8, after the main catch-up.

Verdict: approve

Diff identity: same. old base 9533772, old head 4423900, new main b0ac961, new head f7c37b8 (merge-base of b0ac961 and f7c37b8 is b0ac961). `git diff 9533772 4423900` and `git diff b0ac961 f7c37b8` are identical once `index` lines are removed. The diff is still app/services/welcome_back.rb, spec/services/welcome_back_spec.rb and docs/app_map.yml, so the round-1 code review still applies.

docs/app_map.yml auto-merge: both sides are kept. `git diff 4423900 f7c37b8 -- docs/app_map.yml` is exactly main's change since 9533772 (admin-dashboard summary "Active & lapsed anglers" sentence, and the win-back notes on `_winback` and "Recent sign-ins"). The welcome-back crew_catch_count / crew_spot_count note from this branch is still at f7c37b8:docs/app_map.yml:253.

CI: `CI gate` on f7c37b8 is completed/success. Every check run on that sha succeeded, including Playwright e2e and RSpec (system). This resolves round-1 finding 1.

Findings: none.

Optional (carried from round 1):
- `crew_ids` does not exclude `smoke_test` accounts (`User.real`). This follows the card's definition; S2F-021 could consider it.
- In the spec, the viewer's-own-catch line uses `at: 41.days.ago`, which is outside the window. A catch inside the window would make that line test something.

Review-only principles: 1 ok; 2 n/a; 3 ok; 4 n/a; 5 n/a; 6 ok; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a; 12 ok (merge commit message is git's default; no personal details).

### Round 3, 2026-12-13, delta f7c37b8..92e0e96 (QA f274126 + privacy fix 92e0e96)

Verdict: approve

- Delta: app/services/welcome_back.rb (`crew_spot_count` now starts from `Spot.publicly_listed`; class comment updated), docs/app_map.yml (feed note now says `Spot.publicly_listed`), spec/services/welcome_back_spec.rb (2 new examples). Nothing else changed.
- Departure from the design note: this is the right call. The card's note described `publicly_listed` minus `not_smoke_owned` as the spot-privacy baseline, but spot-privacy rule 2 and engineering principle 2 say code feeding a user-facing surface starts from `Spot.publicly_listed`. Adding `not_smoke_owned` only narrows the count. Criterion 2's spec still passes, and the card gives no reason to count smoke-owned spots. No criterion is loosened. `Spot.publicly_listed` (app/models/spot.rb:71) is exactly the old chain plus `not_smoke_owned`, a `where.not(id: subquery)`, so the count is still one query and criterion 5's spec (<= 6, the same for 2 and 20) is unchanged.
- New spec "leaves spots owned by smoke-test accounts out of the spot count" (welcome_back_spec.rb:252): fails without the change. With the old chain it counts 3 (a's spot, the smoke crew member's save, and a's save of the smoke-owned spot) instead of 1. No stubs.
- QA spec "counts crew items again once an admin dismisses their report" (welcome_back_spec.rb:295): asserts [1, 1]. It would fail if `not_under_review` hid anything ever reported. Test-only, in scope.
- CI: `CI gate` on 92e0e96 is completed/success. All 29 check runs succeeded, including RSpec (system), Playwright e2e and the mutants.

Findings: none.

Optional: `crew_catch_count` still counts catches by `smoke_test` crew members, and `crew_ids` does not use `User.real`. This is consistent with the card. S2F-021 should decide on it before the counts are shown.

Review-only principles: 1 ok; 2 ok (now starts from Spot.publicly_listed); 3 n/a; 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a; 12 ok.

## Conflicts
History: 2026-12-13 catch-up with main b0ac961 (PR 262): no conflicts, not clean (app_map.yml), CI gate green on f7c37b8. 2026-12-13 catch-up with main aff2044 (S2F-030 photo moderation Azure 400, mailer unsubscribe headers, e2e journeys): no conflicts, not clean (app_map.yml), CI gate green on 09cee66. 2026-12-13 catch-up with main 768f61e (#279, S2F-038 rescreen abandoned photos): no conflicts.

- Files: none conflicted. `docs/app_map.yml` changed on both sides in different hunks, and git merged them automatically. Main (#279) added the photo-moderation sweep entries (`spec/support/content_safety_stub.rb`, the sweep spec). This branch updated the welcome-back notes (crew_catch_count / crew_spot_count). The merged file keeps both, and `bin/app-map --check` is OK.
- Old base aff2044, old head 09cee66, new main 768f61e, new head 02a1075 (merge commit with the session trailer).
- Card diff identity: `git diff aff2044 09cee66` equals `git diff 768f61e 02a1075` apart from `index` lines (checked with diff).
- Verification (cloud session, run by hand; not bin/verify): non-system RSpec 4253 examples, 0 failures (63 pending), which includes spec/services/welcome_back_spec.rb. `bin/rubocop`: 696 files, no offenses. `bin/app-map --check`: OK. Not run locally: system specs, bin/lint, brakeman, yarn test. CI covers those.
- CI gate on 02a1075: success.
- Catch-up: not clean. old base aff2044, old head 09cee66, new main 768f61e, new head 02a1075. Reason: main changed `docs/app_map.yml` after the old base, and that file is also in the card's diff. The other two conditions hold (no conflicts; card diff identical).
- Verdict: resolved

## QA
History: round 1, 2026-12-13, f7c37b8 -> f274126 (QA pushed one test-only commit): pass. Round 2, 2026-12-13, 92e0e96 (privacy fix re-check of criteria 2 and 5, no push): pass.

Before reading the code I wrote down how to prove each criterion. Then I checked that the named example passes, that it fails when its guard is mutated by hand (in the working tree only, reverted after each run), and that it passes under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day and 2031-01-01, under TZ Pacific/Kiritimati and America/Adak, and over 5 seeds (`bin/flake-detect`). Every record is created inside `travel_to(now)` with explicit `created_at`. There is no flag, no UI and no iOS, so there was no app run, screenshot or flag-off check (the counts have no caller until S2F-021).

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | crew catch count: only public, unreported crew catches in (since, now] | pass | "counts only public, unreported crew catches logged since the viewer was last active". Killed mutants: drop `not_under_review`, drop `shared_publicly`, `>`->`>=`, `<=`->`<`, drop the upper bound. The "viewer's own catches" mutant is equivalent: `since` is the viewer's latest catch or save `created_at` and `Follow#not_self` forbids a self-follow, so an own catch can never fall inside the window |
| 2 | crew spot count: distinct public, listed spots saved in (since, now] | pass | "counts only public, listed crew spots saved since the viewer was last active". Killed mutants: drop `distinct`, drop `deleted_at`, drop `public_spots`, drop `not_under_review`, both window edges, `user_spots.created_at`->`spots.created_at` |
| 3 | official accounts are left out; following only official accounts gives 0/0 | pass | "leaves official house accounts out of the crew" (house account and founder; asserts no catches/spots SQL is sent for an empty crew). Killed mutants: drop `where(official: false)`, drop either empty-crew guard |
| 4 | blocks either way are excluded while follow rows survive | pass | "leaves blocked anglers out of both counts". Killed mutants: drop the block subtraction, `blocked_either_way_ids`->`blocked_user_ids` (one direction) |
| 5 | at most 6 queries, the same for 2 and 20 followees | pass | "runs a constant number of queries regardless of crew size". Killed mutants: remove `crew_ids` memo, remove count memo |
| + | QA addition: an item whose report was dismissed counts again | pass | "counts crew items again once an admin dismisses their report" (commit f274126). It fails if `not_under_review` treats any report, not just a pending one, as under review |

Gates (cloud session; system specs and Playwright not run here, `CI gate` is the proof for them): `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` 4171 examples, 0 failures, 62 pending; `bin/rubocop` clean; `bin/lint` exit 0; `bundle exec brakeman` 0 warnings; `yarn test` 292 passed; `bin/app-map --check` OK; `bin/tests-accompany-code` ok; `bin/changed-lines-coverage --only ruby` 11/11 lines, 4/4 branches; `bin/test-hygiene` clean. welcome_back.rb is not in config/mutation.yml. `CI gate` on f7c37b8: success. It was still running on f274126 at hand-off.

Notes (not blocking): crew_ids does not exclude `smoke_test` accounts, as the reviewer also noted. S2F-021 should decide whether to add `User.real`.

Verdict: pass

### Round 2, 2026-12-13, head 92e0e96 (delta f274126..92e0e96: crew_spot_count starts from Spot.publicly_listed, plus the smoke-owned example)

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 2 | crew spot count: distinct public, listed spots saved in (since, now] | pass | "counts only public, listed crew spots saved since the viewer was last active" passes. Hand mutants on `Spot.publicly_listed` (reverted after each run): old chain without `not_smoke_owned` -> only the new "leaves spots owned by smoke-test accounts out of the spot count" (:252) fails, so the new guard is held by the new example; `Spot.public_spots` alone and `Spot.all` -> :229, :252, :295 fail; `public_spots.not_under_review.not_smoke_owned` (drop deleted_at) -> :229 fails; drop `distinct` -> :229 fails. Every mutant killed |
| 5 | at most 6 queries, the same for 2 and 20 followees | pass | "runs a constant number of queries regardless of crew size" passes (2 and 20 crew, <= 6, equal). The spot count stays one statement: the smoke filter is a `NOT IN (SELECT ... users.smoke_test ...)` subquery inside `SELECT COUNT(DISTINCT spots.id)` (checked with a sql.active_record subscriber in test env: 1 query) |

Clocks: spec/services/welcome_back_spec.rb 19 examples, 0 failures under default, SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. CI gate on 92e0e96: completed/success. Criteria 1, 3 and 4 are untouched by the delta (crew_catch_count and crew_ids are unchanged) and still pass in the same runs. Full bin/verify not rerun (one-line service change; the non-system suite and gates ran in round 1 and in Dev at 92e0e96; CI gate green). Note, not blocking: `not_smoke_owned` excludes any spot that a smoke account has saved, not only the ones it owns; this is Spot model behaviour, not new in this card.

Verdict: pass

## Risk
History: round 1, 2026-12-13, f274126: auto_merge/low. Round 2, 92e0e96 (privacy fix: Spot.publicly_listed): auto_merge/low. Round 3, 09cee66 (catch-up merge with main aff2044): auto_merge/low.

Verdict: auto_merge
- Round 3 head 09cee66: catch-up merge, no conflicts. Diff identity verified: `git diff b0ac961 92e0e96` equals `git diff aff2044 09cee66` ignoring index/@@ lines (263 lines, identical). Re-scored against origin/main 768f61e: auto_merge, tier low, 6 points, 3 files, 232 lines, coverage 100.0% (11/11), exit 0. CI gate on 09cee66: success. Specs not re-run (diff identical to the round 2 run). No raise.
- Head scored in round 2: 92e0e96 (privacy fix in welcome_back.rb + spec + app_map note). Tier low, 6 structural points (size only), 3 files, 232 lines. bin/risk-score exit 0.
- Changed-line coverage 100.0% (11/11) vs 80% needed for the tier (`yarn test:coverage` run first). Specs from round 1 not re-run in full by this re-score.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, Chrome cannot start): 4171 examples, 0 failures, 62 pending (Azurite-only). System specs rely on `CI gate`.
- CI gate on 92e0e96: green (per orchestrator).
- Hard stops: none. No schema, no ios/, no flag, no workflow or gate files.
- Sanity check: counts only, no coordinates or names returned, no caller until S2F-021, spot privacy filters (public_spots, not_under_review, deleted_at) present. No raise. Round 2: the privacy fix switches to Spot.publicly_listed, which closes the Privacy LOW.
- Gaps: 0. (Non-blocking, for S2F-021: crew_ids does not exclude smoke_test accounts.)

## Privacy
- 2026-12-13 privacy-auditor at f274126: no leak (integers only). 1 LOW, fix before merge: `crew_spot_count` (app/services/welcome_back.rb ~63) hand-rolls `Spot.public_spots.not_under_review.where(deleted_at: nil)`; spot-privacy rule 2 says start from `Spot.publicly_listed` (also applies `not_smoke_owned`). Use `Spot.publicly_listed` and add a smoke-owned spot example. Re-audit the view that renders these counts (S2F-021).

## Release
- 2026-12-13 releaser: merged PR 268 (squash, pinned to 02a1075) as f989d76db8c6bc6b7fea3f6ee732179542e3c02a. Rollback target v142 (768f61e347165e9d8a07f039cf67f28542fc9a6b). Re-verified: QA pass, Risk auto_merge, hard_stops empty (bin/risk-score on 02a1075), CI gate success, mergeable and up to date with main, slot free (v142 current = origin/main). Deploy and watch belong to the release-watcher.

## Release
- Status: released
- Merge sha: f989d76db8c6bc6b7fea3f6ee732179542e3c02a (PR 268)
- Heroku release: v143 (live 2026-12-13T16:48:38Z), previous v142 (768f61e)
- Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49136441754 (success)
- Sentry watch: healthy, 30 min, 16 checks. monitor.yml: latest runs green after release.
- Flag: none. Nothing undone.
