---
id: S2F-221
title: Admins see how many anglers were shown "Light and moon" and how many logged a catch there the next day
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-038
branch: card/S2F-221-light-times-admin-metric
depends_on: [S2F-220]   # the card, LightTimes and the flag must be on main
touches_schema: true    # one additive nullable column: user_spots.light_times_seen_at (no default, index or backfill)
ios: false
flag: spot_light_times
hard_stop: []           # no docs/feature_flags.yml edit; counts only
overlaps: [S2F-220, S2F-074]   # S2F-220: light_times.rb, docs/app_map.yml, e2e/journeys.spec.ts; S2F-074: db/schema.rb and the one-migration-in-flight rule
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, admin, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 468
---

## Why
The judge picked I-038 on the condition that its number exists before `spot_light_times` goes
past admins: how many anglers were shown the card, and what share logged a catch at that spot
the next day (work/decisions.md, 2026-12-25). Nothing records that a spot page was shown, so the
4-week review would have nothing to read.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When an owner or co-owner opens their own spot's page and the "Light and moon" card is on it, that showing is recorded for that angler and that spot. A reopen within 48 hours writes nothing new. Nothing else about the spot or its save date changes, and the page looks the same.
   Verify: integration: `spec/requests/spot_light_times_spec.rb` "records an owner as shown at this spot only", "does not record again within 48 hours", "records again after 48 hours" · unit: `spec/services/light_times_spec.rb` "mark_shown! leaves updated_at alone and runs one UPDATE"
2. Nothing is recorded with the flag off, for a spot without a usable position (no card), for a viewer who does not own the spot, or when a refused bite report re-renders the page.
   Verify: integration: `spec/requests/spot_light_times_spec.rb` "records nothing with spot_light_times off", "records nothing without a card", "records nothing for a non-owner", "records nothing on a refused bite report"
3. `/admin` has a "Light and moon" panel for the last 7 days: anglers shown the card on their own spot, how many of them logged a catch at that same spot the next day, and that share as a whole percent (0 when nobody was shown). A catch on the same day, two days later, at another spot, or by a co-owner does not count. Test and house accounts are left out. It shows at every flag stage, with zeros while the flag is off.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading) · integration: `spec/requests/admin_spec.rb` "dashboard shows the light and moon panel" and "light and moon panel shows zeros with spot_light_times off" · unit: `spec/services/admin_metrics_spec.rb` "light_times_stats counts a catch at the shown spot on the next day only", "judges the next day by the spot's longitude, not UTC", "counts an angler once across spots", "excludes test and house accounts", "with nobody shown reports 0%", "uses at most 2 queries"
4. A member is still refused `/admin`, and the panel names no angler, spot or coordinate.
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` "light and moon panel shows counts only"
5. The migration only adds an empty column, existing rows stay NULL, and the release production runs works on the new schema.
   Verify: `bin/migration-guard` and the `Rollback safety` workflow · unit: `spec/migrations/add_light_times_seen_at_to_user_spots_spec.rb` "adds only a nullable light_times_seen_at and leaves existing rows NULL" · `spec/upgrade_path/verify_data_spec.rb`

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- **The column goes on `user_spots`, not `users`** (open question 1). `users.spot_patterns_seen_at` works for a count of anglers, but this number needs to know *which* spot. A catch can only be logged at a spot you own, and every owner has one `user_spots` row per spot (unique index), so that row is the right place.
- **Migration:** `add_light_times_seen_at_to_user_spots`, modelled on `20261216100000_add_spot_patterns_seen_at_to_users.rb` (`DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, `with_lock_retries`, `if_not_exists`, matching `down`). Nullable datetime, no default, index or backfill. Add `'user_spots' => { 'light_times_seen_at' => nil }` to `NEW_COLUMNS` in `script/upgrade_path/verify_data.rb`; change nothing else there. Check that no other schema card (S2F-074) is in flight before starting.
- **Recording:** `LightTimes.mark_shown!(user, spot, now: Time.current)`, called only from `SpotsController#show`, next to `SpotPatterns.mark_shown!`. It checks the flag and that the spot has a usable position, using the same check as the card, kept in one place. Then one `UPDATE` on `user_spots` for that user and spot where the value is NULL or older than 48 hours (`update_all`, no `updated_at`). No read first, and no row matches for a non-owner.
- **Why 48 hours:** the "next day" of a showing must be over before it is overwritten, or opening the page again after the catch would erase the success. Accepted: a second showing inside the 48 hours is not counted, so the share reads slightly low, never high.
- **Next day:** the day after the showing, both taken as the spot's solar date: `(timestamp + spots.long::float8 * interval '4 minutes')::date`. Use the catch's `created_at`, not `caught_at`, which the angler can back-date. The longitude is used only inside the SQL and never selected.
- **`AdminMetrics#light_times_stats`** returns `{ shown_anglers:, next_day_anglers:, next_day_pct: }`, over `AnglerActivity.anglers`, in at most 2 aggregate queries. Shown means `light_times_seen_at` in the last 7 days. Both counts are distinct anglers.
- **Panel:** `app/views/admin/dashboard/_light_times.html.erb`, same markup as `_trip_forecast.html.erb`, id `light-times`, title "Light and moon", rendered straight after `trip_forecast`. Hint: "Anglers shown the card on their own spot page in the last 7 days, and how many logged a catch at that spot the next day. A showing from today counts as no until tomorrow. Excludes test and house accounts." No new SCSS.
- **Do not edit `docs/feature_flags.yml`:** S2F-220's entry already names this panel, and editing an existing entry is a `gate_integrity` stop.

