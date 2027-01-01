---
id: S2F-074
title: The email addresses once typed into the trip form are deleted for good (trip_emails table dropped)
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-043
branch: card/S2F-074-drop-trip-emails-table
depends_on: [S2F-072, S2F-073, S2F-062]   # S2F-072 RELEASED (production runs code that never touches trip_emails) and clean for a day; S2F-073 merged (CI accepts this one drop); S2F-062 released (one migration in flight; its migration must already be in the rollback baseline)
touches_schema: true
ios: false
flag: none              # no screen changes; the stored addresses stop existing
hard_stop: [user_data_deletion]   # approved by Scott 2026-12-17 (work/decisions.md: "dropping the stored trip_emails rows and table (I-043 slice 3, user_data_deletion)"). This card for this table only.
overlaps: [S2F-062, S2F-072, S2F-073]   # S2F-062: db/schema.rb and the one-migration-in-flight rule; S2F-072: script/rollback_safety/migration_roundtrip.rb; S2F-073: the upgrade-path rules this relies on
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, test, privacy-audit]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/medium
pr: 488
---

## Why
`trip_emails` holds email addresses of people who never signed up, typed into the old trip form
(I-043). Nothing has read them since invites were switched off, S2F-070/S2F-072 stopped writing
them, and S2F-072 removed every code use but a guarded clean-up on trip delete. Personal data
with no use and no way for those people to be told or removed. Scott approved deleting the rows
and the table on 2026-12-17. Expand/contract: this is the contract step's second half, a release
of its own after S2F-072 is live, so the code running during the deploy, and the release a
rollback would return to, both already work without the table.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. After the migration the `trip_emails` table, its two indexes and its foreign key to `trips` no longer exist, and `db/schema.rb` has no `trip_emails`.
   Verify: unit: `spec/migrations/drop_trip_emails_spec.rb` new "drops trip_emails with its rows, indexes and foreign key" (scratch schema like `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb`: a `trips` and a `trip_emails` table with rows and the FK, run `up`, expect the table gone and `trips` rows untouched) · `bin/rails db:migrate` diff of `db/schema.rb` in the PR
2. The migration can be run twice (a retried release) and takes its lock with a timeout: a second `up` is a no-op, and the audit of the SQL it runs finds nothing unsafe.
   Verify: unit: `spec/migrations/drop_trip_emails_spec.rb` "is a no-op when run again" · CI: `Upgrade path` workflow green (its step 6b replays this non-transactional migration; `sql_audit.rb` accepts the drop only under a `lock_timeout`, per S2F-073)
3. The migration is reversible: `down` recreates an empty `trip_emails` exactly as `db/schema.rb` had it (columns `email` not null, `created_at`, `updated_at`, `trip_id`; indexes on `email` and `trip_id`; FK to `trips`), and `up` again drops it.
   Verify: unit: `spec/migrations/drop_trip_emails_spec.rb` "down recreates the table empty, as it was" · `spec/migrations/rollback_roundtrip_spec.rb` (re-baselined, see Design decisions): rolled back, `trip_emails` exists with 0 rows; forward again, the schema equals the one it started from
4. Every other table keeps every row through the migration and through down and up.
   Verify: `spec/migrations/rollback_roundtrip_spec.rb` "keeps every row through down and up" (COUNTED without `trip_emails`) · CI: `Upgrade path` (`verify_data.rb`: every other table's rows unchanged; `trip_emails` may be gone, per S2F-073)
5. The release production runs today serves against the migrated schema: anglers can still create, show and delete trips (including a trip that had stored addresses), and delete their account.
   Verify: CI: `Rollback safety` workflow green with `db/rollback_safety.yml` naming the production release that contains S2F-072 (its old-release journeys create and delete trips and delete an account) · integration: `spec/requests/trips_spec.rb` S2F-072's "deletes a trip when the trip_emails table is gone" still green (now without dropping the table itself, since the schema has none: keep the example, drop its setup step)
6. The post-deploy gate and the Sentry watch pass for its release, and no new error names `trip_emails`.
   Verify: release-watcher: `bin/release-watch` post-deploy gate and 30-minute Sentry watch, recorded in `## Release`

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Do not start development until: S2F-072 is `released` and has run a day without a rollback (`bin/release-watch current` shows a release at or after its merge commit); S2F-073 is merged; no other card with `touches_schema: true` is past `approved` (S2F-062 released).
- Migration `db/migrate/<ts>_drop_trip_emails.rb`, the same `ActiveRecord::Migration[x.y]` as the newest file in `db/migrate`:
  ```ruby
  # frozen_string_literal: true

  # Contract step of I-043 (Scott approved deleting these rows, 2026-12-17).
  # trip_emails held addresses typed into the old trip form's Emails field;
  # nothing has read them since invites were switched off, and since S2F-072
  # no code writes them. Dropping the table deletes them for good.
  #
  # Runs outside a DDL transaction so the brief exclusive lock (on trip_emails,
  # and on trips for its foreign key) is taken with a timeout and retried, and
  # IF EXISTS makes a retried release a no-op. `down` brings the table back
  # empty, as db/schema.rb had it: the rows cannot come back.
  class DropTripEmails < ActiveRecord::Migration[x.y]
    include DbIntegrity::SafeConstraints

    disable_ddl_transaction!

    def up
      with_lock_retries { drop_table :trip_emails, if_exists: true }
    end

    def down
      with_lock_retries do
        create_table :trip_emails, if_not_exists: true do |t|
          t.string :email, null: false
          t.timestamps
          t.bigint :trip_id
          t.index :email
          t.index :trip_id
        end
        add_foreign_key :trip_emails, :trips, if_not_exists: true
      end
    end
  end
  ```
  Nothing else in the migration: no data copy, no export, no log of any address. `bin/migration-guard` will report `hard_stop data_deletion` for it: that is the approved stop.
- `db/schema.rb`: regenerate with `bin/rails db:migrate`; the only changes are the version and the removed `create_table "trip_emails"` block and `add_foreign_key "trip_emails", "trips"`.
- Rollback baseline: in the same PR set `deployed_release` (full sha) and `deployed_schema_version` in `db/rollback_safety.yml` to the release production runs (it must contain S2F-072; check with `bin/release-watch current`), as `docs/deploy_runbook.md` "After a deploy that stays" requires. The release named there today (954fc19, July) still has `has_many :trip_emails, dependent: :destroy` and would fail its trip-delete journey on the new schema; production never runs it.
- Re-baseline `script/rollback_safety/migration_roundtrip.rb` and `spec/migrations/rollback_roundtrip_spec.rb` to what is newer than the new baseline (this migration only): remove the raw `trip_emails` insert from `seed` and `trip_emails` from `COUNTED`; `rolled_back_state` becomes `{ 'version', 'trip_emails_exists', 'trip_emails_rows' }`; `droppable_values` keeps only entries whose column or table a newer migration's `down` drops (none: return `{}` and make the spec's "loses, and only loses" example expect `{}` both before and after, with a comment that dropping trip_emails loses its rows in `up`, not `down`). The other example names stay. Expected rolled-back state: `{ 'version' => <new deployed_schema_version>, 'trip_emails_exists' => true, 'trip_emails_rows' => 0 }`. Keep the seed rows for the other tables so "keeps every row" still means something.
- `Trip#delete_stored_invite_emails` (S2F-072) stays in this release: it is what makes this drop safe for the code already running and for a rollback. Removing it is a later card (DEFERRED below).
- `spec/requests/trips_spec.rb` and `spec/models/trip_spec.rb`: S2F-072's examples that insert `trip_emails` rows with raw SQL can no longer run (no table in the test schema). Delete the setup that inserts rows; keep each example's assertions about deleting and listing trips. The "table is gone" examples lose their `drop_table` step. Do not delete an example outright.
- `docs/app_map.yml` `trips` summary: replace the trip_emails sentence with "The old Emails field's addresses were deleted with the trip_emails table (S2F-074)." Add the migration's spec to the feature that owns `spec/migrations/**` if `bin/app-map --check` asks.
- `script/upgrade_path/seed.sql` keeps its 3 `trip_emails` rows (it loads into the deployed schema, which has the table, so the drop runs over real rows). `verify_data.rb`, `sql_audit.rb` and `bin/ci-upgrade-path` are not touched here (S2F-073).
- Release: the releaser confirms production runs a release with S2F-072 at merge time (the release phase runs the migration while that code is serving). If production was rolled back to a release before S2F-072 for any reason, do not merge.

