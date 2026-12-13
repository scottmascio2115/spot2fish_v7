---
id: S2F-002
title: AdminMetrics can count weekly active, lapsed (30/60/90+ days) and returning anglers (no UI yet)
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-016             # the work/ideas.md entry this came from
branch: card/S2F-002-admin-lapsed-anglers
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # invisible: nothing renders these metrics until S2F-004 (flag lapsed_anglers_admin)
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-013, S2F-020, S2F-022] # S2F-013/S2F-022 edit app/services/admin_metrics.rb + spec/services/admin_metrics_spec.rb; S2F-020 edits app/services/angler_activity.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [admin, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 2, refine: 2 }
risk: auto_merge/medium
pr: 257
---

## Why
/admin's only "active" numbers (`AdminMetrics#active_users_snapshot`, shown on /admin/engagement) come from
Devise's `last_sign_in_at`, not the strategy's definition of an active angler (logged a catch or saved a spot;
`work/strategy.md`, Q1 2027 goal "grow weekly active anglers"). Nobody can see how many anglers have gone quiet,
or whether the win-back work (I-007 email, I-008 welcome-back card) brings any of them back. Idea I-016.
This card adds the one shared definition of "active" (`AnglerActivity`) and the aggregate `AdminMetrics`
methods; S2F-004 shows them on /admin. S2F-020 and S2F-022 build on this card.

## Acceptance criteria

1. Given real anglers who logged catches or saved spots in different weeks, when `weekly_active_anglers` is
   computed, then for each of the last 12 calendar weeks (Monday start, current week included) it returns the
   number of distinct anglers with at least one catch created or spot saved that week; an angler with both a
   catch and a spot in one week counts once; weeks with no activity are 0.
   Verify: spec/services/admin_metrics_spec.rb "#weekly_active_anglers counts each angler once per week across catches and saved spots"
2. Given anglers whose most recent catch or saved spot was 10, 45, 75 and 120 days ago, and an angler who has
   never logged anything, when the lapsed counts are computed, then they read Active (under 30 days) 1,
   Quiet 30-59 days 1, Quiet 60-89 days 1, Quiet 90+ days 1; the never-active angler is in none of them.
   Verify: spec/services/admin_metrics_spec.rb "#lapsed_anglers buckets anglers by days since their last catch or saved spot"
3. Given an angler who saved a spot this week and whose previous catch or spot was more than 30 days before the
   start of this week, an angler whose first-ever activity is this week, and another angler active this week who
   was also active 10 days earlier, when the "came back" count is computed, then it is 1 for this week; the
   weekly "came back" series covers the same 12 weeks as criterion 1, using the same rule per week.
   Verify: spec/services/admin_metrics_spec.rb "#returned_anglers counts anglers active again after 30+ quiet days"
4. Smoke-test accounts (`smoke_test: true`) and official/house accounts (`official: true`, the founder included)
   never appear in any count from criteria 1 to 3, even when they have catches and saved spots; `AnglerActivity`
   events exclude them too.
   Verify: spec/services/admin_metrics_spec.rb "win-back metrics leave out smoke-test and official accounts"; spec/services/angler_activity_spec.rb "events and last_active_at_by_user cover only real, non-official anglers"
5. Computing every win-back metric costs a fixed number of queries regardless of how many anglers, catches and
   spots exist (no per-angler query).
   Verify: spec/services/admin_metrics_spec.rb "win-back metrics run a constant number of queries" (query count with 3 vs 30 anglers is equal)

## Design decisions

- **Activity event** = a row in `catches` (timestamp `catches.created_at`, when it was logged, not `caught_at`,
  which can be backdated) or a row in `user_spots` (timestamp `user_spots.created_at`, when the angler saved the
  spot; covers created and saved-from-feed spots). Soft-deleted spots (`spots.deleted_at`) still count: the save
  happened. Deleted catches/spots are gone and do not count; accepted.
- **Who counts** = `User.real.where(official: false)`. Add a private `AdminMetrics#winback_anglers` for this; do
  not change `anglers` (other metrics keep their current population).
