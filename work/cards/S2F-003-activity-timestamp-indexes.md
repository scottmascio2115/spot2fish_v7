---
id: S2F-003
title: Index catches and saved spots by angler and time so the win-back counts stay cheap
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-006             # the work/ideas.md entry this came from
branch: card/S2F-003-activity-timestamp-indexes
depends_on: []          # card ids that must be merged first
touches_schema: true    # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-010, S2F-020] # card ids touching the same hot files (orchestrator serializes them)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [migration, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 256
---

## Why
The win-back metrics (S2F-002, idea I-006) and the win-back email/welcome-back features (I-007, I-008) all ask
"when was this angler's last catch or saved spot" and "who was active in week W". `catches` is indexed on
`(user_id, caught_at)` but not on `created_at`, and `user_spots` only on `user_id` and `(user_id, spot_id)`, so
both questions scan the tables. The idea lists query cost as its risk and asks for indexed aggregates.

## Acceptance criteria

1. After `db:migrate`, `catches` has a non-unique index `index_catches_on_user_id_and_created_at` on
   `(user_id, created_at)` and `user_spots` has `index_user_spots_on_user_id_and_created_at` on
   `(user_id, created_at)`, both valid, and `db/schema.rb` lists them.
   Verify: spec/migrations/activity_timestamp_indexes_spec.rb "catches and user_spots are indexed on user_id and created_at"
2. The migration builds both indexes concurrently, outside a transaction, and re-running it after an
   interrupted build replaces an INVALID leftover instead of accepting it.
   Verify: bin/migration-guard (run by bin/lint) passes on the new migration; spec/migrations/activity_timestamp_indexes_spec.rb "rebuilds an invalid leftover index"
3. The release production currently runs boots and serves against the migrated schema.
   Verify: the `Rollback safety` workflow (db/rollback_safety.yml) is green on the PR
4. Nothing an angler or admin sees changes: the full suite passes unchanged.
   Verify: bin/verify

## Design decisions

- One migration file, two indexes, using the house helper: `include DbIntegrity::SafeConstraints`,
  `disable_ddl_transaction!`, `build_lookup_index :catches, %i[user_id created_at]` and
  `build_lookup_index :user_spots, %i[user_id created_at]` (pattern:
  `db/migrate/20261210230005_index_spots_on_created_at.rb`). `down` drops both with `if_exists: true`.
- Additive only. Do not drop `index_catches_on_user_id` or `index_user_spots_on_user_id`, even though the new
  composite indexes cover them; dropping is a separate later card.
- No code changes; S2F-002 does not depend on this card and is correct without it.
- Judge: criteria 3 and 4 are proven by named CI gates (`Rollback safety`, `bin/verify`), not a new spec; accepted for an invisible, additive index migration with no behaviour to observe.
- Judge: overlaps filled with S2F-010 and S2F-020 (both edit `db/schema.rb`); `touches_schema` already serializes them.

## Out of scope
- Dropping now-redundant single-column indexes.
- Any change to `AdminMetrics` or `AnglerActivity` queries.
- Indexes on `posts`, `likes` or other engagement tables.

## Notes for the developer
- Only one migration may be in flight at a time (`touches_schema: true`); the orchestrator serializes it with
  any I-007 card that adds opt-out/last-sent columns.
- Write the spec in the style of `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb`, which covers
  `20261210230005_index_spots_on_created_at.rb`. Put the spec where `bin/app-map` maps it and add
  the migration/spec to the right feature in `docs/app_map.yml` if the map lists migrations.
- `bin/ci-upgrade-path` runs the Procfile release against the deployed schema; concurrent index builds are fine
  there.

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: approve (overlaps filled: S2F-010, S2F-020)

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/256 (branch `card/S2F-003-activity-timestamp-indexes`, commit fec9cd7)
- bin/verify: NOT green locally (2026-12-12). Every failure came from the environment: all 281 failing examples are `spec/system/**` specs that could not start a browser (`BrowserStartup::Failed`: ChromeDriver 147 against Chrome 158 in the container, and Selenium Manager cannot download a matching driver because googlechromelabs.github.io is blocked). Every non-system spec passed (4068 examples in total, 0 non-browser failures). bin/verify stops after rspec, so I ran its remaining steps one by one: bin/rubocop clean, bin/lint pass (migration guard "pass (1 migration(s))"; erb_lint needs a UTF-8 locale here), brakeman no warnings, yarn test pass, bin/app-map --check OK, bin/tests-accompany-code "no behaviour change in app/ or lib/". The CI gate on the PR is the authority for system specs and Rollback safety.
- Files changed:
  - `db/migrate/20261212120000_index_catches_and_user_spots_on_user_id_and_created_at.rb` (new)
  - `db/schema.rb` (two indexes added, version bumped)
  - `spec/migrations/activity_timestamp_indexes_spec.rb` (new; mapped through `spec/migrations/**`. The app map does not list migrations)
  - `spec/migrations/join_table_constraints_spec.rb`
