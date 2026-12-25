---
id: S2F-186
title: spot_seeder_spec no longer fails when earlier tests leave queued jobs
status: released
idea: I-150
branch: card/S2F-186-spot-seeder-spec-active-job
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: null
---

## Why
`spec/lib/starter_feed/spot_seeder_spec.rb:23` asserts `expect(GeocodeSpotJob).not_to have_been_enqueued`, but the describe lacks the `:active_job` tag that clears the test adapter's queue. In some orders (seed 48286), jobs enqueued by earlier tests are still queued and the assertion fails, turning any branch's CI gate red (hit PR 407; reproduced on main). Idea I-150 (catch-share thread).

## Acceptance criteria
1. The spec passes with `--seed 48286` over the order that failed, and still fails if the seeder really enqueues a GeocodeSpotJob.
   Verify: unit: spot_seeder_spec run with --seed 48286 over the reproducing file set; a temporary enqueue in the seeder makes it fail (not committed).

## Design decisions
- Add the existing `:active_job` metadata to the describe; use the repo's existing support, no new helper.
- No skips, retries or loosened assertions.

## History
- 2026-12-23 15:20Z orchestrator: created from I-150. Test flake that can block every PR's gate, so it is needed to get the open PRs out (Scott: no new work except what that needs).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/447 (branch `card/S2F-186-spot-seeder-spec-active-job`, head cc37cf7b, off origin/main 85343cba). Assigned to scottmascio2115.
- Change: `spec/lib/starter_feed/spot_seeder_spec.rb` describe gets the existing `:active_job` tag (`spec/support/active_job.rb` includes `RSpec::Rails::RailsExampleGroup` -> `ActiveJob::TestHelper`, which clears the test adapter's queue before each example). This is the only file changed. No app code, no new helper, assertion unchanged.
- Cause: typed specs enqueue into the global `TestAdapter` and only clear it in their own setup, so jobs left by the last typed example stay queued for whatever untyped spec runs next. With `--seed 48286` the last typed example before the seeder spec is `spec/requests/want_to_try_spec.rb[1:1:9]` (line 134), which leaves 1 GeocodeSpotJob. Then 35 untyped `spec/ci/gate_spec.rb` examples run, then the seeder spec. Found with a temporary after-hook probe (in /tmp, not committed) over the full non-system order. The starting set `spec/lib spec/jobs` with that seed (510 examples) did not reproduce, and neither did `spec/lib spec/services`.
- Red first (origin/main 85343cba):
  - `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb" --seed 48286` -> `StarterFeed::SpotSeeder seeds public verified spots ... expected not to enqueue at least 1 jobs, but enqueued 1`
  - `bin/rspec spec/requests/want_to_try_spec.rb spec/lib/starter_feed/spot_seeder_spec.rb --seed 48286` -> `36 examples, 1 failure`, same line. Adding `spec/ci/gate_spec.rb` -> `71 examples, 1 failure`.
- Green: the same two commands give `36 examples, 0 failures` and `71 examples, 0 failures`. Also 0 failures under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
- Still bites: a temporary `GeocodeSpotJob.perform_later(spot.id)` in `SpotSeeder#build` (reverted, not committed) -> `expected not to enqueue at least 1 jobs, but enqueued 23`, both in the seeded order and alone.
- Quick checks (2026-12-23): `bin/verify --fast`, `bin/lint` and `bin/tests-accompany-code --base origin/main` all passed. bin/e2e: n/a (spec-only change).
- CI gate on cc37cf7b: green (every check succeeded or was skipped as not applicable, including both RSpec legs).
- Reviewer: one-line spec metadata change. Other untyped specs that assert `not_to have_been_enqueued` without the tag could have the same order dependence. I did not change them here because that is outside this card.

## Review
Verdict: approve (round 1, 2026-12-23; main 85343cba, head cc37cf7b)

Findings: none.

- Root cause confirmed: `ActiveJob::TestHelper` (via `RSpec::Rails::RailsExampleGroup`) clears the test adapter's queue in `before_setup` only for typed groups; untyped `spec/lib` groups inherit whatever the last typed example left. `spec/support/active_job.rb` already provides the `:active_job` tag for exactly this, and the diff uses it (one line, `spec/lib/starter_feed/spot_seeder_spec.rb:8`).
- Assertion not weakened: `expect(GeocodeSpotJob).not_to have_been_enqueued` unchanged; no skips, retries or stubs. A temporary `GeocodeSpotJob.perform_later` in `SpotSeeder#build` (reverted) fails it with "enqueued 23".
- Scope: only the one spec file; no app code, app map unaffected (no new files). Source is an internal test flake, no untrusted-input surface.
- CI: `CI gate` check run on cc37cf7b = completed/success; PR 447 head is cc37cf7b.
- Test-driven: spec-only fix; red shown on main with the reproducing order (below), so check 11 is met in spirit; no user-visible criterion, no e2e needed.

Optional: other untyped specs asserting `not_to have_been_enqueued` without `:active_job` may share the order dependence (Dev noted it); worth an idea, not this card.

Review-only principles: 1 n/a, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 n/a, 12 ok

## QA
Verdict: pass (2026-12-23, worktree /home/user/wt/S2F-186 at cc37cf7b, TEST_DATABASE_NAME=spot2fish_test_s2f186)

- `bin/rspec spec/requests/want_to_try_spec.rb spec/lib/starter_feed/spot_seeder_spec.rb --seed 48286` on head: 36 examples, 0 failures.
- Same command with main's spec file (85343cba) put back temporarily: 36 examples, 1 failure ("expected not to enqueue at least 1 jobs, but enqueued 1"). Restored afterwards.
- `bin/rspec spec/lib/starter_feed/spot_seeder_spec.rb` alone: 2 examples, 0 failures.
- Mutation: temporary enqueue in `SpotSeeder#build` -> spec fails ("enqueued 23"). Reverted; worktree clean.

## Risk
Re-score (2026-12-24, head 98401534, clean catch-up of main d770072b into 598e709a): auto_merge/low, unchanged. 0 structural points, 1 file, 2 lines, changed-line coverage 100% (0 of 0, needs 80%), no gaps or hard stops. `CI gate` success, no failed checks. Local: seeder spec only, `--seed 48286`, 2 examples, 0 failures; system specs rely on CI. Scored against origin/main 42f21c5e (#454, past d770072b; merges cleanly, not in the CI run).

Verdict: auto_merge (2026-12-23, head cc37cf7b)

- Tier low, 0 structural points, no factors. 1 file, 2 lines (spec-only).
- Changed-line coverage 100% (0 of 0 executable lines); the tier needs 80%.
- Gaps: none. Hard stops: none.
- CI: `CI gate` on cc37cf7b completed/success; no failed checks (the skipped ones are "Already passed on its pull request?"). System specs were not run locally (no Chrome in the cloud session); `RSpec (system)` in CI is green.
- Local: non-system suite with `--seed 46201`: 6417 examples, 0 failures, 63 pending; line coverage 98.26%.
- First local run (same seed) had 1 failure, `spec/jobs/moderate_photo_job_spec.rb:361` for `Errno::ECONNREFUSED` (expected 5 calls to Azure, got 4). That run was inside the scorer's own `timeout 590`, which expired (exit 124) mid-run; the clean rerun passed. The timeout is the likely cause, not proven. Log: `/home/user/wt/S2F-186/tmp/rspec-s2f186-first.log`.
- Base: origin/main moved during scoring, 85343cba -> 623ff3f7 (#430). The script gives the same result against 623ff3f7 and the merge is conflict-free. CI and the local suite ran without #430 merged into the branch.

## Release
- Previous release (rollback target): v291 (20a49fd28f0e708e73e9d37e709063dd12c9ce4d), read with `bin/release-watch current` before the merge.
- 2026-12-24 releaser: PR 447 squash-merged 2026-12-24T03:31:48Z as 87835a6b713a9590728fcde95f47c3ad74f001c7 (head f592a266, sha-pinned; main was 20a49fd2).
- Re-checked before the merge: QA pass; Risk auto_merge/low (recorded at cc37cf7b, re-run on f592a266: auto_merge/low, hard_stops []); `CI gate` success on f592a266; mergeable and up to date. Diff identity: `git diff 85343cba cc37cf7b` and `git diff 20a49fd2 f592a266` have the same patch-id (2477a83a), one file, spec/lib/starter_feed/spot_seeder_spec.rb, so the earlier QA and risk verdicts apply.
- Release slot: `bin/release-watch slot` said busy only for the daily count (9 of 6), treated as lifted on Scott's 2026-12-22 12:47Z message (work/decisions.md). Its 30-minute hold after v291 had passed.
- Deploy: Heroku auto-deploy once CI on main is green; release-watcher to confirm.
- 2026-12-24 release-watcher: CI gate on 87835a6b green (run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51501172451). Heroku released v292 at 03:35:23Z (previous v291, 20a49fd2).
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51501761808
- Sentry watch (since 03:35:23Z): healthy in all four windows, no reasons: 03:44:11Z (8 min, 5 checks), 03:52:20Z (8 min, 5 checks), 04:00:27Z (8 min, 5 checks), 04:08:35Z (7 min, 5 checks). Rule 12 does not exempt this release (a spec file is not a loop record). Latest production monitor run predates the release (2026-12-23 18:11Z, green).
- Undone: nothing. Fix idea: none.
- Status: released
