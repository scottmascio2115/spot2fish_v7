---
id: S2F-062
title: Admins see how many anglers were shown "What works here" and how many catches came from its link
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-018
branch: card/S2F-062-spot-patterns-admin-metric
depends_on: [S2F-060, S2F-061]   # the panel, its SpotPatterns service and link (S2F-060); the catch form's ?spot_id= handling in CatchesController#new (S2F-061)
touches_schema: true    # one additive nullable column: users.spot_patterns_seen_at (no rename, retype, drop, default, index or backfill)
ios: false
flag: spot_patterns
hard_stop: []           # no docs/feature_flags.yml edit (see Design decisions); counts only
overlaps: [S2F-060, S2F-061]   # app/services/spot_patterns.rb, app/views/spots/{show,_patterns}.html.erb (S2F-060); app/controllers/catches_controller.rb (S2F-061)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, admin, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
The judge approved S2F-060 with `metric: none yet` only if the I-018 admin metric is carded in
the same run, and `spot_patterns` stays at admins until it is released (work/decisions.md,
2026-12-16 judge cards S2F-060; strategy "Guardrails, Measurable"). I-018 names the metric: how
many anglers are shown the panel, and how many catches are logged from its "Log a catch here"
link. Today neither can be counted. A catch from the link looks like any form catch, and
nothing records that the panel was shown. Without this the 4-week flag review has nothing to
read.

Cheapest design: the catch half needs no migration. It reuses S2F-040's `catches.logged_via`
(a plain string with an inclusion list) by adding a second value, `spot_patterns`, set by the
server from a top-level `from` parameter, never from `catch_params`. The "shown" half does need
storage, because no table records page views (`throttle_logs` holds only Skipper throttling rows
and is pruned after 31 days). So it adds one nullable timestamp on `users`, the same pattern as
`welcome_back_seen_at` (S2F-020/S2F-022). See open question 1 for a zero-migration fallback.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When an owner (or co-owner) with `spot_patterns` on opens their own spot page (the panel or its empty state), they are recorded as shown: `users.spot_patterns_seen_at` is set to now, at most once an hour (a reopen within the hour writes nothing), with no `updated_at` bump. Opening another angler's public or shared spot, having the flag off, or being signed out records nothing, and the spot page looks exactly as S2F-060 left it.
   Verify: integration: `spec/requests/spot_patterns_spec.rb` "records an owner as shown when the panel renders", "records the empty state as shown too", "does not write again within the hour", "never records a non-owner of a public or shared spot" and "records nothing when spot_patterns is off" · unit: `spec/services/spot_patterns_spec.rb` "mark_shown! writes seen_at only for a visible panel and at most hourly, without touching updated_at"
2. A catch saved from the form reached by the panel's "Log a catch here" link is stored with `logged_via = 'spot_patterns'`, including after a failed save that re-renders the form and is then fixed. A catch from the plain form (no `from`), any other `from` value, an edit, or with `spot_patterns` off is stored as before (`logged_via` nil, and a bite-mode catch keeps `bite_mode`). A `logged_via` inside `catch[...]` is still ignored.
   Verify: e2e: `e2e/journeys.spec.ts` "spot patterns: log a catch here preselects the spot" (extended: the form carries the hidden `from` field and the save succeeds) · integration: `spec/requests/catches_spec.rb` "marks a catch from the spot patterns link as logged via spot_patterns", "keeps the marker through a failed save", "ignores an unknown from value", "ignores from when spot_patterns is off", "update never sets logged_via from from", and the existing "ignores a logged_via param on create" and "keeps logged_via on a bite-mode catch edited through the form" examples still green · unit: `spec/models/catch_spec.rb` "accepts bite_mode, spot_patterns and nil, and rejects any other value"
