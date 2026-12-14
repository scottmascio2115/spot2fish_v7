---
id: S2F-020
title: The app can tell when an angler is back after 30+ quiet days and has not been welcomed for it yet (no UI yet)
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-008             # the work/ideas.md entry this came from
branch: card/S2F-020-welcome-back-eligibility
depends_on: [S2F-002]   # reuses AnglerActivity (the one definition of "active")
touches_schema: true    # adds users.welcome_back_seen_at (additive, nullable)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # invisible: nothing calls the service until S2F-021
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-002, S2F-003, S2F-010]     # both edit app/services/angler_activity.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [migration, feed, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 2 }
risk: auto_merge/medium
pr: 264
---

## Why
Idea I-008 (Scott, win-back plan, 2026-12-12): an angler who returns after weeks away lands on the normal feed
with nothing prompting them to log. The welcome-back card (S2F-021) needs a rule for "this angler is back after a
lapse and hasn't been welcomed for it" and somewhere to remember that they were welcomed. This card adds that rule
as a service plus one nullable column, with no caller, so the migration ships and is proven on its own. The crew
counts the card shows are S2F-023. "Active" follows the strategy's definition (logged a catch or saved a spot;
`work/strategy.md`) through S2F-002's `AnglerActivity`.

## Acceptance criteria

1. Given an angler whose latest catch was logged (`catches.created_at`) 31 days ago and whose latest saved spot
   (`user_spots.created_at`) was 40 days ago, and who has never been welcomed back, then `WelcomeBack#eligible?`
   is true and `#since` is the time of that catch.
   Verify: spec/services/welcome_back_spec.rb "is eligible after 30 quiet days, measured from the latest catch or saved spot"
2. Given an angler whose latest catch was logged 29 days ago, or who saved a spot 2 days ago (even with an old
   catch), then `#eligible?` is false. A catch backdated with an old `caught_at` but logged recently counts as
   recent.
   Verify: spec/services/welcome_back_spec.rb "is not eligible while the angler logged a catch or saved a spot in the last 30 days"
3. Given an eligible angler, after `#mark_seen!` the same angler is no longer eligible (once per return), and
   viewing pages or calling `#mark_seen!` does not change `AnglerActivity.last_active_at` for them. When that
   angler then logs a catch and goes quiet for another 31 days, they are eligible again.
   Verify: spec/services/welcome_back_spec.rb "is shown once per return and becomes eligible again after a new lapse"
4. Given an angler who has never logged a catch or saved a spot, then `#since` is their sign-up time
   (`users.created_at`): eligible from 30 days after sign-up, not before.
   Verify: spec/services/welcome_back_spec.rb "uses the sign-up time for an angler who never logged anything"
5. Smoke-test accounts (`smoke_test: true`) are never eligible.
   Verify: spec/services/welcome_back_spec.rb "never welcomes smoke-test accounts back"
6. The migration adds `users.welcome_back_seen_at` (datetime, nullable, no default), is reversible, and leaves
   every existing user with `NULL`.
   Verify: spec/services/welcome_back_spec.rb "existing users start with no welcome_back_seen_at" plus `bin/rails db:migrate db:rollback db:migrate` and `bin/migration-guard` green in `bin/verify`

## Design decisions

- **Schema:** one migration, `AddWelcomeBackSeenAtToUsers`, `add_column :users, :welcome_back_seen_at, :datetime,
  if_not_exists: true` inside `with_lock_retries` with `disable_ddl_transaction!` and
  `include DbIntegrity::SafeConstraints` (migration skill). No index (it is only read for the current user's own
  row). No backfill. Commit `db/schema.rb`.
- **Activity definition** comes from `AnglerActivity` (S2F-002): a catch row (`catches.created_at`) or a
  `user_spots` row (`user_spots.created_at`). Add one class method there, `AnglerActivity.last_active_at(user)`,
  returning the latest of those two timestamps for that one user (or `nil`), in one query
  (`SELECT GREATEST((SELECT MAX ...catches), (SELECT MAX ...user_spots))`). It is not restricted to S2F-002's
  winback population (official accounts get a value too); document that.
