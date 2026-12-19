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
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 351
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

## Review
History: round 1 (this one).
Shas: main f6a877d51a5696ebd67dbad46282deb8d1087e10, head 9d2c28d70892f04cb6129f82b73efb66fe5931fe (merge-base = main).

Verdict: changes

The code change itself is right: Gemfile.lock:132 moves crass 1.0.9 -> 1.0.10 and nothing else
(loofah's `crass (~> 1.0.2)` at :228 is satisfied). Checked locally: `bin/bundle-audit check --update`
(advisory db 2026-12-18) says "No vulnerabilities found" (main has crass 1.0.9, which the advisory flags), the bundle loads crass
1.0.10, and spec/helpers/ai_helper_spec.rb has 6 examples and 0 failures. The `Brakeman + bundle-audit` check on the head sha is green.

1. work/cards/S2F-110-crass-security-update.md (whole file) and work/ideas.md:623-662 are part of the
   card PR. docs/agent_workflow.md rule 10 says cards are committed to the orchestrator's thread branch,
   never to a card's PR branch ("a card PR's diff is only the change"), and loop records go in the
   records PR (rule 12). Ideas I-071 (json 3), I-072 (unused JS deps) and I-073 (dead User methods) have
   nothing to do with this card (check 6). PRs #347-#350 carry no card or ideas files.
   Done looks like: the PR diff against main is Gemfile.lock only. The card and the I-070..I-073 ideas
   go to the orchestrator's thread branch or records PR.

Not a finding yet: `CI gate` on 9d2c28d7 was still running when this review was written (most jobs
in_progress or queued). It has to go green on the head sha that gets merged. A pending gate is not a pass.

Optional: `## Dev` has no `Red first:` line. For a lockfile-only fix, the red is the bundle-audit result on main
f6a877d5, which `## Dev` already records. Write it as `Red first: bin/bundle-audit check --update on main f6a877d5 flags crass 1.0.9 (GHSA-r354-rvfx-wqvc)` to match the template.

Review-only principles: 1 n/a, 2 n/a, 3 n/a (no disabled checks, no ignore entry added to bundle-audit), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (bundle-audit fails on main and passes on the branch; no stub), 10 n/a, 11 n/a, 12 ok (commit message has no personal details).
- 2026-12-19 orchestrator: finding 1 fixed. PR 351 is now Gemfile.lock only (dcec5cbb); the card, ideas I-070..I-074 and the judge decisions live on the records branch claude/project-thread-6jjmf2 (PR 335). attempts.review: 1.
