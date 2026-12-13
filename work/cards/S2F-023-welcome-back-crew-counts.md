---
id: S2F-023
title: The app can count the public catches and spots a returning angler's real crew logged while they were away (no UI yet)
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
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

## Review
History: round 1 (this one), 2026-12-13, reviewed 4423900.

Verdict: changes

The diff itself (app/services/welcome_back.rb, spec/services/welcome_back_spec.rb, docs/app_map.yml) meets all five criteria and has no code findings. The one blocking item is CI.

1. CI gate on 4423900 is red (check 8). The only failing workflow is `Playwright e2e` (e2e/journeys.spec.ts:123, `#spot_visibility` md-outlined-select stays at `private_spot`). This diff touches no view, JS or controller, so the failure is very likely the select-timing flake that PR 262 (S2F-004) fixes with `chooseOption`. PR 262 is still open, though, and a red gate is never a pass. Done looks like this: once 262 lands, merge main into this branch and get a green `CI gate` on the new head sha. No code change is needed. If the gate is green on the new head with no other diff changes, this becomes approve without another code review.

Checked and ok:
- AC1-5: every criterion has its named spec, and each spec fails without the change (the methods do not exist on main). The window edges (`> since`, `<= now`), private, under review, stranger, own and after-now cases are all covered. Distinct spots, shared, soft-deleted and saved-before-since are covered. Official and founder accounts are covered, and an empty crew sends no SQL to catches or spots. Blocks in both directions are covered with follow rows still present (`insert_all!` bypasses `sever_followships`). Queries are counted as at most 6 and the same at 2 and 20 crew, with memoized repeat calls.
- The code matches the card's design decisions exactly. Crew ids are memoized, it returns counts only, and it reads no coordinates or names.
- app_map feed notes are updated. There are no new files.
- Scope: only the three files named.

Optional:
- A crew member who is a smoke-test account (`smoke_test: true`, not official) would count. The card's crew definition does not exclude them, and `AnglerActivity.anglers` uses `User.real`. S2F-021 could consider `User.real` in `crew_ids` for consistency.
- `public_catch(viewer, at: 41.days.ago)` does not really test "the viewer's own": the viewer can never be in `crew_ids`, and 41 days ago is outside the window anyway. A catch inside the window would make that line meaningful.

Review-only principles: 1 ok (counts only, no coordinates/bbox/distance); 2 n/a (no signed-out surface, no caller); 3 ok (no disables added); 4 n/a (no AzureService); 5 n/a (no forms); 6 ok (window uses the injected `now`, not wall clock; not feed pagination); 7 n/a (not admin); 8 n/a (no backfill/migration); 9 ok (all five specs fail without the change, nothing under test is stubbed); 10 ok (blocks either way excluded; under-review content excluded via `not_under_review`); 11 n/a (no UI); 12 ok (no personal details in commit, PR text, comments or logs).

## Conflicts
History: 2026-12-13 catch-up with main b0ac961 (PR 262 chooseOption fix and lapsed-anglers admin section): no conflicts.

- Files: none conflicted. `docs/app_map.yml` changed on both sides, but in different hunks that git auto-merged. Main updated the admin-dashboard summary and win-back notes (`_winback` partial, "Recent sign-ins"). This branch updated the welcome-back notes (crew_catch_count / crew_spot_count). The merged file keeps both, and `bin/app-map --check` is OK.
- Old base 9533772, old head 4423900, new main b0ac961, new head f7c37b8 (merge commit; message is git's default "Merge remote-tracking branch 'origin/main' into ...", pushed without the session trailer, not amended because the branch is pushed).
- Card diff identity: `git diff 9533772 4423900` equals `git diff b0ac961 f7c37b8` apart from `index` lines (verified with diff).
- Verification (cloud session; Chrome 158 vs chromedriver 147, so system specs cannot start locally): the bin/verify run had 4451 examples. 281 failed, all `spec/system` browser startup failures. Every non-system example passed, including spec/services/welcome_back_spec.rb and spec/requests/admin_spec.rb (57 examples, 0 failures). bin/rubocop, bin/lint (incl. migration guard), brakeman (0 warnings), yarn test and bin/app-map --check were run by hand: all green. System specs left to CI.
- CI gate on f7c37b8: success (incl. RSpec (system) and Playwright e2e).
- Catch-up: not clean. old base 9533772, old head 4423900, new main b0ac961, new head f7c37b8. Reason: `docs/app_map.yml` was changed by main since the old base and is also in the card's diff. The other two conditions hold (no conflicts; card diff identical).
- Verdict: resolved
