---
id: S2F-089
title: Bite reports can be stored, moderated and deleted with their angler (no screen yet)
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
pr: null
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
