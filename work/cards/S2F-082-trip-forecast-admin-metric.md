---
id: S2F-082
title: Admins see how many anglers opened a trip forecast this week, and how many of them were active
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-050
branch: card/S2F-082-trip-forecast-admin-metric
depends_on: [S2F-081]   # TripsController#forecast, TripForecast and the trip_forecast flag must be on main
touches_schema: true    # one additive nullable column: users.trip_forecast_seen_at (no rename, retype, drop, default, index or backfill)
ios: false
flag: trip_forecast
hard_stop: []           # no docs/feature_flags.yml edit (S2F-081's entry already names this panel); counts only
overlaps: [S2F-081, S2F-074]   # S2F-081: trips_controller.rb, trip_forecast.rb; S2F-074: db/schema.rb and the one-migration-in-flight rule (I-051/I-053 cards also add migrations: the orchestrator serializes them)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
Strategy "Guardrails, Measurable": every feature card names the number it should move and how an
admin sees it on `/admin`, and adds the smallest metric that shows it when none does. I-050's
number is behaviour 2 (crew and comeback): members opening the app between trips, and coming
back to be active (a catch or a saved spot, `AnglerActivity`). Nothing records that a forecast
was shown, because no table records page views. Without this card, the 4-week kill review of
`trip_forecast` has nothing to read. The same rule the judge set for `spot_patterns` applies here
(S2F-060/S2F-062): `trip_forecast` stays off or at admins until this card is released.

This follows S2F-062: one nullable timestamp on `users`, written at most hourly. A
zero-migration option is described in open question 1.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When a trip member with `trip_forecast` on loads a trip's forecast frame (`GET /trips/:id/forecast` answers 200), `users.trip_forecast_seen_at` is set to now. It's written at most once an hour (a reload within the hour writes nothing) and doesn't bump `updated_at`. Nothing is recorded for the "shows up here from" note on a trip more than 7 days out, for a non-member (404), with the flag off (404), or for a throttled request. The member sees exactly the page S2F-081 built.
   Verify: integration: `spec/requests/trip_forecast_spec.rb` "records the member as shown when the forecast frame renders", "does not write again within the hour", "records nothing for a non-member or with trip_forecast off" and "records nothing for a trip more than 7 days out" · unit: `spec/services/trip_forecast_spec.rb` "mark_shown! writes seen_at at most hourly without touching updated_at"
2. An admin's `/admin` dashboard shows a "Trip forecast" panel for the last 7 days with: anglers shown a forecast, how many of them were active in the same 7 days (logged a catch or saved a spot), and that share as a whole percent (0 when nobody was shown). Test and house accounts are left out, as in the other panels. The panel shows whatever the flag stage, with zeros while the flag is off.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading "Trip forecast" visible) · integration: `spec/requests/admin_spec.rb` "dashboard shows the trip forecast panel" and "trip forecast panel shows zeros with trip_forecast off" · unit: `spec/services/admin_metrics_spec.rb` "trip_forecast_stats counts shown anglers and the active ones among them over 7 days, excluding test and house accounts", "trip_forecast_stats with nobody shown reports zero share" and "trip_forecast_stats uses at most 2 queries"
3. A member opening `/admin` is still refused. The panel names no angler, email, trip, spot or coordinate (counts only).
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` "trip forecast panel shows counts only" (no seeded angler name, email, trip name or spot name in the section)
4. The migration only adds a nullable column, and the release production runs (`db/rollback_safety.yml`) works against the migrated schema. Existing users start with NULL ("never shown").
   Verify: `bin/migration-guard` and the `Rollback safety` workflow · unit: `spec/migrations/add_trip_forecast_seen_at_to_users_spec.rb` "adds only a nullable trip_forecast_seen_at and leaves existing rows NULL" · `spec/upgrade_path/verify_data_spec.rb` (add the column to the expected migrated users table)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Migration `db/migrate/<ts>_add_trip_forecast_seen_at_to_users.rb`: copy `20261216100000_add_spot_patterns_seen_at_to_users.rb` exactly, with the column renamed (`DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, `with_lock_retries { add_column :users, :trip_forecast_seen_at, :datetime, if_not_exists: true }`, matching `down`). Nullable, no default, no index, no backfill. Only one migration may be in flight: before starting, check that no other card with `touches_schema: true` (S2F-074, and the I-051/I-053 cards) is past `approved`.
