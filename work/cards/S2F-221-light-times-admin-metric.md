---
id: S2F-221
title: Admins see how many anglers were shown "Light and moon" and how many logged a catch there the next day
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 1, conflicts: 1, refine: 0 }
risk: auto_merge/high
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

## Migrations
Verdict: pass
Head `19ca9c6e7c86993dbe7260ea537608ce1bb459d4` (catch-up merge), checked 2026-12-26 against `origin/main` f1b168de. One migration: `db/migrate/20261225100000_add_light_times_seen_at_to_user_spots.rb`. The catch-up changed nothing under `db/`, and main brought no schema or migration change since cd18eecd.

**Script:** `bin/migration-guard --base origin/main`: "Migration guard: pass (1 migration(s))", exit 0. No findings.

**Own findings:** none.
- Expand/contract: one nullable datetime on `user_spots`, no default, NOT NULL, backfill, index or constraint. Code on `main` ignores it, during the release and after a code rollback.
- Lock: `add_column` (:23) runs under `with_lock_retries` with `disable_ddl_transaction!`; `if_not_exists` / `if_exists` make re-runs no-ops.
- `down` (:26-27) drops the recorded showings. It is for local use; a code rollback leaves the column in place.

**Round trip** (scratch database `spot2fish_guard_s2f_221`, dropped afterwards; worktree removed):
1. create, then load `origin/main` schema: ok
2. `db:migrate`: ok
3. `db/schema.rb` matches what migrate produces (`git diff --exit-code` and an explicit dump): ok
4. `db:rollback STEP=1`: ok
5. rolled-back dump equals the `origin/main` schema (version line aside): ok, empty diff
6. re-apply: ok, no schema diff
7. extra, re-run with the column present and the version row removed: ok, no schema diff
8. extra, the migration spec, `rollback_roundtrip_spec.rb` and `verify_data_spec.rb`: 44 examples, 0 failures

**CI on this head when checked:** "Old release on the new schema", "Deployed schema migrates to this commit" and "ERB lint + migration guard + test hygiene" succeeded. `CI gate` was still running (not part of this verdict).

History: 2026-12-25 pass on 32a70d1d; 2026-12-26 pass on 19ca9c6e after catch-up 1.

## Review
Verdict: approve

Round 2 (2026-12-26), after catch-up 1: head `19ca9c6e7c86993dbe7260ea537608ce1bb459d4` on main `f1b168de7b0fa050fae3fb29ec79cab7ff87c6b9`; before it, head `cd5c832841b4c7f0b6e73c9babe58cb4bcf297e5` on `cd18eecd19133f229dea059ca00bf9bb8c18cf22`. `CI gate` on 19ca9c6e: success (both RSpec legs, Playwright e2e, Upgrade path and Rollback safety included).

Findings: none blocking.

**The card's own diff: unchanged.** `bin/catch-up-check` says "not clean" for one reason: main also changed `e2e/journeys.spec.ts` (`docs/app_map.yml` is an allowed registry). So this was reviewed by reading, not passed on identity. Of the 19 files, the 18 approved in round 1 have the same added and removed lines as at 32a70d1d. The other is `spec/requests/spots_spec.rb`, changed only by cd5c8328.

**The merge:** its tree is identical to a plain `git merge-tree` of the two parents, so nothing was hand-edited.
- `e2e/journeys.spec.ts`: this card's 4 lines sit in the admin journey, between the trip forecast and smart catch form checks. S2F-202 changes only the "bite mode offline (S2F-201)" block, far below. No shared helper or assertion is affected and nothing is loosened.
- `docs/app_map.yml`: S2F-202's lines are all under catches, this card's under spots and admin. Both are complete, no path is listed twice in a feature, and both descriptions still hold.
- S2F-202 touches no controller, service or schema file, so the write in `show` and the panel behave as reviewed.

**The two new examples (`spec/requests/spots_spec.rb:301`, `:313`):** sound. They check the stored rows after a real request, with nothing stubbed, and the second also checks that the card is on the page and the exact position is not. Run on 19ca9c6e: the file passes (68 examples, 0 failures). With the `LightTimes.mark_shown!` line removed, `:301` fails; with it recording every owner, both fail. `:313` passes with the line removed, as it must: it guards against recording too much.

Optional:
1. `app/views/admin/dashboard/_light_times.html.erb:2-3`: "the counts are zero while it is off" is not true for up to 7 days after the flag is turned off, as Privacy and QA noted. Reword when the file is next touched.
2. `spec/requests/spot_patterns_spec.rb:408`: "runs on every page view" is true only with `spot_light_times` on and a usable position (from round 1).