- Judge: approved with its order conditions unchanged and one more: development does not start until Scott has approved S2F-073 (currently `needs_scott`) and it is merged. If Scott says no to S2F-073, this card goes back to the judge, not round the loop.
- Judge (2026-12-28): S2F-230 (one nullable column on `catches`) may be released while this card is parked, so PR 488 must not be merged as it stands after that. Whichever of the two is ready to release first goes first, each with its own deploy and watch. If S2F-230 went first, this card's catch-up must:
  1. keep migration version `20261228100000` if it is still newer than main's (S2F-230 is told to use `20261228090000`), else regenerate it; resolve the version line of `db/schema.rb` and keep `catches.caught_at_zone`;
  2. move `deployed_release` and `deployed_schema_version` from b3502a53 / 20261225100000 to the release production then runs, which must contain S2F-230, so the drop is the only newer migration and the round-trip expectations stay as they are;
  3. run migrations, review, QA, privacy, risk and `CI gate` again: this is not a clean catch-up.
  The two gate-file changes only Scott may make are still needed either way.

## Out of scope
- Removing `Trip#delete_stored_invite_emails` and the S2F-072 comments that mention the table: DEFERRED to a follow-up card once this is released and stable (number from the orchestrator; S2F-075+ are reserved for a parallel refine). Until then it is a one-query no-op on trip delete.
- Moving `DEPLOYED_SHA` in `bin/ci-upgrade-path` (gate file; needs `seed.sql` rewritten). DEFERRED, see S2F-073.
- Exporting or archiving the addresses before the drop: Scott approved deleting them; keeping a copy defeats the point.
- Database backups: any backup taken before the release still holds the rows until it ages out under the plan's retention. This card does not touch backups or their settings; noted for Scott.
- Native iOS.

## Notes for the developer
- Files: `db/migrate/<ts>_drop_trip_emails.rb`, `db/schema.rb`, `db/rollback_safety.yml`, `script/rollback_safety/migration_roundtrip.rb`, `spec/migrations/rollback_roundtrip_spec.rb`, `spec/migrations/drop_trip_emails_spec.rb` (new), `spec/requests/trips_spec.rb`, `spec/models/trip_spec.rb`, `docs/app_map.yml`.
- Red first: criteria 1-3's new spec fails before the migration exists; the re-baselined round-trip spec fails until `db/rollback_safety.yml` and the script agree.
- Gate 2 runs the migration-guard agent's real migrate/rollback/migrate round trip on a scratch database; expect `hard_stop` (data deletion, approved) and nothing `fail`.
- Invariants: no request path changes; N+1 unaffected; no spot coordinates, AI or feed code touched. `/privacy-audit` on the diff should find a reduction in stored personal data and nothing else.
- No log line, Sentry event or migration output may print an address: `drop_table` prints none; do not add a count-then-print.

## Log
- 2026-12-17 refiner: created (I-043 slice 3, contract step 2 of 2; Scott approved 2026-12-17)
- 2026-12-17 judge: approve (gate 1 round 1), conditional on S2F-073 approved by Scott and merged, S2F-072 released and a day clean, S2F-062 released. user_data_deletion approved by Scott 2026-12-17 for this table only.
- 2026-12-28 judge: stays needs_scott; S2F-230 may take the schema slot meanwhile (catch-up list in Design decisions)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/488 (head 624abf3b, base main b3502a53). `CI gate` still running at hand-off, and **expected red until Scott settles the two items below**.
- BLOCKERS (both in `gate_integrity` files this card does not cover, so not touched):
  1. `lint.yml` "Migration guard" runs `bin/migration-guard`, which exits 2 on `hard_stop data_deletion`. It has no way to record Scott's approval. `bin/lint` stops there locally too. The same step runs on the push to main after the merge.
  2. `rollback-safety.yml` step "Old release: its release command is a no-op on the new schema" runs the old release's Procfile command. b3502a53's includes `storage:verify` (954fc19's did not), which fails against the placeholder Azure account. Reproduced locally: "storage:verify FAILED, release aborted". Fix: `env: SKIP_STORAGE_VERIFY: "1"` on that step, as the migrate step above it has.
- Quick checks 2026-12-28: `bin/verify --fast` passed (3061 examples, 0 failures, 64 pending because Azurite is not running here); `bin/app-map --check` and `bin/tests-accompany-code` passed; `bin/lint`: ERB lint, ESLint and tsc passed, then exit 2 at the migration guard (blocker 1); `bin/voice-check`, which it did not reach, passed on its own. No `app/javascript/` change, so no `yarn test`.
- `bin/ci-upgrade-path` run locally from a full clone (scratch DB, dropped): "Upgrade path proven for 33 migrations since 954fc19", no unsafe statement.
- `Rollback safety` steps replayed locally with b3502a53 as the old release: `old` and `mixed` stages passed; rolled-back schema equals b3502a53's `db/schema.rb`; forward again equals this branch's. The old release command passed only with SKIP_STORAGE_VERIFY=1.
- `bin/e2e e2e/journeys.spec.ts -g trip`: 10 passed (existing journeys; no screen changed, so none added).
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day on the changed non-system specs: 91 examples, 0 failures each.
- Red first (commit a132920): `bin/rspec` on the six changed spec files, 103 examples, 17 failures:
  - drop_trip_emails_spec, all four examples: `uninitialized constant DropTripEmails`
  - rollback_roundtrip_spec "rolls them all back ...": expected `trip_emails_exists`/`trip_emails_rows`, got the old baseline's state
  - rollback_roundtrip_spec "loses, and only loses, ...": `expected: {} got: {"catches.trophy_revoked_at" => 1, ...}`
  - trips request spec (6), trip model spec (2), trips controller spec (1), trips system spec (2 viewports): trip_emails table exists, `expected false got true`
- Files: `db/migrate/20261228100000_drop_trip_emails.rb`, `db/schema.rb`, `db/rollback_safety.yml`, `docs/app_map.yml`, `script/rollback_safety.rb`, `script/rollback_safety/{migration_roundtrip,seed,journeys}.rb`, `spec/migrations/{drop_trip_emails,rollback_roundtrip}_spec.rb`, `spec/{models,requests,system}/trips?_spec.rb`, `spec/controllers/trips_controller_spec.rb`.
- For the reviewer:
  1. Outside the card's file list: moving the baseline broke the rollback harness. `seed.rb` planted rows the deployed schema now refuses (reproduced: unique violation on user_spots), so those are gone; `Upgrade path` still covers them. `NEW_RELEASE_CONFIG` is now empty, because b3502a53 reads all those vars and `ALLOWED_HOSTS` blocked its own boot check.
  2. Added for criterion 5: the seed stores an address on two trips, and the old release deletes one of those trips and the account behind the other.
  3. Specs that inserted `trip_emails` rows keep their delete/list assertions; several were renamed to say what they still prove. The schema-cache example stubs the stale cache entry instead of dropping the table. The DELETE inside `Trip#delete_stored_invite_emails` is therefore no longer run by any spec (the table cannot exist); the deferred follow-up card removes it.
  4. `docs/deploy_runbook.md` "After a deploy that stays" also asks for pre-flight step 3 (`SOLID_QUEUE_IN_PUMA`) to be deleted and `DEPLOYED_SHA` moved with the baseline. Both are protected files, not done; step 3 is now out of date.

## Dev (catch-up 2026-12-31, main bd096826)
- PR 488, head 4fc49ed8: merge commit 54c34329, then the baseline move. `CI gate` still running at hand-off. This replaces the BLOCKERS and baseline in the Dev section above.
- **Depends on bd096826 staying live**: it was still being deployed and watched when this was written. If it is rolled back, do not merge; the baseline has to move first.
- Both blockers are gone (PR 496): `bin/migration-guard` passes with `WARN approved_table_drop`, and the entry in `approved_table_drops.yml` names exactly this file and table; the old release command step passes with the workflow's SKIP_STORAGE_VERIFY. No gate file touched.
- Judge's list: version 20261228100000 kept (main's newest is 20261228090000); `catches.caught_at_zone` kept; `db/schema.rb` equals a dump from migrating main's schema for real; baseline is bd096826 / 20261228090000, the drop is the only newer migration, round-trip expectations unchanged.
- Main since b3502a53: nothing new in app code uses `trip_emails`, and the rollback harness and its seeds did not change. `verify_data.rb` gained `caught_at_zone`.
- Changed beyond the merge: the two values in `db/rollback_safety.yml` only. No new test: no behaviour changed.
- Passed 2026-12-31: `bin/verify --fast` (3123 examples, 0 failures, 64 pending), `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`; trip and migration specs including system (191, 0 failures); `bin/ci-upgrade-path` (34 migrations since 954fc19); all Rollback safety steps run locally with bd096826 as the old release; `bin/e2e e2e/journeys.spec.ts -g trip` (10 passed).
- Next per the judge: migrations, review, QA, privacy, risk and `CI gate` again.

