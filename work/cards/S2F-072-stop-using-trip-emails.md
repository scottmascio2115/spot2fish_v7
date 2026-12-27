---
id: S2F-072
title: The trip form has no Emails field for anyone, and no code reads or writes trip_emails any more
status: released
idea: I-043
branch: card/S2F-072-stop-using-trip-emails
depends_on: [S2F-070, S2F-071]   # both must be merged before dev starts (neither is on 2026-12-17). Merge gate as well: trip_form_without_emails is `on` and `bin/flag cleanup` lists it as `retire` (on for everyone 3+ days, docs/feature_flags.yml retire_after_days)
touches_schema: false
ios: false              # web form inside the shell; nothing under ios/
flag: none              # retires trip_form_without_emails: everyone already has the new form when this merges, so nobody sees a change
hard_stop: [gate_integrity]   # approved by Scott 2026-12-17 (work/decisions.md, I-043 dead trip-invite code incl. the e2e trip_invites backdoor). It also deletes the trip_form_without_emails entry from docs/feature_flags.yml (a gate file; the flag's standard retirement): see Open questions.
overlaps: [S2F-071, S2F-074]   # S2F-071: trip.rb, trips specs, backdoor, journey; S2F-074: script/rollback_safety/migration_roundtrip.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test, flag-rollout]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/low
pr: 334
---

## Why
After S2F-070 the Emails field is gone for anglers with `trip_form_without_emails` on, but the
flag-off path still renders it and stores addresses in `trip_emails`, and `TripEmail`, the
`has_many :trip_emails` association, `attr_accessor :emails` and the controller's
`add_emails_to_trip` are all still in the code. Scott approved dropping the table and its rows on
2026-12-17 (I-043 slice 3). Expand/contract: this card is the contract step's first half. It stops
every code use of `trip_emails`, so the release that drops the table (S2F-074) and a rollback
across it are both safe. The rows stay until then.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Every angler creating a trip sees no "Participants" heading, no "Emails" field and no "will receive an invite" text, on desktop and phone; they can still name the trip, pick dates, add spots and save, and the trip and its spots are there after a reload. The `/trips` empty state reads "Group your spots into a trip: set the dates and pin the spots." for everyone.
   Verify: e2e: `e2e/journeys.spec.ts` "trips: create with spots, no emails field, only the creator can delete" (renamed from S2F-070's title; asserts `#trip_emails` count 0 and no /receive an invite/i; the `trip_invites` backdoor call and its expectation are removed; keeps `mailFor(anglers.creator.email)` empty) · system: `spec/system/trips_spec.rb` "creates a trip with dates and a spot, with no participants field" (unchanged) · integration: `spec/requests/trips_spec.rb` "new shows no Emails field or invite text" and "empty state does not mention inviting" (S2F-070's examples with the flag stubs and the flag-off context removed)
2. A create request that still carries `trip[emails]` creates the trip exactly as one without it (same redirect, notice, spots) and stores nothing in `trip_emails`; nobody is invited (no job, account, membership, push or email).
   Verify: integration: `spec/requests/trips_spec.rb` "ignores trip[emails]: no stored address, no job, account, membership, push or email" (counts `trip_emails` with `SELECT COUNT(*) FROM trip_emails`, the model is gone) · controller: `spec/controllers/trips_controller_spec.rb` "does not store trip emails"
3. Deleting a trip that already has stored `trip_emails` rows still works for its creator (redirect to `/trips`, the trip is gone) and removes that trip's rows, and only that trip's rows.
   Verify: integration: `spec/requests/trips_spec.rb` "destroys a trip that has stored invite emails" (rows inserted with raw SQL for this trip and another) · unit: `spec/models/trip_spec.rb` "removes only its own stored invite emails when destroyed"