Review-only principles: 1 ok, 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a (no form changed), 6 n/a, 7 ok, 8 n/a (no backfill; the migration fires nothing), 9 ok (new examples checked by breaking the code), 10 n/a (counts for admins only), 11 ok (existing admin grid; the e2e assertion runs at desktop and mobile), 12 ok.

History: round 1 (2026-12-25) approve on 32a70d1d, 0 findings; it judged the one `UPDATE` per spot page view and the changed expectation in `spot_patterns_spec.rb` acceptable.

## Privacy
Privacy auditor on 19ca9c6e vs f1b168de (after the catch-up) and on 32a70d1d vs cd18eecd: 0 findings. The timestamp is written only for the viewer's own row, read only inside the admin SQL aggregate, and reaches no API, export, view, log or Sentry payload; the panel shows counts and a percentage only. Side note: the comment at app/views/admin/dashboard/_light_times.html.erb:2-3 says counts are zero while the flag is off, but showings from before it was turned off stay counted for up to 7 days.

## Visual
Verdict: pass
Re-check after the catch-up: head `19ca9c6e` against `origin/main` f1b168de, 2026-12-26. One worktree, scratch database and port for both runs, `FEATURE_SPOT_LIGHT_TIMES=on`. Comparison run three times with the same result. Screenshots: `/mnt/project-files/feature-loop-2026-12-25/S2F-221/recheck-19ca9c6e/`.

**Covered** (desktop 1280, phone Pixel 7): `/admin`, `/spots/7` (own spot with the "Light and moon" card), `/catches` (logbook, with nothing waiting to send). The other pages were not repeated; they matched main on `32a70d1d`.

- `/spots/7` and `/catches`: 0 pixels different from main, both viewports. `{spots-7,catches}-{desktop,mobile}.png`

**Differences** (`/admin` only, both viewports):
- **intended**: 246 px taller on desktop and 421 px on phone, the same as last round, from the new panel (criterion 3: "`/admin` has a "Light and moon" panel for the last 7 days"). With the panel removed from the page, `/admin` matches main with 0 pixels allowed to differ. `diff-admin-{desktop,mobile}-{expected,actual,diff}.png`
- **breakage**: none.
- **noise**: none.

**The panel** sits between "Trip forecast" and "Smart catch form", three tiles in a row on desktop, two plus one on phone; readable in light and dark, nothing clipped, no horizontal scroll. It read 1 / 0 / 0% after `/spots/7` was opened. `panel-{desktop,mobile}-{light,dark}.png`

History: 2026-12-25 `32a70d1d` vs cd18eecd pass (11 pages; panel also checked with made-up data and at 320 px, where `/admin` already scrolls 12 px sideways without this card; screenshots one folder up); 2026-12-26 `19ca9c6e` pass.

## Conflicts
Verdict: resolved. Merge `19ca9c6e7c86993dbe7260ea537608ce1bb459d4` (parents cd5c8328 and main f1b168de, PRs 469 and 462 / S2F-202), pushed. No textual conflict, no hand edit.

- `docs/app_map.yml`: main added S2F-202's waiting-catches files and notes under catches; this card added its migration, spec and notes under spots and admin. Git kept both.
- `e2e/journeys.spec.ts`: main added the "waiting catches" journeys and changed some bite mode offline lines; this card added the "Light and moon" panel check to the admin journey. Different tests; Git kept both.
- No rule contradicts another: S2F-202 changes no Ruby app code outside views and no schema. This card's migration is still the newest and `db:migrate` left `db/schema.rb` unchanged.
- Checks on 19ca9c6e: this card's specs plus S2F-202's request spec 434 examples, 0 failures; `bin/verify --fast` passed (3333 examples, 0 failures, 64 pending); Vitest 483 passed; `bin/lint` and `bin/migration-guard` pass; `bin/e2e` admin dashboard, waiting catches and bite mode offline 50 passed, desktop and mobile (Chromium build 1243 standing in for 1259, which this sandbox lacks). `CI gate` on the new head not read here.

Catch-up: not clean (`bin/catch-up-check` exit 1: "main changed e2e/journeys.spec.ts, which the card's diff touches"; "registry docs/app_map.yml changed on both sides: allowed"). Old base cd18eecd19133f229dea059ca00bf9bb8c18cf22, old head cd5c832841b4c7f0b6e73c9babe58cb4bcf297e5, new main f1b168de7b0fa050fae3fb29ec79cab7ff87c6b9, new head 19ca9c6e7c86993dbe7260ea537608ce1bb459d4.