- Criteria: 1 and 2 are covered by the new spec (built valid with the schema.rb definition, listed in schema.rb, concurrent and outside a DDL transaction, rebuilds an INVALID leftover, idempotent, rolls back twice and keeps `index_catches_on_user_id`) plus bin/migration-guard. 3 is the `Rollback safety` workflow on the PR. 4 is bin/verify / the CI gate (see above).
- For the reviewer: `join_table_constraints_spec.rb` has an example, "ends with the same columns, indexes and constraints as db/schema.rb", that compares the scratch `user_spots` against the real schema. It failed once the new index existed. That example now also runs this later migration against a stand-in `catches` table, so the scratch copy reaches the end state schema.rb records. The assertion itself is unchanged.
- Migration class uses `Migration[8.0]` to match the other 2026-12 migrations.

## Review
History: round 1 (2026-12-12) approve.

Verdict: approve

Reviewed commit fec9cd7 (`git diff origin/main...origin/card/S2F-003-activity-timestamp-indexes`). `CI gate` on fec9cd7 is completed/success, and every workflow under it is green, including `Old release on the new schema` (Rollback safety), `Deployed schema migrates to this commit`, `ERB lint + migration guard`, `RSpec (system)` and `Tests accompany code`.

Findings: none.

- AC1: the migration builds both composite indexes. The spec "catches and user_spots are indexed on user_id and created_at" checks validity and the exact definition, and `db/schema.rb` lists both (checked by "lists both indexes in db/schema.rb, non-unique"). Without the migration file the require fails and the spec goes red.
- AC2: the migration uses `build_lookup_index` and `disable_ddl_transaction!`. The spec checks that both builds are `CREATE INDEX CONCURRENTLY`, plants a real INVALID index (division by zero during a concurrent build) and asserts it is dropped and rebuilt. The migration-guard CI job is green.
- AC3/AC4: CI gate green, including Rollback safety and the full system suite.
- `down` is reversible and idempotent: it uses `if_exists: true` with a concurrent drop, and the spec rolls back twice. The single-column `user_id` indexes are kept, as the card requires.
- `spec/migrations/join_table_constraints_spec.rb`: the schema-tie assertion is unchanged. The example now also applies the later migration, so the scratch `user_spots` reaches the end state that schema.rb records. This is not a loosening and stays in scope.
- No app code, routes, views, `.github/`, `script/ci/`, `bin/ci-*`, `config/mutation.yml` or coverage skips are touched. The app map lists no migrations, and `spec/migrations/**` is already mapped. Idea I-006 is `Source: scott`, so check 7 does not apply.

Optional:
- `join_table_constraints_spec.rb:518`: the comment shortens the class name to `IndexCatchesAndUserSpots...`. Spelling out the full name would make it greppable.

Review-only principles: 1 ok (no location data); 2 n/a; 3 ok (no new disables); 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 ok (concurrent, idempotent index build; no callbacks, mail or geocoding; no backfill); 9 ok (new specs fail without the migration; nothing under test is stubbed); 10 n/a; 11 n/a; 12 ok (commit, PR text and comments contain no names, emails or account details).

## QA
History: round 1 (2026-12-12) pass.