4. Deleting a trip still works when the `trip_emails` table does not exist (what S2F-074 leaves behind, and what a rollback to this release would find), and the release can be rolled back: the deployed release still runs against this branch (no migration), and the rollback-safety round-trip script still seeds a `trip_emails` row without the model.
   Verify: unit: `spec/models/trip_spec.rb` "destroys a trip when the trip_emails table is gone" (drops the table inside the example's transaction, then `trip.destroy!`) · integration: `spec/requests/trips_spec.rb` "deletes a trip when the trip_emails table is gone" · CI: `Rollback safety` and `Upgrade path` green when they apply (this card adds no migration; `script/rollback_safety/migration_roundtrip.rb` change is exercised by `spec/migrations/rollback_roundtrip_spec.rb`)
5. Trips that have stored rows still list and show; the trips pages and delete add no per-trip queries.
   Verify: integration: `spec/requests/trips_spec.rb` "lists a trip that already has stored emails" (rows via raw SQL) · existing `spec/requests/trips_query_growth_spec.rb` green · prosopite (test mode raises) on every trips example
6. No code is left that knows about the old Emails field or the flag: no `TripEmail` model or factory, no `trip_emails` association, no `Trip#emails` accessor, no `add_emails_to_trip` and its helpers, no `trip_form_without_emails` check, no `trip_invites` backdoor command, no seeded trip_emails rows; the flag registry no longer lists the flag.
   Verify: unit: `spec/models/trip_spec.rb` "has no trip_emails association or emails accessor" (`Trip.reflect_on_association(:trip_emails)` nil, `Trip.new.respond_to?(:emails)` false, `Object.const_defined?(:TripEmail)` false) · `spec/agent_loop/flag_registry_spec.rb` green · `spec/factories_spec.rb` green · `bin/app-map --check` green

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Merge gate (not a code change): do not merge until `bin/flag status` shows `trip_form_without_emails` at `on` and `bin/flag cleanup` lists it as `retire`. The flag climbs through the flag-rollout skill as usual (off -> admins -> pct:25 -> on, then 3 days); this card is its retirement, so no stage is skipped. Development and review can run before that.
- `app/views/trips/_form.html.erb` and `app/views/trips/_empty_state.html.erb`: keep only the flag-on markup (S2F-070 left the old markup verbatim in the flag-off branch so this is a deletion). No other markup or copy change.
- `TripsController`: remove the flag check and the `add_emails_to_trip` call, and delete `add_emails_to_trip`, `parsed_participant_emails`, `valid_participant_emails?`, `valid_email?`, `participant_emails` and the `## ADD EMAILS TO TRIP` markers. `trip_params` stays as is (it never permitted `:emails`); a stray `trip[emails]` is silently ignored, no flash, no log line.
- `app/models/trip.rb`: remove `has_many :trip_emails, dependent: :destroy` (and its comment) and `attr_accessor :emails`. Add, in place of the association, the only code that still names the table:
  ```ruby
  # trip_emails (the old Emails field's addresses) has a foreign key to trips and
  # no model. Until S2F-074 drops the table, a trip's rows go with it; once the
  # table is gone (or after a rollback to this release) this is a no-op.
  # Remove this callback after S2F-074 is released.
  before_destroy :delete_stored_invite_emails

  def delete_stored_invite_emails
    return unless self.class.connection.select_value("SELECT to_regclass('trip_emails')")

    self.class.connection.exec_delete(
      self.class.sanitize_sql(['DELETE FROM trip_emails WHERE trip_id = ?', id]), 'Trip stored invite emails'
    )
  end
  ```
  (private). Use `to_regclass`, not `table_exists?`/`data_source_exists?`, which can answer from a stale schema cache. No rescue: a missing table is handled by the check, and a rescued SQL error would abort the surrounding transaction anyway.
- Delete `app/models/trip_email.rb` and `spec/factories/trip_email.rb`.
- `docs/feature_flags.yml`: delete the whole `trip_form_without_emails` entry, nothing else (flag-rollout: "the PR that removes the flag deletes its entry"). Do not touch Heroku config: the leftover `FEATURE_TRIP_FORM_WITHOUT_EMAILS` var is read by nothing after this release; unsetting it is a config change for the orchestrator after the release watch (it creates a release), not part of this PR.
- `e2e/support/backdoor/commands.rb`: delete `trip_invites` and its name from the command list. `trip_member` stays.
- `e2e/journeys.spec.ts`: rename the trips journey as in criterion 1, drop the `invitee` variable, the "sleep-ok" wait, the `trip_invites` call and `mailFor(invitee)`; keep the field-absent assertions, the reload/durability checks, `mailFor(creator)` empty and the member/delete part unchanged.
- Specs: remove every `FeatureFlag.enabled?` stub for `:trip_form_without_emails` and the "with trip_form_without_emails off" and "at the admins stage" contexts (they test a path that no longer exists). Keep each flag-on example, renamed without "when trip_form_without_emails is on". Insert `trip_emails` rows in specs only with raw SQL (`ActiveRecord::Base.connection.exec_insert` / `insert`), never a model.
- `spec/system/trips_spec.rb`: no change needed beyond removing any flag stub.
- `db/seeds.rb`: delete `FactoryBot.create_list(:trip_email, 5, trip_id: t.id)`; seeds stay idempotent and deterministic.
- `spec/tasks/db_integrity_preflight_spec.rb`: delete `create(:trip_email, trip: trip)` (the preflight never reads `trip_emails`; no assertion counts it).
- `script/rollback_safety/migration_roundtrip.rb`: replace `TripEmail.insert!(...)` with the same row through `connection.execute` (raw `INSERT INTO trip_emails`), keep `trip_emails` in `COUNTED`. S2F-074 removes both.
- `script/upgrade_path/seed.sql` and `verify_data.rb`: unchanged (no migration here; the deployed schema still has the table).
- `config/mutation.yml`: not touched.
- `docs/app_map.yml` `trips`: remove `app/models/trip_email.rb`; summary: "Group your spots into a trip with dates; members can view it and only the creator can delete it. Deleting a trip also deletes any addresses the old Emails field stored for it in trip_emails (no model; the table is dropped by S2F-074)."

- Judge: open question 1 answered: deleting the `trip_form_without_emails` entry from `docs/feature_flags.yml` is covered. It is the flag's ordinary retirement, which Scott's strategy requires ("No dead flags": a flag on for everyone for 3 days is retired, its check and old path removed) and the flag-rollout skill prescribes (delete its entry), for a flag created by this same approved I-043 work; `spec/agent_loop/flag_registry_spec.rb` forces it into the same PR. Condition: the `docs/feature_flags.yml` diff removes only that one entry, nothing added or changed; any other edit sends the card to `needs_scott`. The merge gate stays: the flag must be `on` and listed as `retire` by `bin/flag cleanup` before merge, no stage skipped.
- Judge: `depends_on` says S2F-070 and S2F-071 are merged; on 2026-12-17 neither is. Development starts after both merge.

## Open questions
1. (Answered by the judge 2026-12-17: covered, that one entry only; see Design decisions.) Deleting the `trip_form_without_emails` entry from `docs/feature_flags.yml` is a `gate_integrity` hit in `bin/risk-score` (only additions are exempt). Scott's 2026-12-17 approval names the dead invite code and the table drop, not the registry. Proposed answer: it is the flag's ordinary retirement, which the flag-rollout skill prescribes and which `spec/agent_loop/flag_registry_spec.rb` forces in the same PR, so treat it as covered; if the judge disagrees, ask Scott in one line at gate 1 rather than splitting the card (the entry cannot be removed separately: the registry spec fails whenever the entry and the code disagree).

## Out of scope
- Dropping `trip_emails` or deleting its rows other than with their trip (as today): S2F-074, after this card is released.
- Removing `Trip#delete_stored_invite_emails`: DEFERRED to a follow-up card after S2F-074 is released (number from the orchestrator, S2F-075+ are reserved for a parallel refine).
- Unsetting `FEATURE_TRIP_FORM_WITHOUT_EMAILS` in production (orchestrator, after the release watch).
- The dead invite jobs and mailer (S2F-071). A real invite (I-039, its own `trip_invites` table; must not reuse `trip_emails`).
- Native iOS.

## Notes for the developer
- Files: `app/controllers/trips_controller.rb`, `app/models/trip.rb`, `app/models/trip_email.rb` (delete), `app/views/trips/_form.html.erb`, `app/views/trips/_empty_state.html.erb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `db/seeds.rb`, `spec/factories/trip_email.rb` (delete), `spec/models/trip_spec.rb`, `spec/requests/trips_spec.rb`, `spec/controllers/trips_controller_spec.rb`, `spec/system/trips_spec.rb`, `spec/tasks/db_integrity_preflight_spec.rb`, `e2e/support/backdoor/commands.rb`, `e2e/journeys.spec.ts`, `script/rollback_safety/migration_roundtrip.rb`.
- `grep -rn "TripEmail\|trip_emails\|trip_form_without_emails\|add_emails_to_trip\|trip_invites" app spec lib config e2e db/seeds.rb docs/feature_flags.yml` should leave only: `Trip#delete_stored_invite_emails`, the raw-SQL spec rows, `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb` (its own scratch table), and `db/schema.rb`.
- Red first: criteria 3-4 and 6 fail today (association with `dependent: :destroy` raises on a missing table; `TripEmail` defined); criterion 2 with the flag stub removed fails for flag-off users today. Criteria 1 and 5 (and the guest/EULA examples below) are guards that S2F-070 already made pass.
- Guards (was criterion 6; the existing examples keep proving it, unchanged): a guest posting to `/trips` is sent to sign-in and creates nothing; a user who has not accepted the terms is sent to the EULA redirect (`spec/requests/trips_spec.rb` "redirects a guest posting a trip to sign in, creating nothing" and "new sends a user without terms to the EULA page").
- Invariants: `authenticate_user!` and `ensure_eula!` unchanged; N+1: the callback is one statement per destroyed trip, never per row; no AI path; no coordinates.
- `/trips/new` and `/trips` (empty state) look exactly like S2F-070 with the flag on, so the visual baseline should not change; the visual-reviewer checks `/trips` (no trips) and `/trips/new`, desktop and mobile.
- Privacy: this card stops collecting the addresses for everyone. It deletes no row except with its trip, as today.

## Log
- 2026-12-17 refiner: created (I-043 slice 3, contract step 1 of 2; Scott approved the drop 2026-12-17)
- 2026-12-17 judge: revise (round 1): 8 criteria, cap 6. Fixes: (1) move criterion 6 (guest and EULA guards, existing examples unchanged) to Notes as an invariant the existing examples keep proving; (2) fold criterion 8 (rollback round-trip without the model) into criterion 4, keeping both Verify lines; keep the rest. Open question 1 answered (registry entry deletion covered, that entry only). Wait for S2F-070 and S2F-071 to merge.
- 2026-12-17 refiner: applied judge round 1 fixes: (1) moved criterion 6 (guest/EULA guards) to Notes; (2) folded criterion 8 (rollback round-trip) into criterion 4 with both Verify lines; renumbered (old 7 is 6) and updated the Red-first note; depends_on note corrected. 6 criteria.
- 2026-12-17 judge: approve (round 2): 6 criteria, both round-1 fixes applied; docs/feature_flags.yml diff limited to removing the trip_form_without_emails entry; merge gate (flag on, listed retire) stays. Dev starts after S2F-070 and S2F-071 merge.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/334 (branch `card/S2F-072-stop-using-trip-emails`, from origin/main 7f84162d). Must not merge until `bin/flag cleanup` lists `trip_form_without_emails` as `retire` (said in the PR body).
- Quick checks (2026-12-17, all pass): `bin/verify --fast`, `bin/lint`, `bin/rubocop` on changed Ruby, `bin/app-map --check`, `bin/tests-accompany-code --base origin/main`, `bin/changed-lines-coverage --only ruby` (5/5 lines, 2/2 arms), `bin/mutation-test --subject app/models/trip.rb` (7/7 killed), `spec/migrations/rollback_roundtrip_spec.rb` (7 examples green), trips model/request/controller/preflight specs under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day (63 examples, 0 failures each).
- CI gate: green on head d6b8c4fc (2026-12-17), incl. Playwright e2e, RSpec (system + non-system), Old release on the new schema, Deployed schema migrates to this commit, Mutants, Tests accompany code.
- Red first (commit 7856ccf1, before any code change; `bin/rspec spec/models/trip_spec.rb spec/requests/trips_spec.rb spec/controllers/trips_controller_spec.rb` -> 53 examples, 3 failures):
  - `spec/models/trip_spec.rb:69` "has no trip_emails association or emails accessor": `expected: nil got: #<ActiveRecord::Reflection::HasManyReflection ... @class_name="TripEmail"`
  - `spec/models/trip_spec.rb:99` "destroys a trip when the trip_emails table is gone": `expected no Exception, got #<ActiveRecord::StatementInvalid:"PG::UndefinedTable: ERROR:  relation \"trip_emails\" does not exist`
  - `spec/requests/trips_spec.rb:174` "deletes a trip when the trip_emails table is gone": `PG::UndefinedTable: ERROR:  relation "trip_emails" does not exist` (from `@trip.destroy`)
  - Guards that already passed (as the card says): criteria 1, 2, 3 (own-rows-only), 5.
- bin/e2e: not runnable in this cloud session (no browser/server); the renamed journey runs in CI's Playwright journeys job. System spec also CI only.
- Files: app/controllers/trips_controller.rb, app/models/trip.rb, app/models/trip_email.rb (deleted), app/views/trips/_form.html.erb, app/views/trips/_empty_state.html.erb, db/seeds.rb, docs/app_map.yml, docs/feature_flags.yml (only the trip_form_without_emails entry removed), e2e/journeys.spec.ts, e2e/support/backdoor/commands.rb, script/rollback_safety/migration_roundtrip.rb, spec/factories/trip_email.rb (deleted), spec/models/trip_spec.rb, spec/requests/trips_spec.rb, spec/controllers/trips_controller_spec.rb, spec/system/trips_spec.rb, spec/tasks/db_integrity_preflight_spec.rb.
- For the reviewer:
  - `spec/system/trips_spec.rb` needed one line beyond "no change": it asserted `trip.trip_emails` empty; now counts with `SELECT COUNT(*) FROM trip_emails`.
  - Removed request examples: the "with trip_form_without_emails off" context (5) and "at the admins stage" describe (3), per the card. The "edge cases" describe is renamed "the trip form without emails: edge cases".
  - `Trip#delete_stored_invite_emails` is verbatim from the card (`to_regclass`, no rescue, one statement per trip). The table-gone examples `DROP TABLE trip_emails` inside the example transaction (rolled back).
  - `migration_roundtrip.rb` uses `ActiveRecord::Base.sanitize_sql` for the raw insert (the script has no sanitize helper); `trip_emails` kept in `COUNTED`.
  - Heroku `FEATURE_TRIP_FORM_WITHOUT_EMAILS` untouched (orchestrator, after the release watch).

## Conflicts
- History: 2026-12-22 merged main 5fca45fa (merge b23a7a35; app_map, feature_flags, journeys.spec.ts, backdoor commands combined; resolved, not clean). 2026-12-23 merged main a428f581 (merge 8821060f; backdoor COMMANDS combined with old_shared_catch; resolved, not clean). 2026-12-24 merged main 1b987bb3 (merge 35cea790; backdoor COMMANDS combined with trophy_catch; resolved, not clean).
- 2026-12-26 resolver: merged origin/main 1c46f673 (fetched; main had moved past the expected f1b168de; 40 commits incl. #462 S2F-202, #466 S2F-220, #468 S2F-221, #470 S2F-203, S2F-160 catch_share_link) into the branch in /home/user/wt/S2F-072, merge commit ed3a1bb1, pushed. No rebase, no force-push. Not merged (gate_integrity: Scott merges).
- e2e/support/backdoor/commands.rb (COMMANDS), the only conflict: branch removed trip_invites; main added shared_catch (method in backdoor/shared_catch.rb, required from backdoor.rb). Combined: main's shared_catch (and trophy_catch, old_shared_catch) kept, only trip_invites removed.
- Auto-merged: docs/feature_flags.yml (main's new offline_catch_queue and catch_share_link entries kept; trip_form_without_emails still removed), e2e/journeys.spec.ts, docs/app_map.yml. db/schema.rb not conflicted (branch has no migration). Diff vs main still 17 files, +200/-257.
- Re-grep outside work/ and docs/history: main's 1b987bb3..1c46f673 changes add or remove no line naming TripEmail, trip_emails, trip_form_without_emails or trip_invites; tree-wide match count is 129 both before and after the merge (the card's own cleanup, raw-SQL specs, upgrade-path/rollback scripts, old migrations, db/schema.rb).
- Quick checks: trip model/request/controller, trips_query_growth, flag_registry, factories, rollback_roundtrip, db_integrity_preflight specs 109 examples 0 failures; `bin/app-map --check` OK; `bin/verify --fast` passed (2802 examples, 0 failures, 64 pending; vitest 75 passed). spec/system/trips_spec.rb could not start Chrome here (driver download host blocked); system spec and Playwright: CI.
- Catch-up: not clean (old base 1b987bb3, old head 35cea790, new main 1c46f673, new head ed3a1bb1). bin/catch-up-check reasons: merging the old head with the new main conflicts; main changed docs/feature_flags.yml, e2e/journeys.spec.ts, e2e/support/backdoor/commands.rb, which the card's diff touches; the card's diff of docs/feature_flags.yml and of e2e/support/backdoor/commands.rb differs after the catch-up (registry docs/app_map.yml changed on both sides: allowed). By hand for the reviewer: the card's +/- lines in feature_flags.yml, commands.rb and journeys.spec.ts are identical before and after; only context lines changed (commands.rb's COMMANDS now carries shared_catch, feature_flags.yml's neighbouring entries).
- Verdict: resolved

## Review
History: round 1 (head b23a7a35, catch-up onto 5fca45fa): approve, 0 findings. Round 2 (head d3679e35, onto 98afacbf): approve, 0 findings. Round 3 (head 8821060f, onto a428f581): approve, 0 findings. Round 4 (head 35cea790, onto 1b987bb3): approve, 0 findings. This is round 5: a full re-review after the unclean catch-up merge of main 1c46f673 (merge ed3a1bb1).

Verdict: approve

I re-reviewed head ed3a1bb1 (PR 334) against main 1c46f673, which is also the merge-base. `git diff 1c46f673 ed3a1bb1` has 17 files, +200/-257, the same as round 4.

`bin/catch-up-check --old-base 1b987bb3 --old-head 35cea790 --new-main 1c46f673 --new-head ed3a1bb1` says the catch-up is not clean, for these reasons:
- the commands.rb conflict;
- main touched docs/feature_flags.yml, e2e/journeys.spec.ts and commands.rb;
- the card's diff of feature_flags.yml and of commands.rb differs from round 4.

I compared the card's added and removed lines with round 4's approved diff (1b987bb3..35cea790), one file at a time. All 17 files are identical. Only context lines moved:
- in commands.rb, the `COMMANDS` line now carries main's `shared_catch`;
- in feature_flags.yml, the neighbouring entries changed.

What the orchestrator asked me to confirm:
- **The conflict resolution in e2e/support/backdoor/commands.rb is correct.** `COMMANDS` loses only `trip_invites`, and the `trip_invites` method is deleted. `shared_catch`, `trophy_catch` and `old_shared_catch` stay. Their methods are in backdoor/shared_catch.rb:10, trophy_catch.rb:12 and old_shared_catch.rb:13, all required from backdoor.rb:25-27. `trip_member` stays.
- **The docs/feature_flags.yml diff still removes only the 10-line `trip_form_without_emails` entry.** Main's new `offline_catch_queue`, `catch_share_link` and `spot_light_times` entries are kept. This meets the judge's condition.
- **Nothing on main reads TripEmail, trip_emails, trip_form_without_emails or trip_invites.** I ran `git grep` over the tree, excluding work/ and docs/history. It matches the same 25 files at 1b987bb3 and at 1c46f673, and no added or removed line in 1b987bb3..1c46f673 names these terms. At ed3a1bb1, the only matches in app, lib, config, e2e, db/seeds.rb and docs/feature_flags.yml are:
  - the card's `Trip#delete_stored_invite_emails` (trip.rb:12, 45, 48);
  - the journey's absence assertion (journeys.spec.ts:730).
- **`bin/flag cleanup` still lists `trip_form_without_emails` as `retire`** (stage `on` since 2026-12-18T09:56:46Z, "on for everyone for 8 days").
  - The orchestrator checkout's docs/feature_flags.yml is not identical to main's. That checkout's HEAD is b12f416f, and its registry lacks main's `offline_catch_queue`, `catch_share_link` and `spot_light_times`. Its `trip_form_without_emails` entry is byte-identical to main's, and it gave the same result.
  - To be sure, I also ran `bin/flag cleanup` on 1c46f673's exact `bin/flag`, `script/agent_loop` and registry, extracted with git archive into a temp dir. The result was the same: `retire`. The merge gate holds.
- **Verify specs.** Run locally on ed3a1bb1 (TEST_DATABASE_NAME=spot2fish_test_s2f072rv): spec/models/trip_spec.rb, spec/requests/trips_spec.rb, spec/controllers/trips_controller_spec.rb, spec/requests/trips_query_growth_spec.rb, spec/agent_loop/flag_registry_spec.rb, spec/factories_spec.rb, spec/migrations/rollback_roundtrip_spec.rb and spec/tasks/db_integrity_preflight_spec.rb gave 109 examples, 0 failures. `bin/app-map --check` is OK. The system spec and Playwright did not run here; CI ran them.
- **CI.** `CI gate` completed with **success** on ed3a1bb1 at 2026-12-26T14:40:54Z. Of 35 check runs, 28 succeeded, none failed, and these ran and passed: RSpec (non-system), RSpec (system), Playwright e2e, Old release on the new schema, Deployed schema migrates to this commit, Mutants (1-4/4) and Tests accompany code. The 7 skipped runs are all "Already passed on its pull request?" fast-path jobs, not tests. The diff touches nothing under .github/, script/ci/ or bin/ci-*.

Checks 1-11 carry over from round 4 unchanged, because the card's diff is line-identical. gate_integrity is still the hard stop (the removal of the feature_flags.yml entry, which the judge approved as that one entry only), so Scott merges.

Findings: none.

Optional:
- Unchanged from earlier rounds: `to_regclass` logs "unknown OID 2205" once per connection. Adding `::text` would silence it, and the callback goes away after S2F-074.

Review-only principles: 1 ok · 2 n/a · 3 ok (no disabled checks) · 4 n/a · 5 ok (no new failure path) · 6 n/a · 7 n/a · 8 n/a (no backfill or migration) · 9 ok · 10 ok · 11 n/a (markup removed only; journeys run desktop and mobile) · 12 ok

## QA
History: first QA round (2026-12-22, head b23a7a35, after review approved the unclean catch-up).

Worktree /home/user/wt/S2F-072, TEST_DATABASE_NAME=spot2fish_test_s2f072. Manual run in dev against my own DB (`DATABASE_URL=postgres:///spot2fish_dev_qa_s2f072`), server on port 3072 with `FEATURE_TRIP_FORECAST=on`, Playwright headless, logged in as qa-angler / qa-admin. Screenshots are in /tmp/s2f072qa/shots/. The card has no flag (it retires one), so there was no on/off check.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | No Participants/Emails/invite text, create works, empty state copy | pass | request "new shows no Emails field or invite text", "empty state does not mention inviting", "shows no Emails field in the iOS app variant"; system spec and the renamed Playwright journey are green in CI (`RSpec (system)`, `Playwright e2e` on b23a7a35). By hand: /trips/new at 1280 and 390 wide had 0 `#trip_emails`/`trip[emails]` and no "Participants", "Emails" or "receive an invite" (trips-new-desktop.png, trips-new-mobile.png). Created "QA S2F072 Run" with QA Public Pier, and it was listed with its spot after a fresh load (trips-index.png). qa-admin (no trips) on mobile saw "Group your spots into a trip: set the dates and pin the spots." and no "invite" (trips-empty-mobile.png). |
| 2 | Stray trip[emails] ignored, nobody invited | pass | request "ignores trip[emails]: no stored address, no job, account, membership, push or email" (asserts redirect, notice, spots, 0 rows, no jobs/users/push/mail); controller "does not store trip emails". QA added "ignores trip[emails] sent as an array or a hash: trip created, nothing stored". |
| 3 | Deleting a trip with stored rows removes only its rows | pass | request "destroys a trip that has stored invite emails", model "removes only its own stored invite emails when destroyed". By hand: inserted 2 rows for the new trip and 1 for QA Weekend Trip with raw SQL, then deleted the trip in the UI. Flash "Trip was successfully destroyed."; the trip and its 2 rows are gone and the other trip's row stays. The log shows one `DELETE FROM trip_emails WHERE trip_id = 3` (trips-after-delete.png). QA added: a refused non-creator member, a non-member and a signed-out visitor each leave the stored rows in place; a rolled-back destroy keeps the rows. |
| 4 | Delete works with the table gone; rollback-safe | pass | model "destroys a trip when the trip_emails table is gone", request "deletes a trip when the trip_emails table is gone", `spec/migrations/rollback_roundtrip_spec.rb` green; CI `Old release on the new schema` and `Deployed schema migrates to this commit` green. QA added "destroys a trip when the schema cache still lists the dropped trip_emails table". I checked that it fails when the guard is mutated to `schema_cache.data_source_exists?` (temporary local edit, reverted). |
| 5 | Trips with stored rows list/show; no per-trip queries | pass | request "lists a trip that already has stored emails" (index + show); `trips_query_growth_spec.rb` green; prosopite raised nowhere. By hand: index and show rendered a trip with stored rows. |
| 6 | No code knows the old field or the flag | pass | model "has no trip_emails association or emails accessor"; flag_registry_spec, factories_spec green; `bin/app-map --check` OK (in --fast). A grep of app, lib, config, e2e, db/seeds, script and spec leaves only `Trip#delete_stored_invite_emails`, raw-SQL spec rows, the `#trip_emails` absence assertion, `migration_roundtrip.rb` and the lookup-index migration spec's own table. Seeds: `bin/rails db:seed` ran twice on a fresh dev DB, exit 0 both times, 2 trips, 0 trip_emails rows. |

Other checks:
- Forecast card with FEATURE_TRIP_FORECAST=on: the card and frame render on a trip starting tomorrow (trip-show-forecast.png). It shows "Forecast unavailable" only because this sandbox can't resolve the NWS host (log: `nws_forecast ... Socket::ResolutionError`), which is the graceful path. The forecast request/service/throttle specs are green (145 examples).
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day: 93 card examples, 0 failures each.
- CI on b23a7a35: CI gate, Tests accompany code, Changed JS lines are tested, Mutants 1-4, RSpec (system and non-system), Playwright e2e, Old release on the new schema, and Deployed schema migrates to this commit are all success.
- Ran: `bin/verify --fast` (pass: 2627 examples, 0 failures; vitest 71 passed); `bin/spec-for --no-system` (2627 examples, 0 failures); rubocop on the two edited spec files is clean.
- Observation (not blocking): each new DB connection logs `unknown OID 2205: failed to recognize type of 'to_regclass'` once, because the regclass result is untyped. Casting the result (`to_regclass('trip_emails')::text`) would silence it. The callback is removed after S2F-074 anyway.
- Observation (main, not this card): at 390 wide the bottom nav overlaps the form's Save button until you scroll.
- QA tests: 6 new examples in spec/models/trip_spec.rb and spec/requests/trips_spec.rb, all green locally. They are NOT committed: auto mode denied the commit and push in the worktree. They are left as uncommitted changes in /home/user/wt/S2F-072 for the orchestrator to commit or drop. The head is unchanged (b23a7a35), so the risk score does not need re-scoring for them.

Verdict: pass

## Risk
Verdict: hard_stop
History: round 1, head b23a7a35, hard_stop/low; round 2, head 0c456047, hard_stop/low; round 3, head d3679e35, hard_stop/low; this is round 4 (head 35cea790).

- Re-score 2026-12-24: head 35cea790 (PR 334) against origin/main 1b987bb3 (also the merge base), after a not-clean catch-up that the full re-review approved: hard_stop/low.
- Tier low, 12 structural points: size +12 (17 files, 457 lines). Script exit 2.
- Changed-line coverage 100% (5/5), tier needs 80%.
- Gaps: none.
- Hard stop: gate_integrity, `docs/feature_flags.yml`. The diff against main removes only the `trip_form_without_emails` entry, as the judge's approval in Design decisions requires. The approval does not change the script's verdict, so Scott merges.
- CI: `CI gate` completed success on 35cea790 (RSpec, RSpec (system) and Playwright e2e included); no failed check runs.
- Local specs: full suite not re-run this round (per the orchestrator; `CI gate` is the full run). Coverage comes from the trip model, trips request and trips controller specs: 80 examples, 0 failures.
- Re-score 2026-12-26 (round 5, reviewer): head ed3a1bb1 against origin/main 1c46f673 (also the merge base), after the not-clean catch-up that review round 5 approved: `bin/risk-score --base origin/main` gives hard_stop/low (unchanged). Tier low, 12 structural points (size +12; 17 files, 457 lines). Changed-line coverage 100% (5/5), the tier needs 80%. Hard stop: gate_integrity, docs/feature_flags.yml (only the trip_form_without_emails entry is removed). `CI gate` succeeded on ed3a1bb1. Scott merges.

## Release
- Status: released (healthy; nothing rolled back). Main's `CI gate` on the merge commit is red, see below: needs Scott to re-run a job.
- Merge: 30650664532e9b39f70624d569ac1bee7fbbc314 (PR 334, merged by Scott 2026-12-27T00:11:58Z). The release also carries PR 476 (d30c349e).
- Heroku: v320, live 2026-12-27T00:15:47Z. Previous (rollback target): v319 (8fa5d5f2). No migration in this card.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52030260617
- Sentry watch: healthy, four foreground windows (8 + 8 + 8 + 7 min; 5, 5, 5, 5 checks), verdicts at 00:24:28Z, 00:32:40Z, 00:40:51Z, 00:49:01Z; no regression reasons (trip pages, trip summary, add-user-to-trip included: all project issues are read). monitor.yml has not run since the release (latest 2026-12-26T16:57Z, green).
- CI on main: red. Run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52029796322 : `Playwright e2e` was cancelled at its 15-minute job timeout (328 of 353 passed, 1 skipped, 0 failures reported, both trips journeys desktop and mobile passed; 24 had not reported), so `CI gate` (run 52029796301) failed. Every other CI job and workflow passed. Not rolled back: no test failed and production checks are green. The suite is close to the limit (13m46s on d30c349e, about 14m on PR 334's head), so a re-run can time out again.
- Heroku released before CI finished: `CI` and `CI gate` for 30650664 were queued behind d30c349e's runs (concurrency group on main) until 00:26, and Heroku released at 00:15:47. "Wait for CI to pass" did not hold this deploy.
- Undone: nothing. `FEATURE_TRIP_FORM_WITHOUT_EMAILS` not touched (orchestrator, after this watch). Fix idea: none (no failed release).
