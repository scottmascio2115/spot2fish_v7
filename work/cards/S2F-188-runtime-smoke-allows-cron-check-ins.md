---
id: S2F-188
title: Runtime smoke accepts Sentry cron check-ins, so the 10-minute OperationsCheck no longer turns main red
status: released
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
risk: hard_stop/low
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/451 (head c9df5d26, branch card/S2F-188-runtime-smoke-allows-check-ins from origin/main 1f294148; assigned to scottmascio2115). Gate file: Scott merges (stated in the PR body).
- Quick checks (2026-12-23): `bin/verify --fast` passed (2424 examples, 0 failures, 97 pending; after `yarn build`/`yarn build:css` in the fresh worktree, because the first run failed only because sassc/assets were missing); `bin/lint` passed; `bin/app-map --check` OK; `bin/tests-accompany-code --base origin/main` OK; `ruby script/ci/workflow_policy.rb` OK. The new spec passes under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (it creates no dated records).
- CI gate on c9df5d26: green (all checks success, including "Runtime smoke (production boot behind Puma)").
- Red first:
  - `bin/rspec spec/sentry/runtime_smoke_sentry_stage_spec.rb` (commit 2ebd6148, spec only) gave 5 examples, 1 failure. `with a cron check_in item from the OperationsCheck monitor passes...` failed with `RuntimeSmoke::Failure: only events, transactions, sessions and client reports were sent (check_in, client_report, event, sessions, transaction)`, the same failure main's CI showed. The unknown-type example and both leak-check-on-check_in examples passed before the fix. That is expected: they pin behaviour that must not change.