## Privacy
- 2026-12-31 privacy-auditor: **PASS** for PR 488 at head 4fc49ed817b6435dfa9b44fba2f5dc2eabff9aa9 against main bd096826. 4 findings (0 high, 1 medium, 3 low); none is introduced by the diff, none blocks the merge.
- No address reaches a log, Sentry event, migration output, seed, fixture or CI artifact: `db/migrate/20261228100000_drop_trip_emails.rb:17-31` only drops or recreates (no select, no print, no copy); addresses on added lines use only a reserved test domain; CI databases hold synthetic rows; `emails` params are filtered (`config/initializers/filter_parameter_logging.rb:6`).
- No code reads or uses the stored addresses. `app/models/trip.rb:44-49` only deletes by trip_id and is a no-op without the table.
- The privacy policy (`app/views/home/privacy_policy.html.erb`) makes no statement about trip_emails or invitee addresses; nothing in it becomes false. The retention section (from line 181) already says data may persist in routine backups.
- MED (not in the diff; follow-up for Scott) the drop does not reach accounts the old invite job may have made. At 954fc19, `app/models/trip.rb` queued `TripSummaryKickoffJob` -> `AddUserToTrip`, which did `User.find_or_create_by(email:)` with `agreed_to_terms: true`. Any such row in `users` keeps the address of a person who never signed up, and `app/controllers/profiles_controller.rb:93` would list it in the Anglers directory under a name taken from the address (`app/models/user.rb:144-147`). Whether production has any was not checked. Do not describe this release as deleting every address typed into the trip form. Deleting accounts is a user_data_deletion stop.
- LOW (pre-existing) `README.md:22` still says anglers can invite others to a trip and get a trip summary.
- LOW (pre-existing) `docs/ios_app.md:63` still lists a "trip invite" push.
- LOW (noted on the card) backups taken before the release hold the rows until they age out; any manual dump or copy of the database would too.

## Review
Verdict: approve

Head `4fc49ed817b6435dfa9b44fba2f5dc2eabff9aa9`, main and merge base `bd096826ba220119f6f39a6777201448964063c9` (first review, 2026-12-31; no earlier rounds). All 14 files read in full. `CI gate` success on this head.

Findings: none.

**What was checked**
- **Criteria 1-3:** own scratch copy and database: migration, trip, upgrade-path and approved-drop specs, 259 examples, 0 failures. Four deliberately weakened migrations (no lock timeout, no `if_exists`, `down` without the email index, `up` doing nothing) each failed the new or round-trip specs.
- **Criteria 4-5:** read in the CI logs of this head. `Upgrade path`: 34 migrations, the drop audited ok. `Rollback safety`: bd096826 as the old release deleted a trip with a stored address and an account, side by side passed, schema identical after down and after up. Criterion 6 is for the release.
- **Judge's 2026-12-28 list:** version 20261228100000 kept and newest; `catches.caught_at_zone` kept; baseline is bd096826 / 20261228090000, which contains S2F-230 and S2F-072, so the drop is the only newer migration.
- **Approval:** `script/agent_loop/approved_table_drops.yml` is on main, not edited here, with one entry: exactly this migration file and `trip_emails`. `bin/migration-guard` passes with `WARN approved_table_drop`. `bin/risk-score` against bd096826: one hard stop, `user_data_deletion` (the approved one); no `gate_integrity` file in the diff.
- **Remaining use on main:** only `Trip#delete_stored_invite_emails` (`app/models/trip.rb:44`), which looks for the table first. See the known risk.
- **Harness changes outside the file list:** needed by the baseline move and sound. bd096826's schema has the unique indexes, NOT NULLs and foreign keys that refuse the removed seed rows, and its code reads all seven config vars removed from `NEW_RELEASE_CONFIG`. The stored-address trip delete is new coverage.
- **Tests:** example counts are unchanged in all five edited spec files (49, 14, 6, 17, 7); nothing skipped. Renames and lost row assertions follow from the table being gone and are what the card prescribes. Failing specs (a1329203) precede the code (d5d54529).

**Known risk, not blocking (the design is fixed by the card, and the code at issue is already in production)**
- A trip delete that lands inside the drop itself (about 3 ms in CI) can pass the table check and then fail with `PG::UndefinedTable`. Reproduced: two threads deleting trips non-stop through 15 drops gave 9 and 12 errors in 600 deletes. That angler sees one error page; the transaction rolls back. With a reader blocking `trips` during the drop, the delete waited and succeeded. Release-watcher: a single such Sentry event timed at the release phase is this race; any later one is a real failure of criterion 6.

**Before merging (releaser)**
- Confirm production runs bd096826; I did not check production. If it does not, the baseline must move first.

Optional:
1. `docs/deploy_runbook.md` pre-flight step 3 (`SOLID_QUEUE_IN_PUMA`) and the step name and header comment in `.github/workflows/rollback-safety.yml` ("rows the new constraints forbid") are out of date once this merges. Both are gate files, so rightly left alone; they need a follow-up Scott approves.
2. `docs/deploy_runbook.md` also asks for `DEPLOYED_SHA` to move with the baseline; the card defers it.

Review-only principles: 1 ok (no location code), 2 n/a, 3 ok (no disabled check added), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 ok (no backfill; no callbacks or mail), 9 ok (new specs fail on weakened migrations; the one stub fakes only the stale schema cache), 10 n/a, 11 n/a (no UI change), 12 ok (only example.test addresses; migration output prints none)

## Migrations (head 4fc49ed817b6435dfa9b44fba2f5dc2eabff9aa9, main bd096826, 2026-12-31)
Verdict: pass (no blocking finding; the drop destroys data, which Scott approved on 2026-12-17)

**Script:** `bin/migration-guard --base bd096826` exit 0, `WARN approved_table_drop db/migrate/20261228100000_drop_trip_emails.rb: drops trip_emails for good` (approval read from `script/agent_loop/approved_table_drops.yml`, already on main; the branch does not change it).

**Data loss, plainly:** every row of `trip_emails` (address, trip link, timestamps) is deleted for good.
- A code rollback to bd096826 brings back nothing: the table stays dropped. bd096826 works without it.
- `down` (only runnable from a build that has this file; bd096826 does not) recreates an empty table with its columns, two indexes and foreign key. No rows.
- The only remaining copies would be database backups taken before the release, until they expire. Not checked (production not touched).

**Findings (none needs a change to this head in the current merge order)**
1. Order with S2F-241 (`users.season_review_seen_at`, branch version 20261231100000, `origin/card/S2F-241-season-review-admin-metric` at f25d8c95).
   - Best: this card goes first. S2F-241 keeps its version, then catches up: schema.rb keeps trip_emails gone plus its column; move `db/rollback_safety.yml` to the release holding this drop (20261228100000); redo the round-trip expectations (they expect `trip_emails_exists => true`, which is false from that baseline) and list `users.season_review_seen_at` in `droppable_values`.
   - If S2F-241 must go first: renumber ITS migration now to between 20261228090000 and 20261228100000 (e.g. 20261228095000). Then this file keeps its name and approval; only the baseline moves here (to the release holding S2F-241, version 20261228095000), schema.rb gains the column at version 20261228100000, and gates run again.
   - If S2F-241 lands first as 20261231100000: **do not merge this head.** Checked by simulation: the drop is then older than the baseline and `rollback_roundtrip_spec.rb` fails 2 of 7 (lines 69, 79). Renaming the drop to a later version is `HARD_STOP data_deletion` (exit 2), because the approval names the exact file; `spec/agent_loop/approved_table_drops_spec.rb:44` names it too. That route needs Scott's own gate PR first.
