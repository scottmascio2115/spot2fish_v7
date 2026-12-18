---
id: S2F-089
title: Bite reports can be stored, moderated and deleted with their angler (no screen yet)
status: needs_scott        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-053
branch: card/S2F-089-spot-reports-table-and-rules
depends_on: []
touches_schema: true    # one new table spot_reports (create_table + 2 indexes + 2 FKs on the new table only); no change to any existing table
ios: false
flag: none              # invisible: no route, view or button reads the table until S2F-090/S2F-091 (behind spot_bite_reports)
hard_stop: []
overlaps: [S2F-074, S2F-082, S2F-083]     # judge: S2F-082/083 also change db/schema.rb; db/schema.rb + db/rollback_safety.yml checks: one schema card in flight at a time (S2F-074 drops trip_emails; I-051's schema card, numbered in S2F-083..085, also adds a column)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 337
---

## Why
I-053 (Scott picked it 2026-12-17 22:27Z): anglers walking off the water want to say how a spot
fished ("none, slow, good or hot"), with a short note and, in winter, ice thickness (Scott
2026-12-17 22:23Z), and their crew wants that fresh, dated word. This card lays the storage and
the rules everything else in Slice 1 reads: the table, the validations, who may see a report,
and the moderation plumbing (`Reportable`, report filing, the admin queue, the author's email),
so S2F-090 (form and own list) and S2F-091 (crew panel) are views over tested rules. Nothing a
member sees changes in this PR.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Migrating creates an empty `spot_reports` table (`spot_id`, `user_id`, `bite`, `note`, `ice_thickness_in`, timestamps) with indexes on `[spot_id, created_at]` and `[user_id, created_at]` and foreign keys to `spots` and `users` that cascade on delete; rolling back removes it; the release production runs boots against the migrated schema.
   Verify: unit: `spec/migrations/create_spot_reports_spec.rb` "creates the table, its indexes and cascading foreign keys" and "rolls back cleanly" · `spec/migrations/rollback_roundtrip_spec.rb` (existing, must stay green) · CI: `Rollback safety` and `Upgrade path` workflows under `CI gate`
2. A bite report is valid only with a bite of none, slow, good or hot; the note is optional, stripped and squished, and at most 140 characters; ice thickness is optional, in inches, greater than 0 and at most 60, with at most one decimal place; the reporter must be able to view the spot (`Spot#viewable_by?`). One angler may file at most one report per spot in 6 hours and at most 20 in a rolling day; a further one is invalid with a message saying when they can report again ("You reported this spot in the last 6 hours" / "You've posted 20 bite reports today").
   Verify: unit: `spec/models/spot_report_spec.rb` "requires one of the four bites", "squishes the note and refuses 141 characters", "accepts 0.5 to 60 inches with one decimal and refuses 0, 60.5 and 4.25", "refuses a spot the angler cannot view", "refuses a second report on the same spot within 6 hours" and "refuses the 21st report in a day"
3. Who sees a report (`SpotReport#viewable_by?(viewer)` and `SpotReport.crew_recent(spot, viewer)`): the author always sees their own. Anyone else sees it only when all hold: they own the spot (any co-owner) or follow the reporter; it was created in the last 7 days; it is not under review; neither has blocked the other; the reporter is not a smoke-test account; and the viewer can view the spot. `crew_recent` returns at most 3 such reports at that spot, newest first, never the viewer's own. A stranger (neither owner nor follower) sees none, even on a public spot.
   Verify: unit: `spec/models/spot_report_spec.rb` "an owner and a co-owner see a stranger's report on their public spot", "a follower of the reporter sees it", "a stranger never does", "drops reports older than 7 days", "hides a report under review from everyone but its author", "hides it when either angler blocked the other", "hides smoke-test reporters", "returns at most 3, newest first, without the viewer's own"
4. A bite report can be reported like any feed item: `POST /reports` with `reportable_type=SpotReport` hides it at once (under review), the author is emailed once that their "bite report" is under review, a member who cannot see the report gets the same 404 as a missing id, and the admin queue lists it (bite, note and ice thickness as the preview, the author's name) with Allow restoring it and Delete removing it.
   Verify: integration: `spec/requests/reports_spec.rb` "a visible bite report can be reported and goes under review", "a bite report the member cannot see answers 404"; `spec/requests/admin_spec.rb` "the reports queue lists, allows and deletes a reported bite report" · unit: `spec/mailers/report_mailer_spec.rb` "names a bite report"; `spec/requests/admin_reports_query_growth_spec.rb` "bite reports in the queue add no queries per item"
5. Deleting an account deletes that angler's bite reports, and destroying a spot deletes the reports on it (the database cascade and `dependent: :destroy` agree, so their pending moderation reports go too).
   Verify: integration: `spec/requests/account_deletion_spec.rb` "removes the angler's bite reports" · unit: `spec/models/spot_report_spec.rb` "is destroyed with its spot and with its author"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Migration `db/migrate/<ts>_create_spot_reports.rb`, `# frozen_string_literal: true`, reversible `change`:
  `create_table :spot_reports` with `t.references :spot, null: false, foreign_key: { on_delete: :cascade }, index: false`, `t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false`, `t.integer :bite, null: false`, `t.string :note, limit: 140`, `t.decimal :ice_thickness_in, precision: 4, scale: 1`, `t.timestamps`, then `t.index %i[spot_id created_at]` and `t.index %i[user_id created_at]`. A brand-new table needs no `with_lock_retries` or concurrent index (nothing reads it); adding FKs locks `spots`/`users` briefly only at creation: wrap the `create_table` in `with_lock_retries` from `DbIntegrity::SafeConstraints` (with `disable_ddl_transaction!`) so the Upgrade path lock-timeout check passes. No change to any existing table, no default, no backfill. Commit `db/schema.rb`.
- Model `app/models/spot_report.rb`: `belongs_to :spot`, `belongs_to :user`, `include Reportable`, `enum :bite, { none: 0, slow: 1, good: 2, hot: 3 }, prefix: true, validate: true` (prefix because `none` would clash with `ActiveRecord::QueryMethods#none`). Labels live in one constant `SpotReport::BITE_LABELS = { 'none' => 'Skunked (no bites)', 'slow' => 'Slow', 'good' => 'Good', 'hot' => 'Hot' }` (used by S2F-090/091 and the admin preview).
- `before_validation` normalises `note` with `to_s.squish.presence`. Note is plain text: never `html_safe`, never auto-linked.
- Limits are model constants: `NOTE_MAX = 140`, `ICE_MAX_IN = 60`, `REPEAT_WINDOW = 6.hours`, `DAILY_LIMIT = 20`, `CREW_WINDOW = 7.days`, `CREW_LIMIT = 3`. Repeat and daily checks are `validate ..., on: :create`, counted on `created_at`.
- Spot check: `validate :spot_viewable, on: :create` using `spot.viewable_by?(user)`. The controller (S2F-090) also 404s first; this is the belt.
- Visibility lives in the model: `viewable_by?(viewer)` (single record, used by `ReportsController#find_reportable`, which already calls `viewable_by?` when the record responds to it) and `self.crew_recent(spot, viewer)` (relation, `limit(CREW_LIMIT)`, `order(created_at: :desc)`). Rule: `user_id == viewer.id` OR (`spot.viewable_by?(viewer)` AND (`spot.owned_by?(viewer)` OR viewer follows `user`) AND `created_at >= CREW_WINDOW.ago` AND not under review AND `user_id` not in `viewer.blocked_either_way_ids` AND reporter not `smoke_test`). `crew_recent` additionally excludes the viewer's own (`where.not(user_id: viewer.id)`). In SQL: `not_under_review`, `where(user_id: viewer.following.select(:id))` OR-ed with all reports when the viewer owns the spot (decide the branch in Ruby from `spot.owned_by?(viewer)`, not in SQL), `where.not(user_id: viewer.blocked_either_way_ids)`, `joins(:user).merge(User.where(smoke_test: false))`. Admins get no extra visibility here (the queue is their view).
- No `Spot#visible_to`/public scope ever includes reports; there is deliberately no `SpotReport.public`/feed scope.
- `User has_many :spot_reports, dependent: :destroy`; `Spot has_many :spot_reports, dependent: :destroy` (so each report's `has_many :reports` moderation rows go too; the FK cascade is the backstop for `delete`).
- Moderation: add `'SpotReport'` to `ReportsController::REPORTABLE_TYPES` and `NOTIFIABLE_TYPES`, to `Admin::ReportsController::REPORTABLE_TYPES`; `ReportMailer::CONTENT_LABELS['SpotReport'] = 'bite report'`; `ReportsHelper#reportable_preview_text` gets `when SpotReport then [label, note, ice ("Ice 6.5 in")].compact.join(' — ')`; `ReportQueuePreload` preloads `user` for SpotReports like Posts (no per-item query). Update the class comments that list the reportable types.
- Spot reports are NOT added to `User#under_review_content_count` (posting suspension): catches and comments are not counted either; changing that threshold is a separate moderation call.
- Judge: rate limits confirmed as written: 1 report per angler per spot per 6 hours and 20 per rolling 24 hours, as `on: :create` model validations (no rack-attack rule, no unique index). A rare concurrent double-post may slip through; acceptable for a 4-value note. The two quoted messages are the requirement; they need not print a time.
- Factory `spec/factories/spot_reports.rb` (`bite { :slow }`, a spot the user owns by default).
- `docs/app_map.yml`: add `app/models/spot_report.rb`, the migration and the factory to the `spots` feature, the new specs to its specs, and one sentence to its summary ("Bite reports (SpotReport): how a spot fished, crew-only for 7 days."); moderation summary gains "bite reports".

## Out of scope
- Any route, controller, view or form (S2F-090), the crew panel (S2F-091), `AnglerActivity`/admin counts (S2F-092), the feature flag and its registry entry (S2F-090).
- Counting reports toward posting suspension.
- Slice 2 (crew feed item for a "hot" report; bite mode's Done offering a report after a fishless session): DEFERRED, its own idea/cards after Slice 1 ships and `spot_bite_reports` has been reviewed.
- Any rename, retype or drop of an existing column or table.

## Notes for the developer
- Files: `db/migrate/<ts>_create_spot_reports.rb`, `db/schema.rb`, `app/models/spot_report.rb`, `app/models/user.rb`, `app/models/spot.rb`, `app/controllers/reports_controller.rb`, `app/controllers/admin/reports_controller.rb`, `app/mailers/report_mailer.rb`, `app/helpers/reports_helper.rb`, `app/services/report_queue_preload.rb`, `spec/factories/spot_reports.rb`, `spec/models/spot_report_spec.rb`, `spec/migrations/create_spot_reports_spec.rb`, request/mailer specs named above, `docs/app_map.yml`.
- Invariants: spot privacy (a report has no coordinates of its own and never will; the table stores `spot_id` only; nothing here renders a location); blocks both ways (`blocked_either_way_ids`); `Reportable` (hidden the moment it is reported); N+1 (prosopite raises in test: the admin queue and `crew_recent` must not query per row).
- Schema serialisation: S2F-074 (approved, drops `trip_emails`) and I-051's column card also change `db/schema.rb`; the orchestrator runs one schema card at a time. Rebase onto whichever merged first; never hand-merge `schema.rb` lines, regenerate it.
- `spec/routing/ownership_sweep_spec.rb` is not touched here (no new route); S2F-090 adds its rules.
- Bite labels: the idea says none/slow/good/hot; "Skunked (no bites)" is the display text for `none` so a blank day reads as a real result.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1); judge filled overlaps (S2F-082, S2F-083 schema cards); one schema card in flight at a time, after S2F-074

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/337 (branch `card/S2F-089-spot-reports-table-and-rules`, head `801c465`), worktree `/home/user/wt/S2F-089`.
- Quick checks (2026-12-17, all passed): `bin/verify --fast`, `bin/lint` (migration guard: pass), `bin/rubocop` on changed files, `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby --base origin/main` (68/68 lines, 19/19 arms), `bin/app-map --check`, `ruby script/ci/workflow_policy.rb`, `bin/mutation-test --subject app/models/spot_report.rb` (114 of 115 killed, 1 equivalent with its reason) and `--subject app/models/spot.rb` (53/54, its existing equivalent). No `app/javascript/` change.
- `CI gate` on `801c465`: **green** (includes Rollback safety "Old release on the new schema", Upgrade path "Deployed schema migrates to this commit", mutation 1-4/4, RSpec both legs, Playwright).
- SPEC_CLOCK: the new and changed non-system specs pass under `utc-midnight`, `month-end`, `year-end` and `leap-day` (72/72 each). The model spec freezes time (`travel_to` 2026-12-17 15:00) and backdates with `update_columns`.
- Red first (commit `5137f07`, before any code existed):
  - `bin/rspec spec/models/spot_report_spec.rb`: `NameError: uninitialized constant SpotReport` (file fails to load, 0 examples run)
  - `bin/rspec spec/migrations/create_spot_reports_spec.rb`: 4 of 4 fail, `NameError` at `Object.const_get(:CreateSpotReports)` (no migration)
  - `bin/rspec spec/requests/reports_spec.rb`: 3 failures (`create(:spot_report)`: `NameError: uninitialized constant SpotReport`): "a visible bite report can be reported and goes under review", "a bite report the member cannot see answers 404" and a third example. That third one was later replaced by "does not email an author who reports their own bite report": once a report is under review it is hidden from the second member, so that member gets the 404, not a second report.
  - `bin/rspec spec/requests/admin_spec.rb:768` "the reports queue lists, allows and deletes a reported bite report": `uninitialized constant SpotReport`
  - `bin/rspec spec/mailers/report_mailer_spec.rb:42` "names a bite report": `NameError`
  - `bin/rspec spec/requests/admin_reports_query_growth_spec.rb:35` "bite reports in the queue add no queries per item": `uninitialized constant SpotReport`
  - `bin/rspec spec/requests/account_deletion_spec.rb:61` "removes the angler's bite reports": `uninitialized constant SpotReport`
- bin/e2e: not run. There is no new route, page or member-visible change, so no e2e test applies (the card has no e2e Verify).
- Files changed: `db/migrate/20261217230000_create_spot_reports.rb`, `db/schema.rb`, `app/models/spot_report.rb` (new), `app/models/spot.rb`, `app/models/user.rb`, `app/controllers/reports_controller.rb`, `app/controllers/admin/reports_controller.rb`, `app/mailers/report_mailer.rb`, `app/helpers/reports_helper.rb`, `app/services/report_queue_preload.rb`, comments in `app/models/concerns/reportable.rb` and `app/models/report.rb`, `config/mutation.yml` + `.github/workflows/mutation.yml` (new subject "Bite report visibility"), `spec/coverage/floor.rb` (`spot_report.rb` 100/100 in CRITICAL_FILES), `script/upgrade_path/verify_data.rb` (`spot_reports` in NEW_TABLE), `docs/app_map.yml`, `spec/factories/spot_reports.rb`, `spec/models/spot_report_spec.rb`, `spec/migrations/create_spot_reports_spec.rb`, `spec/helpers/reports_helper_spec.rb` (new), and additions to `spec/requests/{reports,admin,admin_reports_query_growth,account_deletion}_spec.rb` and `spec/mailers/report_mailer_spec.rb`.
- For the reviewer:
  1. **Departs from the card: the migration uses `up`/`down`, not `change`.** `with_lock_retries` calls `execute "SET/RESET lock_timeout"`, so a `change` version raises `IrreversibleMigration` on `db:rollback`. I tried it and it does. `create_table if_not_exists` / `drop_table if_exists` keep re-runs no-ops. Everything else is as the card specifies.
  2. Ice: the decimal(4,1) column rounds 4.25 to 4.3 on assignment, so the one-decimal check reads `ice_thickness_in_before_type_cast`.
  3. `Spot`: the three presence validations are merged into one line (same behaviour, `spot_spec` passes) so `Metrics/ClassLength` stays at 100 after the new `has_many`.
  4. HTML `POST /reports` for a record you can't see redirects with "Record not found" (the app-wide `record_not_found`). Only Turbo Stream answers 404. The spec checks that both answer exactly like a missing id.
  5. Not done, outside this card: smoke-account purge (`SmokeAccount::CONTENT_ASSOCIATIONS`) does not yet include `spot_reports`. S2F-090 may want it, since smoke anglers will post through the form.
- CI gate on e36d44d (2026-12-17): red, only because Playwright `e2e` job [journeys-mobile] `e2e/journeys.spec.ts:468` "trips: create with spots, only the creator can delete, invites send nothing" timed out (run 50182449540, job 154758616413): it stalled waiting for the second `.nested-form-wrapper md-outlined-select` after "Add Spot". Not caused by this card (no trip, form, view or JS change; head commit is spec-only; locally 10 of 10 passed on e36d44d, mobile and desktop). Filed as health idea I-054 in work/ideas.md. Not re-run, nothing pushed.

## Review
History: round 1 approve (full review at 801c465); 2026-12-18 diff-identity check after the clean catch-up (this entry).

Diff identity: same. Old base 8c65c2d933c62cc71fd319786d43010369fec2d0, old head e36d44d536904ff1276c0154d1da2fed23c29625, new main af2cd684ce8a0fa8c244ebc0b5195837ce2146e3, new head 17901968448c3383fa46ecc54c48cad26f15291b. `bin/catch-up-check` exit 0 ("Catch-up: clean"; `docs/app_map.yml` changed on both sides: allowed). Checked by hand too: the same 26 files with the same stats on both ranges; the diffs outside `docs/app_map.yml` match line for line once `index` lines are dropped, and the card's own added/removed lines in `docs/app_map.yml` match. The earlier verdict stands. The gate_integrity hard stop (`config/mutation.yml`, `.github/workflows/mutation.yml`) still applies. `CI gate` on 1790196 is reported as success under `## Conflicts`. I could not query it from here (`gh` returned no check runs), so the orchestrator should confirm it before merging.

Verdict: approve

Reviewed `git diff 8c65c2d933c62cc71fd319786d43010369fec2d0 801c465acd0fcffbffd28effbc8636e9e50e2f58` (merge base = current `origin/main`, 26 files). `CI gate` on `801c465`: success (Rollback safety "Old release on the new schema", Upgrade path "Deployed schema migrates to this commit", mutation 1-4/4, RSpec both legs, Playwright, workflow lint all success). `bin/risk-score`: `hard_stop` (gate_integrity, see below).

Findings: none blocking.

Criteria: 1-5 each implemented with the named specs; the specs were committed failing in `5137f07` before the code in `801c465`. Post-red spec edits only tighten (exact enum values, authorless case, exactly-7-days boundary, `update_columns` backdating) or replace an example that could not happen (a second member cannot report a bite report that is already hidden); "emailed once" is still asserted by `have_been_enqueued...once` and the mailer spec. The `up`/`down` migration instead of the card's `change` is a justified departure: `with_lock_retries` runs `execute`, which `change` cannot reverse; `down` restores the pre-migration state and the spec proves up/down/up.

Gate files outside the card's file list (asked by the orchestrator):
- `config/mutation.yml` (new subject "Bite report visibility" for `app/models/spot_report.rb`, one `equivalent`): needed. The test skill ("Adding to it") requires new visibility/ownership/blocking code to join the mutation subjects in the PR that adds it. Additive; removes no subject, method or existing equivalent. The equivalent is true: `where(user_id: relation)` with no select makes Rails select the relation's primary key (`users.id`), the same column `.select(:id)` names. **gate_integrity hard stop** (`config/mutation.yml` is on the `bin/risk-score` gate list).
- `.github/workflows/mutation.yml` (one `paths:` line for `app/models/spot_report.rb`): needed, the same skill rule says to add the subject's path to the workflow. It only widens when the check runs; `Workflow lint` passed. **gate_integrity hard stop** (`.github/`).
- `spec/coverage/floor.rb` (`app/models/spot_report.rb` at line 100 / branch 100 in `CRITICAL_FILES`): needed, test skill: new moderation/blocking rule files join `CRITICAL_FILES` at the coverage they have. Only tightens. Not on the gate_integrity list, so not a hard stop.
- `script/upgrade_path/verify_data.rb` (`spot_reports` added to `NEW_TABLE`): needed; without it the Upgrade path check fails with "unexpected new table; teach this check about it". The table must still be new and empty, the same pattern used before for `photo_screenings` and `skipper_daily_reports`. It does not loosen the check for any other table. Not on the gate_integrity list, so not a hard stop.
So the card is a gate_integrity hard stop because of the first two files, whatever this verdict says: Scott has to approve it before it merges.

Optional:
- `db/migrate/20261217230000_create_spot_reports.rb:31`: `if_not_exists: true` would quietly skip a table that already exists with a different shape. Harmless on a new name, but plain `create_table` would fail loudly.
- `app/models/spot.rb:63`: merging the three presence validations into one line is a small refactor outside the card. It changes no behaviour and was done to keep `Metrics/ClassLength` within its limit.
- For S2F-090: add `spot_reports` to `SmokeAccount::CONTENT_ASSOCIATIONS`, and add an e2e test for a bite report in the admin queue once a member can create one. Here no UI path can create a report, so the missing e2e test is acceptable.

Review-only principles: 1 ok (no coordinates; table stores `spot_id` only) · 2 n/a (no signed-out surface) · 3 ok (`allow_n_plus_one` in `spec/requests/account_deletion_spec.rb:61` gives its reason, and the reason is true: dependent-destroy loads each bite report's moderation reports, bounded by the account; the mutation `equivalent` entry is true) · 4 n/a · 5 n/a (no new form; existing `ReportsController` turbo-stream 404 path is unchanged) · 6 n/a · 7 ok (preload only, no aggregation in admin) · 8 ok (no backfill; migration fires no callbacks, mail or geocoding) · 9 ok (red first in `5137f07`; no stub of the subject) · 10 ok (blocks both ways in `viewable_by?`/`crew_recent`; `include Reportable`, hidden at once, in both admin type lists) · 11 n/a (no UI) · 12 ok (no names, emails or account details in commits, PR text, code comments or logs)

## QA
History: round 1 (this one), 2026-12-17, worktree `/home/user/wt/S2F-089`, DB `spot2fish_test_s2f089_qa`.

Plan written before reading code: C1 migration spec + schema FK/cascade + CI Rollback safety/Upgrade path; C2 every boundary (140/141, 0/0.5/60/60.5/4.25, 6 h and 20/day both sides, on: :create only); C3 each visibility clause alone (owner, co-owner, follower-only mix, stranger on public spot, 7-day edge, review, blocks both ways incl. crew_recent, smoke, spot access, limit/order/own); C4 request paths incl. follower, blocked member, signed out; C5 destroy and raw-delete cascade.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Table, indexes, cascading FKs, rollback, old release boots | pass | `spec/migrations/create_spot_reports_spec.rb` (4 examples) and `rollback_roundtrip_spec.rb` green; `db/schema.rb` has both indexes and `on_delete: :cascade` FKs; `CI gate` on `801c465` green incl. Rollback safety + Upgrade path. Migration is `up`/`down` not `change` (justified, reviewed). |
| 2 | Validations and rate limits | pass | `spec/models/spot_report_spec.rb` validation examples cover both sides of every boundary (140/141 after squish, 0.5..60 and 0/60.5/4.25/'60.04'/'0.05', 6 h -1 s allowed, 20th allowed / 21st refused, rolling day, other angler/spot not counted, limits only on create) with the quoted messages. |
| 3 | Who sees a report / `crew_recent` | pass | Developer's 15 visibility examples plus QA additions: "a follower who does not own the spot gets only the anglers they follow", "a follower the reporter has blocked sees nothing, by record or by list", "the author still sees their own after losing access to the spot", "reported bite reports do not count toward posting suspension" (card invariant). Mutation: `bin/mutation-test --subject app/models/spot_report.rb` 114/115 killed, 0 survivors, 1 equivalent (`.select(:id)` drop: Rails selects the PK for a relation subquery; true). |
| 4 | Reporting, email once, 404 parity, admin queue | pass | `spec/requests/reports_spec.rb` dev examples (turbo + HTML 404 parity with a missing id, job enqueued once, no self-email) plus QA: "a follower of the author (not an owner) can report it", "a spot owner the author has blocked gets 404 and files nothing", "signed out, nothing is filed"; `admin_spec.rb` list/allow/delete (HTML-escaped note); `report_mailer_spec.rb` "names a bite report"; `admin_reports_query_growth_spec.rb` flat query count. |
| 5 | Deleted with account and with spot | pass | `account_deletion_spec.rb` "removes the angler's bite reports" (moderation reports go too, co-owner's report stays); model "is destroyed with its spot and with its author" + raw `delete_all` cascade example. |

- Unhappy paths: signed out, stranger, blocked both ways, admin with no extra visibility, private/unshared spot, invalid bite/ice/note all covered. No UI, route, flag or iOS change, so no app run, screenshots or mobile/`:app` check apply (card has `flag: none`, `ios: false`).
- SPEC_CLOCK: card specs (140 examples) green under `utc-midnight`, `month-end`, `year-end`, `leap-day`; model spec freezes time with `travel_to`.
- Gates: `Tests accompany code` and mutation green on `801c465`; local `bin/changed-lines-coverage --only ruby` 68/68 lines, 19/19 arms; `bin/tests-accompany-code` ok.
- Ran: `bin/verify --fast` (passed) and `bin/spec-for --no-system` (2953 examples, 0 failures, 63 pending). Full `bin/verify`, system specs and Playwright not run here; `CI gate` on the new head is the proof.
- Pushed test-only commit `e36d44d` (`spec/models/spot_report_spec.rb`, `spec/requests/reports_spec.rb`): orchestrator should re-score risk on the new head; `CI gate` on `e36d44d` was in progress at hand-off.
- Note for S2F-090 (not a finding here): `SmokeAccount::CONTENT_ASSOCIATIONS` lacks `spot_reports` (dev already flagged).

Verdict: pass

## Risk

Verdict: hard_stop (tier high)

- Head 1790196 (clean catch-up onto main af2cd68). Ran `bin/rspec` without system specs (cloud session, no Chrome): 4984 examples, 0 failures, 63 pending (Azurite not reachable). System specs rely on `CI gate`.
- `CI gate`: completed, success. No failed workflow, including RSpec (system), Playwright, Rollback safety and mutation 3/4 and 4/4.
- `bin/risk-score`: tier high, 115 structural points (auth 20 `app/models/user.rb`, spot_privacy 20 `app/models/spot.rb`, schema 15, config 15, moderation_blocks 10, jobs_mail 5, admin 5, size 25), 26 files, 1005 lines.
- Changed-line coverage 100.0% (68/68); the tier needs 95%. No coverage gaps.
- Hard stops (2, one category): gate_integrity `.github/workflows/mutation.yml` (adds `app/models/spot_report.rb` to the critical files) and gate_integrity `config/mutation.yml` (adds the "Bite report visibility" mutation target, with one documented equivalent mutant). This is the only hard stop. Both changes only add coverage to the mutation gate. Scott's approval is still pending (asked 2026-12-17).
- My own checks: no gap to raise. The new model is mutation-gated and covered by specs for visibility, block and report behaviour.

Gaps: none.

History: round 1 only.

## Migrations

Verdict: pass (head e36d44d, 1 migration: `db/migrate/20261217230000_create_spot_reports.rb`)

Script: `bin/migration-guard --base origin/main` exit 0, "pass (1 migration(s))", no findings.

Manual review (0 findings): new empty table, no existing table altered, no default or backfill; old code never reads it (expand-only, safe across the release gap and a code rollback). Both FKs and the two composite indexes are created inside `with_lock_retries` with `disable_ddl_transaction!`, with `if_not_exists:`/`if_exists:`. The indexes are on the new table, so no concurrent build is needed.

Round trip (scratch DB `spot2fish_test_s2f089_mg`, dropped afterwards):
- schema load of origin/main schema: ok
- `db:migrate`: ok
- `git diff --exit-code db/schema.rb`: clean
- `db:rollback STEP=1`: ok
- schema dump vs base (minus version): empty diff
- re-migrate: ok, schema.rb clean

## Privacy
privacy-auditor, PR 337 at e36d44d vs 8c65c2d (2026-12-17): 0 findings (0 HIGH / 0 MEDIUM / 0 LOW). Raw coordinates clean (table holds spot_id only; admin preview shows bite label, note, ice thickness). Public surfaces clean (no route, view, JSON or sitemap; visibility only through SpotReport#viewable_by? and .crew_recent: author always; others need 7-day window, not under review, no block either way, non-smoke reporter, spot.viewable_by?, and own the spot or follow the author; admins get no extra visibility). Param trust clean (REPORTABLE_TYPES whitelist + viewable_by?, 404 parity). User data clean (under-review mail only to the author with a content label; nothing to Sentry/analytics/Azure). Observations: SmokeAccount::CONTENT_ASSOCIATIONS lacks spot_reports (S2F-090); any viewer can hide a report by reporting it (existing Reportable model, 20/day cap).

## Conflicts
- History: 2026-12-18 first catch-up (main af2cd68, adds NwsForecast service).
- 2026-12-18, merged origin/main af2cd68 into card/S2F-089-spot-reports-table-and-rules: no conflicted files. Main added `app/services/nws_forecast.rb`, its specs/fixtures/stub, `config/application.rb` + `config/environments/test.rb` lines and `docs/app_map.yml` entries; none overlap this card's files apart from the shared registry, merged automatically. Main added no migration, so `20261217230000_create_spot_reports.rb` stays the newest; `db/schema.rb` untouched by main.
- Quick checks: card Verify specs + `spec/services/nws_forecast_spec.rb` (216 examples, 0 failures), `bin/verify --fast` passed. Pushed merge 1790196 (no force-push). `CI gate` on 1790196: success.
- Verdict: resolved
- Catch-up: clean (old base 8c65c2d933c62cc71fd319786d43010369fec2d0, old head e36d44d536904ff1276c0154d1da2fed23c29625, new main af2cd684ce8a0fa8c244ebc0b5195837ce2146e3, new head 17901968448c3383fa46ecc54c48cad26f15291b). bin/catch-up-check exit 0: "registry docs/app_map.yml changed on both sides: allowed".