- bin/e2e: not applicable (CI script, no route or UI).
- Files: `script/runtime_smoke/sentry_stage.rb` (`check_in` added to `ALLOWED_ITEM_TYPES` with a comment naming its source, `OperationsCheck#check_in`; check label now lists cron check-ins; label interpolation moved to a local to fit 120 columns), `spec/sentry/runtime_smoke_sentry_stage_spec.rb` (new; already covered by platform's `spec/sentry/**` glob, so app_map is unchanged).
- Reviewer: nothing else is loosened. The leak check still serialises every item, check_in included. The spec drives the real `SentryStage.inspect_event` with a fake listener and stubs `RuntimeSmoke::LOG_DIR` to a tmpdir. The spec file is next to the other Sentry specs instead of at the card's suggested `spec/script/runtime_smoke/` path, so no new app-map entry was needed.

## Risk
Verdict: hard_stop

Scored 2026-12-23, head c9df5d26 against origin/main 1f294148.

- Tier: low. Structural points: 0 (no factors). 2 files, 103 changed lines.
- Changed-line coverage: script reports 100% of 0 executable lines (0/0); tier needs 80%. The figure says nothing about `script/runtime_smoke/sentry_stage.rb`; its evidence is the new spec.
- `bin/risk-score`: `auto_merge`, exit 0, no hard stops, no gaps. Raised by the scorer to `hard_stop` (below).
- Gaps: none for QA.
- Hard stops:
  1. `gate_integrity`: `script/runtime_smoke/sentry_stage.rb:23` adds `check_in` to the item types the runtime smoke accepts, which loosens an assertion in a CI gate (runtime smoke feeds `CI gate`). The card's front matter already declares this stop. The script's `gate_integrity` patterns did not flag the file. Scott merges.
- Review note: only the item-type allowlist is widened (and its label, lines 228-229). The spec covers an unknown type still failing and secrets or coordinates in a `check_in` item still failing the leak check.
- CI on c9df5d26: `CI gate` success; no failed checks (the "Already passed on its pull request?" jobs are skipped). "Runtime smoke (production boot behind Puma)" success.
- Local: only `spec/sentry/runtime_smoke_sentry_stage_spec.rb` was run, as requested (5 examples, 0 failures). The full `bin/rspec` was not run locally; the suite result comes from CI.
- PR 451: open, mergeable state clean at scoring time.

## Review
Round 1 (2026-12-23), PR 451, head c9df5d26, base 1f294148 (= origin/main).

Verdict: approve

Findings: none.

Checked:
- Diff is two files: `script/runtime_smoke/sentry_stage.rb` (`check_in` appended to `ALLOWED_ITEM_TYPES`, label text updated, label interpolation moved to a local) and the new `spec/sentry/runtime_smoke_sentry_stage_spec.rb`. No other allowed type, check, threshold, workflow or `script/ci/` file changed; nothing else is loosened.
- Leak check unchanged: `everything = JSON.generate(listener.items)` still serialises every item, check_in included. Mutant that drops check_in items from the leak scan is killed by the two check_in leak examples (2 failures).
- Unknown type still fails: mutant that makes the type check always true is killed by the `profile` example (1 failure). The example asserts on the failure message naming the type.
- Red first is real: spec-only commit 2ebd6148 precedes fix c9df5d26; running the new spec against the pre-fix stage file gives 5 examples, 1 failure (the check_in example), matching `## Dev`.
- CI: `CI gate` success on c9df5d26, including "Runtime smoke (production boot behind Puma)" success. All other check runs success; the only skipped ones are the "Already passed on its pull request?" helpers.
- Card scope matches; Source of I-074 is orchestrator (not triager/feedback/release); no new host, env read, route or surface. App map: the spec sits under the platform's `spec/sentry/**` glob; `bin/app-map --check` passes.
- Gate integrity: this is a runtime-smoke gate file (`hard_stop: [gate_integrity]`); it widens the accepted item types by exactly the one type the card names and does not change what counts as a failure otherwise. Scott merges.

Optional: the card suggested `spec/script/runtime_smoke/sentry_stage_spec.rb`; the chosen `spec/sentry/` path is fine and avoids an app-map entry.

Review-only principles: 1 ok (no new location surface; coordinates only used as leak-check secrets in the spec), 2 n/a, 3 ok (no disabled checks), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (each example fails without the change or pins behaviour shown by mutation; the real `inspect_event` runs, only the listener and LOG_DIR are faked), 10 n/a, 11 n/a, 12 ok.

## QA
Round 1 (2026-12-23), worktree /home/user/wt/S2F-188 at c9df5d26, TEST_DATABASE_NAME=spot2fish_test_s2f188.

Result: pass

- `bin/rspec spec/sentry/runtime_smoke_sentry_stage_spec.rb`: 5 examples, 0 failures.
- Against the pre-fix stage file (1f294148): 5 examples, 1 failure (check_in example), as criterion 1 requires.
- Mutation checks (stage file restored after each): leak scan skipping check_in -> 2 failures; type check disabled -> 1 failure.
- `bin/verify --fast`: passed, 2424 examples, 0 failures, 97 pending (Azurite-dependent).
- Criterion 2: CI "Runtime smoke (production boot behind Puma)" success on c9df5d26; `CI gate` success.
- e2e: not applicable (CI script, no route or UI).

## Release
Release-watcher, 2026-12-24:
- Merged by Scott 2026-12-23T23:41:33Z, PR https://github.com/scottmascio2115/spot2fish_v7/pull/451, as main c9546bda062c2a7b8bc391e32d40c0f7a429fc7a. Previous release (rollback target): v288 (5ee046d222ab54d4b4fb9553cd9d817ac262dacf).
- `CI gate` on c9546bda: success at 23:43:47Z (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51465817739/job/159042349463).
- Heroku v289 released 2026-12-23T23:45:24Z. It also carries S2F-187 (1f294148).
- Post-deploy gate: success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51466507319, attempt 1, 26 curl checks, 73 Playwright passed).
- Sentry watch: healthy, 23:45:24Z to 2026-12-24T00:16:10Z (three 8-minute windows, 5 checks each, verdicts at 23:59:54Z, 00:08:03Z, 00:16:10Z). The latest `monitor.yml` run (2026-12-23T18:11Z) predates the release.
- Nothing rolled back, no flag changed, no new fix idea. The release freeze from S2F-187 ends with this release.
- Status: released.