- Put the definition in one reusable query object, `AnglerActivity` in `app/services/angler_activity.rb`,
  exposing `events` (a SQL relation/subquery: `user_id, created_at` from `catches` UNION ALL `user_spots`,
  restricted to winback anglers) and `last_active_at_by_user` (a subquery `user_id, MAX(created_at)`). I-007
  (win-back email) and I-008 (welcome-back card, S2F-020) reuse it; keep its API small and documented with a
  class comment. `AdminMetrics` owns the admin-facing methods (public, so S2F-004 can render them):
  - `weekly_active_anglers(weeks: 12)` -> `{ Date(week start) => count }`, via `group_by_week` on the events
    relation with `COUNT(DISTINCT user_id)`; weeks with no activity are 0.
  - `lapsed_anglers` -> `{ 'Active (<30 days)' => n, 'Quiet 30–59 days' => n, 'Quiet 60–89 days' => n,
    'Quiet 90+ days' => n }`, one grouped query over `last_active_at_by_user` with a SQL `CASE`. Boundaries:
    `< 30 days` active, `30..59`, `60..89`, `>= 90`, measured in whole days from `Time.zone.now`. All four keys
    are always present (0 when empty).
  - `returned_anglers(weeks: 12)` -> `{ Date(week start) => count }`: anglers with an event in week W whose
    latest event before W's start is earlier than `W.start - 30.days`. First-ever activity is not a return.
  - `winback_series` -> `[{ name: 'Active', data: weekly }, { name: 'Came back', data: returned }]` for Chartkick.
- Weeks use groupdate's default week start (the app's, Monday) and `Time.zone`, matching `week_range`.
- Every method is a fixed number of SQL aggregates; no Ruby loops over users. No caching in this card.
- No view, controller, route or flag changes in this card: nothing calls these methods until S2F-004, so
  `flag: none`.

## Out of scope
- Showing anything on /admin, the `lapsed_anglers_admin` flag and the engagement relabel: S2F-004.
- Any per-angler list, export or drill-down of who is lapsed (counts only, by design).
- Sending anything to lapsed anglers (I-007) or showing them anything (I-008).
- Indexes for these queries: S2F-003 (this card must be correct without them).
- Changing `active_users_snapshot` or any existing `AdminMetrics` method.
- Excluding seeded starter-feed spots by any rule other than their owners being official accounts.

## Notes for the developer
- Files: `app/services/admin_metrics.rb` (already `Metrics/ClassLength`-disabled; keep methods short),
  new `app/services/angler_activity.rb`, `spec/services/admin_metrics_spec.rb`, new
  `spec/services/angler_activity_spec.rb`. Add the new service and spec to the `admin` feature in
  `docs/app_map.yml` (`bin/app-map --check` fails otherwise) and mention the win-back metrics in its notes.
- Invariants: counts only, no coordinates, names or emails in any returned value (operations rule: signals carry
  counts); N+1 (prosopite: aggregate SQL only, criterion 5).
- Use `travel_to` in specs so week boundaries are deterministic; set `created_at` explicitly on catches and
  user_spots via FactoryBot. Count queries with `ActiveSupport::Notifications` `sql.active_record` (ignore
  SCHEMA/transaction names).
- Overlaps: S2F-013 and S2F-022 add methods to the same `admin_metrics.rb` and spec; S2F-020 extends
  `angler_activity.rb`. The orchestrator serializes them; this card merges first.

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: revise. Fixes:
  1. 8 criteria (cap 6): split. Keep id S2F-002 for `AnglerActivity` + the `AdminMetrics` methods (criteria 1-4, 8) so S2F-020/S2F-022 dependencies stay valid; move the dashboard section, flag-off and engagement relabel (criteria 5-7) to a new card that depends on S2F-002.
  2. Fill `overlaps`: S2F-013 and S2F-022 also edit `app/services/admin_metrics.rb`, `spec/services/admin_metrics_spec.rb` and the admin dashboard/engagement views.
