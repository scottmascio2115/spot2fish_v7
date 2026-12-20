---
id: S2F-073
title: The upgrade-path check accepts exactly one documented table drop (trip_emails), and the runbook's schema-rollback section stops naming a fixed baseline
status: deploying        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-043
branch: card/S2F-073-upgrade-path-accepts-trip-emails-drop
depends_on: []          # independent of the app code; must merge before S2F-074
touches_schema: false   # no migration; changes how the CI scripts judge one
ios: false
flag: none              # CI and migration tooling only; nothing an angler sees
hard_stop: [gate_integrity]   # edits bin/ci-upgrade-path (a bin/ci-* gate file), docs/deploy_runbook.md (gate doc) and the upgrade-path judges. NOT covered by Scott's 2026-12-17 approval (that names the dead invite code and the drop itself): needs Scott at gate 1, see Open questions.
overlaps: [S2F-074]     # S2F-074 relies on these rules; S2F-062 adds a migration the upgrade path replays (no shared file)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/low
pr: 326
---

## Why
S2F-074 drops `trip_emails` (Scott approved 2026-12-17, I-043 slice 3). Today's CI cannot pass any
table drop, by design, and three of its checks would fail on it for reasons that are not about the
drop being unsafe:

- `bin/ci-upgrade-path` still starts from `DEPLOYED_SHA` 954fc19 (July), so
  `20261210230002_index_trip_emails_on_email` is pending there and step 6b replays it after every
  migration has run: `build_lookup_index :trip_emails` on a dropped table raises. Step 6c then
  plants an INVALID `index_trip_emails_on_email` on a table that no longer exists, so its planted
  count is wrong.
- `script/upgrade_path/sql_audit.rb` calls any `DROP TABLE` "unsafe on a live table".
- `script/upgrade_path/verify_data.rb` fails any table that is gone after the migrations and
  expects `trip_emails`' 3 seeded rows to be unchanged.

This card teaches those checks about one named, documented drop, the way they already name the
documented clean-ups (`CLEANED_UP`, `REWRITTEN`), and keeps every other table and statement judged
exactly as today. It is written so it passes before and after the drop, so it can merge first and
S2F-074 (the migration and its rollback baseline) touches no gate file.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. The SQL audit allows `DROP TABLE trip_emails` (with or without `IF EXISTS`) only when it runs under a `lock_timeout`; the same statement with no `lock_timeout` is still reported, and `DROP TABLE` of any other table is still unsafe.
   Verify: unit: `spec/upgrade_path/sql_audit_spec.rb` new "allows the documented drop of trip_emails under a lock_timeout", "notes the documented drop when it runs with no lock_timeout", "still calls a drop of any other table unsafe"
2. The data check accepts `trip_emails` being gone after the migrations, and only that table; if `trip_emails` is still there, its rows must be unchanged as today; any other table that disappears still fails.
   Verify: unit: `spec/upgrade_path/verify_data_spec.rb` new "accepts trip_emails dropped by the migrations", "still requires trip_emails' rows unchanged when it is kept", "fails any other table that is gone"
