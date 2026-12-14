---
id: S2F-031
title: Users can record when they were last told a trophy record was beaten (schema only, nothing reads it yet)
status: released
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
risk: auto_merge/medium
pr: 270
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/270 (head 26e587b66d2ed1fa677c166d9bb8165a78c1a1ce, base main b0ac961)
- Cloud session, so no `bin/verify` (no Chrome). These stages passed by hand on 2026-12-13: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4167 examples, 0 failures, 62 pending), `bin/rubocop`, `bin/lint` (includes migration guard: pass, 1 migration), `bundle exec brakeman` (no warnings), `yarn test`, `bin/app-map --check`, `bin/tests-accompany-code`, `bin/changed-lines-coverage` (after `yarn test:coverage`). `CI gate` on the head sha: success (all 29 other checks success, including RSpec (system), Playwright e2e, "Deployed schema migrates to this commit" and "Old release on the new schema").
- SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: the migration spec and verify_data spec pass under each. They create no dated records (the migration spec inserts raw rows with no timestamps).
- Criteria:
  1. `spec/migrations/add_trophy_beaten_notified_at_to_users_spec.rb` "adds the column as nullable and reverses" (+ "runs outside a DDL transaction and is a no-op on a second run"); written first, failed (migration missing), then passed. `bin/migration-guard`: pass. Also checked `db:rollback` / `db:migrate` locally.
  2. `NEW_COLUMNS['users']` has `'trophy_beaten_notified_at' => nil`; `spec/upgrade_path/verify_data_spec.rb` fixture adds the column. With the fixture but without the NEW_COLUMNS entry the spec went red ("unexpected new column(s) trophy_beaten_notified_at"). Upgrade path workflow green in CI.
  3. Rollback safety ("Old release on the new schema") green in CI.
- Files: `db/migrate/20261213110000_add_trophy_beaten_notified_at_to_users.rb`, `db/schema.rb`, `spec/migrations/add_trophy_beaten_notified_at_to_users_spec.rb`, `script/upgrade_path/verify_data.rb`, `spec/upgrade_path/verify_data_spec.rb`, `docs/app_map.yml` (migration + spec under `trophies`, a note about the column added).
- For the reviewer: the migration and spec are the welcome-back ones with the name changed. Side note, not from this change: `bin/rspec spec/upgrade_path/verify_data_spec.rb` run by itself errors in `spec_helper` (`uninitialized constant DatabaseCleaner`) because nothing loads `rails_helper`. It passes when run with any rails_helper spec and in the full suite. Same on main.

## Review
Round 1 (2026-12-13), range b0ac961..26e587b (merge-base = origin/main b0ac961, head 26e587b66d2ed1fa677c166d9bb8165a78c1a1ce).

Verdict: approve

Findings: none.

- AC1: the migration adds one nullable `datetime` with no default and no index. It uses `SafeConstraints`, `disable_ddl_transaction!`, `with_lock_retries` and `if_not_exists`, and has an explicit `down` with `if_exists`. Apart from names and the comment, it matches `AddWelcomeBackSeenAtToUsers` exactly. The spec checks `after.keys - before.keys == ['trophy_beaten_notified_at']`, the type, nullability, no default, the existing rows being NULL, and that two rollbacks restore the table. The second example fails if `if_not_exists` is removed. Both examples fail without the migration, because the `require` of the migration file would fail. `db/schema.rb` version is 2026_12_13_110000 and the column is in the right place.
- AC2: `NEW_COLUMNS['users']` has the entry. The `verify_data_spec` fixture adds the column, so the spec fails without the NEW_COLUMNS entry.
- AC3 and CI: `CI gate` on 26e587b is `success` (check-run read via the REST API).
- Scope: only the 6 files the card lists. Nothing reads the column. No route, env var, outbound call or permission change. Idea source is not triager/feedback/release. `.github/`, `script/ci/` and `bin/ci-*` are not touched.
- App map: the migration and its spec are under `trophies`, and the notes describe the column truthfully.

Optional: none.