- Judge (question 1, where the column lives): on `user_spots`, as proposed. My gate 0 note said to follow `spot_patterns_seen_at`; that holds for how it is written, not where. The number is "a catch at that spot the next day", and one timestamp per angler cannot name the spot. The unique index on user and spot makes it one row per owner. It is one additive nullable column, so not a hard stop.
- Judge (bad longitudes must not break `/admin`): nothing validates `spots.long`, and a spot can be edited after its showing was recorded. On this Postgres, a NaN or huge longitude makes the solar-date sum fail with "interval out of range", which would take down the whole dashboard. Do the sum inside a `CASE WHEN spots.long BETWEEN -180 AND 180 THEN ... END` (a plain `AND` does not fix the order of evaluation). Such a spot counts as shown, with no next-day catch. Add the unit example "a spot moved out of range does not break the panel" to `spec/services/admin_metrics_spec.rb`.
- Judge (deleted spots): leave out spots with `deleted_at` set, from both counts, as `want_to_try_stats` does.
- Judge (what the number means): it is a rough guide, not strictly a low estimate. It misses showings that were skipped or overwritten, but `created_at` also counts an older fish typed in, or a waiting catch sent, the next day. Accepted for a small admin panel; do not write "never high" in code or docs. Panel hint: "Anglers shown the card on their own spot page in the last 7 days (latest recorded showing per spot), and how many logged a catch at that spot the next day. Showings from today and yesterday can still turn into a yes. Excludes test and house accounts."
- Judge (recording): `mark_shown!` asks `LightTimes.visible_to?`, the method S2F-220 adds, so the card and the record cannot disagree. The flag is read nowhere else.

## Open questions
All answered by the judge on 2026-12-25; see the `Judge:` lines in Design decisions.
1. **Column on `user_spots` instead of `users` (judge).** The judge's note says to follow `spot_patterns_seen_at`, which is on `users`. Proposed answer: `user_spots`, because a single timestamp per angler cannot say which spot was shown. The alternative, keeping it on `users`, would only support "logged a catch anywhere the next day".

## Out of scope
- Counting viewers of other anglers' spots: they cannot log a catch there.
- A history table of showings, charts, or a comparison with anglers not shown the card.
- Any change to the card members see, or to the flag's stage.
- `catches_controller`, the catch form, bite mode and the offline queue.

## Notes for the developer
- Model the specs on S2F-062 and S2F-082 (`spot_patterns_stats`, `trip_forecast_stats` and their migration specs). `spec/requests/admin_spec.rb` checks the order of neighbouring panels; update that order without weakening it.
- `user_spots.created_at` feeds `AnglerActivity`; this card must not touch it.
- Freeze time in every example. For the solar date, use a spot at longitude -94.42 with a showing at 02:00 UTC (still the evening before there) and a catch at 14:00 UTC the same UTC date: that is the next day.
- Invariants: spot privacy (counts only; the raw longitude stays in SQL), N+1 (at most 2 queries on `/admin`, one `UPDATE` per spot page view), `ensure_eula!` unchanged.
- `docs/app_map.yml`: add the migration and its spec to `spots`, and the panel to the `admin` summary and notes.
- Rollout rule: `spot_light_times` goes no wider than admins until this card is released.