- 2026-12-12 refiner: revised per judge. Fix 1: split; this card keeps `AnglerActivity` + `AdminMetrics` methods (old criteria 1-4, 8, now 1-5), now `flag: none`; dashboard section, flag-off and engagement relabel (old 5-7) moved to S2F-004. Fix 2: `overlaps` filled (S2F-013, S2F-022 on admin_metrics; S2F-020 on angler_activity).
- 2026-12-12 judge: approve (round 2). Split done (5 criteria, all with specs); overlaps filled; flag none is right since nothing renders until S2F-004.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
History: round 1 scored auto_merge at 4245504; rounds 2 and 3 re-scored auto_merge at 5a285cc and f18f29c (merges of main only).

Verdict: auto_merge

- Tier medium; 17 structural points (+5 admin `app/services/admin_metrics.rb`, +12 size); 5 files, 331 lines.
- Changed-line coverage 100.0% (35/35); the tier needs 90%.
- `bin/rspec` at f18f29c: 4089 examples, 0 failures, 62 pending (Azurite not reachable). Script exit 0.
- `CI gate` on f18f29c: completed, success.
- Hard stops: none. No migration, flag, view, route, controller or ios change.
- Gaps: 0. Card diff unchanged since the last score; counts and Date keys only.

## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/257 (branch `card/S2F-002-admin-lapsed-anglers`)
- bin/verify: not run end to end (2026-12-12). It stops at spec/system here because ChromeDriver 147 does not match Chrome 158 and the driver download is blocked. I ran the rest by hand and it is green: non-system RSpec (3790 examples, 0 failures), bin/rubocop, bin/lint, brakeman (0 warnings), yarn test (292 passed), bin/app-map --check, bin/tests-accompany-code and bin/changed-lines-coverage (35/35 changed lines). System specs are left to `CI gate`.
- Files: `app/services/angler_activity.rb` (new), `app/services/admin_metrics.rb`, `spec/services/angler_activity_spec.rb` (new), `spec/services/admin_metrics_spec.rb`, `docs/app_map.yml` (admin code/specs plus notes on the win-back metrics).
- For the reviewer:
  - groupdate's default week start is Sunday, not the app's Monday as the design notes say. I pass `week_start: Date.beginning_of_week` explicitly, and the spec checks Monday 00:00 against Sunday 23:59.
  - `AnglerActivity.events` is a UNION ALL built from Arel nodes and aliased `user_spots`, read through `UserSpot`, so the normal query methods (`where(user_id:)`, `group_by_week(:created_at)`, `pluck`) work on its two columns. This is documented in the class comment. Brakeman flagged an earlier string-interpolated version, so I replaced it.
  - I did not add the private `AdminMetrics#winback_anglers`. The population is `AnglerActivity.anglers`, which AdminMetrics never needs directly, so the method would have been dead code.
  - `returned_anglers` is one CTE query. The week windows and their "start - 30 days" cutoffs are computed in Ruby (`Time.zone`) and passed as sanitized VALUES rows. Being quiet exactly 30 days before the week start is not a return, and a spec covers that.
  - Query count for all win-back methods is 5 with 3 anglers and with 30.

## Review
History: round 1 (2026-12-12, f5f8f59): approve, 0 findings. Round 2 (2026-12-13, 6649b22): approve, 0 findings, after QA's spec and the merge of main (7d749dd). Round 3 (2026-12-13, 5a285cc): approve, 0 findings, after the clean merge of main (#259, #260). Round 4 (this one, 2026-12-13, f18f29c): re-review after the clean merge of main fa1dbbd (#261).

Verdict: approve