History: 2026-12-26 catch-up 1, resolved, not clean.

## QA
Verdict: pass

Round 2 (2026-12-26) on `19ca9c6e7c86993dbe7260ea537608ce1bb459d4` (main f1b168de, S2F-202 merged in). No tests added, nothing pushed. The card's added and removed lines are identical before and after the catch-up. `CI gate` is green on this head, including RSpec, Playwright e2e, "Tests accompany code", "Old release on the new schema" and "Deployed schema migrates to this commit". No mutation check applies: the diff touches no file in `config/mutation.yml`.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Owner's showing recorded, not again within 48 hours, nothing else changes | pass | Named specs pass. Live on a phone viewport: opening spot 508 as QA Angler set that one row; a reload left it alone; a 49-hour-old one was replaced; the spot row and the link's dates were unchanged. Opening the logbook records nothing. Also recorded with a "Turbo Native iOS" user agent. Co-owner by spec only. |
| 2. Nothing recorded with the flag off, no card, a non-owner, a refused bite report | pass | Named specs pass. Live: nothing with the flag off, for QA Friend on a shared and a public spot (card visible), for a blocked viewer (sent to `/spots`) or signed out (sent to sign-in). No card and refused bite report by spec only. |
| 3. `/admin` panel | pass | Named specs pass. Live: 0 / 0 / 0%, then 1 / 0 / 0% after a showing, then 1 / 1 / 100% after a next-day catch (showing back-dated one day in SQL); zeros with the flag off and nobody shown. Screenshots `/tmp/qa221r2/panel-desktop.png`, `panel-mobile.png`; no sideways overflow at 390 px. |
| 4. Member refused, counts only | pass | Named request specs pass. Live: a member is sent to `/`, a signed-out visitor to sign-in; the panel HTML had no spot name, email, coordinate or link. |
| 5. Migration only adds an empty column | pass | `bin/migration-guard` pass; migration and `verify_data` specs pass; both schema workflows green. |

**With S2F-202:** a bite mode catch tapped without signal stayed on the phone while the spot page was opened, and that reopen changed no showing. The logbook said "1 catch waiting" and `/admin` did not count it. Once sent, it was logged once and the panel went to 1 / 1 / 100%. With nothing waiting, the logbook card is hidden. No script errors on any page, no 500s. Screenshot `/tmp/qa221r2/logbook-waiting-mobile.png`.

**Ran:** the card's nine spec files plus `spec/requests/offline_catch_queue_spec.rb`, at the real clock and `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day: 434 examples, 0 failures each. Not repeated here, as asked: `bin/verify --fast`, `bin/spec-for` and `bin/e2e` (the resolver ran verify --fast and the journeys on this head). The 23 hand-made faults of round 1 were not repeated either; the app code and the specs that caught them are unchanged.

**Notes, not blocking:**
1. A waiting catch counts by the day it reaches the server, not the day it was caught. One caught on the day of the showing and sent the next day is a "yes"; one caught the next day and sent later is missed. The judge accepted the first in Design decisions; the offline queue makes both likelier once `offline_catch_queue` is on.
2. From round 1, still true: after the flag is turned off, earlier showings stay counted for up to 7 days, so the comment in `_light_times.html.erb:2-3` is wrong on "zero while it is off".

History: round 1 (`32a70d1d`) pass; round 2 (`19ca9c6e`) pass.

## Risk
Verdict: auto_merge