## Log
- 2026-12-25 refiner: created
- 2026-12-25 judge: approve (gate 1 round 1): 5 observable criteria with Verify paths, one additive nullable column, counts only, no registry edit. Column on `user_spots` confirmed. `Judge:` lines add the guard for out-of-range longitudes, deleted spots, the panel hint and the shared `visible_to?`. Starts only after S2F-220 is on main and with no other schema card (S2F-074) in flight. hard_stop stays [].

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/468, head `32a70d1d` on `origin/main` cd18eecd. Worktree `/home/user/wt/S2F-221`.

**Checks (2026-12-25, cloud session, on the head):** `bin/verify --fast` green (3331 examples, 0 failures, 64 pending; no system specs), `bin/lint` green, `bin/tests-accompany-code` ok, `bin/migration-guard` pass, `bin/changed-lines-coverage --only ruby` 13 of 13 lines and 4 of 4 arms. Brakeman 0 warnings (run before the last commit, which only changes specs). The specs of this card pass at `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day (290 examples each).
**`bin/e2e`** (also before the specs-only last commit): "admin: dashboard, analytics, reports queue; everyone else is refused" and "light and moon: today and tomorrow in the phone's time zone", 4 passed (desktop and mobile).
**`CI gate`: still running at hand-off**; not watched. Not run here: system specs, the Upgrade path and Rollback safety workflows.

**Red first** (commit 1 of the branch, before any code):
- `bin/rspec spec/services/light_times_spec.rb` "mark_shown! leaves updated_at alone and runs one UPDATE", "keeps a showing for 48 hours, then replaces it", "asks visible_to?, ...": `undefined method 'mark_shown!' for class LightTimes`
- `bin/rspec spec/requests/spot_light_times_spec.rb` "records an owner as shown at this spot only", "records nothing with spot_light_times off", "... without a card", "... for a non-owner", "... on a refused bite report": `column user_spots.light_times_seen_at does not exist`; "does not record again within 48 hours", "records again after 48 hours": `undefined method 'light_times_seen_at' for an instance of UserSpot`
- `bin/rspec spec/services/admin_metrics_spec.rb` "with nobody shown reports 0%": `undefined method 'light_times_stats' for an instance of AdminMetrics`; the other ten `#light_times_stats` examples: `column "light_times_seen_at" of relation "user_spots" does not exist`
- `bin/rspec spec/requests/admin_spec.rb` "light and moon panel shows zeros with spot_light_times off", "counts a member shown the card ...": no `#light-times` section (`undefined method 'css' for nil`); "dashboard shows the light and moon panel", "light and moon panel shows counts only": `column "light_times_seen_at" ... does not exist`; the smart catch form order: `expected: 9 got: 8`. "refuses the dashboard, light and moon included, to a member" was green from the start (existing gate).
- `bin/rspec spec/upgrade_path/verify_data_spec.rb`: `user_spots: unexpected new column(s) light_times_seen_at; add them to NEW_COLUMNS`
- `bin/rspec spec/migrations/add_light_times_seen_at_to_user_spots_spec.rb`: `cannot load such file -- .../20261225100000_add_light_times_seen_at_to_user_spots.rb` (the migration is what is missing)
- `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard"`: `locator('#light-times') ... element(s) not found`, both viewports

**Files:** migration `20261225100000`, `db/schema.rb`, `light_times.rb`, `spots_controller.rb` (`show`), `admin_metrics.rb`, `admin/dashboard/_light_times.html.erb` and `index.html.erb`, `script/upgrade_path/verify_data.rb` (one line), `docs/app_map.yml`, specs, 4 lines in `e2e/journeys.spec.ts`. `docs/feature_flags.yml` untouched.

**For the reviewer:**
1. Three existing specs the card did not name had to change. `spot_patterns_spec.rb` "adds at most one UPDATE to the spot page" expected no UPDATE on a quiet view; this card runs one on every view, so it now names both statements. `join_table_constraints_spec.rb` runs the new migration too, and `verify_data_spec.rb` "fails when the newest duplicate is kept" has the new column.
2. The `Judge:` line on NaN longitudes: a spot cannot hold one, because the `ll_to_earth` index on `spots` refuses it. Huge ones (1e300) can be stored, and without the `CASE` they do raise "interval out of range" (checked by taking the guard out). The example uses 1e300, -1e300, 1e9 and just past 180.
3. The stats take one query, not two.
4. S2F-074 is `approved` with no open PR, so no other schema card was in flight.