- Recording: `TripForecast.mark_shown!(user, now: Time.current)` writes `user.update_column(:trip_forecast_seen_at, now)` only when the value is nil or older than `TripForecast::SEEN_THROTTLE = 1.hour`. It's called from `TripsController#forecast` after the flag check passes and `@forecast` is built, before rendering. Only that action calls it, so the "later" note on `show` (no frame) never records, and a 404 or a 429 (rack-attack answers before the controller) never reaches it. "Shown" means the frame rendered for that member, whether every spot had a forecast or some said "Forecast unavailable". Known approximation: only the latest showing is stored, and the hourly throttle can make it up to an hour early. That's accepted, the same trade as `spot_patterns_seen_at`.
- `AdminMetrics#trip_forecast_stats` returns `{ shown_anglers:, active_shown_anglers:, active_pct: }` for the last 7 days, in at most 2 aggregate queries. Shown = `AnglerActivity.anglers.where(trip_forecast_seen_at: 7.days.ago..)`. Active among them = the distinct `user_id`s in `AnglerActivity.events.where(created_at: 7.days.ago.., user_id: <shown relation>.select(:id))`, counted in SQL. `active_pct` = `shown.zero? ? 0 : (active * 100.0 / shown).round`, a whole percent as in `spot_patterns_stats` (not `percentage_of`).
- Panel `app/views/admin/dashboard/_trip_forecast.html.erb`: the same markup as `_spot_patterns.html.erb` (`admin-section`, id `trip-forecast`, title "Trip forecast", then an `admin-metric-grid`). Its hint reads: "Anglers shown the forecast card on a trip page in the last 7 days, and how many of them logged a catch or saved a spot in the same 7 days. Excludes test and house accounts." Labels: "Anglers shown a forecast", "Of them, active", "Shown anglers who were active". Render it from `admin/dashboard/index.html.erb` right after `render 'spot_patterns'`. It isn't flag-gated. No new SCSS.
- Do NOT edit `docs/feature_flags.yml`: S2F-081's `trip_forecast.metric` line already names this panel, and editing an existing entry is a `gate_integrity` stop. If the wording doesn't match the panel title, leave it and note it in the Dev section.
- Judge (open question 1): keep the column. The zero-migration query counts anglers who could see the card, not anglers who opened it, and at the admins stage that includes members who never see it, so the 4-week kill review would read the wrong denominator. Same call as S2F-062 (`users.spot_patterns_seen_at`).
- Judge: also add `'trip_forecast_seen_at' => nil` to the `users` entry of `NEW_COLUMNS` in `script/upgrade_path/verify_data.rb`. It is the counterpart of criterion 4's `verify_data_spec.rb` line, as in S2F-062, and it is not a gate path. Change nothing else in that file.
- `docs/app_map.yml`: add the migration, the partial and the migration spec to the features `bin/app-map for` reports (trips/admin), and one note sentence to `admin`: "Trip forecast panel: users.trip_forecast_seen_at (S2F-082)."

## Open questions
1. Zero-migration fallback (judge to decide). Drop criterion 4 and the column, and count "anglers with a trip in the forecast window" instead (members of a trip under way or starting within 7 days that has spots) as a pure query. That counts who could see the card, not who opened it. At the admins stage it would also count non-admins who never see it, so the 4-week review would read the wrong denominator. Proposed answer: keep the column, as the judge decided for S2F-062.

## Out of scope
- Per-trip or per-spot counts, the number of frame loads, NWS error rates on /admin (the `nws_forecast` log lines from S2F-080 are enough for now), charts or history beyond the 7-day panel.
- Any change to the member-visible card, `docs/feature_flags.yml`, or the flag stage.
- Native iOS work.

## Notes for the developer
- Read the `migration` and `admin` skills. Model the migration spec on `spec/migrations/add_spot_patterns_seen_at_to_users_spec.rb`, and the stats/panel on S2F-062's `spot_patterns_stats` and `_spot_patterns.html.erb`.
- Prosopite: the panel adds 2 queries to `/admin`, whatever the number of users. `update_column` in the forecast action is one write, at most hourly.
- Files: `db/migrate/<ts>_add_trip_forecast_seen_at_to_users.rb`, `db/schema.rb`, `app/services/trip_forecast.rb`, `app/controllers/trips_controller.rb`, `app/services/admin_metrics.rb`, `app/views/admin/dashboard/{index,_trip_forecast}.html.erb`, `docs/app_map.yml`, `spec/requests/trip_forecast_spec.rb`, `spec/services/trip_forecast_spec.rb`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `spec/migrations/add_trip_forecast_seen_at_to_users_spec.rb`, `spec/upgrade_path/verify_data_spec.rb`, `e2e/journeys.spec.ts`.
- Rollout rule for the flag-rollout step: `trip_forecast` no wider than admins until this card is released.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1); open question 1 answered: keep the column; NEW_COLUMNS line added (Judge lines in Design decisions)
