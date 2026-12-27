---
id: S2F-135
title: Unit specs pin what DbIntegrity::SafeConstraints deletes and builds, on scratch tables only
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-091             # the work/ideas.md entry this came from
branch: card/S2F-135-safe-constraints-specs
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-123, S2F-126, S2F-127, S2F-128, S2F-132]   # docs/app_map.yml (platform specs list); split from S2F-128 at gate 1
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, migration]   # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 381
---

## Why
`DbIntegrity::SafeConstraints` (`lib/db_integrity/safe_constraints.rb`) is mixed into the constraint migrations so
they can run unattended on the live database: each helper first deletes the rows a constraint forbids (NULLs,
orphans, duplicates), then adds the constraint, and must be safe to re-run after a failure part-way through. It is
the code that deletes production rows during a release, and I-091 lists it as having no spec of its own: only the
migration specs (`spec/migrations/join_table_constraints_spec.rb` and friends) reach it, through specific
migrations. A regression in one helper (keeping the wrong duplicate, deleting NULL foreign keys, leaving
`lock_timeout` set, logging row data) would show up only if a migration spec happened to seed that case. This card
adds tests only and pins how the module behaves today. It was split out of S2F-128 at gate 1 because it is the
riskiest spec in I-091 (non-transactional, schema DDL).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

The module has no UI and no request path, so only the unit level applies. Every example is in one new file,
`spec/lib/db_integrity/safe_constraints_spec.rb`, and runs against tables in a throwaway Postgres schema (see
Design decisions), never the app's real tables.

1. `enforce_not_null`: on a scratch table with NULL rows, it deletes those rows and leaves the column NOT NULL with
   no `<table>_<column>_not_null` check constraint left over. Run a second time, it changes nothing and raises
   nothing. If a run stopped after adding the NOT VALID check, the next run finishes the job.
   Verify: unit: `spec/lib/db_integrity/safe_constraints_spec.rb` "enforce_not_null deletes NULL rows, sets NOT NULL, drops its check and is re-runnable"
2. `enforce_foreign_key`: it deletes rows that point at a missing parent, keeps rows whose key is NULL and rows with
   a valid parent, and leaves the foreign key validated. Run a second time, it is a no-op.
   Verify: unit: `spec/lib/db_integrity/safe_constraints_spec.rb` "enforce_foreign_key deletes orphans only, keeps NULLs, validates the key"
3. `delete_duplicates` + `build_unique_index`: it keeps the lowest-key row of each duplicate group, ignores rows
   with a NULL in the key columns, builds a valid unique index, and drops and rebuilds an INVALID index of the same
   name. On `ActiveRecord::RecordNotUnique` it retries up to `INDEX_ATTEMPTS` times and then re-raises.
   Verify: unit: `spec/lib/db_integrity/safe_constraints_spec.rb` "dedupes keeping the lowest key and builds a valid unique index, retrying then re-raising"
4. `delete_in_batches`: with `BATCH_SIZE` stubbed to 2 and 5 matching rows, it removes all 5, returns 5, and logs
   the line "<table>: removed 5 row(s) <description>", with no row values in it.
   Verify: unit: `spec/lib/db_integrity/safe_constraints_spec.rb` "delete_in_batches removes every batch and logs only a count"
5. `with_lock_retries`: it retries on `ActiveRecord::LockWaitTimeout` up to `LOCK_ATTEMPTS` times (with
   `LOCK_RETRY_SLEEP` stubbed to 0) and then re-raises. After success and after failure alike, `SHOW lock_timeout`
   reads the same value as before the call.
   Verify: unit: `spec/lib/db_integrity/safe_constraints_spec.rb` "with_lock_retries retries, gives up after LOCK_ATTEMPTS, and always resets lock_timeout"