- **Service:** `app/services/welcome_back.rb`, `WelcomeBack.new(user, now: Time.current)`. Public API in this
  card: `eligible?`, `since`, `mark_seen!`. Constant `LAPSE = 30.days`. S2F-023 adds the crew counts to the same
  class; keep the constructor signature as written so it can.
  - `since` = `AnglerActivity.last_active_at(user) || user.created_at` (memoized).
  - `eligible?` = `!user.smoke_test? && since <= now - LAPSE && (user.welcome_back_seen_at.nil? ||
    user.welcome_back_seen_at < since)`. This is what "once per return" means: once welcomed, the angler is not
    welcomed again until a new catch/spot moves `since` past `welcome_back_seen_at` and a new 30-day lapse passes.
  - `mark_seen!` = `user.update_column(:welcome_back_seen_at, now)` (no callbacks, no `updated_at` bump).
- Official accounts are not excluded from eligibility here (they are house personas that never sign in; the
  founder is a real person and may see the card). Only smoke-test accounts are excluded.
- The service never reads or returns coordinates, spot names or catch details.
- Judge: criterion 6's reversibility is proven by `spec/migrations/rollback_roundtrip_spec.rb`, which rolls back and re-applies every migration newer than the deployed release; that spec must stay green. Overlaps now also name S2F-003 and S2F-010 (both add migrations and edit `db/schema.rb`; one schema card in flight at a time).

## Out of scope
- Crew catch/spot counts: S2F-023.
- Any UI, controller wiring, flag check or copy: S2F-021 (card) and S2F-024 (dismiss).
- The admin metric for the card: S2F-022.
- Visit-based "away" tracking (last page view); lapse is catch/spot activity only, by design (the idea's risk:
  page views must not count as active).
- Emails or pushes to lapsed anglers (I-010, I-011).
- Changes to `AnglerActivity` beyond adding `last_active_at(user)`.

## Notes for the developer
- Files: new `db/migrate/<ts>_add_welcome_back_seen_at_to_users.rb`, `db/schema.rb`, new
  `app/services/welcome_back.rb`, `app/services/angler_activity.rb` (one method), new
  `spec/services/welcome_back_spec.rb`. Add the service and spec to the `feed` feature in `docs/app_map.yml`
  (`bin/app-map --check`).
- `depends_on: [S2F-002]` means its metrics half (`AnglerActivity`); S2F-002 is being split and keeps
  `AnglerActivity`, so the dashboard UI card (S2F-004) is not a dependency.
- Only one schema card in flight at a time: S2F-003 (indexes for S2F-002) also touches schema; the orchestrator
  serializes them.
- Rollback safety: the old release must boot against the migrated schema; an added nullable column is fine.
- Invariants: N+1 (single-user aggregates only); no coordinates or user data in the service's output.
- Use `travel_to` and explicit `created_at` on catches/user_spots in specs.

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: revise. Fixes:
  1. 10 criteria (cap 6): split. Keep id S2F-020 for the migration and eligibility (criteria 1-5, 10); move the crew counts (criteria 6-9) to a new card depending on it, and point S2F-021's `depends_on` at both.
  2. Crew must leave out official (house persona) accounts: every new angler auto-follows them (`FollowGraph#follow_official_accounts`), so seeded persona content would be shown as "your crew logged ...", which is fake activity on the strategy's never-list. Add it to the crew rule and to the counts' spec (S2F-002 already leaves official accounts out of its population).
- 2026-12-12 refiner: revised per judge fix 1 (crew counts moved to S2F-023; 6 criteria); fix 2 applied in S2F-023
- 2026-12-12 judge: approve (round 2). Split done (6 criteria); official accounts excluded from the crew in S2F-023; schema overlaps added (S2F-003, S2F-010).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/264 (head d434e2b; CI gate: success, every workflow green incl. RSpec (system), Old release on the new schema, Deployed schema migrates to this commit)
- bin/verify: run 2026-12-13; every non-system example green (4440 examples, 281 failures, all in spec/system: Chrome cannot start in this sandbox; system specs left to CI). bin/verify stops after rspec, so the remaining stages were run by hand, all green: bin/rubocop, bin/lint (incl. migration guard: pass, 1 migration), bundle exec brakeman (no warnings), yarn test (292), bin/app-map --check, bin/tests-accompany-code, bin/changed-lines-coverage (21/21 lines, 6/6 branches), spec/migrations/rollback_roundtrip_spec.rb, `bin/rails db:rollback db:migrate`.
- Files: app/services/welcome_back.rb (new), app/services/angler_activity.rb (`last_active_at(user)`), db/migrate/20261213100000_add_welcome_back_seen_at_to_users.rb, db/schema.rb, spec/services/welcome_back_spec.rb, spec/migrations/add_welcome_back_seen_at_to_users_spec.rb, script/upgrade_path/verify_data.rb + spec/upgrade_path/verify_data_spec.rb (NEW_COLUMNS), docs/app_map.yml (feed code/specs/notes; admin note).
- For the reviewer: `last_active_at` is built with Arel (GREATEST over two scalar subqueries, no FROM), not interpolated SQL; select_value returns a Time, converted with `in_time_zone`. Its spec (single query, nil for no activity) lives in welcome_back_spec.rb, as the card names that file. "Viewing pages" in criterion 3 is simulated by updating Devise sign-in tracking and `touch`, since this is a service spec with no caller yet. `mark_seen!` uses `update_column` per the design; no rubocop disable was needed.

