---
id: S2F-074
title: The email addresses once typed into the trip form are deleted for good (trip_emails table dropped)
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
pr: null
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
