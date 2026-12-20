---
id: S2F-082
title: Admins see how many anglers opened a trip forecast this week, and how many of them were active
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/medium
pr: 349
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/349 (branch `card/S2F-082-trip-forecast-admin-metric`, head `34e16a3`, assignee scottmascio2115)
- Quick checks (2026-12-18), all passed: `bin/verify --fast` (2436 examples, 0 failures), `bin/lint`, `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby` (12/12 lines, 4/4 arms), `bin/migration-guard` (pass, 1 migration), `bin/app-map --check`, `bin/rubocop` on changed Ruby. `db:rollback` + `db:migrate` leave `db/schema.rb` byte-identical. None of the touched files is a `config/mutation.yml` subject.
- `CI gate` on `34e16a3`: green (incl. RSpec, Playwright e2e, "Old release on the new schema", "Deployed schema migrates to this commit").
- SPEC_CLOCK: the 7 changed spec files pass under utc-midnight, month-end, year-end and leap-day (229 examples each); every new example freezes time.
- One-migration-in-flight: `20261218100000_add_trip_forecast_seen_at_to_users.rb` is newer than main's newest (`20261217230000_create_spot_reports.rb`); the orchestrator serializes the other schema cards.

Red first (commit `785831f`, run before any app/db code; 43 failures, all for the missing column/method/panel):
- `bin/rspec spec/services/trip_forecast_spec.rb` "mark_shown! writes seen_at at most hourly without touching updated_at": `NoMethodError: undefined method 'mark_shown!' for class TripForecast` (same for "defaults to the current time"; "writes nothing within the hour" failed on `update_column(:trip_forecast_seen_at, ...)`; "has an hourly throttle" failed on `SEEN_THROTTLE`)
- `bin/rspec spec/requests/trip_forecast_spec.rb` "records the member as shown when the forecast frame renders", "records a member shown only Forecast unavailable", "does not write again within the hour", "records nothing for a non-member or with trip_forecast off", "records nothing for a trip more than 7 days out", "records nothing from the trip page itself or for an ended trip": `NoMethodError: undefined method 'trip_forecast_seen_at' for an instance of User`
- `bin/rspec spec/requests/trip_forecast_throttle_spec.rb` "records nothing for a throttled request": `undefined method 'trip_forecast_seen_at' for an instance of User`
- `bin/rspec spec/services/admin_metrics_spec.rb` the 5 `#trip_forecast_stats` examples: `undefined method 'trip_forecast_stats' for an instance of AdminMetrics` / `update_column(:trip_forecast_seen_at, at)` failing
- `bin/rspec spec/requests/admin_spec.rb` "dashboard shows the trip forecast panel", "trip forecast panel shows counts only", "trip forecast panel shows zeros with trip_forecast off", "counts a member shown the forecast who was active": `undefined method 'css' for nil` (no `#trip-forecast` section) / missing column; "dashboard shows the smart catch form panel" (order): `expected: 6`
- `bin/rspec spec/upgrade_path/verify_data_spec.rb` (21 examples): `users: unexpected new column(s) trip_forecast_seen_at; add them to NEW_COLUMNS`
- `bin/rspec spec/migrations/add_trip_forecast_seen_at_to_users_spec.rb`: `LoadError: cannot load such file -- .../db/migrate/20261218100000_add_trip_forecast_seen_at_to_users.rb`
- e2e: the journey line was committed with the red specs but not run red (needs the booted app); it passed after the code (below).

bin/e2e (2026-12-18): `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"` 2 passed (desktop + mobile); `bin/e2e e2e/pages.spec.ts -g "admin pages are refused to a member"` passed.

Criteria:
1. unit `spec/services/trip_forecast_spec.rb` ".mark_shown!" (4 examples) · integration `spec/requests/trip_forecast_spec.rb` "recording who was shown the forecast" (6 examples) + `spec/requests/trip_forecast_throttle_spec.rb` "records nothing for a throttled request" · the existing S2F-081 frame specs still pass unchanged (member sees the same page).
2. unit `spec/services/admin_metrics_spec.rb` "#trip_forecast_stats" (5 examples) · integration `spec/requests/admin_spec.rb` "dashboard shows the trip forecast panel", "trip forecast panel shows zeros with trip_forecast off", "counts a member shown the forecast who was active" · e2e `e2e/journeys.spec.ts` admin journey (heading "Trip forecast").
3. integration `spec/requests/admin_spec.rb` "trip forecast panel shows counts only", "refuses the dashboard, trip forecast included, to a member" · e2e `e2e/pages.spec.ts` "admin pages are refused to a member" (existing).
4. unit `spec/migrations/add_trip_forecast_seen_at_to_users_spec.rb` (adds only nullable column, reverses twice, no-op re-run) · `spec/upgrade_path/verify_data_spec.rb` · `bin/migration-guard` pass · CI "Old release on the new schema" green.