Round 3 (2026-12-26), head `19ca9c6e7c86993dbe7260ea537608ce1bb459d4` (catch-up merge) against `origin/main` f1b168de (still main's tip after CI finished). `bin/risk-score` exit 0.

- **Tier:** high, 60 structural points: spot_privacy +20 (`app/controllers/spots_controller.rb`), schema +15 (migration, `db/schema.rb`), admin +5 (`admin_metrics.rb`, `_light_times.html.erb`, `dashboard/index.html.erb`), size +20. 19 files, 669 lines.
- **Changed-line coverage:** 100% (13 of 13 executable lines); high needs 95%.
- **Gaps:** none.
- **Hard stops:** none.
- **Specs here:** every spec file outside `spec/system/` (401), in three groups run at once, each with its own test database: 1886 + 2346 + 2617 = 6849 examples, 0 failures, 64 pending. Merged whole-app coverage: lines 98.34%, branches 93.02%. System specs cannot start Chrome in this cloud session; they rest on CI ("RSpec (system)" green).
- **CI on this head:** `CI gate` success; "RSpec", "Playwright e2e", "Deployed schema migrates to this commit" and "Old release on the new schema" included; no failed check run.
- **Other sections when scored:** `## Migrations` and `## Visual` cover 19ca9c6e. `## Review` and `## QA` still show round 1 on `32a70d1d`; neither covers this head yet. This verdict is on the code, coverage and CI only and does not stand in for them (the catch-up was not clean, see `## Conflicts`).

History: round 1 `32a70d1d` more_tests/high, coverage 100%, 1 gap; round 2 `cd5c8328` auto_merge/high, coverage 100%, 0 gaps; round 3 `19ca9c6e` auto_merge/high, coverage 100%, 0 gaps.

## Tests
Round 1 (2026-12-25), QA in risk-gaps mode. New head `cd5c832841b4c7f0b6e73c9babe58cb4bcf297e5` (tests only, one commit on `32a70d1d`; risk must be scored again on it).

**Gap closed:** 1, `request_spec_not_updated` for `SpotsController#show`. Two examples added to `spec/requests/spots_spec.rb`, under `GET /spots/:id`, "recording who was shown the Light and moon card":
- "records the owner who opened the page, not their co-owner": the owner's row is set to now, the co-owner's stays empty.
- "records nobody when a non-owner is shown the card on a public spot": the card is on the page, the exact latitude is not, and no row is set.

**Proven to fail** by breaking the `LightTimes.mark_shown!` line in `show`, restored after each run:

| Break | Owner example | Non-owner example |
| --- | --- | --- |
| Line removed | fails | passes, as it must: nothing is recorded |
| Records the spot's first owner, not the viewer | fails | fails |
| Records every owner of the spot | fails | fails |

**Ran:** `spec/requests/spots_spec.rb`, 68 examples, 0 failures each time, at the real clock and at `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day; rubocop on it, no offenses; `bin/app-map --check` ok. `docs/app_map.yml` needed no change, it already lists the spec. `bin/spec-for` and the wide suite were not run here.

**Bugs found:** none.

**`bin/risk-score`:** still `more_tests` (high, 60 points), exit 1. The request spec gap is gone. The one gap left is `uncovered_lines` in `app/services/admin_metrics.rb` (20%), because `coverage/` held only this one spec file's run; it was 100% after the wide suite on `32a70d1d`. Score again after `rm -rf coverage` and the wide suite. `CI gate` on the new head was not checked.

History: round 1, 1 gap closed.

## Release
- Before merge (2026-12-25 ET, 2026-12-26 03:11Z): live is Heroku v311, commit f1b168de7b0fa050fae3fb29ec79cab7ff87c6b9 (rollback target). Release slot free; releaser re-checked head 19ca9c6e: CI gate success, "Old release on the new schema" success, hard_stops empty.
- Not merged (2026-12-26 UTC): the merge call for PR 468 was denied by the Claude Code auto mode classifier ("[Destructive or Unwanted Actions]"). Not retried. Status stays ready_to_release.
- Not merged (2026-12-26 UTC, the one permitted retry): denied again by the Claude Code auto mode classifier ("[Destructive or Unwanted Actions]"). Checks on 19ca9c6e passed just before. No other route tried. Status stays ready_to_release; needs Scott.
- Release watch (2026-12-26): merged by Scott 14:16:33Z as 8638bf6e56bd9facb5f33b67244970bc7bb4b864. No release of 8638bf6e itself. PR 470 (S2F-203) merged 16 seconds later, and Heroku deployed only the newer head, after its CI gate passed about 15:01Z (XCUITest on the Mac runner queued, then ran and passed; nothing was red).
- Released: v314, commit 1c46f6731ffb5784a58465a998f8e20ac143afb2 (carries 8638bf6e and PR 470), live 15:03:13Z. Previous: v313 (f1b168de). The migration's release phase succeeded.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51965285570 (started by itself, expected_revision 1c46f673).
- Sentry watch: healthy, --since 15:03:13Z, foreground windows of 9, 8, 8 and 3 minutes ending 15:13:47Z (6 checks), 15:22:51Z (5), 15:30:58Z (5), 15:35:06Z (3). No reasons. Gaps between windows are covered because each re-reads from SINCE. No uptime issue. monitor.yml did not run after SINCE (latest 2026-12-25 17:55Z, green).
- Caveat (I-163): no application error event seen. The newest error issue in Sentry is still from 2026-12-17, so no /admin/sentry_test event has arrived either; a healthy watch cannot show that errors would be reported.
- Undone: nothing (no rollback, no flag change). No new idea.
- Status: released