2. Baseline: `deployed_release` bd096826ba220119f6f39a6777201448964063c9 and `deployed_schema_version` 20261228090000 match production (`bin/release-watch current`: v338, succeeded) and that commit's schema.rb. At 23:56Z its 30-minute watch was NOT over (16 min). If it is rolled back, move the baseline first. Never roll production back to a release before S2F-072 once this has run: that code needs the table for trip delete.
3. Small window at deploy (`app/models/trip.rb:45-48` on bd096826): the old code checks `to_regclass`, then deletes. A trip delete that lands while the drop holds its lock sees the table, waits, then fails with `PG::UndefinedTable` (reproduced): one error, delete rolled back, a retry works. Milliseconds when `trips` is free, up to 5 s per lock attempt when it is not. May show in the Sentry watch as an error naming trip_emails (criterion 6): one such event at release time is this, a repeating one is not.
4. Lock behaviour (measured). The drop takes `trip_emails`, then `trips` (foreign key), ACCESS EXCLUSIVE, `lock_timeout` 5 s, 20 attempts.
   - A transaction holding `trips` for 12 s: reads of `trips` stalled up to 5.0 s per attempt, then the migration succeeded.
   - A transaction holding only `trip_emails`: `trips` reads unaffected; succeeded.
   - Held for about 2 minutes: the release fails with the table intact, and trip pages stall repeatedly meanwhile.
   - A transaction that read `trips` and then touched `trip_emails` deadlocks the migration (not retried; release fails safely, rerun is fine). No app path does this: trip delete reads `trips` before its transaction and reaches `trip_emails` first inside it.

**Round trip** (own worktree and scratch database, base = bd096826 schema, 1 trip and 3 stored rows)

| Step | Result |
| --- | --- |
| load main's schema, seed | pass |
| migrate | pass; table absent, trip kept; `db/schema.rb` no diff |
| `up` again | pass (no-op) |
| rollback 1 | pass; schema dump equals main's apart from the version line; table back with 0 rows |
| migrate again | pass; schema.rb no diff |
| `down` run a second time | pass |

**Old release on the new schema:** one bd096826 test-env process started before the migration and left running (stale schema cache), requests over the integration session: trip index, show, create, delete (including a trip that had a stored address) and account deletion all succeeded after migrate, after down, and after migrating again. This drove trips and accounts only; CI's `Old release on the new schema` (the wider journeys) is success on this head.

**Also run:** `spec/migrations` + `approved_table_drops_spec.rb` 104 examples, 0 failures; `bin/app-map --check` OK; `CI gate` success on this head. Scratch database dropped, temporary worktrees removed, `/home/user/wt/S2F-074` untouched (clean at 4fc49ed8).

## QA (head 4fc49ed817b6435dfa9b44fba2f5dc2eabff9aa9, main bd096826, 2027-01-01)
First QA round. Tests only run, nothing committed.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Table, indexes and foreign key gone; not in `db/schema.rb` | pass | Own database on main's schema, 55 stored rows, migrated while main's server was running: no relation or constraint named after the table left; schema dump equals `db/schema.rb`, which has 0 mentions. `drop_trip_emails_spec.rb` "drops trip_emails with its rows, indexes and foreign key" |
| 2. Safe to run twice, lock timeout, audit clean | pass | `bin/ci-upgrade-path`: 34 migrations since 954fc19, none unsafe, second release ran nothing, replay changed no row. Specs "is a no-op when run again" and "gives up after its attempts ..." |
| 3. Reversible | pass | After the browser runs, `db:rollback`: table back with 0 rows, dump equals main's schema; migrated again, dump equals the branch's. Spec "down recreates the table empty, as it was"; `rollback_roundtrip_spec.rb` |
| 4. Every other table keeps every row | pass | Count and checksum of every table except Solid Queue's: after the drop only `trip_emails` and `schema_migrations` differ; after down and up on the used data, no other table differs. `ci-upgrade-path` data check; "keeps every row through down and up" |
| 5. Production's release works on the migrated schema | pass | Browser runs below, desktop and phone, no 5xx and no page error |
| 6. Post-deploy gate and Sentry watch | not tested | For the release-watcher |

**Browser runs for criterion 5** (desktop Chrome and Pixel 7 size), each on three servers: main's code already running when the table was dropped, main's code booted afterwards (a rollback), and this branch's code. All 12 passed on the final run.
- Trips: open and delete a trip that had stored addresses, with a creator and with none; dismissed confirm keeps it; a form with no end date is refused; create with two spots; rename a spot on the trip and share it with a followed angler, who sees it; a member sees the trip but no delete link, also in the iOS shell's web pages; outsider refused; signed out goes to sign-in; delete.
- Account: an angler with two trips that had stored addresses deletes the account and cannot sign in again; the shared trip stays and its other member can open and delete it.
- A trip itself has no edit page and no share button (`/trips/:id/edit` is a 404, by design), so "edit" and "share" were tested on the trip's spot and through trip membership. The membership was planted, as invites are off.
- The first attempt failed on two faults in my own script (wrong expected error text; a click 70 ms after navigation, while Turbo was swapping the page). Fixed, then everything was rerun from an empty database.

**Also run:** `bin/verify --fast` passed (3123 examples, 0 failures, 64 pending); trip and account deletion journeys 14 passed; the card's migration, model, request and controller specs at SPEC_CLOCK utc-midnight, month-end, year-end, leap-day, 91 examples, 0 failures each; `spec/system/trips_spec.rb` passed. `bin/spec-for` was not run separately (`--fast` runs the mapped specs without browser specs). `CI gate` is success on this head. `ci-upgrade-path` ran with SKIP_STORAGE_VERIFY=1, in a full scratch clone because the worktree's clone is shallow.

