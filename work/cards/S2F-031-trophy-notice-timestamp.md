---
id: S2F-031
title: Users can record when they were last told a trophy record was beaten (schema only, nothing reads it yet)
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-031-trophy-notice-timestamp
depends_on: []          # card ids that must be merged first
touches_schema: true    # adds users.trophy_beaten_notified_at (additive)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # invisible: a nullable column nothing reads until S2F-032
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # no other card in flight adds a migration or edits db/schema.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [migration, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
I-009 notifies an angler when another angler takes their Trophy Case record, "at most one per day". The cap needs a
durable per-member timestamp that two jobs running at once can claim atomically (Redis cache is not durable and is
not the house place for a send cap; S2F-010 used `users.winback_email_sent_at` the same way). This card adds only
the column, so the idea has one schema card and the rest can ship without touching `db/schema.rb`.

## Acceptance criteria

1. The migration adds `users.trophy_beaten_notified_at` (datetime, nullable, no default, no index) and nothing
   else; existing rows get `NULL`, and it rolls back cleanly.
   Verify: `spec/migrations/add_trophy_beaten_notified_at_to_users_spec.rb` "adds the column as nullable and reverses"; `bin/migration-guard` passes
2. The upgrade-path check knows the new column (existing users read `NULL` after the release phase migrates the
   deployed schema).
   Verify: `script/upgrade_path/verify_data.rb` `NEW_COLUMNS[:users]` includes `'trophy_beaten_notified_at' => nil`; `bin/ci-upgrade-path` (CI: upgrade-path.yml) green
3. The release production runs today (`db/rollback_safety.yml`) boots and serves against the migrated schema.
   Verify: `Rollback safety` workflow green on the PR

## Design decisions

- One additive migration, `AddTrophyBeatenNotifiedAtToUsers`, modelled on
  `db/migrate/20261213100000_add_welcome_back_seen_at_to_users.rb`: `include DbIntegrity::SafeConstraints`,
  `disable_ddl_transaction!`, `with_lock_retries { add_column ..., if_not_exists: true }`, an explicit `down` with
  `remove_column ..., if_exists: true`.
- No index: the column is only read and written by primary key (`User.where(id:)`) in S2F-032's claim.
- No backfill: `NULL` means "never notified", which is correct for everyone.
- Model the migration spec on `spec/migrations/add_welcome_back_seen_at_to_users_spec.rb` (scratch database,
  `after.keys - before.keys == ['trophy_beaten_notified_at']`, column type `timestamp without time zone`, nullable).
- App map: add the migration and its spec to the `trophies` feature (`code` / `specs`).
- Judge: overlaps `[]` checked: S2F-003, S2F-010 and S2F-020 (the other schema cards) are released and no other card in flight has `touches_schema: true`. The develop step still holds this card until no schema card is in flight.

## Out of scope
- Anything that reads or writes the column (S2F-032).
- Renames, retypes or drops of any column.

## Notes for the developer
- Files: `db/migrate/*_add_trophy_beaten_notified_at_to_users.rb`, `db/schema.rb`,
  `spec/migrations/add_trophy_beaten_notified_at_to_users_spec.rb`, `script/upgrade_path/verify_data.rb`
  (`NEW_COLUMNS`; S2F-010's round 1 went red without this), `docs/app_map.yml`.
- Only one schema card in flight at a time; check none is in progress before starting.

## Log
- 2026-12-13 refiner: created
- 2026-12-13 judge: approve. 3 criteria with specs (migration spec, upgrade-path NEW_COLUMNS, Rollback safety); one additive nullable column modelled on S2F-020; flag none is right (nothing reads it); no hard stop.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