Review-only principles: 1 ok (no location data), 2 n/a, 3 ok (no disabled checks), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 ok (no backfill, and the migration fires no callbacks, mail, moderation or geocoding), 9 ok (both new tests fail without the change, nothing stubbed), 10 n/a, 11 n/a, 12 ok (the commit message, code comments and author-written PR text have no names, emails or account details; the PR's "Requested by" header is platform attribution).

## QA
History: round 1 (2026-12-13) pass; added a spec example (head 26e587b -> 35119c4).

Worktree /home/user/wt/S2F-031, head 35119c4764320adb5cd5219ead685967f2dd068c. Cloud session, so no `bin/verify` (no Chrome). These stages passed by hand on 35119c4: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4168 examples, 0 failures, 62 pending), `bin/rubocop`, `bin/lint` (migration guard: pass), `bundle exec brakeman` (0 warnings), `yarn test` (292 passed), `bin/app-map --check`, `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (no changed lines in scope). The proof for system specs and Playwright is `CI gate` on 35119c4: success, with all 30 check runs successful.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Migration adds a nullable datetime column with no default and no index, nothing else; existing rows are NULL; it rolls back cleanly | pass | `spec/migrations/add_trophy_beaten_notified_at_to_users_spec.rb` "adds the column as nullable and reverses" passes. `bin/migration-guard`: pass. Mutants fail as they should: a default, `:date`, a no-op `down`, or dropping `if_not_exists` each turn the spec red. **Finding:** adding an index to the migration left the spec green. I added the example "adds no index" (it compares `pg_indexes` in the scratch schema before and after) and confirmed it kills that mutant (commit 35119c4, test-only). A real `db:rollback`/`db:migrate` on my test DB removes and restores the column as `timestamp(6)`, null true, default nil. |
| 2 | Upgrade-path check knows the new column | pass | `NEW_COLUMNS['users']` has `'trophy_beaten_notified_at' => nil`. If that entry is removed, `spec/upgrade_path/verify_data_spec.rb` goes red. Locally, `bin/ci-upgrade-path` on scratch DB `spot2fish_upgrade_qa_s2f031` (with SKIP_STORAGE_VERIFY=1 and a throwaway SECRET_KEY_BASE) passed steps 1-7: the data was migrated as expected, the schema dump is identical to db/schema.rb, and the SQL audit found 1 safe statement. Step 8 (serving pages) needs the Azurite emulator, so the proof for it is CI "Deployed schema migrates to this commit": success on 26e587b and on 35119c4. |
| 3 | The release production runs today boots and serves against the migrated schema | pass | CI "Old release on the new schema" (Rollback safety): success on 26e587b and on 35119c4. |

- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: the migration spec and the verify_data spec pass under each. They create no dated records.
- Flag: none. Not a UI change. Nothing reads the column, so there are no signed-out, other-user or mobile paths to try. iOS: n/a.
- Mutation testing: the diff touches no file in `config/mutation.yml`. The CI mutation shards are green.
- Note for other agents: `bin/ci-upgrade-path` run locally precompiles into `public/assets` in the worktree. That makes `spec/lib/asset_hygiene_spec.rb` fail on the next local rspec run. Delete `public/assets` afterwards (I did).

Verdict: pass

## Migrations
Verdict: pass (0 findings)
- Script: `bin/migration-guard --base origin/main` exit 0, "pass (1 migration(s))".
- Manual read of `db/migrate/20261213110000_add_trophy_beaten_notified_at_to_users.rb`: additive nullable datetime, no default, no index, no backfill; `with_lock_retries`, `disable_ddl_transaction!`, `if_not_exists`/`if_exists`. Main's code is unaffected by an extra nullable column and a code rollback is safe.
- Round trip (scratch DB spot2fish_guard_s2f031, head 35119c4): schema load of main's schema ok; migrate ok and committed `db/schema.rb` matches; rollback STEP=1 ok and dump equals base (empty diff); re-migrate ok and schema.rb matches; scratch DB dropped.

## Risk
Round 1 (2026-12-13), head 35119c4764320adb5cd5219ead685967f2dd068c, worktree /home/user/wt/S2F-031.

Verdict: auto_merge
Tier: medium. 21 structural points (+15 schema: db/migrate/20261213110000_add_trophy_beaten_notified_at_to_users.rb, db/schema.rb; +6 size), 6 files, 140 lines. `bin/risk-score` exit 0.
Coverage: changed-line coverage 100.0% (0/0 changed Ruby lines in scope), tier needs 90%. Full non-system `bin/rspec`: 0 failures, line 97.35%. `yarn test:coverage`: 100% lines.
Cloud session: system specs not run locally (no Chrome). `CI gate` on 35119c4: success.
Hard stops: none. Gaps: 0 (additive nullable column, no index, nothing reads it; migration spec, NEW_COLUMNS and Rollback safety cover the three criteria).

## Privacy
- 2026-12-13 privacy-auditor at 35119c4: pass, 0 findings. Re-audit S2F-032: the notice must not reveal the other angler's spot or location, no coordinates in push/email payloads, timestamp not exposed on profiles or JSON.

## Conflicts
History: round 1 (2026-12-13) catch-up merge of origin/main 05de6ea, no conflicts.

- Merge: `git merge origin/main` (05de6ea) into card/S2F-031-trophy-notice-timestamp in /home/user/wt/S2F-031, no conflicted files. Merge commit 63ea132fc89887c0ba559ff404d8259a64ac64a1, pushed (no rebase, no force-push).
- Main since the old base (S2F-005, -011, -014, -023, -030, -038, CI ImageMagick, #284) added no migration and did not touch `db/schema.rb` or `script/upgrade_path/verify_data.rb`. The only shared file is `docs/app_map.yml`, and git merged it automatically (different hunks). Branch migration 20261213110000 is still the newest, so the schema version stays 2026_12_13_110000. `NEW_COLUMNS['users']` keeps `winback_email_sent_at`, `welcome_back_seen_at` and `trophy_beaten_notified_at`.
- Schema check: I loaded main's `db/schema.rb` into this worktree's test DB, then ran `db:migrate`. The dumped `db/schema.rb` is byte-identical to the committed one.
- Verify (cloud session, so no `bin/verify`; system specs and Playwright are covered by CI): `bin/app-map --check` OK; `bin/migration-guard --base origin/main` pass (1 migration); `bin/rubocop` 0 offenses; the card's specs (migration spec + verify_data spec) 25 examples, 0 failures; `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` 4278 examples, 0 failures, 63 pending. Not re-run by hand: bin/lint (apart from the migration guard), brakeman, yarn test.
- CI gate on 63ea132: success (all 30 check runs successful, including "Old release on the new schema" and "Deployed schema migrates to this commit").
- Catch-up: not clean. Old base b0ac961a82e67dca62ff109b8fc9ac65ea667738, old head 35119c4764320adb5cd5219ead685967f2dd068c, new main 05de6eade1448dd7514cbf732ee071d98ab28401, new head 63ea132fc89887c0ba559ff404d8259a64ac64a1. Of the three conditions, two hold: the merge had no conflicts, and `git diff <old base> <old head>` equals `git diff <new main> <new head>` apart from index lines. The third fails because main changed `docs/app_map.yml` (other features' entries), which is also in the card's diff. The card's own app-map hunks (trophies code/specs/notes) are unchanged.

Verdict: resolved

## Conflicts (round 2, release batch B)
History: round 1 catch-up of 05de6ea, no conflicts (resolved); round 2 below.

- Batch B chain (2026-12-13): 270 <- origin/main 15f0144; 274 <- new 270; 275 <- new 274; 280 <- new 275; 281 <- new 280. Merge commits only, no rebase, no force-push. No head changes config/mutation.yml or .github/ relative to main.
- Merge: `git merge origin/main` (15f0144: S2F-022 #272, S2F-021 #273, S2F-024 #276) into card/S2F-031-trophy-notice-timestamp. No conflicted files. Main added 20261213100000 (welcome_back_seen_at); this branch's 20261213110000 is still newest, schema version 2026_12_13_110000, schema diff vs main is the one added column.
- Local checks: bin/app-map --check OK; bin/rubocop (changed Ruby files) 0 offenses. No conflicted files, so no extra specs run here; the whole chain's mapped specs ran on the 281 head (2324 examples, 0 failures, 63 pending). No bin/verify run (cloud session).
- Catch-up: not clean. Old base 05de6eade1448dd7514cbf732ee071d98ab28401, old head 63ea132fc89887c0ba559ff404d8259a64ac64a1, new main 15f014443593c20a35c70fd41a43b2640842e1d0, new head ac0f76987cefbe45b0f0bf7ae0ca5bba6cb982ae. Merge had no conflicts and the card's diff is identical (minus index lines), but main changed docs/app_map.yml, which is also in the card's diff.

Verdict: resolved
- CI gate on ac0f769: success.

## Release

2026-12-13: batch B (trophy "record beaten" chain), merged with merge commits; merge sha 7e3a713; final main 78140427714df646fe4181d55cf434307ed8a8f4. Rollback target Heroku v148 (15f014443593c20a35c70fd41a43b2640842e1d0). Status: deploying.

Release verified (release-watcher): Heroku v149 (7814042) released 2026-12-13T22:11:07Z, previous v148 (15f0144); gate run 49170806122 (Post-deploy gate 7814042) success; Sentry watch healthy (ended 2026-12-13T22:43:56Z); monitor.yml no red run after release. Covers batch B. Status: released.
