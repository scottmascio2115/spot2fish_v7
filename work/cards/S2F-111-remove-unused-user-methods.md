---
id: S2F-111
title: Remove three unused User methods (official_accounts, liked?, angler_details?)
status: in_review
idea: I-073
branch: card/S2F-111-unused-user-methods
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: [gate_integrity]   # deletes test examples; Scott approved 2026-12-19 ("sure", via project chat)
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 355
---

## Why
Dead code in app/models/user.rb: `User.official_accounts`, `#liked?` (one query per call, an N+1 trap) and `#angler_details?` have no callers in app, lib, config, script, ios, docs or e2e. Idea I-073.

## Acceptance criteria
1. The three methods are gone and nothing calls them.
   Verify: unit: spec/models/user_spec.rb, spec/models/user_profile_spec.rb green; grep finds no callers
2. The feed like system specs still prove the like was saved.
   Verify: e2e/system: spec/system/feed_spec.rb like examples (Like.exists?)

## Design decisions
- Delete the two model examples for the removed methods (Scott approved deleting them).
- Keep `scope :official` and `#follow_official_accounts`.

## Out of scope
- Other User cleanup.

## Notes for the developer
- user.rb is in the auth risk area: expect a higher tier from bin/risk-score.

## Log
- 2026-12-19 orchestrator: created from I-073 after Scott's approval; developed by orchestrator. Model + job specs green (46), rubocop clean.
