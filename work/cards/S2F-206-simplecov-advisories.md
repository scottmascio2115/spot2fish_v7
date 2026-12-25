---
id: S2F-206
title: The security check passes again (simplecov 1.3.3)
status: in_qa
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
risk: null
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

## Log
- 2026-12-25 orchestrator: created from the red bundle-audit job on PR 462
