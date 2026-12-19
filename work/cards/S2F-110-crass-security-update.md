---
id: S2F-110
title: CI goes green again: crass 1.0.9 -> 1.0.10 (CSS sanitizer advisory)
status: in_review
idea: I-070
branch: card/S2F-110-crass-advisory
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
Advisory GHSA-r354-rvfx-wqvc (crass CSS sanitizer bypass, fixed in 1.0.10) reached the
ruby-advisory-db on 2026-12-18. CI runs `bin/bundle-audit check --update`
(.github/workflows/ci.yml), so every new run on main and on open PRs fails, and CI gate with it.
Real exposure is low: the only `sanitize` call (app/helpers/ai_helper.rb) allows no attributes.

## Acceptance criteria
1. Given the updated lockfile, when bundle-audit runs with a fresh advisory database, then it reports no vulnerabilities.
   Verify: unit: `bin/bundle-audit check --update` (CI "ci" workflow bundle-audit step)
2. Skipper replies are still sanitized the same way (no attributes, allowed tags only).
   Verify: unit: spec/helpers/ai_helper_spec.rb

## Design decisions
- Lockfile only: `bundle update --conservative crass`. No other gem moves.

## Out of scope
- Other outdated gems (Dependabot's weekly group).

## Notes for the developer
- Only Gemfile.lock changes. Loofah/rails-html-sanitizer use crass.

## Log
- 2026-12-19 orchestrator: created from I-070 (judge skipped: security fix that unblocks CI, size S); developed by orchestrator.

## Dev
- `bundle update --conservative crass`: Gemfile.lock crass 1.0.9 -> 1.0.10, nothing else.
- `bin/bundle-audit check --update`: No vulnerabilities found (main at f6a877d5: crass 1.0.9 flagged).
- spec/helpers: green on the branch.