## Review
History: round 1 (2026-12-13, head d434e2b): approve.

Verdict: approve

Findings: none blocking.

Checked: every criterion 1-6 has the named example in `spec/services/welcome_back_spec.rb` (plus `spec/migrations/add_welcome_back_seen_at_to_users_spec.rb` for up/down/re-run on rows), each fails without the change (class/column/method absent); boundary at exactly 30 days, saved-spot-newer, backdated `caught_at`, founder/official, single-query and nil cases also covered. `WelcomeBack` matches the design exactly (`since` memoized, `eligible?` order, `mark_seen!` via `update_column`). `AnglerActivity.last_active_at` is one bound Arel query, `unscoped` like the existing `events`, no other AnglerActivity change. Migration: `with_lock_retries` + `disable_ddl_transaction!` + `if_not_exists`/`if_exists`, reversible, no index/backfill/callbacks; `db/schema.rb` committed; `Migration[8.0]` matches every other migration in the repo. `script/upgrade_path/verify_data.rb` NEW_COLUMNS + its spec fixture are required by the Upgrade path check for any added column (in scope). `docs/app_map.yml` lists the new service and specs under `feed` with a truthful note, and the admin note points at the new method. No `.github/`, `script/ci/`, `bin/ci-*`, `config/mutation.yml` or coverage-skip changes. Idea I-008 is `Source: scott`, so check 7 does not apply. CI gate on d434e2b: completed/success.

Optional:
- spec/services/welcome_back_spec.rb:95 `expect(updated_at).to be <= user.updated_at` holds trivially after the explicit `user.touch`; it proves nothing. The "leaves updated_at alone" example at :111 is the real check, so this line could go.
- spec/migrations/add_welcome_back_seen_at_to_users_spec.rb:86 the "no-op on a second run" example only asserts no error; also asserting `columns` is unchanged between the runs would make it say what its name says.

Review-only principles: 1 ok (no coordinates or location read or returned), 2 n/a (no signed-out surface), 3 n/a (no disabled checks added), 4 n/a (no AzureService), 5 n/a (no forms), 6 n/a (no feed composition or pagination; `now:` is injected), 7 n/a (no admin aggregation), 8 ok (no backfill; migration fires no callbacks, mail, moderation or geocoding), 9 ok (every new example fails without the change; nothing under test is stubbed), 10 n/a (no new way to see or act on content), 11 n/a (no UI), 12 ok (commit message, PR text and comments carry no names, emails or account details beyond the standard attribution header).

