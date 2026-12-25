---
id: S2F-206
title: The security check passes again (simplecov 1.3.3)
status: in_dev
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
pr: null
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

## Log
- 2026-12-25 orchestrator: created from the red bundle-audit job on PR 462
