---
id: S2F-206
title: The security check passes again (simplecov 1.3.3)
status: in_review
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

## Log
- 2026-12-25 orchestrator: created from the red bundle-audit job on PR 462
