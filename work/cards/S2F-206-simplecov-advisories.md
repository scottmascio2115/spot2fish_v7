---
id: S2F-206
title: The security check passes again (simplecov 1.3.3)
status: released
idea: none              # new advisories, found by bundle-audit in CI
branch: card/S2F-206-simplecov-advisories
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
pr: 464
---

## Why
Three advisories against simplecov 1.3.2 were published on 2026-12-25 (GHSA-22cm-mw22-5p4v, GHSA-4cj5-hmwx-r888, GHSA-v34c-wjr3-v6v9), fixed in 1.3.3. simplecov only runs in tests, so anglers are not exposed, but bundle-audit now fails on every branch and blocks every merge.

## Acceptance criteria
1. Given the current advisory database, bundle-audit reports no vulnerabilities.
   Verify: `bundle exec bundle-audit check --update` (CI job "Brakeman + bundle-audit")
2. Coverage is still collected and the coverage gates read it as before.
   Verify: a spec run that writes the coverage result, plus `spec/agent_loop/`

## Design decisions
- Lockfile only: simplecov to 1.3.3 and nothing else, except a dependency it requires.
- Never ignore an advisory, and change no gate or threshold.

## Out of scope
- Other gem updates.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/464, head `51216ccc40502d1fa5c3f9952f176438b7040717`
- Files changed: `Gemfile.lock` only, one line (simplecov 1.3.2 -> 1.3.3). No dependency moved.
- Quick checks (2026-12-25): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` pass. `--fast` maps 0 specs to a lockfile change, so CI is the first full-suite run on 1.3.3.
- `CI gate`: not checked; it had just been triggered by the push at hand-off.
- Red first: `bundle exec bundle-audit check --update` -> `Vulnerabilities found!` (exit 1, the three advisories). After, `bin/bundle-audit check --update`: `No vulnerabilities found` (exit 0), same advisory-db commit aca3f098.
- Upstream (changelog and gem diff read): security fixes only, in the HTML report's validation, `root_filter` path expansion and `--annotate github` escaping. The resultset writer is unchanged.
- Coverage: `spec/models/trip_spec.rb spec/models/spot_spec.rb spec/lib`, seed 1234, 274 examples on each version. `.resultset.json` coverage data equal (109 files); `.last_run.json` and the output of `bin/coverage-collate`, `bin/coverage-summary`, `bin/risk-score` and `bin/changed-lines-coverage` identical. Collate exits 2 on both because a partial run is under the floor.
- `coverage.json` differed only in the order of some `methods` lists; two runs on 1.3.3 differ in that order too.
- `spec/agent_loop` + `spec/coverage`: 285 examples, 0 failures.
- No new test and no `bin/e2e` run: dependency bump, no app behaviour.

## Review
Verdict: approve

Round 1, head `51216ccc40502d1fa5c3f9952f176438b7040717`, base `13624c0a42f3df7bfe2505501fd1fb7da38d391f`.

No blocking findings. What was checked:
- Diff: `Gemfile.lock:449` only, simplecov 1.3.2 -> 1.3.3. No other gem moved; `bundle check` passes with the lockfile frozen.
- Source: the lockfile's only remote is rubygems.org. 1.3.3 is published there (2026-12-22, not yanked, no runtime dependencies, Ruby >= 3.3). The downloaded gem's sha256 matches the registry's (`a24750402d42...`), and the installed copy matches the published one.
- Advisories: all three list `patched_versions: >= 1.3.3`. The lockfile has no `CHECKSUMS` section, so none needed updating.
- Criterion 1: bundle-audit (advisory-db aca3f098) exits 1 on the base lockfile with exactly these three advisories, and reports "No vulnerabilities found" on the head. No ignore file or gate change.
- Criterion 2: gem diff read in full. Only `cli/annotations.rb`, `viewer_data_validator.rb`, `root_filter.rb`, the version and the man page changed. The repo does not use `--annotate`; the validator runs only when HTML is built from an existing `coverage.json`, which nothing here does; `root_filter` now expands paths, a no-op for the absolute paths SimpleCov writes. CI's merged result on 1.3.3 is 6806/6920 lines and 1873/2016 branches, the same as PRs 461 and 462 on 1.3.2. `spec/agent_loop` + `spec/coverage` run here: 285 examples, 0 failures.
- Red first: the failing audit is the red evidence; no spec applies to a lockfile bump.
- `CI gate` on the head: still in progress when reviewed (XCUITest queued); every other check that ran passed. Not a pass until it is green.

Review-only principles: 1 n/a, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 n/a (no new test), 10 n/a, 11 n/a, 12 ok (the PR body's requester line is the generated attribution every recent PR carries)

## QA
Round 1, 2026-12-25, head `51216ccc40502d1fa5c3f9952f176438b7040717`, base `13624c0a`.

| Criterion | Result | Evidence |
|---|---|---|
| 1. bundle-audit reports no vulnerabilities | pass | `bundle exec bundle-audit check --update` in the worktree: `No vulnerabilities found`, exit 0, advisory-db aca3f098. CI job "Brakeman + bundle-audit" (159850618179): same result, same database commit. |
| 2. Coverage still collected and read by the gates | pass | `bin/rspec spec/models/trip_spec.rb spec/agent_loop spec/coverage`: 293 examples, 0 failures. It wrote a fresh `.resultset.json` and `coverage.json` (`simplecov_version` 1.3.3; `trip.rb` 18/18 lines). `bin/coverage-collate` read that partial result and failed it on the coverage floor (exit 2), as it should. CI job "RSpec" (159855059566) merged both legs: 6806/6920 lines, 1873/2016 branches, floor passed. |

- Production bundle: simplecov is in the `:test` group only and is not resolved for default + production.
- CI legs on this head: non-system 6776 examples, 0 failures, 98 pending; system 302 examples, 0 failures.
- `Tests accompany code` and the four mutation jobs are green. Changed-lines coverage is green but had nothing to judge ("No changed executable lines in scope"); that gate's own specs are in the `spec/agent_loop` run above.
- `bin/verify --fast` passes and `bin/spec-for` ran; both map 0 specs to a lockfile change.
- Not run, not applicable: browser tour, `SPEC_CLOCK` runs, signed-out and mobile paths (no app change, no new specs). No commits made.
- `CI gate` at 03:01 UTC: in progress, waiting on "XCUITest (app + dev server)". Every other check that ran succeeded. It must be green before merge.

Verdict: pass

## Risk
Verdict: auto_merge

Round 1, head `51216ccc40502d1fa5c3f9952f176438b7040717`, base `13624c0a`.

- `bin/risk-score`: exit 0, tier low, 10 structural points (+10 dependencies, `Gemfile.lock`), 1 file, 2 lines.
- Changed-line coverage: 100% (0/0, no executable changed lines); tier low needs 80%.
- Gaps: none. Hard stops: none. Verdict not raised: a test-group patch bump, no app code, gate or threshold changed.
- `CI gate` on the head: success (2026-12-25 03:15 UTC). No failed check run.
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (no Chrome here; system specs rely on `CI gate`): 6776 examples, 0 failures, 64 pending; lines 6804/6920 (98.32%), branches 1874/2016 (92.95%). An earlier run here was invalid (worktree had no built assets, `cannot load such file -- sassc`); it passed after `yarn build && yarn build:css`.
- Before release: `main` has since moved to `311fea36` (PR 463), so the branch is behind. PR 463 does not touch `Gemfile.lock` and GitHub reports the PR mergeable; the catch-up (workflow step 7) needs its own `CI gate` and re-score on the new head.

## Log
- 2026-12-25 orchestrator: created from the red bundle-audit job on PR 462

## Release
Status: released

- Merge: PR 464, `69c802528a3ac25b5f44283187342caa30dc6e3e`, by Scott at 2026-12-25T03:37:45Z, directly on PR 463 (`311fea36`, merged a minute earlier).
- Heroku: v305 at 2026-12-25T03:52:23Z, commit `69c80252`. Previous and rollback target: v304 (`13624c0a`). `311fea36` had no release of its own; v305 is the first with PR 463.
- Post-deploy gate: success, 26 curl checks (revision matched; includes `/agentic-flow`) and 76 browser tests: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51720171362
- Sentry watch: healthy, since 03:52:23Z, four windows (to 04:02:31Z 5 checks, 04:10:41Z 5, 04:18:50Z 5, 04:24:57Z 4). No reasons. A direct read at 04:25Z found no issues for the release and none unresolved and seen in the previous 35 minutes.
- Main at 04:29Z: `CI` success on `69c80252`; `CI gate` and `iOS UI` still in progress (XCUITest), so the gate on main has no verdict yet. Heroku released before it concluded. On `311fea36` both succeeded.
- Undone: nothing. Flag: none.
- Not checked: live `/up/ready`, `monitor.yml` after the release (latest run 2026-12-24T17:54Z, green), a view-count beacon (`POST /blog/views`), rate limiting, the admin dashboard.
