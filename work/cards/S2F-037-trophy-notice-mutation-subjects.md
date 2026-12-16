---
id: S2F-037
title: The trophy-beaten notice code is mutation-tested on every PR that touches it
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-009
branch: card/S2F-037-trophy-notice-mutation-subjects
depends_on: [S2F-032]
touches_schema: false
ios: false
flag: none
hard_stop: [gate_integrity]
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 303
---

## Why
Split out of S2F-032 by its reviewer (2026-12-13). The S2F-032 developer added `app/services/trophy_beaten_notice.rb` and `app/jobs/trophy_beaten_notice_job.rb` as subjects in `config/mutation.yml` and their paths to `.github/workflows/mutation.yml` `paths:`. Both files are gate files (`docs/agent_workflow.md` hard-stop table; `script/agent_loop/risk_score.rb` lists `config/mutation.yml`), so only Scott can approve them. The `test` skill (section 3, "Adding to it") tells developers to add new critical code to both files in the same PR, which contradicts the hard-stop table: Scott to settle which rule wins.

## Acceptance criteria
1. `config/mutation.yml` lists the two new subjects (and the extra spec on the `catch.rb` and `trophy_awarder.rb` subjects) as S2F-032's developer wrote them at 8375678. Verify: `bin/mutation-test` kills 100% of mutants or lists equivalent survivors with reasons.
2. `.github/workflows/mutation.yml` `paths:` includes the two new files. Verify: workflow-lint passes.

## Out of scope
Any other mutation subject or workflow change.

## Log
- 2026-12-13 orchestrator: created from S2F-032 review finding 1; needs_scott (gate_integrity). Source hunks: `git diff 35119c4 8375678 -- config/mutation.yml .github/workflows/mutation.yml`.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/303 (head 36509e5, branch card/S2F-037-trophy-notice-mutation-subjects). Hard stop gate_integrity: Scott approved it on 2026-12-15 ("go for it"). Scott merges it and is the assignee.
- CI gate on 36509e5: success (2026-12-15). Every check passed, including all four mutation shards and actionlint + zizmor + workflow policy. bin/verify was not run: the change is config plus one spec file, so CI gate stands in for it.
- Criterion 1: the `config/mutation.yml` hunks from 35119c4..8375678 are applied as written. They add the subjects "Trophy beaten notice rule" (one equivalent: `#still_competing?` drop `.to_sym`) and "Trophy beaten notice job", and add `spec/services/trophy_beaten_notice_spec.rb` to the catch.rb and trophy_awarder.rb subjects. On current main the rule file scored 74.5%, with 13 survivors, all in `TrophyBeatenNotice::Copy` (added by S2F-034 after 8375678). Two examples on `TrophyBeatenNotice::Copy` now kill all 13, in spec/services/trophy_beaten_notice_spec.rb: "names the species in lower case under its category title, with whole inches for a length record" and "rounds a weight record to one decimal, in pounds". Results of `bin/mutation-test`:
  - The two new subjects: 108 mutants, 100.0% (rule: 51 killed, 1 equivalent; job: 56 killed).
  - The catch.rb and trophy_awarder.rb subjects: 50 mutants, 100.0% (4 existing equivalents).
- Criterion 2: both app paths are in `.github/workflows/mutation.yml` `paths:`. Main stopped listing spec paths there after 8375678, so the job spec path from that hunk was left out on purpose. `ruby script/ci/workflow_policy.rb` printed OK. actionlint and zizmor are not installed locally; CI's workflow-lint passed.
- Red first: there was no app code to change. The 13 surviving mutants on current main were the failing evidence (`bin/mutation-test --subject app/services/trophy_beaten_notice.rb`: "FAILED: 13 surviving mutant(s)").
- Other checks: `bin/rubocop` on the spec found no offenses; `bin/app-map --check` printed OK. With SPEC_CLOCK utc-midnight, month-end, year-end and leap-day, the spec gave 22 examples, 0 failures each time.
- Files: config/mutation.yml, .github/workflows/mutation.yml, spec/services/trophy_beaten_notice_spec.rb.
- For the reviewer: the spec addition goes beyond the 8375678 hunks. It was needed for 100% because of code that main added later.