Files: `db/migrate/20261218100000_add_trip_forecast_seen_at_to_users.rb`, `db/schema.rb`, `app/services/trip_forecast.rb`, `app/controllers/trips_controller.rb`, `app/services/admin_metrics.rb`, `app/views/admin/dashboard/_trip_forecast.html.erb`, `app/views/admin/dashboard/index.html.erb`, `script/upgrade_path/verify_data.rb` (NEW_COLUMNS line only), `docs/app_map.yml` (trips: migration + migration spec + note; admin: summary + note), `spec/services/trip_forecast_spec.rb`, `spec/requests/trip_forecast_spec.rb`, `spec/requests/trip_forecast_throttle_spec.rb`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `spec/migrations/add_trip_forecast_seen_at_to_users_spec.rb`, `spec/upgrade_path/verify_data_spec.rb`, `e2e/journeys.spec.ts`.

For the reviewer:
- S2F-101 (merged after this card was written) renders `smart_catch_form` right after `spot_patterns`, and its spec asserted that adjacency. Per this card the new panel sits between them, so that existing assertion now checks the three in a row (`trip-forecast` = spot-patterns + 1, `smart-catch-form` = spot-patterns + 2): same strength, not weakened.
- `trip_forecast_stats` counts active shown anglers with `AnglerActivity.events.where(created_at: 7.days.ago.., user_id: shown.select(:id)).distinct.count(:user_id)` (one `COUNT(DISTINCT user_spots.user_id)` over the union); the shown count is the second query.
- `mark_shown!` has no flag/visibility check of its own: the controller only reaches it after the flag and `:soon` window checks, as the design decision says.
- `docs/feature_flags.yml` untouched; its `trip_forecast.metric` line ("/admin Trip forecast panel (S2F-082)") already matches the panel title.
- Test DB: `db:prepare` on the new test DB also ran seeds into it; I reloaded the schema (`db:schema:load`) so it is empty like the sibling worktree DBs.

## Review
History: round 1 approve on `34e16a3` (no findings); QA then added `542b6ae`. Round 2 (this one): catch-up re-review.

Verdict: approve

Diff identity: same, apart from line context in `e2e/journeys.spec.ts` and `docs/app_map.yml`. Old base `f6a877d51a5696ebd67dbad46282deb8d1087e10`, old head `542b6aeb466e9e7719ef89a0d2f23cd6874d801f`, new main `17a63235ada9f57e6337e7d43dcc87e8b87ba5b1`, new head `34817191409ac34b7f4dda5a9a30a0d1410d97d2`. `bin/catch-up-check` reported "not clean" only because main (S2F-090) also edited `e2e/journeys.spec.ts`. I compared that file by hand: `git diff f6a877d 542b6ae` and `git diff 17a6323 3481719` differ only in the `index` line, so the card's 4 added lines (the `#trip-forecast` assertions in the admin journey) are byte-identical. The card's added and removed lines in `docs/app_map.yml` are identical too. The other 15 files have identical diffs once `index` lines are ignored. The earlier verdict stands.

Findings: none blocking.

Notes on the merge:
- Both sides are intact. At head, `e2e/journeys.spec.ts` has the card's trip-forecast admin assertions and S2F-090's three `bite reports` journeys (lines ~1298 and ~1360). `bin/app-map --check` passes with both features' entries. `tsc` over e2e/ is clean.
- Interaction with S2F-090: none. S2F-090 touches spot_reports (controller, helper, views, route, flag, SmokeAccount), not `AdminMetrics`, the admin dashboard, `TripsController` or `users` columns. The schema needs no reorder: the card's `20261218100000` is newer than main's latest migration, `20261217230000_create_spot_reports`, and `schema.rb` is at `2026_12_18_100000`.
- I re-ran locally on the merged tree with a fresh test DB: the card's 7 changed spec files plus `spec/requests/spot_reports_spec.rb`, 270 examples, 0 failures.
- `CI gate` on `3481719`: completed / success. No check run on that sha failed or was cancelled.