- `git diff 5a285cc f18f29c` equals `git diff 3c2e393 fa1dbbd`, which is main's #261 (e2e page coverage gate, `bin/e2e`, showcase page, agent docs; 21 files). Only blob hashes and hunk offsets differ. None of the card's code or spec files is touched. #261 changes `.claude/`, `bin/e2e` and the e2e specs, but it comes from main, not from this card, so it raises no `gate_integrity` concern here.
- The card's own diff is unchanged: `git diff origin/main...f18f29c` matches `git diff 3c2e393...5a285cc` line for line. The only difference is the `docs/app_map.yml` index line, because main added `e2e/pages.spec.ts` to a different feature entry. It is the same 5 files, with 330 insertions and 1 deletion.
- The card adds no page or route, so #261's rule that every page has an e2e spec has nothing new to check.
- CI: `CI gate` on f18f29cb2ea8afc8d89e95d4f600b06f49a1e04a completed with success.
- My analysis from rounds 1 to 3 (AC1 to AC5, scope, security, invariants) still holds, since no card code changed.

Findings: none blocking.

Optional (carried from round 1, still open):
- Name `anglers` in `AnglerActivity`'s class comment too, because S2F-020 and I-007 will rely on it.

Review-only principles: 1 ok (counts and Date keys only); 2 n/a (no signed-out surface); 3 ok (no new disable); 4 n/a (no AzureService); 5 n/a (no forms); 6 n/a (no feed code); 7 ok (aggregations in AdminMetrics with the shared AnglerActivity query object); 8 n/a (no backfill or migration); 9 ok (tests unchanged since round 2; no stubs); 10 n/a (aggregate counts only); 11 n/a (no UI); 12 ok (merge commit message carries no personal details).

## QA
History: round 1 (this one), 2026-12-12, branch at 4245504 (QA spec added on top of f5f8f59).

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Weekly active anglers, 12 Monday weeks, distinct per week, 0 when empty | pass | `spec/services/admin_metrics_spec.rb` "#weekly_active_anglers counts each angler once per week across catches and saved spots" passes. It asserts the 12 Monday keys, an angler with a catch and a spot counted once, Monday 00:00 vs Sunday 23:59, empty weeks 0, and the 13-weeks-ago event left out. Removing `.distinct` or `week_start:` would fail it. |
| 2 | Lapsed buckets 10/45/75/120 days give 1/1/1/1; never-active angler in none | pass | "#lapsed_anglers buckets anglers by days since their last catch or saved spot" (exact hash, with a 200-day older event so MIN instead of MAX fails) plus the 29/30/59/60/89/90 boundary example (`[1,2,2,1]`) and the all-keys-present example. |
| 3 | "Came back" = 1 this week (returner, first-timer, regular); same rule per week over the same 12 weeks | pass | "#returned_anglers counts anglers active again after 30+ quiet days" passes. **QA gap found and closed:** dropping the NOT EXISTS clause (latest *earlier* event) or using `>` for the week start left every spec green, because the "regular" angler had no event older than 30 days. QA added "judges a return by the latest earlier event, and counts an event at Monday 00:00 in its week" (commit 4245504). Its angler is active 100 days ago, 10 days ago and this week, so must not count; a returner at exactly Monday 00:00 must count. With both mutations applied by hand it fails, and on the real code it passes. |
| 4 | Smoke-test and official (founder) accounts never counted; AnglerActivity excludes them | pass | "win-back metrics leave out smoke-test and official accounts" (all three methods give all 0s) and `spec/services/angler_activity_spec.rb` "events and last_active_at_by_user cover only real, non-official anglers" (exact rows). The excluded users have both a catch and a spot, so dropping the filter from either half of the union fails. |
| 5 | Fixed query count regardless of data size | pass | "win-back metrics run a constant number of queries": 5 queries with 3 anglers and with 30 (SCHEMA/TRANSACTION excluded); there is no Ruby loop over users. |

