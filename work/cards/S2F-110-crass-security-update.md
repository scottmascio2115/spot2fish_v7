---
id: S2F-110
title: CI goes green again: crass 1.0.9 -> 1.0.10 (CSS sanitizer advisory)
status: released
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
risk: auto_merge/low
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

## Review (round 2)
History: round 1 changes (card and ideas in the PR diff); round 2 this one.
Shas: main f6a877d51a5696ebd67dbad46282deb8d1087e10, head dcec5cbb952cd42dbb21cd0a86a5524f028327b9 (merge-base = main).

Verdict: approve

Round-1 finding 1 is fixed: `git diff f6a877d5 dcec5cbb` is Gemfile.lock only, one line (Gemfile.lock:132 crass 1.0.9 -> 1.0.10).
Re-checked on the head: `bin/bundle-audit check --update` (advisory db 2026-12-18) says "No vulnerabilities found";
spec/helpers/ai_helper_spec.rb 6 examples, 0 failures. `Brakeman + bundle-audit`, `Tests accompany code`, ERB lint and ESLint
are green on dcec5cbb.

No findings.

Condition, not a finding: `CI gate` on dcec5cbb was in_progress when this review was written (RSpec, e2e, mutants and others queued or running).
A pending gate is not a pass; the merge needs `CI gate` green on dcec5cbb (or whatever head gets merged).

Optional: add the `Red first:` line to `## Dev` as suggested in round 1.

Review-only principles: 1 n/a, 2 n/a, 3 n/a (no disabled checks, no bundle-audit ignore), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (bundle-audit fails on main, passes on the branch; no stub), 10 n/a, 11 n/a, 12 ok (commit messages have no personal details).

## QA
History: round 1 (this one), head dcec5cbb952cd42dbb21cd0a86a5524f028327b9.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | bundle-audit with a fresh advisory db reports no vulnerabilities | pass | `bin/bundle-audit check --update` on head (advisory db 2026-12-18, commit 2e52e617): "No vulnerabilities found". Red on main confirmed: same db against origin/main's Gemfile.lock flags crass 1.0.9, GHSA-r354-rvfx-wqvc, "update to >= 1.0.10". `Gem.loaded_specs["crass"]` = 1.0.10. Diff vs main is Gemfile.lock:132 only. CI "Brakeman + bundle-audit" green on head. |
| 2 | Skipper replies sanitized the same way (no attributes, allowed tags only) | pass | spec/helpers/ai_helper_spec.rb 6/0. `sanitize` has one caller (app/helpers/ai_helper.rb:12; posts_helper uses `simple_format(..., sanitize: false)` on safe_join output, so it does not depend on loofah). Mapped specs (`bin/app-map specs app/helpers/ai_helper.rb`, non-system): 84 examples, 0 failures once assets were built. Ad hoc on crass 1.0.10: fenced block ```` ```ruby ```` renders `<pre><code>` (Redcarpet emits `class="ruby"`, stripped); `<p style class>` -> `<p>`, `<div>` dropped; default sanitize drops `style="background:url(javascript:...)"`. SPEC_CLOCK utc-midnight/month-end/year-end/leap-day: ai_helper + ai request specs 20/0 each. |

Gap, not blocking (lockfile-only card, so no app code to mutate): nothing in ai_helper_spec checks the `attributes: []` half of criterion 2. If that argument were removed, all 6 examples would still pass. A Redcarpet fenced block with a language (`class="ruby"`) would catch it: `expect(helper.skipper_markdown("```ruby\nx\n```")).not_to include('class=')`. Not committed (this QA run was told not to commit); worth a tech-debt card.

Environment note: the first spec-for run failed 6 examples in landing_and_chat_query_count_spec / send_email_spec with `LoadError: sassc`. The worktree had no node_modules and an empty app/assets/builds. After `yarn install && yarn build:css && yarn build`: 10/0. This was the environment, not the change.

Ran: `bin/verify --fast` (passed; spec-for says "No mapped tests" for Gemfile.lock and asks for the full run, which CI does), `bin/spec-for --no-system app/helpers/ai_helper.rb`, the mapped specs listed above. No browser/e2e (lockfile only). CI on head at QA time: Brakeman + bundle-audit, Tests accompany code, RuboCop, Vitest and the others completed are green; RSpec, Playwright, mutation and `CI gate` were still in_progress. Gate 2 needs `CI gate` green on dcec5cbb.
No test commits pushed.

Verdict: pass

## Risk

Verdict: auto_merge
Tier: low. Structural points: 10 (dependencies: Gemfile.lock). 1 file, 2 lines (crass 1.0.9 -> 1.0.10, patch bump, lockfile only).
Changed-line coverage: 100.0% (0/0 executable Ruby lines changed); tier needs 80%.
CI gate on dcec5cbb: completed, success.
Local specs were not re-run for this scoring: no Ruby or test code changed, and CI gate (every applicable workflow, system specs included) is green. The risk-score ran against the existing coverage directory.
Gaps: none.
Hard stops: none.
History: round 1 (this is the first risk round).

## Release
Merge sha: a37e2362aab4fd30cfd53d26b817525aad0e0499 (PR 351, merged by Scott 2026-12-19T02:46:14Z)
Heroku: v225 released 2026-12-19T03:07:57Z (previous / rollback target: v224, commit f6a877d5). Heroku waited for CI on main, then deployed.
Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50435775733 success
Sentry watch: 30 min after SINCE 03:07:57Z, three windows (8 min, 8 min, 4 min plus the first one that timed out), all healthy (5 + 5 + 3 checks). No new issues, no uptime issue. monitor.yml latest run (2026-12-18) predates the release.
Undone: nothing. No fix idea.
Status: released