Review-only principles: 1 ok · 2 n/a (no signed-out surface) · 3 n/a (no new disables) · 4 n/a (no AzureService) · 5 n/a (no form) · 6 n/a (no feed code) · 7 ok (aggregation in AdminMetrics) · 8 ok (no backfill; migration fires no callbacks) · 9 ok · 10 n/a (admin counts only) · 11 ok (e2e journey runs desktop and mobile) · 12 ok

## QA
History: round 1 (this one), no earlier rounds.

Tested branch head `34e16a3`, then pushed test-only commit `542b6ae` ("test(S2F-082): QA examples for the admins flag stage, terms, signed out and admin counting"). `CI gate` on `542b6ae`: success (RSpec both legs, Playwright e2e, Tests accompany code, Old release on the new schema, Deployed schema migrates to this commit). The orchestrator should re-score risk on the new head.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Frame render records `trip_forecast_seen_at`, at most hourly, no `updated_at` bump; nothing for later note / non-member / flag off / 429 | pass | Developer's named examples pass in `spec/requests/trip_forecast_spec.rb`, `spec/requests/trip_forecast_throttle_spec.rb`, `spec/services/trip_forecast_spec.rb` (59 min no write, 60 min write, so the `>=` boundary mutant is killed). QA added: "records only the admin member at the admins stage of trip_forecast" (real `FEATURE_TRIP_FORECAST=admins`), "records nothing for a member who has not agreed to the terms", "records nothing for a signed-out request and leaves other members alone". Running app on :3082 with `FEATURE_TRIP_FORECAST=admins`: QA Admin (trip member) got the frame 200 and was recorded once. A second load seconds later (phone context) left the timestamp unchanged. QA Angler (non-admin member) got no frame and no record. Screenshot `/tmp/s2f082qa/shots/trip-admin-phone.png` (frame shows "Forecast unavailable" because outbound NWS is blocked here; still recorded, as designed). |
| 2 | `/admin` "Trip forecast" panel: shown, active among them, whole percent; excludes test/house; shows with flag off | pass | `spec/services/admin_metrics_spec.rb` "#trip_forecast_stats" (5 dev examples + QA "counts an admin shown the forecast", "counts activity earlier in the window than the showing"); `spec/requests/admin_spec.rb` panel/zeros/end-to-end examples; `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"` 2 passed (desktop + mobile). Running app: panel renders 1 / 0 / 0% after the admin's showing. Screenshots `/tmp/s2f082qa/shots/admin-trip-forecast-desktop.png`, `/tmp/s2f082qa/shots/admin-trip-forecast-phone.png` (tiles stack cleanly at 390 px). |
| 3 | Member refused `/admin`; panel counts only | pass | `bin/e2e e2e/pages.spec.ts -g "admin pages are refused to a member"` passed; `spec/requests/admin_spec.rb` "trip forecast panel shows counts only" and "refuses the dashboard, trip forecast included, to a member". Running app: QA Angler on `/admin` is redirected to `/` with no `#trip-forecast` (`/tmp/s2f082qa/shots/member-admin-refused-phone.png`). |
| 4 | Migration adds only a nullable column; old release works on the new schema; existing rows NULL | pass | `spec/migrations/add_trip_forecast_seen_at_to_users_spec.rb` (3 examples), `spec/upgrade_path/verify_data_spec.rb`, `bin/migration-guard` pass (1 migration), CI "Old release on the new schema" and "Deployed schema migrates to this commit" green. Fresh `db:prepare` of a private dev DB: column present, seeded users NULL. |