3. Re-running a lookup-index migration whose table a later migration dropped does nothing and says so, instead of raising; on an existing table it still builds, and rebuilds an INVALID index, as today.
   Verify: unit: `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb` new "IndexTripEmailsOnEmail is a no-op once trip_emails is gone" (drops the scratch `trip_emails` table, runs the migration's `up`, expects no error and no index) plus the existing examples unchanged
4. The upgrade path no longer plants an INVALID `index_trip_emails_on_email`; every other lookup index in the list is still planted and must be dropped and rebuilt.
   Verify: CI: `Upgrade path` workflow (`bin/ci-upgrade-path`) green on the PR, its log showing 5 planted INVALID lookup indexes, all 5 dropped and rebuilt
5. Nothing else about the upgrade path or rollback checks changes: same seed, same deployed commit, same rules for every other table.
   Verify: CI: `Upgrade path` and `Rollback safety` green; `spec/upgrade_path/**` and `spec/migrations/**` green with no existing example edited
6. The runbook's "Rolling the schema back" section stays true when the rollback baseline moves (S2F-074 moves it): it no longer names 954fc19 or a fixed list of what a schema rollback destroys, and instead points at `db/rollback_safety.yml` and the spec that pins the losses.
   Verify: review of `docs/deploy_runbook.md` against `spec/migrations/rollback_roundtrip_spec.rb` (doc-only; no test can read prose)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One named list, written twice on purpose like the existing literals: `DROPPED = %w[trip_emails].freeze` in `script/upgrade_path/sql_audit.rb` and `DROPPED_TABLES = %w[trip_emails].freeze` in `script/upgrade_path/verify_data.rb`, each with a comment: "Tables a contract-step migration is documented to drop, after the code stopped using them (I-043: S2F-072 stopped all use, S2F-074 drops it; Scott approved deleting its rows 2026-12-17). Add a table here only with that approval."
- `sql_audit.rb`: in `judge`, a `DROP TABLE [IF EXISTS] <name>` whose table is in `DROPPED` is not "unsafe"; if `statement.lock_timeout` is false it gets the same per-migration note as a brief exclusive lock with no `lock_timeout` (so it still fails). `TRUNCATE` and `LOCK TABLE` are unchanged. Every other `DROP TABLE` stays unsafe.
- `verify_data.rb`: `structure` skips the "table is gone" failure only for a table in `DROPPED_TABLES`; `migrated` compares such a table's rows only when it still exists after the migrations. `CONTENT`, `CONTENT_COUNTS` (the seed must still hold 3 `trip_emails` rows, so the drop runs over real rows) and every other rule unchanged.
- `lib/db_integrity/safe_constraints.rb#build_lookup_index`: first line `return say("#{table}: table is gone (dropped by a later migration), no index to build") unless table_exists?(table)`. Nothing else in the module changes. No old migration file is edited (`bin/migration-guard` forbids it).
- `bin/ci-upgrade-path`: remove only the `index_trip_emails_on_email:trip_emails` line from `lookup_indexes`. `DEPLOYED_SHA` is not moved here (moving it means rewriting `seed.sql` for the constraints the newer schema already has: a separate piece of work, see Out of scope).
- `script/upgrade_path/seed.sql`: unchanged; it loads into the deployed schema, which still has `trip_emails`.
- `docs/deploy_runbook.md`, section "Rolling the schema back (last resort, owner only)": replace "every migration since `954fc19` has a working `down`" with "every migration newer than `deployed_release` in `db/rollback_safety.yml` has a working `down`", and replace the sentence listing what it destroys with "What it destroys for good, and what it cannot bring back, is pinned per migration in `spec/migrations/rollback_roundtrip_spec.rb` ("loses, and only loses, ..."); read that example before running it. A dropped table (S2F-074: `trip_emails`) comes back empty: its rows were deleted when it was dropped." Nothing else in the file.
- Comments only, no behaviour: `bin/ci-upgrade-path`'s header list item 5 gains "(a table a migration is documented to drop, script/upgrade_path/verify_data.rb DROPPED_TABLES, may be gone)".

- Judge: open question 1: stays `needs_scott`. This card changes what CI accepts as a safe migration (a `DROP TABLE` exception in `script/upgrade_path/sql_audit.rb` and `verify_data.rb`), edits `bin/ci-upgrade-path` and `docs/deploy_runbook.md`, both `gate_integrity` paths in `bin/risk-score`. Scott's 2026-12-17 approval names the dead invite code and the drop, not loosening a gate; a gate that is loosened must be approved by Scott in his own words. The card is otherwise sound (6 observable criteria, real Verify paths, one named table, still requires a lock_timeout, other drops still fail). Question for Scott, one line: "S2F-074's trip_emails drop needs the upgrade-path check to accept that one named drop under a lock timeout, plus a runbook wording fix; OK?" On yes, the judge approves it as written.

## Open questions
1. Scott's 2026-12-17 approval covers deleting the dead invite code and dropping `trip_emails`; it does not name changes to the upgrade-path judges, `bin/ci-upgrade-path` or `docs/deploy_runbook.md`. Without this card S2F-074 cannot pass CI. Proposed answer: ask Scott at gate 1 (one line: "S2F-074's drop needs the upgrade-path check to accept that one named drop; OK?"). The card is built so the exception is one table, under a lock timeout, written twice, with specs that prove every other drop still fails.

## Out of scope
- The migration that drops `trip_emails` (S2F-074).
- Moving the upgrade-path baseline (`DEPLOYED_SHA`, still 954fc19 from July) and the rollback baseline in general. S2F-074 moves `db/rollback_safety.yml` because its own check needs it; moving `DEPLOYED_SHA` needs `seed.sql` rewritten for the constraints the newer deployed schema has. DEFERRED: worth a health idea of its own ("upgrade-path baseline is five months behind production"), not part of I-043.
- Any other part of `docs/deploy_runbook.md`.

## Notes for the developer
- Files: `docs/deploy_runbook.md`, `script/upgrade_path/sql_audit.rb`, `script/upgrade_path/verify_data.rb`, `lib/db_integrity/safe_constraints.rb`, `bin/ci-upgrade-path`, `spec/upgrade_path/sql_audit_spec.rb`, `spec/upgrade_path/verify_data_spec.rb`, `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb`.
- Red first: criteria 1-3's new examples fail today. Criteria 4-5 are proven by the workflows (run `bin/ci-upgrade-path` locally against a scratch `*upgrade*` database if you can; otherwise CI).
- `with_lock_retries` sets `lock_timeout` with `SET lock_timeout = '5s'` (session), which `sql_audit.rb` already tracks as `:session`; S2F-074's drop runs inside it.
- No app code, no route, no view; no spot, AI, feed or N+1 invariant applies.
- `bin/risk-score` will report `gate_integrity` for `bin/ci-upgrade-path`: that is the expected stop for Scott.

## Log
- 2026-12-17 refiner: created (I-043 slice 3, CI prerequisite of the drop found while refining)
- 2026-12-17 judge: needs_scott (gate_integrity not covered by Scott's 2026-12-17 approval: bin/ci-upgrade-path, docs/deploy_runbook.md, and a new DROP TABLE exception in the upgrade-path judges). Card content is approvable as written once Scott says yes. S2F-074 cannot merge until this is merged.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/326 (head 28e3437; assigned to Scott; gate_integrity approved by Scott 2026-12-17, Scott merges)
- Quick checks 2026-12-17, all passed: `bin/verify --fast` (2005 examples, 0 failures), `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code --base origin/main`, `bin/changed-lines-coverage --only ruby` (2/2 lines, 2/2 branch arms). No `app/javascript/` change, so no `yarn test`. Not in `config/mutation.yml`.
- `bin/ci-upgrade-path` run locally (scratch DB `spot2fish_s2f073_upgrade`, dropped afterwards; SKIP_STORAGE_VERIFY=1): green, "INVALID lookup indexes planted (5)", "5 INVALID lookup indexes were dropped and rebuilt", "Upgrade path proven for 22 migrations since 954fc19". (Needed `git fetch --unshallow` in the shared clone: the cloud clone was shallow, so the ancestor check failed first.)
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day: the touched spec files 75 examples, 0 failures each (no dated records).
- CI gate on 28e3437: green (2026-12-17). Upgrade path workflow log: "INVALID lookup indexes planted (5)", "5 INVALID lookup indexes were dropped and rebuilt", "Upgrade path proven for 22 migrations since 954fc19". `Rollback safety` was listed n/a by the gate (its path filter excludes this change: no migration or db/ edit), so criterion 5's Rollback safety half is shown only by it not applying.
- Red first (commit df6bad2, `bin/rspec spec/upgrade_path spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb`, 6 failures):
  - sql_audit_spec "allows the documented drop of trip_emails under a lock_timeout": expected `["drop table on a live table: DROP TABLE trip_emails"].empty?` to be truthy
  - sql_audit_spec "notes the documented drop when it runs with no lock_timeout": same, the drop was called unsafe
  - verify_data_spec "accepts trip_emails dropped by the migrations": got `["trip_emails: table is gone after the migrations", "trip_emails: 2 expected row(s) missing or changed, ..."]`
  - verify_data_spec "fails any other table that is gone": expected not to include a trip_emails failure, got "trip_emails: table is gone after the migrations"
  - verify_data_spec "counts the seeded trip_emails rows before the migrations once the table is dropped": `["trip_emails row count: expected 2, got 0"]`
  - lookup_indexes_and_lock_timeouts_spec "IndexTripEmailsOnEmail is a no-op once trip_emails is gone": `PG::UndefinedTable: relation "trip_emails" does not exist`
  - Passing already (guards against loosening, green before and after): "still calls a drop of any other table unsafe", "still requires trip_emails' rows unchanged when it is kept", "still requires trip_emails to keep its columns when it is kept", "counts the trip_emails rows after the migrations while the table is kept".
- bin/e2e: not applicable (no page, route or browser behaviour).
- Files: `script/upgrade_path/sql_audit.rb`, `script/upgrade_path/verify_data.rb`, `lib/db_integrity/safe_constraints.rb`, `bin/ci-upgrade-path`, `docs/deploy_runbook.md`, `spec/upgrade_path/sql_audit_spec.rb`, `spec/upgrade_path/verify_data_spec.rb`, `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb`.
- For the reviewer:
  1. Beyond the design decisions: `verify_data.rb#sentinels` checked `CONTENT_COUNTS['trip_emails'] = 3` against the AFTER snapshot, which would read 0 once S2F-074 drops the table, so the card's "passes before and after the drop" could not hold. A `DROPPED_TABLES` table that is gone is now counted from the BEFORE snapshot (the seed must still hold 3 rows, as the card asks); while kept it is counted after, as before. Covered by the two row-count examples.
  2. The sql_audit exemption matches only an exact `DROP TABLE [IF EXISTS] trip_emails` (anchored at the end); `CASCADE` or a multi-table drop stays unsafe.
  3. `build_lookup_index`'s guard is a 3-line `unless ... end` instead of the card's one-line modifier: the one-liner is 121 chars and fails `Layout/LineLength`. Same behaviour and message.
  4. Runbook: the paragraph was reflowed to 78 columns after the two sentence replacements; no other wording changed.

## Review
- History: round 1 (this one).

Verdict: approve

Reviewed `git diff 4f3575419b36f56c66db866f6c013f8a1d10b280 28e3437095cd0ed6aef7b5140c6f56999077d8ed` (merge-base = origin/main 4f35754). `CI gate` on 28e3437: success (Upgrade path "Deployed schema migrates to this commit": success; Rollback safety not applicable, no `db/` change).

How narrow the gate loosening is (the question for this review):
- `script/upgrade_path/sql_audit.rb:182`: the exemption matches only a statement that is exactly `DROP TABLE [IF EXISTS] <word>` (anchored with `\s*\z`, quotes already stripped by `parse`), and `judge_drop` exempts only an exact, case-sensitive `trip_emails`. `CASCADE`, a multi-table drop, `public.trip_emails`, and any other table all still reach "drop table on a live table". With no `lock_timeout`, the drop becomes a migration note, and `unguarded_locks?` aborts the script on that (`sql_audit.rb:266`), so the drop still fails. `TRUNCATE`/`LOCK TABLE` on `trip_emails` are unchanged (the spec proves it).
- `script/upgrade_path/verify_data.rb:130`: `dropped?` is true only for `trip_emails` AND only when it is missing from the AFTER snapshot. A kept `trip_emails` gets the full row and column comparison as before (the spec proves it). `unchanged`/`pruned` (re-run and prune comparisons) are untouched, so a table that disappears there still fails. `CONTENT` keeps `trip_emails`, so `seed_is_dirty_enough` still needs seeded rows. The `sentinels` change (count a dropped table from BEFORE) goes beyond the design decisions, but it is needed so the check passes after the drop, and it still requires the 3 seeded rows.
- `bin/ci-upgrade-path:217`: only the `index_trip_emails_on_email` line is removed. `DEPLOYED_SHA` and `seed.sql` are unchanged. The planted count is computed, not hard-coded, and the CI log shows 5 planted and 5 rebuilt. The INVALID rebuild for `IndexTripEmailsOnEmail` on an existing table is still unit-tested (`LOOKUPS` in the lookup-index spec).
- `lib/db_integrity/safe_constraints.rb:97`: the guard is what the card prescribes (written over 3 lines because of `Layout/LineLength`). The rest of the module is unchanged, and no old migration was edited.
- `docs/deploy_runbook.md`: only the "Rolling the schema back" paragraph changed: the two prescribed sentence replacements, then a reflow. `deployed_release` exists in `db/rollback_safety.yml`, and the "loses, and only loses, ..." example exists in `spec/migrations/rollback_roundtrip_spec.rb:103`.
- Hard stop `gate_integrity`: Scott's own approval of this card is recorded in `work/decisions.md:295` ("Yes, allow this one drop"). It is still a `gate_integrity` hard stop whatever this verdict says, and Scott merges.

Test-first: df6bad2 (specs only) comes before 28e3437 (code). `## Dev` has a Red-first line for each new example, plus the guards that were green before and after. No existing example was edited, deleted or loosened. No coverage skips, no mutation.yml change. e2e/request specs: n/a (no route, page or controller).

Findings: none.

Optional:
- `lib/db_integrity/safe_constraints.rb:97`: the missing-table no-op covers every table, not only `DROPPED` ones (the card prescribes this). A future migration that calls `build_lookup_index` with a mistyped table would print a line and carry on. The `db/schema.rb` dump comparison would most likely catch it, but a later card could limit the guard to tables that once existed.
- `spec/upgrade_path/verify_data_spec.rb:212`: `check.send(:sentinels)` calls a private method. It works, but going through `migrated` with a full seed fixture would test the public path.
- `docs/deploy_runbook.md`: "pins both facts" now comes after two sentences about the dropped table, so its referent is a little loose.

Review-only principles: 1 n/a, 2 n/a, 3 ok (no disabled checks added), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a (no migration or backfill; the guard fires no callbacks), 9 ok (each new example failed red or guards an unchanged rule; `stub_const` only shrinks the fixture count, not the logic under test), 10 n/a, 11 n/a, 12 ok.

## QA
- History: round 1 (this one), 2026-12-17, worktree /home/user/wt/S2F-073, test DB spot2fish_test_s2f073qa.

Head tested: 28e3437 (dev) + 7c5a935 (QA, tests only: `spec/upgrade_path/sql_audit_spec.rb`, `spec/upgrade_path/verify_data_spec.rb`). The orchestrator should re-score risk on 7c5a935.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | SQL audit allows only `DROP TABLE [IF EXISTS] trip_emails`, and only under a lock_timeout | pass | Dev's 3 named examples pass. QA added "the edges of the trip_emails exemption" (sql_audit_spec): CASCADE, multi-table and `trip_emails_archive` drops are still unsafe; `SET LOCAL` covers the drop until COMMIT and the next drop gets a note; `SET lock_timeout = '0'` gets a note; a JSON production log is judged the same way. Hand mutations were all killed: allow trailing text (CASCADE/multi caught), prefix match (archive caught), drop the lock_timeout requirement (3 examples caught). |
| 2 | Data check accepts trip_emails gone and only that table; a kept trip_emails is compared row by row | pass | Dev's 3 named examples plus 2 row-count examples pass. QA added (verify_data_spec): a dropped trip_emails does not hide a changed row in `trips`; trip_emails kept but emptied fails; seed still needs trip_emails rows (`CONTENT`) when the table is dropped; `#unchanged` and `#pruned` still fail if trip_emails exists in only one snapshot. Mutations killed: `dropped?` ignoring AFTER (4 examples caught), sentinels always reading AFTER (caught). |
| 3 | A lookup-index replay on a dropped table does nothing and says so; on a live table it still builds and rebuilds INVALID | pass | `lookup_indexes_and_lock_timeouts_spec.rb` "IndexTripEmailsOnEmail is a no-op once trip_emails is gone" asserts the message and that no index exists. Mutations: removing the guard is caught (PG::UndefinedTable), and always returning is caught by 5 existing examples. |
| 4 | Upgrade path plants 5 INVALID lookup indexes, no trip_emails one; all 5 rebuilt | pass | CI job "Deployed schema migrates to this commit" on 28e3437 (job 153940371618): "INVALID lookup indexes planted (5)", "5 INVALID lookup indexes were dropped and rebuilt", "22 migrations, 169 statements, none unsafe", "Upgrade path proven for 22 migrations since 954fc19". |
| 5 | Nothing else changes; no existing example edited | pass | `git diff origin/main...28e3437 -- spec` contains only added lines. `DEPLOYED_SHA` and `seed.sql` are unchanged. Upgrade path is green. Rollback safety was n/a in CI-gate (its path filter excludes this diff: no `db/` change), so its half of this criterion is shown only by it not applying. |
| 6 | Runbook rollback section points at `db/rollback_safety.yml` and the roundtrip spec, and no longer names 954fc19 | pass | The section has 0 mentions of 954fc19. `deployed_release` exists (`db/rollback_safety.yml:11`) and so does "loses, and only loses, ..." (`rollback_roundtrip_spec.rb:103`). Nit (already raised in Review): the closing "pins both facts" now has a loose referent. |

Other checks:
- SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: the card's specs (86 examples) had 0 failures each. No dated records.
- Unhappy paths for a CI script are the edge cases above. There is no UI, flag, route or iOS work, so run-app, e2e and the signed-out/blocked-user checks are n/a.
- Observation, not this card's doing: `bin/rspec spec/upgrade_path` run on its own errors before any example (`uninitialized constant DatabaseCleaner`: these specs require only `spec_helper`). It passes when run alongside a rails_helper spec, as `bin/spec-for` and CI do. This is the same with the branch code, so it is not a regression from this card. It is worth a small health idea.
- Not in `config/mutation.yml`, so no `bin/mutation-test` run (hand mutations above instead). Dev reported changed-lines coverage at 2/2 lines and 2/2 branch arms. "Tests accompany code" was green on 28e3437.
- CI gate on 7c5a935: success (2026-12-17).
- Ran: `bin/spec-for --no-system` (2016 examples, 0 failures, 63 pending: Azurite) and `bin/verify --fast` (passed). The full `bin/verify` was not run: CI gate on the new head is the full proof.

Verdict: pass

## Risk
- History: round 1 (this one), head 7c5a935.

Verdict: hard_stop

- Tier low; 12 structural points (size only); 8 files, 307 lines. Changed-line coverage 100% (2/2 executable lines, `lib/db_integrity/safe_constraints.rb`), tier needs 80%. The other changed Ruby (`script/upgrade_path/*`) is not in the coverage filter; its new examples are in `spec/upgrade_path/*` and passed.
- Hard stops: gate_integrity: `bin/ci-upgrade-path`; gate_integrity: `docs/deploy_runbook.md`. Approved by Scott in `work/decisions.md` (2026-12-17 00:37Z); Scott merges this PR himself. Reported as found.
- CI gate on 7c5a935: completed, success.
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (system specs cannot start Chrome here; CI gate covers them): 4798 examples, 2 failures, 63 pending. Neither touches this diff:
  - `spec/lib/asset_hygiene_spec.rb:26`: the ignored, precompiled `public/assets` in this worktree holds `app_store_qr`/`app_store_badge` copies; a local artefact, no asset is in the diff.
  - `spec/requests/skipper_answer_failures_spec.rb:90`: passes when run alone (see below); order-dependent flake, unrelated to the diff.
  Both pass in CI (gate green), so not scored `red`.
- Sanity check: no gap the script missed (no app code, route, view, spot or AI surface). Optional items from `## Review` stand.

Gaps: none.

## Release
- Merges: S2F-071 PR 330 8ae194f8, S2F-073 PR 326 0aaf07f5 (tip of the pair). Both are ancestors of 7f84162d (PR 325, merged after them), which is the commit Heroku actually built.
- Heroku: `bin/release-watch released 0aaf07f5` returned `timeout` only because the live release is the later tip. Live v206 (succeeded, created 2026-12-17T21:28:47Z = SINCE, commit 7f84162d, includes both cards). Previous v205 (5b85a235).
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50162030027 "Post-deploy gate 7f84162d": success.
- Sentry watch (since SINCE, 9 min window run at 22:15Z, 47 min after release): healthy, 0 regressions, no errors from deleted job classes (TripSummaryKickoffJob, AddUserToTrip, TripSummaryMailer). monitor.yml latest run (red) is from 17:19Z, before the release, so not counted.
- Note for Scott: on 7f84162d the checks `CI gate` and `Runtime smoke (production boot behind Puma)` are red, yet Heroku released it and the live gate passed. Not a production failure; worth a look.
- Rolled back: nothing. Final Status: released