6. `build_lookup_index`: it builds a plain index concurrently. If the table does not exist, it logs that and builds
   nothing.
   Verify: unit: `spec/lib/db_integrity/safe_constraints_spec.rb` "build_lookup_index builds a plain index and skips a missing table"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Tests only. Do not change `lib/db_integrity/safe_constraints.rb`, any migration that includes it, `db/` or any
  other app code. If an example shows a bug, do not assert the wrong behaviour and do not fix it. Record it under
  `## Dev` in this card as a finding.
- Isolation: copy the pattern of `spec/migrations/join_table_constraints_spec.rb` (and
  `spec/migrations/activity_timestamp_indexes_spec.rb`). Tag the group `:without_transaction`, set
  `self.use_transactional_tests = false`, and create a scratch Postgres schema with its own name (e.g.
  `safe_constraints_spec`) in an `around` hook, point `connection.schema_search_path` at it, and restore the
  original path and drop the schema (`CASCADE`) in an `ensure`. Add an `after(:all)` that fails if the schema still
  exists or the search path still names it. Create every table with raw SQL inside the scratch schema. Never read
  from or write to the app's real tables.
- Include `DbIntegrity::SafeConstraints` into a bare `ActiveRecord::Migration[8.0]` subclass defined in the spec
  (the version the repo's recent migrations use), with `disable_ddl_transaction!` as the module requires, and capture
  `say` output (override `say` on the instance to append to an array) instead of printing it. Assert log lines on
  that array.
- Simulate `RecordNotUnique` and `LockWaitTimeout` with `allow(...).to receive(...).and_raise` on the migration
  instance's `add_index` / `with_lock_timeout`. Do not hold a real lock from a second connection; the migration
  specs already do that.
- Stub constants with `stub_const('DbIntegrity::SafeConstraints::BATCH_SIZE', 2)` and
  `stub_const('DbIntegrity::SafeConstraints::LOCK_RETRY_SLEEP', 0)`. Add no `sleep`, `skip`, `pending` or retry.
- Seed rows with values that carry no meaning (integers, short fixed strings). Criterion 4 asserts the log line
  contains none of the seeded values.
- App map: `spec/lib/db_integrity/safe_constraints_spec.rb` is not matched by any `platform` glob today
  (`lib/db_integrity/**` is under `code:`, and `spec/lib/*` files are listed one by one), so add it to the
  `platform` feature's `specs:` list in `docs/app_map.yml` in the same PR (`bin/app-map --check` fails otherwise).
  Change nothing else in the map.
- No coverage-floor change (`spec/coverage/floor.rb` untouched).
- `hard_stop: []`. Calling existing delete helpers on scratch tables in the test database is not
  `user_data_deletion` (that category is migrations, rake tasks, seeds and production data; same reasoning as the
  judge's ruling on S2F-127's purge spec). Adding a migration, touching `db/` or pointing the spec at a real table
  would make it one.

## Out of scope
- Any change to `DbIntegrity::SafeConstraints`, the constraint migrations, `lib/tasks/db_integrity.rake` or
  `db/schema.rb`.
- The existing migration specs under `spec/migrations/` (do not move or edit their examples; some overlap is fine).
- The other I-091 classes (S2F-126, S2F-127, S2F-128).
- `spec/coverage/floor.rb`, `config/mutation.yml`, `.github/`, `bin/verify`, gate scripts, `.claude/`.

## Notes for the developer
- Code: `lib/db_integrity/safe_constraints.rb` (`enforce_not_null`, `enforce_foreign_key`, `build_unique_index`,
  `build_lookup_index`, `delete_duplicates`, `delete_in_batches`, `with_lock_retries`/`with_lock_timeout`, and the
  catalog helpers they use). Isolation pattern: `spec/migrations/join_table_constraints_spec.rb`.
- Catalog lookups resolve names through the search path (`to_regclass`), which is why the scratch schema must be
  first on `schema_search_path` for every call.
- `with_lock_timeout` ends with `RESET lock_timeout`, so "same as before" holds against the session default. Read
  `SHOW lock_timeout` before and after each call rather than hard-coding a value.
- The default row key is `ctid`; for "keeps the lowest key" use a table with an `id` and pass `key: 'id'`, so the
  kept row is predictable. Add one `ctid` case only if it can be asserted without relying on physical order.
- Invariants: counts-only logs (`docs/operations.md` signal rule: no row data in signals), which criterion 4 pins.
  Spot privacy, feed seed/anchor, Skipper caps and `ensure_eula!` are not touched. Prosopite only scans controller
  actions, so it does not apply.
- `:without_transaction` examples are slower and must not leak state to other files: QA step before handing over
  is `bin/spec-for spec/lib/db_integrity/safe_constraints_spec.rb` and
  `bin/flake-detect rspec --runs 5 -- spec/lib/db_integrity/safe_constraints_spec.rb`, leaving no scratch schema,
  table or `lock_timeout` change behind and needing no prosopite allowlist change.

## Log
- 2026-12-21 refiner: created at gate 1 round 1 by splitting S2F-128 (its old criteria 5-10, the scratch-schema isolation rules and the app_map line), as the judge asked; idea I-091.
- 2026-12-21 judge: approve (gate 1 round 1): 6 observable criteria in one new spec/lib/db_integrity/safe_constraints_spec.rb; scratch schema with ensure-drop and an after(:all) leak check, raw-SQL scratch tables only, Migration[8.0] matches db/migrate, raised errors simulated with stubs, constants stubbed, counts-only log pinned; app_map platform specs line needed (spec/lib files are listed one by one). Not user_data_deletion (scratch tables in the test DB); pointing at a real table or touching db/ would make it one. flag none, hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/381 (branch `card/S2F-135-safe-constraints-specs`, head `863b7304`), assigned to scottmascio2115.
- Quick checks passed on 2026-12-21: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/test-hygiene`, `bin/app-map --check`, `bin/spec-for --no-system`, `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day (16/16 each), `bin/flake-detect rspec --runs 5 -- spec/lib/db_integrity/safe_constraints_spec.rb` (same result in every run). After the runs, `pg_namespace` has no `safe_constraints_spec`.
- `CI gate` on 863b7304: green (completed success).
- Red first: there is no red run from before the code, because the card only adds tests for a module that already exists and must not change. Instead, I injected faults into `lib/db_integrity/safe_constraints.rb` one at a time on a local copy (restored each time, never committed) and ran `bin/rspec spec/lib/db_integrity/safe_constraints_spec.rb --seed 1`. Each fault turned the spec red:
  - remove the final `remove_check_constraint`: 3 failures (criterion 1 examples)
  - drop `IS NOT NULL AND` from the orphan clause: 1 failure ("enforce_foreign_key deletes orphans only, keeps NULLs, validates the key")
  - remove `validate_foreign_key`: 1 failure (same)
  - `ORDER BY key DESC` in delete_duplicates: 2 failures (criterion 3)
  - drop the NULL filter in delete_duplicates: 3 failures (criterion 3 + ctid)
  - `break` after one batch: 2 failures (criterion 4)
  - add row payloads to the removal log line: 10 failures (criterion 4 among them)
  - `raise` with no index retry: 2 failures; `INDEX_ATTEMPTS + 1`: 1 failure (criterion 3)
  - never drop an INVALID index: 2 failures (criterion 3 INVALID + criterion 6 INVALID)
  - remove `RESET lock_timeout`: 7 failures (criterion 5 + every helper example, via the per-example lock_timeout check in the `around` hook)
  - `raise` with no lock retry: 2 failures (criterion 5)
  - `unique: true` in build_lookup_index: 2 failures; ignore the missing-table guard: 1 failure (criterion 6)
- bin/e2e: not applicable (no UI and no request path; unit level only, per the card).
- Files: `spec/lib/db_integrity/safe_constraints_spec.rb` (new, 16 examples), `docs/app_map.yml` (one line added to the `platform` specs).
- For the reviewer:
  - Isolation follows `join_table_constraints_spec.rb`. The spec is tagged `:without_transaction` with `use_transactional_tests = false`. The `around` hook creates the scratch schema and always restores the search path, resets `statement_timeout` and drops the schema in `ensure`. I added one thing to that pattern: the hook resets `lock_timeout` before each example and raises if the example leaves it changed. Without that, a missing reset was caught only by `after(:all)`, depending on order. `after(:all)` checks the schema, the search path, and `pg_settings.setting <> reset_val` for `lock_timeout`.
  - The INVALID indexes are real ones, made by a `CREATE UNIQUE INDEX CONCURRENTLY` over duplicates. That build fails and leaves the index behind; the test does not touch `pg_index`.
  - `RecordNotUnique` and `LockWaitTimeout` are simulated with stubs on `add_index`/`with_lock_timeout`, or by raising from the block. No second connection holds a lock.
  - Findings: none. Every helper behaved as its comments and the card describe.

## Review
History: round 1 (this one).

Verdict: approve

Reviewed `git diff 0bb0e761 863b7304` (merge-base = origin/main 0bb0e761; head 863b7304): `docs/app_map.yml` +1 line, `spec/lib/db_integrity/safe_constraints_spec.rb` new (410 lines). `CI gate` on 863b7304: completed/success.

Findings: none.

Isolation (as the orchestrator asked): the spec only ever works in the throwaway `safe_constraints_spec` schema, and that schema is always dropped. The `around` hook drops any leftover schema and recreates it. It sets `schema_search_path` to the scratch schema alone, so `public` cannot be reached by unqualified names. Every table is raw-SQL `CREATE TABLE` inside it, and nothing in the file qualifies `public.` or names an app table. The `ensure` restores the search path and `statement_timeout`, drops the schema `CASCADE` and clears the schema cache. No global `after` hook in `spec/support` touches the DB while the path points at scratch, and the `:without_transaction` path in `spec_helper.rb` just runs the example. Checked in my own run (detached worktree, own DB `spot2fish_test_rev135`): 16/16 green; afterwards there is no `safe_constraints_spec` namespace, `users` is untouched (0 rows), and no scratch table names exist in `public`. I deleted the ensure-drop from a local copy and ran it: the `after(:all)` guard raised "did not restore the database: [\"safe_constraints_spec\"]" and rspec exited 1, so a leak fails the run.

Criteria: 1-6 each have the named example plus edge examples (NOT VALID resume, leftover check, ctid paths, INVALID rebuild, exact-batch boundary, non-lock error resets lock_timeout). Constants are stubbed with `stub_const`, and the raised errors are stubbed only on `add_index`/`with_lock_timeout` or raised from the block, as the design says. The spec has no `sleep`, `skip`, `pending` or retry. I injected my own faults into the module and each one turned the spec red: keep-highest (2), no `RESET lock_timeout` (7), orphan clause without the NULL guard (1), single batch (2), `INDEX_ATTEMPTS + 1` (1), `LOCK_ATTEMPTS - 1` (2), no INVALID drop in `build_lookup_index` (1). `bin/app-map --check` OK; rubocop clean. Scope: no change to the module, migrations, `db/`, the floor, mutation config or the gates.

Test-driven: the card is tests-only for code that already exists and must not change, so a single commit is expected. `## Dev` replaces red-first with a fault-injection list, and I reproduced it above. No user-visible criterion, so no e2e test or route entry applies.

Optional:
- Removing `validate_check_constraint` from `enforce_not_null` still passes, because `SET NOT NULL` scans anyway. This is not a criterion. A later card could assert that the check is validated (for example by stopping after that step) if the no-long-scan property matters.

Review-only principles: 1 ok (no coordinates; seeded values are meaningless integers/strings) · 2 n/a · 3 ok (no disables added) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 ok (no backfill or migration added; spec harness only, test DB scratch schema) · 9 ok (fault injection reproduced; stubs only simulate DB errors, never the helper under test) · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1 (this one).

Worktree `/home/user/wt/qa-S2F-135` (detached, own DB `spot2fish_test_qa135`, truncated after seed). Branch head checked: 863b7304 (`CI gate` success, `Tests accompany code` success; no app/lib lines changed, so changed-lines coverage and mutation do not apply; `lib/db_integrity` is not in `config/mutation.yml`). After the runs `pg_namespace` has no `safe_constraints_spec` and `public` has no scratch tables.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | enforce_not_null | pass | "enforce_not_null deletes NULL rows, sets NOT NULL, drops its check and is re-runnable" + NOT VALID resume + leftover-check examples. QA added "enforce_not_null adds the check NOT VALID before deleting and validates it before SET NOT NULL" (kills: no `validate_check_constraint`, delete before check) |
| 2 | enforce_foreign_key | pass | "enforce_foreign_key deletes orphans only, keeps NULLs, validates the key". QA added "enforce_foreign_key adds the key before deleting orphans and honours on_delete" (kills: `on_delete` dropped, orphans deleted before the key) |
| 3 | delete_duplicates + build_unique_index | pass | "dedupes keeping the lowest key and builds a valid unique index, retrying then re-raising" + INVALID rebuild + ctid. QA "builds and drops indexes concurrently" kills a non-concurrent unique build / INVALID drop |
| 4 | delete_in_batches | pass | "delete_in_batches removes every batch and logs only a count" (BATCH_SIZE 2, 5 rows, exact line, no seeded value in any log line) + exact-batch boundary |
| 5 | with_lock_retries | pass | "with_lock_retries retries, gives up after LOCK_ATTEMPTS, and always resets lock_timeout" + stubbed `with_lock_timeout` count + non-lock error; the `around` hook also fails any example that leaves lock_timeout changed |
| 6 | build_lookup_index | pass | "build_lookup_index builds a plain index and skips a missing table". The card says "concurrently", but no example proved that until QA added "builds and drops indexes concurrently" (kills: `algorithm: :concurrently` removed from add_index/remove_index) |

Fault injection (local only, reverted): 7 faults survived the developer's 16 examples or had not been tried. 5 of them survived (non-concurrent lookup build, non-concurrent unique build, non-concurrent INVALID drop, no `validate_check_constraint`, `on_delete` ignored). The other 2 were reorders that had not been tried (NULLs deleted before the check, orphans deleted before the FK). All 7 fail against the 19 examples. Pushed test-only commit 028ba8b1 (3 examples in `spec/lib/db_integrity/safe_constraints_spec.rb`); the orchestrator should re-score risk on the new head.

Ran: `bin/rspec` on the file (19/19); `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day, random order (19/19 each); `bin/flake-detect rspec --runs 5` (stable); `bin/test-hygiene` clean; rubocop clean; `bin/verify --fast` passed; `bin/spec-for` over the spec, the module and `docs/app_map.yml` (2128 examples, 0 failures, 63 pending). Full `bin/verify` not run (CI gate on the new head is the full run). Not applicable: UI, e2e, flag (none), iOS (false), signed-out/blocked paths (no request path).

Verdict: pass

## Risk
History: round 1 (this one).

Verdict: auto_merge
- Tier low; 12 structural points (size factor only), 2 files, 482 lines (new spec file + one `docs/app_map.yml` line). `bin/risk-score` exit 0.
- Changed-line coverage: 100% (0/0 executable lines; no app/lib code changed), tier needs 80%.
- Specs: `spec/lib/db_integrity/safe_constraints_spec.rb` 19/19 green locally at 028ba8b1 (own DB `spot2fish_test_risk135`); `spec/migrations` run alongside. Full suite not run locally (mapped specs only); `CI gate` is the full run.
- CI: `CI gate` on 028ba8b1 completed/success.
- Hard stops: none. Scratch schema only, no db/ or migration change.
- Gaps: none.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 381), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