## QA
History: round 1 (2026-12-13, head d434e2b -> d8b3ff7): pass after a spec-only fix (time bomb in the criterion 3 example).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Catch 31d / spot 40d, never welcomed: eligible, `since` = catch time | pass | `welcome_back_spec.rb` "is eligible after 30 quiet days, measured from the latest catch or saved spot" (exact `since` match). Kills these mutants: GREATEST->LEAST, `.minimum`, catches only, `>=`/29/31-day boundary |
| 2 | Catch 29d, or spot 2d with an old catch, or a backdated `caught_at` logged recently: not eligible | pass | "is not eligible while the angler logged a catch or saved a spot in the last 30 days" (all three cases, plus `since` == created_at for the backdated one). Kills the `caught_at` mutant and the UserSpot-dropped mutant. Boundary: "is eligible exactly 30 days after the last activity" |
| 3 | Once per return; page views and `mark_seen!` do not move `last_active_at`; eligible again after a new catch + 31 quiet days | pass (spec fixed by QA) | "is shown once per return and becomes eligible again after a new lapse". On d434e2b it **failed whenever the clock was past 2026-12-13 12:00 UTC** (user created at wall-clock time, then `touch`ed under `travel_to(now)`, so `updated_at` went backwards; repro: `SPEC_CLOCK=2026-12-14T09:00:00Z bin/rspec spec/services/welcome_back_spec.rb`). Fixed in d8b3ff7: user created under the frozen clock, and the `updated_at` comparison dropped because it asserted nothing (the reviewer's optional note). New example "records the injected time and stays welcomed when the welcome is at the same instant as the latest activity" kills the `seen <= since` and `Time.current` mutants, which had survived |
| 4 | No activity: `since` = sign-up; eligible from 30 days after sign-up, not before | pass | "uses the sign-up time for an angler who never logged anything" (30d true, 29d false). Kills the `created_at`->`updated_at` mutant |
| 5 | Smoke-test accounts are never eligible | pass | "never welcomes smoke-test accounts back" (90d lapse, still false). Kills the guard-removed mutant. Official and founder accounts stay eligible ("counts official accounts...") |
| 6 | Nullable datetime column with no default, reversible, existing rows NULL | pass | "existing users start with no welcome_back_seen_at"; `spec/migrations/add_welcome_back_seen_at_to_users_spec.rb`; `spec/migrations/rollback_roundtrip_spec.rb` green; manual `db:rollback` (column gone) then `db:migrate` gives `[:datetime, true, nil]`, and `db/schema.rb` is unchanged; `bin/migration-guard` pass; CI "Old release on the new schema" + "Deployed schema migrates to this commit" green on d434e2b |

Other checks: no UI, flag or iOS work, so no app run was needed. 12/12 examples pass under every `SPEC_CLOCK` (none, utc-midnight, month-end, year-end, leap-day, 2026-12-14, 2027-03-01) and in TZ=America/Los_Angeles; `bin/flake-detect --runs 5` is stable. 16 hand mutants of `welcome_back.rb` and `angler_activity.rb#last_active_at` are all killed after the fix; neither file is in `config/mutation.yml`. `bin/verify`: 4441 examples, all 281 failures are in `spec/system` (Chrome cannot start in this sandbox); rubocop, lint and migration guard, brakeman (0 warnings), vitest (292), app-map, tests-accompany-code and changed-lines coverage (21/21 lines, 6/6 branches) were run by hand and are green. CI gate on d434e2b: success with every check green; CI needs to re-run on d8b3ff7 (spec-only change).

Verdict: pass

## Migrations
Verdict: pass (0 findings) — head d8b3ff7

Script: `bin/migration-guard --base origin/main` exit 0, "pass (1 migration(s))", no findings.

Manual read of `db/migrate/20261213100000_add_welcome_back_seen_at_to_users.rb`: additive nullable column, no default, no backfill, no index; expand/contract safe (old code ignores the column, rollback of code is fine); `with_lock_retries` + `disable_ddl_transaction!` + `if_not_exists`/`if_exists` make it idempotent and lock-safe. No unsafe patterns.

Round trip on scratch DB `spot2fish_guard_s2f_020` (dropped afterwards):
1. schema:load from origin/main schema: ok
2. db:migrate: ok
3. `git diff --exit-code db/schema.rb`: clean (committed schema matches)
4. db:rollback STEP=1: ok
5. schema dump diff vs base (ignoring version line): empty
6. re-migrate + schema diff: clean

History: (none previous)

## Risk
History: round 1 (2026-12-13, head d8b3ff7): auto_merge/medium.

Verdict: auto_merge
Tier: medium (27 structural points: +15 schema, +12 size; 9 files, 387 lines)
Changed-line coverage: 100.0% (21/21), tier needs 90%
Specs: bin/rspec excluding spec/system: 4160 examples, 0 failures (62 pending, Azurite/Chrome-dependent). System specs left to CI.
CI: `CI gate` on d8b3ff7 completed/success.
Hard stops: none.
Gaps: none (0). Sanity check: no coordinates or user content in the service; migration is additive, nullable, reversible; Old release / Deployed schema / rollback roundtrip checks green.

## Release
- 2026-12-13 releaser: merged PR 264 as 95337723049177539dbe7dc087ec60d4f0b25847 (squash, pinned to head d8b3ff7). Previous release v134 (af722745d190819cb8c53600839b84ed87b920e2). Release-watcher next.
- 2026-12-13 release-watcher: Heroku v135 released the merge (created_at 2026-12-13T06:03:40Z, previous v134 af722745). Gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49074751731 (Post-deploy gate 95337723): success. Sentry watch 30 min: healthy (16 checks). monitor.yml: no run after release went live, latest earlier run success. No rollback, no idea written.
- Status: released