**Seen, not caused by this card** (app code is identical to main's)
- Trip form with a missing date says "Please fix the highlighted fields below." but no date field is highlighted.
- A trip with no spots says "You don't have attached to this trip!" (words missing).

Not tested here: a trip delete landing inside the drop itself (already measured in Review and Migrations).

Screenshots (this machine only): `/tmp/qa074/shots/`

Verdict: pass

## Review (head 16df603dafadba469c20271df15d6716e3b55161, main 4f38f38889ee302ffaad23db00ca879721123a2a, 2027-01-01)
Verdict: changes (by the diff-identity rule only; no code change is needed)

Earlier round: 2026-12-31, approve at 4fc49ed8 on main bd096826 (section above).

Diff identity: **not the same**. Old bd096826ba220119f6f39a6777201448964063c9..4fc49ed817b6435dfa9b44fba2f5dc2eabff9aa9, new 4f38f38889ee302ffaad23db00ca879721123a2a..16df603dafadba469c20271df15d6716e3b55161.
- `bin/catch-up-check` is clean for the merge commit cdf219ff, but exits 1 for the head. The only differing file is `db/rollback_safety.yml`, and the only differing line is `deployed_release`.

Findings:
1. `db/rollback_safety.yml:11`: the card's diff differs from the approved one, so `docs/agent_workflow.md` step 7 does not let the earlier QA, Migrations and Privacy results carry over, and the judge's 2026-12-28 note says the same of a baseline move. Done looks like: this head unchanged, with review, QA, migrations, privacy and risk recorded for it and `CI gate` green. It was still running at 00:31Z.

**The change itself is right**
- The value is the full sha of main's tip, and `bin/release-watch current` shows production on it (v339, succeeded). `deployed_schema_version` 20261228090000 matches that commit's `db/schema.rb`, so the drop is still the only newer migration.
- 4f38f388 contains S2F-230 and S2F-072's guarded trip delete.
- bd096826..4f38f388 is blog content, blog grading and voice tooling. Nothing in it touches trips or `trip_emails`; `db/`, `bin/`, `config/`, `.github/`, models, controllers, jobs, the rollback harness and `script/upgrade_path` are identical.
- On this head, in a scratch database since dropped: round-trip, drop and approved-drop specs, 16 examples, 0 failures. `bin/migration-guard` against 4f38f388 exits 0 with `WARN approved_table_drop`.
- The PR body is accurate for this head.

**Before merging:** v339 was created at 00:13:53Z, so its 30-minute watch was not over when this was written. If it is rolled back, the baseline must move first.

Review-only principles: unchanged from the round above (the new line is a commit sha).

## Risk (head 16df603dafadba469c20271df15d6716e3b55161, main 4f38f38889ee302ffaad23db00ca879721123a2a, 2027-01-01)
Verdict: red (`CI gate` failed on this head). `bin/risk-score` itself says `hard_stop`, and that stop stands whatever CI later shows.
First risk round.

- Tier: medium, 27 structural points: schema 15 (`db/migrate/20261228100000_drop_trip_emails.rb`, `db/schema.rb`), size 12 (14 files, 446 lines).
- Changed-line coverage: 100% as the script reports it, but 0 of 0 lines measurable (the diff has no app or lib code); tier needs 90%.
- Hard stop: `user_data_deletion`, `db/migrate/20261228100000_drop_trip_emails.rb` (drops or deletes stored user data). Approved by Scott 2026-12-17; he presses Merge.
- Other hard stops: none. `db/rollback_safety.yml`, `script/rollback_safety.rb` and `script/rollback_safety/*` are not in the script's `gate_integrity` paths, and no file in the diff is.
- `bin/migration-guard --base 4f38f388`: pass, `WARN approved_table_drop`.
- Local `bin/rspec`, full suite including system specs: 7838 examples, 0 failures, 64 pending (Azurite not running here). Line coverage overall 98.46%.
- CI: `CI gate` failure. One failed check, `Playwright e2e`: 364 passed, 1 failed, 1 skipped. Failed: `e2e/journeys.spec.ts:706` "trips: create with spots, no emails field, only the creator can delete" (desktop), 120 s timeout waiting for the second spot select after "Add spot" (line 724). All other checks succeeded or were skipped as already passed.
- The failure looks intermittent, which is an inference: the diff changes nothing under `app/`, `e2e/` or `config/`, and the same test run here at this head passed 10 of 10 (5 desktop, 5 mobile). Cause not established. It does not lift the red: `CI gate` has to be green on the head that is merged.
- Baseline: `db/rollback_safety.yml` names 4f38f388, which `bin/release-watch current` shows as production (v340, succeeded).
- Catch-up since 4fc49ed8: the branch's changed lines against main differ only in `deployed_release` in `db/rollback_safety.yml`.

Gaps for QA: none (0).
Noted, not a gap: the DELETE at `app/models/trip.rb:47` (unchanged line) is run by no spec, as there is no table in the test schema; its removal is the card's deferred follow-up.

## Dev (CI failure on 16df603d, 2027-01-01)
- PR 488, new head b70dabbf74ac7a7e00a08acf1b76e7d5fe4f2fc1: one commit, `e2e/support/journey.ts` only. `CI gate` was still running at hand-off.
- **Cause: the test's own race.** When the spot select's menu closes (about 150 ms) it shrinks, then is back at full height for a moment before it is hidden. Playwright checks its target only as the mouse goes down, so the mouse can go down on "Add Spot" and come up on the menu. The browser then sends the click to the form, not the button, and no row is added. The second guess (click before the nested form connects) did not reproduce: 0 of 80 with application.js and fonts delayed.
- CI's own trace could not be downloaded (artifact host blocked here), so the link to that run is the matching symptom, not its trace.
- **Seen by chance:** 1 loss in 80 fresh forms with random server delays. Recorded events: pointerdown on the button, pointerup on a menu item, click on the form, then `closed`.
- **Red first** (scratch spec, not committed; menu held at 149 ms of its close and ended while the mouse is down): `expect(locator).toHaveCount(expected) failed`, 10 of 10 at normal speed and 9 of 10 at 4x slower CPU, desktop and phone.
- **Fix:** `chooseOption` also waits for the select's own `closed` event after picking. No sleep, retry, longer timeout or weaker assertion.
- **After:** the forced case passed 80 of 80 and this journey 80 of 80 (each 20 desktop and 20 phone, normal and 4x slower); random server delays 0 lost of 160; all of `e2e/journeys.spec.ts` 208 passed.
- **Could an angler hit it?** Not in practice. With an 80 ms press, every lost press landed on the still-visible menu within 0.15 s of picking a spot (up to 0.2 s at 6x slower CPU). Once the menu is gone every press worked, and a second press works. No app change proposed.
- Also passed: ESLint, tsc, `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`. Not run: `bin/verify --fast` (no Ruby changed).
- For the orchestrator: main is now 7c71dc62, past the baseline 4f38f388 in `db/rollback_safety.yml`. Check what production runs before merging. Gate results recorded for 16df603d are for the older head.
- Note on the second guess: in this journey the trip form opens in a frame on a page whose scripts already run, so delaying application.js only slowed the page before it.

## Privacy
- 2027-01-01 privacy-auditor: **PASS** for PR 488 at head 493054b6c9f690612b152679cac8c9b3fdfc124e against main 7c71dc6288d1444d2cefc1a05d61cf04685a354b. No new findings.
- Compared with the PR diff passed at 4fc49ed8 (against bd096826): only `e2e/support/journey.ts` (new in the PR) and the `deployed_release` line of `db/rollback_safety.yml` differ in added or removed lines; the merge commit 8216a701 shows no hand resolution.
- Neither adds an address or personal data: `journey.ts` only makes `chooseOption` wait for the select's `opened` and `closed` events (no logging, no stored or sent data); the yml line is a commit sha.
- Earlier findings stand: 0 high, 1 medium (accounts made from invites, now idea I-291, needs-scott), 3 low. None blocks the merge. CI results and what production runs were not checked in this pass.

## Migrations (head 493054b6c9f690612b152679cac8c9b3fdfc124e, main 7c71dc62, 2027-01-01)
Verdict: pass (no new findings; the drop deletes the stored rows for good, as Scott approved on 2026-12-17)

History: pass at 4fc49ed8 on main bd096826 (2026-12-31, section above).

- **Identical to 4fc49ed8** (same blob ids): `db/migrate/20261228100000_drop_trip_emails.rb`, `db/schema.rb`, `script/rollback_safety.rb`, `script/rollback_safety/{migration_roundtrip,seed,journeys}.rb`. `spec/migrations` and `approved_table_drops.yml` show no difference either. Within `db/`, only `deployed_release` in `db/rollback_safety.yml` changed.
- **Baseline:** 7c71dc6288d1444d2cefc1a05d61cf04685a354b / 20261228090000 matches main's tip (fetched 02:31Z), that commit's `db/schema.rb`, and the live release (`bin/release-watch current`: v341, succeeded, created 01:33:27Z). The drop is the only migration newer than it. Sentry and the v341 watch result were not checked.
- **Script:** `bin/migration-guard --base 7c71dc62` exit 0, pass, `WARN approved_table_drop`.
- **Round trip** (own worktree and scratch database, main's schema, 1 trip and 3 stored rows):

| Step | Result |
| --- | --- |
| load main's schema, seed | pass |
| migrate | pass; table absent, trip kept; `db/schema.rb` no diff |
| rollback 1 | pass; dump equals main's apart from the version line; table back with 0 rows |
| migrate again | pass; table absent, trip kept; `db/schema.rb` no diff |

- **Not repeated:** the lock measurements and the old-release journeys. The migration and schema are unchanged. The findings above still apply, including the merge order with S2F-241 (its branch was not rechecked) and the brief trip-delete race at deploy; read their bd096826 baseline as 7c71dc62.
- Scratch database dropped, my worktree removed, `/home/user/wt/S2F-074` left clean at 493054b6.

## Review (head 493054b6c9f690612b152679cac8c9b3fdfc124e, main 7c71dc6288d1444d2cefc1a05d61cf04685a354b, 2027-01-01)
Verdict: approve

Earlier rounds: 2026-12-31 approve at 4fc49ed8 on bd096826; 2027-01-01 changes at 16df603d (diff-identity rule only).

Findings: none.

**What changed since 4fc49ed8**
- The card's diff (bd096826..4fc49ed8 against 7c71dc62..493054b6) differs in two places only: `deployed_release` in `db/rollback_safety.yml`, and `e2e/support/journey.ts`. Everything else is line for line the same.
- Both catch-up merges (cdf219ff, 8216a701) have no hand edits. Main's part is blog content, grading and voice tooling, then `work/` files.
- Baseline (`db/rollback_safety.yml:11`): main's tip and the live release (v341, succeeded, created 01:33:27Z, still current at 02:45Z). `deployed_schema_version` 20261228090000 matches that commit's `db/schema.rb`.
- `CI gate` success on this head, including `Playwright e2e`, `Old release on the new schema` and `Deployed schema migrates to this commit`. `bin/migration-guard --base 7c71dc62` exits 0 with the approved-drop warning.

**`chooseOption` (`e2e/support/journey.ts:156-169`)**
- It listens for `closed` before the click, so the event cannot be missed. The installed select fires it when its close animation finishes; only reopening the menu during the close would cancel it, and no caller does that.
- Cannot hang for good: with the option click deliberately blocked, the test failed at its 120 s limit, pointing at `journey.ts` line 169 (168 in the committed file) and the calling line. A menu that never closes is a failure, never a pass.
- All 11 journeys that call it passed here, desktop and phone (22 of 22, one run).
- Hidden faults: one caller is affected in principle, Optional 1. No assertion was removed or loosened.

Optional:
1. `e2e/journeys.spec.ts:504` "Save straight after choosing a visibility submits the form even when the menu is still closing": Save is now always pressed after the menu has closed, so the title, its comment (500-503) and the comment at 437-442 are no longer true. Not blocking, because no coverage was lost where measured: with the old helper Save was also pressed after `closed` in 16 of 16 runs (at least 126 ms after). Follow-up: reword them, or make that journey press Save during the close on purpose.
2. `docs/test_reliability.md` has no row for this flake (CI run 53062472263); add one in the same follow-up.
3. The runbook and workflow wording notes from the first round still stand.

Before merging: production must still run 7c71dc62.

Review-only principles: 1 ok, 2 n/a, 3 ok (no disabled check added), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 ok, 9 ok (the helper change adds no test; its cause is recorded in Dev), 10 n/a, 11 n/a (no UI change), 12 ok

## QA (head 493054b6c9f690612b152679cac8c9b3fdfc124e, main 7c71dc62, 2027-01-01)
Second QA round; the first passed criteria 1 to 5 at 4fc49ed8 (section above). Nothing committed.

| Criterion | Result | Ran again on this head | Carried over from 4fc49ed8 |
| --- | --- | --- | --- |
| 1. Table, indexes, foreign key gone | pass | `drop_trip_emails_spec.rb`; real migrate from main's schema with stored rows: table gone, `db/schema.rb` unchanged by the dump | Search for leftover relations and constraints |
| 2. Safe to run twice, lock timeout, audit | pass | `drop_trip_emails_spec.rb`, SQL audit specs; CI "Deployed schema migrates to this commit" success | Local `bin/ci-upgrade-path` |
| 3. Reversible | pass | `drop_trip_emails_spec.rb`, `rollback_roundtrip_spec.rb`; real rollback and migrate twice | Schema dump compared with main's after rollback |
| 4. Other tables keep every row | pass | "keeps every row through down and up"; CI upgrade path success | Count and checksum of every table |
| 5. Production's release works without the table | pass | Browser runs below; CI "Old release on the new schema" success | The same trips and accounts on this branch's code; iOS shell pages; sharing a trip's spot |
| 6. Post-deploy gate and Sentry watch | not tested | For the release-watcher | |

The migration, its specs and the rollback harness are identical to 4fc49ed8; only `deployed_release` moved.

**Criterion 5, main's code (7c71dc62), desktop and phone**
- Server running while the table was dropped: open and delete trips that had stored addresses (with and without a creator), create with two spots, delete; delete an account that had such trips, and its shared trip still opens and deletes for the other member. 4 passed.
- Repeated on the same process after it had served trip and account deletes with the table present: the repo's trip create, trip dates, trip delete and account deletion journeys, 8 passed; again after a restart, 8 passed. In this repeat my own trip script deleted the stored-address trips, then stopped on a name clash in the script (it matched three links), not on the app.
- No 5xx after the drop and no database error in the server log.
- Before the drop, the first warm-up on main's freshly started server had 3 of 4 fail: three 500s "Asset material-symbols-outlined.woff2 was not declared to be precompiled", in the first simultaneous page loads. Not seen again. Probably a cold asset cache in the test environment; cause not proven.

**Browser helper fix**
- Every journey that picks from a select (19, desktop and phone): 38 passed.
- Trip create journey: 10 of 10 desktop, 10 of 10 phone. No 5xx from the server in either run. Other agents' test runs kept the machine busy during these.

**`bin/verify --fast`: passed on the third run** (3132 examples, 0 failures, 64 pending; rubocop and app map ok).
- Run 1: 2 failures in `spec/redis/rack_attack_spec.rb`. Another agent's full RSpec run was using the same Redis test database, which these specs flush.
- Run 2: 1 failure in `spec/redis/tls_spec.rb`, caused by me: I moved the specs to another Redis database and that spec has number 15 written in.
- `bin/spec-for` ran inside it, without browser specs.

Not run again: the SPEC_CLOCK runs and `spec/system/trips_spec.rb` (CI's system RSpec job is green). `CI gate` is success on this head.

Optional: "spots: Save straight after choosing a visibility ... even when the menu is still closing" now waits for the menu to close first, so its title no longer describes what it does.

Screenshots (this machine only): `/tmp/qa074b/s/shots/`

Verdict: pass

## Risk (head 493054b6c9f690612b152679cac8c9b3fdfc124e, main 7c71dc6288d1444d2cefc1a05d61cf04685a354b, 2027-01-01)
Verdict: hard_stop (`user_data_deletion`, approved by Scott 2026-12-17; he presses Merge). Not red: `CI gate` is success on this head.
Earlier round: 16df603d, red (`CI gate` failed on one Playwright journey; cause since fixed in `e2e/support/journey.ts`).

- Tier: medium, 27 structural points: schema 15 (`db/migrate/20261228100000_drop_trip_emails.rb`, `db/schema.rb`), size 12 (15 files, 466 lines).
- Changed-line coverage: 100% as reported, but 0 of 0 lines measurable (no app or lib code in the diff); tier needs 90%.
- Hard stop: `user_data_deletion`, `db/migrate/20261228100000_drop_trip_emails.rb` (drops stored user data). No other hard stop; no `gate_integrity` file in the diff.
- `bin/migration-guard --base 7c71dc62`: pass, `WARN approved_table_drop`.
- Local `bin/rspec`, full suite including system specs, own database: 7838 examples, 0 failures, 64 pending. The first attempt did not finish: the Ruby interpreter segfaulted (exit 139) in `spec/support/self_signed_tls_relay.rb:63`, a file this PR does not change. One rerun completed. The crash is not explained.
- CI: `CI gate` success; every check on the head is success or skipped (Playwright e2e, both RSpec jobs, Old release on the new schema, Deployed schema migrates).
- `e2e/support/journey.ts` (new since 16df603d): adds a wait for the select's `closed` event; no assertion, timeout or retry changed.
- Baseline: `db/rollback_safety.yml` names 7c71dc62, which is main and what `bin/release-watch current` shows as production (v341, succeeded).

Gaps for QA: none (0).
Noted, not a gap: the DELETE at `app/models/trip.rb:47` (unchanged line) is run by no spec, as the test schema has no such table; its removal is the card's deferred follow-up.

## Privacy
- 2027-01-01 privacy-auditor: **PASS** for PR 488 at head e6c0fe1eeaada6cea696c35b34a7112797454227 against main 75c67b40f837bb668dff958d9a466223c5163637. No new findings.
- Compared with the PR diff passed at 493054b6 (against 7c71dc62): the only added or removed line that differs is `deployed_release` in `db/rollback_safety.yml`, now 75c67b40. It is a commit sha, with no address or personal data.
- Earlier findings stand as recorded for 493054b6; none blocks the merge. CI results and what production runs were not checked in this pass.

## Migrations (head e6c0fe1eeaada6cea696c35b34a7112797454227, main 75c67b40, 2027-01-01)
Verdict: pass (no new findings; the drop deletes the stored rows for good, as Scott approved on 2026-12-17)

History: pass at 4fc49ed8 (bd096826) and at 493054b6 (7c71dc62).

- **Identical to 493054b6** (same blob ids): the migration, `db/schema.rb`, `script/rollback_safety.rb`, `script/rollback_safety/{migration_roundtrip,seed,journeys}.rb`, both migration specs, `approved_table_drops.yml`, `bin/migration-guard`. In `db/`, only `deployed_release` in `db/rollback_safety.yml` changed.
- **Baseline:** 75c67b40f837bb668dff958d9a466223c5163637 / 20261228090000 matches main's tip (fetched about 05:03Z), that commit's `db/schema.rb`, and the live release (`bin/release-watch current`: v342, succeeded, created 04:29:06Z). The drop is the only migration newer than it. The v342 watch result and Sentry were not checked.
- **Script:** `bin/migration-guard --base origin/main` exit 0, pass, `WARN approved_table_drop`.
- **Round trip** (own worktree and scratch database, main's schema, 1 trip and 3 stored rows with placeholder values):

| Step | Result |
| --- | --- |
| load main's schema, seed | pass |
| migrate | pass; table absent, trip kept; `db/schema.rb` no diff |
| rollback 1 | pass; dump equals main's apart from the version line; table back with 0 rows |
| migrate again | pass; table absent, trip kept; `db/schema.rb` no diff |

- A first attempt had a fault in my seed script (`trips.name` is required), so it ran over an empty table; the table above is the full rerun.
- **Not repeated:** specs, lock measurements, old-release journeys, CI status. The earlier findings (merge order with S2F-241, not rechecked; the brief trip-delete race at deploy) still apply; read their baseline as 75c67b40.
- Scratch database dropped, my worktree removed, `/home/user/wt/S2F-074` left clean at e6c0fe1e.

## QA (head e6c0fe1eeaada6cea696c35b34a7112797454227, main 75c67b40, 2027-01-01)
Third QA round, a confirmation: criteria 1 to 5 passed at 493054b6 (section above). Nothing committed.

New since 493054b6: main's blog wording and voice check, and `deployed_release` in `db/rollback_safety.yml` (now 75c67b40). The migration, its specs, the rollback harness and the trip code are identical; `app/`, `lib/` and `config/` are the same on main and on this branch.

| Criterion | Result | Ran again on this head | Carried over |
| --- | --- | --- | --- |
| 1. Table, indexes, foreign key gone | pass | `drop_trip_emails_spec.rb`; real migrate from main's schema with 2 stored rows: table gone, `db/schema.rb` unchanged by the dump | Search for leftover relations (4fc49ed8) |
| 2. Safe to run twice, lock timeout, audit | pass | `drop_trip_emails_spec.rb`, `sql_audit_spec.rb`; CI "Deployed schema migrates to this commit" success | Local `bin/ci-upgrade-path` (4fc49ed8) |
| 3. Reversible | pass | `drop_trip_emails_spec.rb`, `rollback_roundtrip_spec.rb` against the new baseline | Hand-run rollback and migrate (493054b6) |
| 4. Other tables keep every row | pass | "keeps every row through down and up"; CI upgrade path success | Count and checksum of every table (4fc49ed8) |
| 5. Production's release works without the table | pass | Browser runs below; trip request, model, controller and system specs; CI "Old release on the new schema" success | Browser delete of trips that had stored addresses, and of an account with such trips (493054b6) |
| 6. Post-deploy gate and Sentry watch | not tested | For the release-watcher | |

- RSpec: every file in `spec/migrations`, the trip model, request and controller specs, `spec/upgrade_path`, and the migration-guard and approved-drop specs: 289 examples, 0 failures. `spec/system/trips_spec.rb`: 12 examples, 0 failures.
- Main's code (75c67b40), table dropped while its server was running: 14 passed (7 journeys, desktop and phone: trip create and delete, trip dates, delete confirm, the two forecast journeys, account deletion, account deletion with waiting catches). No 5xx and no database error in the server log. Two trips that had stored addresses, one without a creator, were then deleted through main's model code, not the browser.
- This branch's code: the same 14 passed, no 5xx.
- These used this branch's Playwright files in both runs, because main's lack the select-helper fix.
- Ran on separate databases and a separate Redis server, so the risk agent's run was not touched.

Not run, as instructed: full RSpec, `bin/verify --fast`, `spec/redis`. Also not repeated: `bin/spec-for` and the SPEC_CLOCK runs.

CI at 05:06 UTC: "RSpec (non-system)", "RSpec (system)", "Playwright e2e" and `CI gate` were still running; every other check was success or skipped. `CI gate` must be green on this head before the merge.

Verdict: pass

## Risk (head e6c0fe1eeaada6cea696c35b34a7112797454227, main 75c67b40f837bb668dff958d9a466223c5163637, 2027-01-01)
Verdict: hard_stop (`user_data_deletion`, approved by Scott 2026-12-17; he presses Merge). `CI gate` still running at 05:16Z, so the score is pending on it: if it fails, the verdict is red.
Earlier rounds: 16df603d red (one Playwright journey, since fixed); 493054b6 hard_stop/medium, `CI gate` success.

- Tier: medium, 27 structural points: schema 15 (`db/migrate/20261228100000_drop_trip_emails.rb`, `db/schema.rb`), size 12 (15 files, 466 lines).
- Changed-line coverage: 100% as reported, but 0 of 0 lines measurable (no app or lib code in the diff); tier needs 90%.
- Hard stop: `user_data_deletion`, `db/migrate/20261228100000_drop_trip_emails.rb` (drops stored user data). No other hard stop; no `gate_integrity` file in the diff.
- `bin/migration-guard --base 75c67b40`: pass, `WARN approved_table_drop`.
- Local `bin/rspec`, full suite including system specs, own database (`spot2fish_test_risk074`, dropped afterwards), default Redis: 7847 examples, 0 failures, 64 pending; line coverage overall 7392 of 7507 (98.46%).
- CI at 05:16Z: `CI gate` and `RSpec (non-system)` in progress; every other check on the head success or skipped, none failed (includes Playwright e2e, RSpec system, Old release on the new schema, Deployed schema migrates).
- Since 493054b6: the PR's added and removed lines differ only in `deployed_release` in `db/rollback_safety.yml`.
- Baseline: `db/rollback_safety.yml` names 75c67b40, which is main and what `bin/release-watch current` shows as production (succeeded, created 04:29:06Z).

Gaps for QA: none (0).
Noted, not a gap: the DELETE at `app/models/trip.rb:47` (unchanged line) is run by no spec; its removal is the card's deferred follow-up.

## Review (head e6c0fe1eeaada6cea696c35b34a7112797454227, main 75c67b40f837bb668dff958d9a466223c5163637, 2027-01-01)
Verdict: approve

Earlier rounds: approve at 4fc49ed8 on bd096826; changes at 16df603d (diff-identity rule only); approve at 493054b6 on 7c71dc62.

Findings: none.

- **Card's diff:** 7c71dc62..493054b6 against 75c67b40..e6c0fe1e differs in one line, `deployed_release` in `db/rollback_safety.yml:11`. `bin/catch-up-check` exits 1 for that line alone, so this is not recorded as `Diff identity: same`; the line was reviewed here, and QA, migrations, privacy and risk are being recorded for this head.
- **Merge 4908ef93:** no hand edits. e6c0fe1e changes only that line.
- **Main's change (PR 515):** 12 files of blog content, grading, voice tooling, its specs and agent instructions. Nothing under `app/`, `lib/`, `config/`, `db/`, `e2e/` or `script/rollback_safety*`; no mention of trips, `trip_emails` or the rollback harness in its lines.
- **Baseline:** 75c67b40 is main's tip and the live release (v342, succeeded, still current at 05:18Z). `deployed_schema_version` 20261228090000 matches that commit's `db/schema.rb`; the drop is the only newer migration.
- **Checks:** `CI gate` success on this head, including `Old release on the new schema`, `Deployed schema migrates to this commit`, `Playwright e2e` and both RSpec jobs. Run here: `bin/migration-guard --base 75c67b40` passes with the approved-drop warning; `bin/app-map --check` passes. No RSpec run here.
- **PR body:** accurate for this head (baseline, schema version, S2F-230 contained, #496 on main, empty config-var list, `chooseOption`).

Optional: the three notes from the 493054b6 round still stand.

Before merging: production must still run 75c67b40, and main must not have moved.

Review-only principles: 1 ok, 2 n/a, 3 ok (no disabled check added), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 ok, 9 ok, 10 n/a, 11 n/a (no UI change), 12 ok

## Privacy
- 2027-01-01 privacy-auditor: **PASS** for PR 488 at head 2c295135ff739367616097b59cfeeef6777bb17b against main 3155ec72c30df059b525506f5f42b31b9cc9bc7a. No new findings.
- Compared with the PR diff passed at e6c0fe1e (against 75c67b40): the only added or removed line that differs is `deployed_release` in `db/rollback_safety.yml`, now 3155ec72. It is a commit sha, with no address or personal data. Merge adf4db60 shows no hand resolution.
- Earlier findings stand as recorded for 493054b6; none blocks the merge. Main's own incoming changes (PR 506), CI results and what production runs were not checked in this pass.

## Review (head 2c295135ff739367616097b59cfeeef6777bb17b, main 3155ec72c30df059b525506f5f42b31b9cc9bc7a, 2027-01-01)
Verdict: approve

Earlier rounds: approve at 4fc49ed8 on bd096826; changes at 16df603d (diff-identity rule only); approve at 493054b6 on 7c71dc62; approve at e6c0fe1e on 75c67b40.

Findings: none.

- **Card's diff:** 75c67b40..e6c0fe1e against 3155ec72..2c295135 differs in one line, `deployed_release` in `db/rollback_safety.yml:11`. `bin/catch-up-check` exits 1 for that line alone, so this is not recorded as `Diff identity: same`; the line was reviewed here, and QA, migrations, privacy and risk are being recorded for this head.
- **Merge adf4db60:** its tree equals a plain merge of e6c0fe1e and 3155ec72, so no hand edits. 2c295135 changes only the baseline line.
- **Main's change (PR 506):** 23 files: blog posts, grades and images, announcements, and three spec files (`spec/blog/examples_spec.rb`, `spec/requests/blog_addresses_spec.rb`, `spec/agent_loop/contracts/gates_spec.rb`). Nothing under `app/models`, `lib/`, `config/`, `db/`, `script/`, `bin/` or `.github/`. No mention of `trip_emails` or the rollback harness; the only "trip" is a sentence of blog prose. The `gates_spec.rb` change is about index helpers and does not affect this card.
- **Baseline:** 3155ec72 is main's tip. `deployed_schema_version` 20261228090000 matches its `db/schema.rb`, the same version as 75c67b40, so the drop is still the only newer migration.
- **Production, 17:17Z:** `bin/release-watch current` does NOT show 3155ec72 yet. It still shows 75c67b40 (v342, succeeded).
- **Checks, 17:17Z:** `CI gate` on this head is queued; 3 checks succeeded (ERB lint + migration guard, Redis specs, gitleaks), the rest are running or queued, none failed. Main's own `CI gate` on 3155ec72 is also still running. Run here: `bin/migration-guard --base 3155ec72` passes with the approved-drop warning; `bin/app-map --check` passes. No RSpec run here.
- **PR body:** accurate for this head. "Production must still be running 3155ec72" is a condition for the merge, and is not true yet.

Optional: the three notes from the 493054b6 round still stand.

Before merging, all of: `CI gate` success on this head; `bin/release-watch current` shows 3155ec72 and its watch is over; main has not moved.

Review-only principles: 1 ok, 2 n/a, 3 ok (no disabled check added), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 ok, 9 ok, 10 n/a, 11 n/a (no UI change), 12 ok

## Migrations (head 2c295135ff739367616097b59cfeeef6777bb17b, main 3155ec72, 2027-01-01)
Verdict: pass (no blocking finding; the drop destroys data, which Scott approved on 2026-12-17)

Re-confirmation of the pass on e6c0fe1e.
- **Identical to e6c0fe1e (blob ids):** the migration, `db/schema.rb`, `script/rollback_safety.rb`, everything under `script/rollback_safety/`, `rollback_roundtrip_spec.rb`, `drop_trip_emails_spec.rb`. In `db/` only `deployed_release` in `db/rollback_safety.yml` changed (75c67b40 to 3155ec72). `spec/agent_loop/contracts/gates_spec.rb` also differs from e6c0fe1e; that comes from main (no difference from 3155ec72).
- **Baseline:** 3155ec72 / 20261228090000 equals origin/main's tip and its schema.rb version.
- **Script:** `bin/migration-guard --base 3155ec72` exit 0, `WARN approved_table_drop` for `trip_emails`.
- **Round trip** (scratch database `spot2fish_guard_s2f_074_mg2`, dropped; stored rows: 3 `trip_emails`, 3 trips, 3 trip_users, 1 user): load main's schema ok; migrate ok (`trip_emails` absent); `db/schema.rb` matches; rollback ok (`trip_emails` back with 0 rows); schema equals main's apart from the version line; migrate again ok; `db/schema.rb` matches. Counts and content digest of the other tables with rows were the same at every step. Two earlier attempts stopped while seeding (errors in my seed script, before any migration ran) and are not counted.

Findings
1. Before merging (releaser): at 17:17Z `bin/release-watch current` showed production on 75c67b40 (v342), not yet 3155ec72 (merged 17:15Z). Confirm 3155ec72 is released and stays before merging; if it does not, move the baseline first. 75c67b40..3155ec72 changes no file under `db/` and no app code (blog content, announcements, three specs), and both have schema version 20261228090000.

The data-loss note, deploy-window race and lock findings in the earlier section still apply, since the migration is unchanged (not re-measured here).

## QA (head 2c295135ff739367616097b59cfeeef6777bb17b, main 3155ec72, 2027-01-01)
Fourth QA round, a confirmation: criteria 1 to 5 passed at e6c0fe1e (section above). Nothing committed.

New since e6c0fe1e: main's blog post with its images, grades and specs, one reworked example in `spec/agent_loop/contracts/gates_spec.rb`, and `deployed_release` in `db/rollback_safety.yml` (now 3155ec72, main's tip). The migration, its specs, the rollback harness and all app code are identical; `app/`, `lib/` and `config/` are the same on main and on this branch.

| Criterion | Result | Ran again on this head | Carried over |
| --- | --- | --- | --- |
| 1. Table, indexes, foreign key gone | pass | `drop_trip_emails_spec.rb`; real migrate from main's schema with 2 stored rows: table gone, `db/schema.rb` unchanged by the dump | Search for leftover relations (4fc49ed8) |
| 2. Safe to run twice, lock timeout, audit | pass | `drop_trip_emails_spec.rb`, `sql_audit_spec.rb`; CI "Deployed schema migrates to this commit" success | Local `bin/ci-upgrade-path` (4fc49ed8) |
| 3. Reversible | pass | `drop_trip_emails_spec.rb`, `rollback_roundtrip_spec.rb` against the new baseline | Hand-run rollback and migrate (493054b6) |
| 4. Other tables keep every row | pass | "keeps every row through down and up"; CI upgrade path success | Count and checksum of every table (4fc49ed8) |
| 5. Production's release works without the table | pass | Browser runs below; trip request, model, controller and system specs; CI "Old release on the new schema" success | Browser delete of trips that had stored addresses, and of an account with such trips (493054b6) |
| 6. Post-deploy gate and Sentry watch | not tested | For the release-watcher | |

- RSpec: every file in `spec/migrations` and `spec/upgrade_path`, the trip model, request and controller specs, the migration-guard and approved-drop specs, and the three spec files the merge changed: 340 examples, 0 failures. `spec/system/trips_spec.rb`: 12 examples, 0 failures.
- Main's code (3155ec72), table dropped while its server was running: 14 passed (7 journeys, desktop and phone: trip create and delete, trip dates, delete confirm, the two forecast journeys, account deletion, account deletion with waiting catches). No 5xx and no database error in the server log. Two trips that had stored addresses, one without a creator, were then deleted through main's model code, not the browser.
- This branch's code: the same 14 passed, no 5xx.
- Both runs used this branch's Playwright files, because main's lack the select-helper fix.
- Ran in scratch copies with separate databases and a separate Redis server, so the risk agent's run was not touched.

Not run, as instructed: full RSpec, `bin/verify --fast`, `spec/redis`. Also not repeated: `bin/spec-for` and the SPEC_CLOCK runs. Not checked: which release production runs; the releaser must confirm it is 3155ec72, the new baseline.

CI at 17:21 UTC: "RSpec (non-system)", "RSpec (system)", "Playwright e2e", "Runtime smoke" and `CI gate` were still running; every other check was success or skipped. `CI gate` must be green on this head before the merge.

Verdict: pass

## Risk (head 2c295135ff739367616097b59cfeeef6777bb17b, main 3155ec72c30df059b525506f5f42b31b9cc9bc7a, 2027-01-01)
Verdict: hard_stop (`user_data_deletion`, approved by Scott 2026-12-17; he presses Merge). Not red: `CI gate` is success on this head.
Earlier rounds: 16df603d red (one Playwright journey, since fixed); 493054b6 and e6c0fe1e hard_stop/medium.

- Tier: medium, 27 structural points: schema 15 (`db/migrate/20261228100000_drop_trip_emails.rb`, `db/schema.rb`), size 12 (15 files, 466 lines).
- Changed-line coverage: 100% as reported, but 0 of 0 lines measurable (no app or lib code in the diff); tier needs 90%.
- Hard stop: `user_data_deletion`, `db/migrate/20261228100000_drop_trip_emails.rb` (drops stored user data). No other hard stop; no `gate_integrity` file in the diff.
- `bin/migration-guard --base 3155ec72`: pass, `WARN approved_table_drop`.
- Local `bin/rspec`, full suite including system specs, own database (`spot2fish_test_risk074c`, dropped afterwards), default Redis: 7853 examples, 0 failures, 64 pending; overall line coverage 98.46%.
- CI: `CI gate` success; no check on the head is failed or unfinished (read 17:39Z).
- Since e6c0fe1e: the PR's added and removed lines differ only in `deployed_release` in `db/rollback_safety.yml`; main's changes are blog content, its specs and `work/` files.
- Baseline: `db/rollback_safety.yml` names 3155ec72, which is main and what `bin/release-watch current` shows as production (v343, succeeded, created 17:30:59Z). Its release watch was not checked here; if it is rolled back, the baseline must move before the merge.

Gaps for QA: none (0).
Noted, not a gap: the DELETE at `app/models/trip.rb:47` (unchanged line) is run by no spec; its removal is the card's deferred follow-up.

## Release

PR 488 merged 2027-01-01 18:03Z as 589b1e78, live as v344. Post-deploy gate and main's CI green, 30-minute Sentry watch healthy at 18:38Z (run by the merge-queue thread). Rollback is code only, to v343; the migration stays.