Notes:
- Flag: criteria checked with the flag on (test default) and at the real `admins` stage. With it stubbed off, the frame is a 404 and nothing is recorded (dev spec), and the panel shows zeros (dev spec).
- Mutation check by hand: excluding admins from `AnglerActivity.anglers` makes the panel read 0 at the admins stage (the only stage until release); the new example "counts an admin shown the forecast" fails on that mutant (got 0/0/0). Reverting `trips_controller.rb`, `trip_forecast.rb`, `admin_metrics.rb` to main fails 4 of the 5 new QA examples; the terms example is a regression guard and passes either way. No touched file is in `config/mutation.yml`.
- SPEC_CLOCK: the 7 card spec files pass (229 examples) under default, utc-midnight, month-end, year-end and leap-day; the new examples pass under default, leap-day and year-end. Every dated example freezes time.
- Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (2441 examples, 0 failures). The mapped system spec `spec/system/trips_spec.rb` could not start Chrome locally (ChromeDriver 147 vs the installed Chrome, and the driver download host is blocked); `RSpec (system)` is green in CI on `542b6ae`.
- Not in scope: iOS (ios: false).

Verdict: pass

## Migrations
History: round 1 (this one), no earlier rounds.

Verdict: pass

Checked head `542b6ae` against `origin/main` (`f6a877d`), migration `db/migrate/20261218100000_add_trip_forecast_seen_at_to_users.rb` (the only one added).

Script: `bin/migration-guard --base origin/main`: pass (1 migration(s)), exit 0.

Own findings: none (0).
- Expand/contract: adds a nullable `datetime` to `users`, no default, no index, no backfill. Old code ignores the column, so it is safe between release phase and dyno restart and after a code rollback.
- Lock: `with_lock_retries` (`DbIntegrity::SafeConstraints`) with `disable_ddl_transaction!`; `if_not_exists` / `if_exists` make a re-run after a failed release a no-op.
- No rename, retype, drop or NOT NULL; no backfill loop; no index on an existing table.

Round trip on scratch DB `spot2fish_s2f082_migguard` (RAILS_ENV=test, schema loaded from `origin/main` db/schema.rb):
1. `db:schema:load` of main schema: ok
2. `db:migrate`: ok
3. `git diff --exit-code db/schema.rb`: clean (committed schema matches)
4. `db:rollback STEP=1`: ok
5. schema dump vs main (ignoring version line): empty diff
6. `db:migrate` again + schema.rb diff: ok, clean
7. DB dropped, `db/schema.rb` restored, scratch `tmp/guard` removed.

## Risk
Verdict: auto_merge
Head: 542b6aeb466e9e7719ef89a0d2f23cd6874d801f (round 1; no earlier rounds)
- Tier: medium. Structural points 40 (schema +15: users.trip_forecast_seen_at migration and db/schema.rb; admin +5: admin_metrics, dashboard partial; size +20: 17 files, 621 lines).
- Changed-line coverage 100.0% (12/12); medium tier needs 90%.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5221 examples, 0 failures, 63 pending. System specs rely on `CI gate`.
- CI: `CI gate` success on 542b6ae (RSpec system, Playwright, Brakeman, upgrade path, rollback safety, runtime smoke all success).
- Hard stops: none.
- Sanity check: the admin panel shows counts only (no names, emails, coordinates); `mark_shown!` is throttled to one hour and uses `update_column`. Nothing the script missed.
Gaps: none.

## Conflicts
- 2026-12-19 (orchestrator record): merged main 17a6323 (PR 351, PR 348 S2F-090) -> head 3481719, no conflicts; app_map.yml and e2e/journeys.spec.ts auto-merged keeping both sides; card + S2F-090 specs 278/0, bin/verify --fast passed, migration-guard pass. Verdict: resolved. Catch-up: not clean (main changed e2e/journeys.spec.ts).

## Release
2026-12-19: merged PR 349 squash, merge commit d5ca0914c7bf3f3ec1d8445e6002d762255b4bcc (pinned to head 3481719). Previous release (rollback target): Heroku v226, commit 17a63235ada9f57e6337e7d43dcc87e8b87ba5b1. Migration expand-only (nullable column, old code ignores it). Hard-stop re-check on head: none. Watch: release-watcher next.

Release (release-watcher 2026-12-19):
- Heroku v227 released d5ca0914 at 05:57:27Z, status succeeded (release phase ok, migration ran); previous v226 (17a63235).
- Gate run 50451632324 (Post-deploy gate d5ca0914): success. https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50451632324
- Sentry watch since 05:57:27Z: windows healthy at 06:08:15Z, 06:19:05Z, 06:31:58Z (last re-read everything since release; 34 min covered). One window hit the shell timeout without a verdict and was re-run. monitor.yml latest run (2026-12-18) predates release. No rollback.
Status: released