Tested commit fec9cd7 in worktree /home/user/wt/S2F-003. `CI gate` on fec9cd7 is completed/success, and all 30 check runs under it are green.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Both composite indexes exist, non-unique and valid, and `db/schema.rb` lists them | pass | `spec/migrations/activity_timestamp_indexes_spec.rb` "catches and user_spots are indexed on user_id and created_at" and "lists both indexes in db/schema.rb, non-unique" pass. After `RAILS_ENV=test db:prepare`, `pg_index` shows `index_catches_on_user_id_and_created_at` and `index_user_spots_on_user_id_and_created_at` as indisvalid=t, indisunique=f, btree (user_id, created_at). `index_catches_on_user_id` and `index_user_spots_on_user_id` are kept. `db/schema.rb` lines 106 and 530. |
| 2 | Built concurrently, outside a transaction; an INVALID leftover is rebuilt | pass | `bin/migration-guard`: "pass (1 migration(s))", also green in CI as "ERB lint + migration guard". Named spec "rebuilds an invalid leftover index" passes. Manual mutation 1: swapping to `add_index ... if_not_exists: true` killed (fails "rebuilds an invalid leftover index"). Manual mutation 2: removing `disable_ddl_transaction!` killed (fails "builds concurrently, outside a DDL transaction"). Both reverted. |
| 3 | The release production runs boots against the migrated schema | pass | Rollback safety check "Old release on the new schema" is success on fec9cd7. So is "Deployed schema migrates to this commit". |
| 4 | Nothing visible changes; the full suite passes | pass | Local `bin/verify` (log /tmp/s2f003_verify.log): 4068 examples, 281 failures. All 281 are `spec/system/**` with `BrowserStartup::Failed`, because the proxy blocks the ChromeDriver download. 0 non-system failures. The rest of the gate, run step by step: app-map OK, rubocop no offenses, bin/lint pass, brakeman 0 warnings, Vitest 292 passed. CI "RSpec (system)", "RSpec (non-system)" and "Playwright e2e" are success. |

Other checks: no flag (`flag: none`), no UI and no app code changed, so unhappy-path and UI runs do not apply. `ios: false`. "Tests accompany code", changed-lines coverage and all four mutation shards are green. The diff touches no file in `config/mutation.yml`. The `join_table_constraints_spec.rb` change keeps its assertion and passes; the related specs give 35 examples, 0 failures.

Verdict: pass

## Migrations
History: round 1 (2026-12-12) pass.

Verdict: pass

Commit fec9cd7, migration `db/migrate/20261212120000_index_catches_and_user_spots_on_user_id_and_created_at.rb`.

Script (`bin/migration-guard --base origin/main`): exit 0, "pass (1 migration(s))", no findings.

Own findings: none.
- Expand/contract: additive only (two composite indexes). `main` code is unaffected before or after a rollback; no column or table is changed.
- Indexes use `build_lookup_index` (concurrent, drops and rebuilds an INVALID leftover) with `disable_ddl_transaction!`. `down` drops both with `algorithm: :concurrently, if_exists: true`.
- No backfill, no column removal, no ALTER TABLE lock.

Round trip (scratch DB `spot2fish_guard_s2f_003_mg`, dropped afterwards, `db/schema.rb` restored):
1. Load origin/main schema: ok
2. `db:migrate`: ok
3. `git diff --exit-code db/schema.rb`: clean (committed schema matches)
4. `db:rollback STEP=1`: ok
5. Rolled-back dump vs base (ignoring version): identical
6. Re-migrate and schema.rb diff: ok, clean

## Risk
History: round 1 (2026-12-12) auto_merge/medium.

Verdict: auto_merge

Scored commit fec9cd7 (worktree /home/user/wt/S2F-003). Script exit 0.
- Tier: medium, 21 structural points: +15 schema (the migration and db/schema.rb), +6 size (4 files, 188 lines).
- Changed-line coverage: 100.0% (0/0 executable app/lib lines; the change is a migration, schema and specs). The tier needs 90%.
- Specs: non-system `bin/rspec` gave 3787 examples, 0 failures, 62 pending. System specs can't start Chrome in this container, so CI covers them. Line coverage 97.29%.
- CI: `CI gate` on fec9cd7 completed/success.
- Hard stops: none.
- Sanity check: the migration is additive, concurrent and outside a DDL transaction, and `down` is idempotent. No app code, views or public pages change, so there is nothing to raise.

Gaps: none.

## Release
- 2026-12-12 releaser: squash-merged PR 256 (head fec9cd7) as 7d749dd47151c363cb880590eb64d0ae0f4ce364. Deploys via Heroku auto-deploy once CI on main is green; release-watcher takes over.
- Previous release (rollback target): v128, commit 6df0cdf762b37ae01d2e9c6d415e7c2a45fe750f, released 2026-12-12T22:58:38Z (bin/release-watch current).
- Re-checked: QA pass, Risk auto_merge, hard_stops empty (bin/risk-score on fec9cd7), Migrations pass, CI gate success, Rollback safety success, mergeable, up to date with main.

Status: released
- Release: Heroku v129 (commit 7d749dd4), created_at 2026-12-13T00:03:04Z; previous v128 (6df0cdf).
- Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49043534849 (success).
- Sentry watch: healthy, 16 checks over 30 minutes.
- Monitor.yml: see release-watcher reply (no run went red after the release).
- Nothing rolled back, no fix idea.