Other checks:
- Scope: nothing outside `app/services/` calls the new methods (grep), and there is no view, route, controller or flag change. `flag: none` is correct and there is no UI to run. The unhappy UI paths (signed out, other user, mobile, `:app`) are n/a.
- Return values hold counts and Date keys only, with no names, emails or coordinates.
- Mutation: the diff touches no file in `config/mutation.yml`. The CI "Mutants" jobs were green on f5f8f59.
- CI gate on f5f8f59: green (RSpec system and non-system, Tests accompany code, Changed JS lines, Playwright). CI on 4245504 was queued at QA time, so the pre-merge checks must see `CI gate` green on 4245504.
- `bin/verify` (local): 4072 examples, 281 failures, and all 281 are `spec/system` failing with "ChromeDriver only supports Chrome version 147" (an environment limit; the driver download is blocked). There are 0 non-system failures. Run by hand: `bin/app-map --check` OK, brakeman 0 warnings, rubocop clean, `bin/tests-accompany-code` ok. Local `bin/changed-lines-coverage` needs JS coverage output, so I rely on CI and the Dev's 35/35.
- Not tested: a non-UTC `Time.zone`. The app runs in UTC (`config.time_zone` is unset), so this is accepted.

Verdict: pass

## Risk
History: round 1 (this one).

Verdict: auto_merge

- Tier medium; 17 structural points (+5 admin `app/services/admin_metrics.rb`, +12 size); 5 files, 331 lines.
- Changed-line coverage 100.0% (35/35); the tier needs 90%.
- `bin/rspec` at 4245504, system specs excluded (Chrome unavailable here): 3791 examples, 0 failures, 62 pending (Azurite not reachable). Script exit 0.
- `CI gate` on 4245504: completed, success. Every other check run was green, including RSpec (system), Mutants 1-4/4 and Tests accompany code.
- Hard stops: none. No migration, flag, view, route, controller or ios change.
- Gaps: 0. The sanity check found nothing to raise: the methods return counts and Date keys only, with no public surface, and the SQL is built from Arel and sanitized values.

