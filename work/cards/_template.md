---
id: S2F-000
title: One-line outcome a user would notice
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-000             # the work/ideas.md entry this came from
branch: card/S2F-000-short-slug
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # card ids touching the same hot files (orchestrator serializes them)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: []              # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
The problem, for whom, and the evidence (link to analytics, Sentry issue, report, or idea).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

Written test-first by the developer: name every level that applies (e2e for anything a
person sees, integration for each action and refusal, unit for each rule).

1. <Given / when / then, in user terms>
   Verify: e2e: <e2e/*.spec.ts test name> · integration: <spec/requests/... example> · unit: <spec/... example>
2. ...

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- ...

## Out of scope
- ...

## Notes for the developer
Files likely involved, invariants that apply (spot privacy, feed seed/anchor, AI caps, N+1), gotchas.

## Log
- YYYY-MM-DD refiner: created

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
