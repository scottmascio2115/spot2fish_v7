---
id: S2F-188
title: Runtime smoke accepts Sentry cron check-ins, so the 10-minute OperationsCheck no longer turns main red
status: approved
idea: I-074
branch: card/S2F-188-runtime-smoke-allows-check-ins
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: [gate_integrity]
overlaps: []
fixes_release: S2F-187
release_attempt: 1
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
I-074 / I-152: `script/runtime_smoke/sentry_stage.rb`'s "only events, transactions, sessions and client reports were sent" check fails whenever the OperationsCheck recurring task's Sentry cron check-in (every 10 minutes) lands in the Sentry stage. On 2026-12-23 18:41Z it turned main's CI gate red on 1f294148 (bootsnap security fix, S2F-187), so Heroku never deployed it and the release order froze. Fourth occurrence.

## Acceptance criteria
1. A `check_in` envelope item is accepted by the item-type check; an unknown item type still fails it; the secret-leak checks still scan check_in items.
   Verify: unit: spec for sentry_stage (existing spec file or new spec/script/runtime_smoke/sentry_stage_spec.rb): check_in passes, unknown type fails, a secret inside a check_in payload fails.
2. `ruby script/runtime_smoke.rb` style run (or the spec harness the repo uses) still passes.
   Verify: CI "Runtime smoke" green.

## Design decisions
- Add `check_in` to the allowed item types only; nothing else loosened. Update the check's label text to list check_in.
- Gate file: Scott merges (gate_integrity).

## History
- 2026-12-23 19:15Z orchestrator: created from I-074 / I-152 after the freeze on main.