3. An admin's `/admin` dashboard shows a "What works here" panel for the last 7 days with: anglers shown the panel, catches logged from its link, anglers who logged from its link, and the share of shown anglers who logged from it as a whole percent (0 when none were shown). Test and house accounts are excluded as in the other panels. It is shown whatever the flag stage, and shows zeros while the flag is off.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading "What works here" visible) · integration: `spec/requests/admin_spec.rb` "dashboard shows the what works here panel" and "what works here panel shows zeros with spot_patterns off" · unit: `spec/services/admin_metrics_spec.rb` "spot_patterns_stats counts shown anglers and link catches over 7 days, excluding test and house accounts", "spot_patterns_stats with nobody shown reports zero share" and "spot_patterns_stats uses at most 2 queries"
4. A member opening `/admin` is still refused, and the panel names no angler, email, spot or coordinate (counts only).
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` "what works here panel shows counts only" (no seeded angler name, email or spot name in the section)
5. The migration only adds a nullable column, and the released code (`db/rollback_safety.yml`) runs against the migrated schema. Existing users start with NULL ("never shown").
   Verify: `bin/migration-guard` and the `Rollback safety` workflow · unit: `spec/migrations/add_spot_patterns_seen_at_to_users_spec.rb` "adds only a nullable spot_patterns_seen_at and leaves existing rows NULL" · `spec/upgrade_path/verify_data_spec.rb` (add the column to the expected migrated users table)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Migration `db/migrate/<ts>_add_spot_patterns_seen_at_to_users.rb`: copy `20261213100000_add_welcome_back_seen_at_to_users.rb` (`DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, `with_lock_retries { add_column :users, :spot_patterns_seen_at, :datetime, if_not_exists: true }`, matching `down`). Nullable, no default, no index, no backfill. Only one migration in flight: check no other card with `touches_schema: true` is past `approved` before starting (none today).
- Visibility rule in one place: add `SpotPatterns.visible_to?(user, spot)` (`spot.owned_by?(user) && FeatureFlag.enabled?(:spot_patterns, user)`) to `app/services/spot_patterns.rb`. `spots/show.html.erb` uses it in place of S2F-060's inline condition, so "rendered" and "recorded" can never disagree. Do not change the condition itself.
- Recording: `SpotPatterns.mark_shown!(user, spot, now: Time.current)` returns early unless `visible_to?`. It writes `user.update_column(:spot_patterns_seen_at, now)` only when the value is nil or older than `SpotPatterns::SEEN_THROTTLE = 1.hour`. Call it from `SpotsController#show` (the only controller change there: `def show; SpotPatterns.mark_shown!(current_user, @spot); end`). `set_viewable_spot`, `authenticate_user!` and `ensure_eula!` are unchanged. The flag is read only in `spot_patterns.rb` and `catches_controller.rb`, both already in S2F-060's registry entry, so `spots_controller.rb` needs no registry line.
- Shown means the page rendered the panel or its empty state for that angler. A count of distinct anglers is what's asked, so one timestamp per angler is enough. Known approximation: only the latest showing is stored, and the hourly throttle can make it up to an hour early. Accepted at this scale, the same trade as `welcome_back_seen_at`.
- Link marker, no migration: `Catch::LOGGED_VIA = %w[bite_mode spot_patterns].freeze` (string column from S2F-040; the inclusion validation already allows nil). S2F-060's empty-state link becomes `new_catch_path(spot_id: @spot.id, from: 'spot_patterns')`. In `CatchesController`, a private `from_spot_patterns?` is `params[:from] == 'spot_patterns' && FeatureFlag.enabled?(:spot_patterns, current_user)`. `new` and `create` set `@from = 'spot_patterns'` when it is true. `catches/_form.html.erb` renders `hidden_field_tag :from, @from` only when `@from` is present (top-level, outside `catch[...]`, so a failed `create` re-render keeps it). `create` sets `@catch.logged_via = 'spot_patterns'` after building from `catch_params` when `from_spot_patterns?`. `catch_params` still does not permit `logged_via`. `update` and `edit` never read `from`. Do not touch `BiteModeController`.
- The marker counts the click, not the spot: a catch from the link is marked whatever spot is finally chosen (S2F-061 has already limited the preselect to own spots). An angler could add `from=spot_patterns` by hand. That only marks their own catch for an admin count, so it is accepted, as with bite mode.
- `AdminMetrics#spot_patterns_stats` returns `{ shown_anglers:, link_catches:, link_anglers:, link_pct: }` for the last 7 days, using at most 2 aggregate queries. Shown = `AnglerActivity.anglers.where(spot_patterns_seen_at: 7.days.ago..).count`. Link catches and anglers = one `pick` over `Catch.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: 7.days.ago.., logged_via: 'spot_patterns')` (`COUNT(*)`, `COUNT(DISTINCT catches.user_id)`), the same exclusion and window as `bite_mode_counts`. `link_pct` is a whole percent: `shown_anglers.zero? ? 0 : (link_anglers * 100.0 / shown_anglers).round`, as `bite_mode_stats` does. Do not use `percentage_of`, which returns one decimal place.
- Panel `app/views/admin/dashboard/_spot_patterns.html.erb`: same markup as `_bite_mode.html.erb` (`admin-section`, id `spot-patterns`, title "What works here", a hint saying "Anglers shown the panel on their own spot page, and catches logged from its Log a catch here link, in the last 7 days. Excludes test and house accounts.", then an `admin-metric-grid`). Labels: "Anglers shown the panel", "Catches from its link", "Anglers who logged from it", "Shown anglers who logged". Rendered from `admin/dashboard/index.html.erb` right after the `bite_mode` render. It is not gated by the flag: it is admin-only, and the counts are zero while the flag is off. No new SCSS.
- Do NOT edit `docs/feature_flags.yml`. Its `spot_patterns.metric` line (written by S2F-060) already names this panel. Editing an existing entry is a `gate_integrity` stop. If the line's wording ends up not matching the panel title, leave it and note it in the card's Dev section for the flag-rollout step.
- `docs/app_map.yml`: add the migration, the partial and the migration spec to their features (spots/admin as `bin/app-map for` reports). Add one sentence to the `admin` feature notes: "What works here panel: spot_patterns_seen_at + logged_via spot_patterns".

