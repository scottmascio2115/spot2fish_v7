---
id: S2F-037
title: The trophy-beaten notice code is mutation-tested on every PR that touches it
status: needs_scott        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
pr: null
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