## Conflicts
History: round 1 (2026-12-13): merged origin/main (7d749dd, S2F-003 index migration). No textual conflicts. Resolved. Round 2 (2026-12-13): merged origin/main (3c2e393, #259 and #260). No textual conflicts. Resolved; details below the round 1 verdict. Round 3 (2026-12-13): merged origin/main (fa1dbbd, #261). No textual conflicts. Resolved; details at the end of this section.

- Merge commit 6649b22 (`Merge origin/main into card/S2F-002-admin-lapsed-anglers`), pushed. Branch head before the merge was 4245504.
- Conflicted files: none. Main changed `db/migrate/20261212120000_index_catches_and_user_spots_on_user_id_and_created_at.rb`, `db/schema.rb`, `spec/migrations/activity_timestamp_indexes_spec.rb` and `spec/migrations/join_table_constraints_spec.rb`. This branch changed `app/services/{admin_metrics,angler_activity}.rb`, their specs and `docs/app_map.yml`. The two sides touch no file in common.
- What each side wanted: main (S2F-003, #256) adds (user_id, created_at) indexes on catches and user_spots. This branch adds the AnglerActivity and AdminMetrics win-back counts. These fit together: the new indexes back the activity queries on this branch, and no behaviour on either side changes.
- Schema: main's `db/schema.rb` taken as-is (this branch has no migration). After the merge the test DB was dropped, recreated and loaded from that schema; `db/schema.rb` is unchanged.
- Specs: admin_metrics, angler_activity, activity_timestamp_indexes and join_table_constraints specs (46 examples) gave 0 failures. That includes every `Verify:` spec on this card.
- bin/verify: not green end to end here. bin/rspec ran 4078 examples with 281 failures, all of them in spec/system: Chrome/driver can't start here because the driver download is blocked, and `CI gate` covers those specs. No other spec failed. bin/verify stops at rspec, so I ran the remaining stages by hand: bin/app-map --check passed, bin/rubocop found no offenses, bin/lint passed (migration guard: no new migrations), brakeman found 0 warnings and yarn test passed 292/292.

Verdict: resolved

### Round 2 (2026-12-13)
- Merge commit 5a285cc (`Merge origin/main into card/S2F-002-admin-lapsed-anglers`), pushed. Branch head before the merge was 6649b22. Main was at 3c2e393.
- Conflicted files: none. Main (#259 53a93c3 and #260 3c2e393) changed `.github/workflows/monitor.yml`, `bin/post-deploy-check`, `bin/production-monitor`, `docs/operations.md` and `script/post_deploy_check_test.rb`. The card's diff is still its 5 files (`app/services/{admin_metrics,angler_activity}.rb`, their specs, `docs/app_map.yml`). The two sides share no file.
- What each side wanted: main added a post-deploy page check and a public-domain monitor, and then skips the bare domain until its forwarding keeps the path. This branch adds the win-back counts. These are independent, and neither side's behaviour changes.
- Schema: neither side touched `db/schema.rb` in this round.
- Specs: admin_metrics and angler_activity specs ran 22 examples with 0 failures, covering every `Verify:` spec. `script/post_deploy_check_test.rb` can't run here because it needs precompiled assets with a REVISION file; it runs in CI (post-deploy-check.yml).
- bin/verify: not green end to end here. bin/rspec ran 4078 examples with 281 failures, all in spec/system: Chrome can't start because the driver download is blocked. bin/verify stops at rspec, so I ran the remaining stages by hand: app-map --check, rubocop, bin/lint and brakeman all exited 0, and yarn test passed 292/292.
- CI: `CI gate` on 5a285ccca91d3ec370cd43af0bab386a1dfa48aa completed with success.

Verdict: resolved

### Round 3 (2026-12-13)
- Merge commit f18f29c (`Merge origin/main into card/S2F-002-admin-lapsed-anglers`), pushed. Branch head before the merge was 5a285cc. Main was at fa1dbbd.
- Conflicted files: none. Main (#261) changed 21 files: `bin/e2e`, `e2e/pages.spec.ts`, `e2e/journeys.spec.ts`, `e2e/route_coverage.yml`, `spec/routing/e2e_route_coverage_spec.rb`, the agentic-flow showcase page, `docs/agent_workflow.md`, `docs/engineering_principles.md`, `work/cards/_template.md` and one entry in `docs/app_map.yml`. The only file both sides touch is `docs/app_map.yml`, in different feature entries, and git merged it cleanly.
- What each side wanted: main requires every GET route to have an e2e spec listed in `e2e/route_coverage.yml`, and it adds `bin/e2e` and the TDD showcase copy. This branch adds the win-back counts. This branch adds no route, so the new coverage manifest needs no entry from it.
- The card's diff did not change: `git diff 3c2e393...5a285cc` and `git diff fa1dbbd f18f29c` are the same 5 files with the same hunks.
- Schema: neither side touched `db/schema.rb` in this round.
- Specs: admin_metrics, angler_activity and main's new e2e_route_coverage spec ran 313 examples with 0 failures, covering every `Verify:` spec.
- bin/verify: not green end to end here. bin/rspec ran 4370 examples with 281 failures, all in spec/system, because ChromeDriver 147 doesn't match Chrome and the driver download is blocked. No other spec failed. I ran the remaining stages by hand: rubocop found no offenses, bin/lint exited 0, brakeman found 0 warnings and yarn test passed 292/292. app-map --check passed inside bin/verify.
- CI: `CI gate` on f18f29cb2ea8afc8d89e95d4f600b06f49a1e04a completed with success, including RSpec (system) and Playwright e2e.

Verdict: resolved

## Release
- 2026-12-13: merged as 9ec9b0cc183b2c68c2c4c0591646d4e923ffa367 (squash, PR 257, head f18f29c). Previous release: v132 (fa1dbbd913cdcd6715f5e5dda6e9797d1ccef739). Awaiting release-watcher.

## Release
- Merge: 9ec9b0cc183b2c68c2c4c0591646d4e923ffa367 (PR 257, 2026-12-13 02:33:47Z)
- Heroku: v133 (succeeded, live 2026-12-13T02:42:26Z); previous v132 (fa1dbbd913cd)
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49057760547 (Post-deploy gate 9ec9b0cc, success)
- Sentry watch: healthy, 16 checks over 30 min (to 03:29:04Z). monitor.yml: latest run success (2026-12-12 21:29Z); nothing went red after SINCE.
- Undone: nothing. Flag: none.

Status: released