- Judge: open question 1 answered: keep the `users.spot_patterns_seen_at` column; do not fall back to "panel ready". The S2F-060 gate-1 condition asked for the I-018 metric as named (anglers shown the panel, catches from its link), and strategy "Measurable" wants the number the card should move visible on `/admin`; "panel ready" counts anglers who could see it, not those who did, and at the admins stage it would count non-admin owners who never see the panel, so the 4-week review would read a misleading denominator. The cost is one additive nullable column, which strategy accepts ("no migration or one additive migration"), copying the `welcome_back_seen_at` pattern already shipped, and no other `touches_schema: true` card is past `approved` today (re-check before starting, as written above). Easy to undo: flag off leaves only a NULL-able timestamp nobody reads but the admin panel.
- Judge: hard_stop stays `[]`: an additive column is not a hard-stop category, no `docs/feature_flags.yml` edit, no route, host, env var, AI spend or user-data deletion. Ship order: after PR 314 (S2F-060) and S2F-061 merge; `spot_patterns` stays at admins until this card is released.

## Open questions
1. (Answered by the judge in Design decisions: keep the column.) Zero-migration fallback. If the judge would rather not spend the one migration slot, drop criterion 1 and criterion 5, and replace "anglers shown" with "anglers with the panel ready" (real anglers who own a spot where they have 3 or more of their own catches). That is a pure query, but it counts anglers who could see the panel, not those who opened it, and at the admins stage it would count non-admins who never see it. Proposed answer: keep the column. The judge asked for anglers shown, and only a stored view gives that number.

## Out of scope
- Per-week history or charts beyond the 7-day panel. Counting views per spot or per showing (only distinct anglers).
- A "came back / logged within N days of being shown" conversion like welcome-back. Only catches from the link are counted.
- Marking catches from bite mode opened via the spot page, or from the spots list link (I-040's `?from=spots_list` is its own card. It can reuse the `from` mechanism by adding a value to `LOGGED_VIA`).
- Any change to `docs/feature_flags.yml`, the flag stage, or the panel's member-visible content. Native iOS work: the hidden field rides in the web form the shell already renders.

## Notes for the developer
- Files: `db/migrate/<ts>_add_spot_patterns_seen_at_to_users.rb`, `db/schema.rb`, `app/models/catch.rb`, `app/services/spot_patterns.rb`, `app/controllers/spots_controller.rb`, `app/controllers/catches_controller.rb`, `app/views/spots/show.html.erb`, `app/views/spots/_patterns.html.erb`, `app/views/catches/_form.html.erb`, `app/services/admin_metrics.rb`, `app/views/admin/dashboard/{index,_spot_patterns}.html.erb`, `docs/app_map.yml`, and the specs named above (`spec/models/catch_spec.rb`'s LOGGED_VIA example changes from `%w[bite_mode]`).
- Read the `migration` skill. Model the migration spec on `spec/migrations/add_logged_via_to_catches_spec.rb`.
- Invariants: spot privacy (the panel shows counts only, never names, emails, spots or coordinates, per the docs/operations.md signal rule. The seen marker is written only for an owner of the spot). N+1/prosopite: the spot page adds at most one `UPDATE`, the dashboard panel at most 2 queries, so assert both with a query counter. `ensure_eula!`/`authenticate_user!` stay on for `spots#show` and `catches#new/create`. Admin gate via `Admin::BaseController`.
- In test an unset flag counts as on, so stub `FeatureFlag.enabled?` for the off cases. Use `travel_to` for the hourly throttle example.
- Rollout reminder (judge, S2F-060): `spot_patterns` stays at admins until this card is released.

## Log
- 2026-12-16 refiner: created (I-018 admin metric card required by the judge at gate 1 for S2F-060)
- 2026-12-16 judge: approve (open question 1: keep spot_patterns_seen_at; after PR 314 and S2F-061; spot_patterns held at admins until this card is released)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
