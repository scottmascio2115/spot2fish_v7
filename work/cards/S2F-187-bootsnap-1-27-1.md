---
id: S2F-187
title: bootsnap 1.27.1 clears the new advisory that turns every CI gate red
status: approved
idea: I-151
branch: card/S2F-187-bootsnap-1-27-1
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
GHSA-g89x-j74c-fw84 (bootsnap < 1.27.1, Medium) appeared in ruby-advisory-db on 2026-12-23. `bundle-audit` in the "Brakeman + bundle-audit" check now fails on main and every PR (first seen on PR 447, job 158829942853), so the CI gate is red everywhere.

## Acceptance criteria
1. Gemfile.lock pins bootsnap 1.27.1 (only bootsnap changes); `bundle exec bundle-audit check --update` passes; the app boots and `bin/verify --fast` passes.
   Verify: CI "Brakeman + bundle-audit" green; runtime smoke green.

## Design decisions
- `bundle update bootsnap --conservative`. No other gem moves. No advisory ignore entries.

## History
- 2026-12-23 18:15Z orchestrator: created from the advisory (blocks every PR, so it is needed to get the open PRs out).
