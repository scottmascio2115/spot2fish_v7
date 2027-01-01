---
id: S2F-241
title: Admins see how many anglers opened their season page and how many catches were logged from it
status: in_checks        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-037
branch: card/S2F-241-season-review-admin-metric
depends_on: [S2F-240]   # the page, its log button and the flag must be on main
touches_schema: true    # one additive nullable column: users.season_review_seen_at; waits for a free schema slot (S2F-230 in PR 499 holds it now)
ios: false
flag: season_review
hard_stop: []           # no docs/feature_flags.yml edit; counts only
overlaps: [S2F-074, S2F-230, S2F-231, S2F-233, S2F-240]   # db/schema.rb, verify_data.rb, catch.rb, catches_controller.rb, admin_metrics.rb, admin dashboard index, app_map, journeys
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, admin, test]
attempts: { review: 0, qa: 0, tests: 1, conflicts: 1, refine: 0 }
risk: more_tests/high
pr: 512
---

## Why
The judge picked I-037 on the condition that its number exists before `season_review` goes past
admins: how many anglers opened the page, and how many catches were logged from its link
(work/decisions.md, 2026-12-30). Nothing records either today, so the 4-week review would have
nothing to read.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When an angler opens a season page, that is recorded for them, at most once an hour. The full page and the "log a catch" page of a thin year both count. A 404 (flag off, or another year) records nothing. The angler's `updated_at` does not change and the page looks the same.
   Verify: integration: `spec/requests/season_reviews_spec.rb` "records the angler as having opened it", "records a thin year too", "does not record again within the hour", "records nothing on a 404 or with season_review off" · unit: `spec/services/season_review_spec.rb` "mark_shown! leaves updated_at alone and runs one UPDATE"
2. A catch saved after pressing "Log a catch" on the season page is marked as logged from it, also when the first save failed and was corrected. With the flag off, or with any other `from` value, it is not marked. The "What works here" link keeps its own marker, and editing a catch never changes the marker. In the iPhone app both season buttons fall under the same rules as the plain log button: the form opens as a modal, without pull-to-refresh.
   Verify: e2e: `e2e/journeys.spec.ts` "season review: a thin year asks for the next catch" (extended: presses the button, lands on `/logbook/catches/new`, saves, and the form carries `from=season_review`) · integration: `spec/requests/season_reviews_spec.rb` "both log buttons open as a modal without pull-to-refresh under the served iOS rules" · `spec/requests/catches_spec.rb` "marks a catch logged from the season page", "the season page's form opens unmarked with season_review off", "the season page's address decides the marker, not the query", "keeps the marker through a failed save", "ignores from=season_review with season_review off", "ignores an unknown from" · unit: `spec/models/catch_spec.rb` "accepts season_review as logged_via"
3. `/admin` has a "Season review" panel for the last 28 days: anglers who opened the page, catches logged from its link, anglers who logged one, and that last number as a whole percent of those who opened it (0 when nobody did). Test and house accounts are left out. It shows at every flag stage, with zeros while the flag is off, and holds counts only.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading) · integration: `spec/requests/admin_spec.rb` "dashboard shows the season review panel", "season review panel shows zeros with season_review off", "season review panel shows counts only" · unit: `spec/services/admin_metrics_spec.rb` "season_review_stats counts openers and link catches over 28 days, excluding test and house accounts", "with nobody opening it reports 0%", "uses at most 2 queries"
4. A member is still refused `/admin`.
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` (existing non-admin redirect)
5. The migration only adds an empty column, existing rows stay NULL, and the release production runs works on the new schema.
   Verify: `bin/migration-guard`, the `Upgrade path` and `Rollback safety` workflows · unit: `spec/migrations/add_season_review_seen_at_to_users_spec.rb` "adds only a nullable season_review_seen_at and leaves existing rows NULL" · `spec/upgrade_path/verify_data_spec.rb`

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- **Migration:** `add_season_review_seen_at_to_users`, modelled on `20261216100000_add_spot_patterns_seen_at_to_users.rb` (`DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, `with_lock_retries`, `if_not_exists`, matching `down`). Nullable datetime, no default, index or backfill. Give it a version newer than the newest on `main` when you start. Add `'season_review_seen_at' => nil` to `users` in `NEW_COLUMNS` in `script/upgrade_path/verify_data.rb`; change nothing else there.
- **Schema slot:** do not start while another schema card is in flight. Today that is S2F-230 (inside PR 499). S2F-074 (PR 488) is parked at `needs_scott` and does not hold the slot (judge, 2026-12-28). Never release this and another schema card in one deploy or one watch.
- **Recording:** `SeasonReview.mark_shown!(user, now: Time.current)`, the same shape as `SpotPatterns.mark_shown!`: skip when the stored time is under 1 hour old, else `update_column`. Called only from `SeasonReviewsController#show`, after the flag and year checks.
- **One timestamp, not a history:** a count of anglers with an opening in the last 28 days is exact with only the latest opening stored. How often they open it is not measured.
- **The link:** both log buttons on the season page become `new_season_catch_path`, a second address for the same form: `get 'logbook/catches/new', to: 'catches#new', as: :new_season_catch, defaults: { from: 'season_review' }`, next to the `logbook/:year` route. Never a query string on this link: the iOS rules are anchored at the end and matched against path plus query.
  - **Judge (2027-01-01):** replaces `new_catch_path(from: 'season_review')`, which no iOS modal or pull-to-refresh rule matches (`## Risk` gap 1). `configurations_controller.rb` and `ios/` stay untouched, so no `app_store` stop.
  - **Judge: no year in the address.** The form opens on today whichever season page it came from and would ignore a year, so there is nothing to validate. `/logbook/2026/catches/new` would also suggest the catch is dated 2026.
  - **Judge: flag off:** the address answers 200 with the plain form and no marker, never a 404, so an angler with the page still open can log the fish. `from_link` already does this; add no check to the action.
  - **Judge: the address wins:** route defaults beat the query, so `?from=` on this address changes nothing. `FROM_LINKS`, `from_link`, the hidden field and `create` stay as they are. `/catches/new?from=season_review` still marks a catch, but nothing links to it.
  - **Judge: the iOS test** opens the full page and a thin year, takes each button's real `href` (path plus query), reads the rules from `GET /configurations/ios_v1`, applies each pattern as a regex, merges the properties of the matching rules in order, and expects `context: modal` and `pull_to_refresh_enabled: false`. It must fail on `832dc738` first. Do not compare with a hard-coded path only.
- **`CatchesController`:** replace the `spot_patterns`-only check with one frozen list of allowed `from` values, each gated by the flag of the same name: `spot_patterns` and `season_review`. `@from` and `logged_via` are set from that list, never from the raw param. The order stays: link marker first, then the smart form's prefill marker. The link chooses no spot; `smart_catch_form` may still prefill one.
- **`Catch::LOGGED_VIA`** gains `season_review`. There is no database constraint on the column, so no migration for it. Update the comment above the constant.
- **`AdminMetrics#season_review_stats`** returns `{ opened_anglers:, link_catches:, link_anglers:, link_pct: }` over `AnglerActivity.anglers`, in at most 2 aggregate queries, using the catch's `created_at` (never `caught_at`, which the angler can back-date). Generalise the private `spot_patterns_link_counts` to take the marker and the window; `spot_patterns_stats` keeps its 7 days and its figures. Cap nothing: if more anglers logged than opened in the window, show the real percent.
- **28 days, not 7:** the page is looked at once or twice a season, and the review is after 4 weeks.
- **Panel:** `app/views/admin/dashboard/_season_review.html.erb`, same markup as `_spot_patterns.html.erb`, id `season-review`, title "Season review", rendered straight after `personal_bests`. Hint: "Anglers who opened their season page, and catches logged from its Log a catch button, in the last 28 days. A catch kept on the phone without signal is not marked. Excludes test and house accounts." No new SCSS.
- **Do not edit `docs/feature_flags.yml`:** S2F-240's entry already names this panel, and editing an existing entry is a `gate_integrity` stop.
- **Judge (gate 1, 2026-12-30):** the 28-day window is accepted, and so is the real percent without a cap. Both log buttons carry the marker. Development starts once S2F-240 and PR 499 are merged.

## Out of scope
- The spot page's `from=spot_patterns` link, which has the same iPhone problem on main: I-286.
- Any edit to `app/controllers/configurations_controller.rb` or `ios/`.
- Carrying the marker through the offline queue: a catch that waited on the phone is saved without it. Accepted for a rough admin number.
- Charts, a week-by-week table, or catches logged within 24 hours of a visit without the button.
- Any change to what members see, or to the flag's stage.

## Notes for the developer
- `spec/requests/admin_spec.rb` checks the order of neighbouring panels; extend it without weakening it.
- PR 499 also changes `catches_controller.rb#update`, `catch.rb`, `admin_metrics.rb`, the dashboard index and `verify_data.rb`. This card starts after it merges, so build on that version.
- Catches marked `season_review` stay form catches in every other panel (those exclude only `bite_mode`), and like `spot_patterns` catches they are not counted as prefilled in the smart catch form panel. Leave both as they are.
- Rollback: the previous release does not know `season_review` as a `logged_via` value, so editing such a catch there would be refused by the inclusion check. Same as when `spot_patterns` was added; accepted, and turning the flag off stops new ones.
- Freeze time in every Ruby example, with the 28-day edge covered on both sides.
- `docs/app_map.yml`: the migration and its spec go to `catches`; the panel goes into the `admin` notes; correct the `catches` notes on `from` and `logged_via`.
- Invariants: N+1 (at most 2 queries on `/admin`, one `UPDATE` per hour per angler), counts only on `/admin`, `catch_params` never permits `logged_via`, `ensure_eula!` unchanged. No coordinates or spot names involved.
- New address (judge, 2027-01-01): add `new_season_catch_path` to the `catches#new` entry in the native variant and location privacy sweeps in `spec/routing/` (they are keyed by action, so nothing fails if you forget), add `/logbook/catches/new` to the `catches` routes in `docs/app_map.yml` and correct its notes, and the comments in `catches_controller.rb`. Specs that expect `/catches/new?from=season_review` on the buttons move to the new address, including the journey's `toHaveURL`; `season_review_marker_qa_spec.rb:55` looks for links starting with `/catches/new` and would pass without checking anything, so point it at the new address too.
- Rollout rule: `season_review` goes no wider than admins until this card is released. Target for members: about 2027-01-15, else back to the judge.

## Log
- 2026-12-30 refiner: created
- 2026-12-30 judge: approve (gate 1 round 1): 5 observable criteria with Verify paths, one additive nullable column, counts only, no registry edit. Starts once S2F-240 and PR 499 are merged
- 2026-12-30 orchestrator: QA of S2F-240 left three extra request examples (shared spot never named, names shown as text, admins stage); add them here: /mnt/project-files/season-review/S2F-240-extra-specs.patch
- 2027-01-01 judge: approve stands, "The link" changed: the season buttons go to `/logbook/catches/new` (no year, `from` set by the route), so the existing iOS rules match and `ios/` is not edited. Criterion 2 and its Verify line extended; the spot page's link is I-286

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/512, head `f25d8c954707866f33674b7043f0d68821fff8fa` (branched from `bd096826`).

**Checks, 2026-12-31, all on the head commit**
- `bin/verify --fast`: passed (4115 examples, 0 failures, 64 pending because Azurite is not running here; Vitest 310 passed; RuboCop and app map ok)
- `bin/lint` (with migration guard), `bin/tests-accompany-code --base origin/main`, `bundle exec brakeman`: passed
- `bin/changed-lines-coverage --only ruby`: 22 of 22 lines, 6 of 6 branch arms
- `bin/mutation-test --subject app/models/catch.rb`: 10 of 10 killed
- The seven Rails spec files touched, with `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end`, `leap-day`: 482 examples, 0 failures each
- `bin/e2e e2e/journeys.spec.ts -g "season review|admin: dashboard, analytics|What works here|spot patterns"`: 12 passed (desktop and mobile); `bin/e2e e2e/pages.spec.ts -g "admin pages are refused"`: passed
- Not run here: system specs (cloud session), `bin/ci-upgrade-path` (stops at its first step: this clone is shallow, so the deployed commit can't be shown to be an ancestor) and Rollback safety. CI runs all three.
- `CI gate`: still running at hand-off. Already green on this head: Upgrade path, Rollback safety, Runtime smoke, Lint, PR gates, Storage, Queue in Puma, Heroku build, Secret scan. Waiting on CI and Mutation testing.

**Red first** (commit `test(S2F-241): failing specs for criteria 1..5`, before any app code)
`bin/rspec` on the files below: 513 examples, 51 failures; the migration spec was run by itself.
- `spec/migrations/add_season_review_seen_at_to_users_spec.rb` (3 examples): `LoadError: cannot load such file -- .../20261231100000_add_season_review_seen_at_to_users.rb`
- `spec/services/season_review_spec.rb` "mark_shown! leaves updated_at alone and runs one UPDATE": `undefined method 'mark_shown!' for class SeasonReview`
- same file, "writes again from one hour on, not a second before": `can't write unknown attribute 'season_review_seen_at'`
- `spec/requests/season_reviews_spec.rb` "records the angler as having opened it", "records a thin year too", "does not record again within the hour", "records nothing on a 404 or with season_review off", "records only the angler who opened it, and nobody from the logbook": `undefined method 'season_review_seen_at' for an instance of User`
- same file, the three existing examples that find the log button (full page, thin year, year without catches), now expecting the new link: `no item found` / `expected: 1 got: 0`
- `spec/models/catch_spec.rb` "accepts season_review as logged_via": `expected #<Catch ...> to be valid`; the `LOGGED_VIA` list example: `expected [... "season_review" ...]`
- `spec/requests/catches_spec.rb`, from the season page: "marks a catch logged from the season page" and "keeps the marker through a failed save" failed at `expect(from_field.pluck('value')).to eq(['season_review'])`; "each link goes by its own flag" and "wins over the prefill marker" on `logged_via`; "editing never changes the marker" because the marker was not a valid value
- `spec/services/admin_metrics_spec.rb` `#season_review_stats` (5 examples): `undefined method 'season_review_stats'` or `can't write unknown attribute 'season_review_seen_at'`
- `spec/requests/admin_spec.rb`, season review section ("dashboard shows", "shows zeros", "shows counts only", "counts a member who opened the page"): missing column, missing `from` field or missing panel; the personal bests example on panel order at `ids.index('season-review')`
- `spec/upgrade_path/verify_data_spec.rb`: `users: unexpected new column(s) season_review_seen_at; add them to NEW_COLUMNS`
- `bin/e2e e2e/journeys.spec.ts -g "a thin year asks|admin: dashboard, analytics"`: 4 failed: `Expected pattern: /\/catches\/new\?from=season_review$/ Received: ".../catches/new"`, and the "Season review" heading not visible
- Never red on missing behaviour, because they guard what must stay so: "ignores an unknown from", "refuses the dashboard, season review included, to a member", and the three examples from the S2F-240 patch.
- "ignores from=season_review with season_review off" was red both before and just after the code, for a fault in the test: it read `user.catches`, which still holds the form's unsaved build. Three more examples needed test fixes after the code: "marks a catch logged from the season page" (same cause), "records the angler as having opened it" (the sign-in itself bumps `updated_at`, so it now signs in first) and "uses at most 2 queries" (missing `QueryCounter` include). No assertion was loosened.

**Files:** migration, `db/schema.rb`, `script/upgrade_path/verify_data.rb`, `season_reviews_controller.rb`, `season_review.rb`, `season_reviews/show.html.erb`, `catches_controller.rb`, `catch.rb`, `admin_metrics.rb`, `admin/dashboard/_season_review.html.erb` and `index.html.erb`, `docs/app_map.yml`, and the specs above. The S2F-240 patch applied unchanged.

**For the reviewer**
- `CatchesController#from_link` picks from `FROM_LINKS`, so the raw param never reaches `@from` or `logged_via`. `spot_patterns` behaves as before; its existing examples are unchanged.
- The card does not name the panel's tile labels. I chose "Anglers who opened it", "Catches from its link", "Anglers who logged from it" and "Openers who logged".

**Finding 1 after the catch-up, 2027-01-01, head `832dc738c8c8b35917099d5977527ffca57301f2`:** fixed. `migration_roundtrip.rb` seeds `users.season_review_seen_at` on one of its two users, lists it in `droppable_values` and reports it in `added_columns_left`; `rollback_roundtrip_spec.rb` expects 1 before, 0 after and no column left after `down`. Both outdated "today" comments corrected, and the one about "the one newer migration". `db/rollback_safety.yml` and the runbook (it points at the spec) are unchanged. Red first: `bin/rspec spec/migrations/rollback_roundtrip_spec.rb`, 7 examples, 2 failures: `expected: {"users.season_review_seen_at" => 1} got: {}` and `added_columns_left` missing. Then `spec/migrations` and `spec/upgrade_path`: 177 examples, 0 failures; `bin/rubocop`, `bin/lint`, `bin/app-map --check` passed; `bin/risk-score`: no hard stop. `CI gate` on this head: not finished at hand-off.

**Risk gap 1, 2027-01-01, head `2024b4dc235b02169e399db0682879cbd7584b70`:** fixed as the judge ruled. Both season buttons open `new_season_catch_path` (`/logbook/catches/new`, `from` set by the route). No check added to the action; `FROM_LINKS`, `from_link`, the hidden field and `create` are unchanged, and so are `configurations_controller.rb`, `ios/` and the gate files. 0 commits behind main.
- **Red first** (commit `test(S2F-241): failing specs for criterion 2, ...`, on `832dc738`'s app code; `bin/rspec` on the three request files and two sweeps: 400 examples, 10 failures):
  - "both log buttons open as a modal without pull-to-refresh under the served iOS rules": `2026: /catches/new?from=season_review`, `-"context" => "modal", -"pull_to_refresh_enabled" => false`
  - "marks a catch logged from the season page", "the season page's form opens unmarked with season_review off", "the season page's form is the plain form but for the marker, on the web and in the iPhone app": `expected :ok (200) but it was :not_found (404)` (the last one first failed on a missing `TimeHelpers` include; fixed and seen red again for the 404 before the code)
  - "the season page's address decides the marker, not the query": no marker for `from=spot_patterns`
  - the three examples that find the log buttons: `no item found` / `expected: 1 got: 0`; both sweeps: `undefined ... 'new_season_catch_path'`
  - `bin/e2e e2e/journeys.spec.ts -g "a thin year asks"`: 2 failed, `Expected pattern: /\/logbook\/catches\/new$/ Received: ".../catches/new?from=season_review"`
- **Changed after the code:** "links to the other year" collected every link under `/logbook/`, which now includes the log button. It leaves out that one exact address only; its expectations are the same. The QA example for a suspended angler now looks for any link to `/catches/new` and first checks that the page is there.
- **Does anything key on the `/catches/new` path?** No. The offline queue posts to `/catches` and reads the form, not the address; the zone, prefill and bite mode scripts read no address; the active tab goes by controller and the Mark Spot button by action; `app_aware_frame_tag` by user agent; analytics sends the address as it is, so the page shows up there under its own address. An example compares the whole page with the plain form, web and iPhone app: the same, apart from the marker, per-request tokens, canonical link and `og:url`.
- **Checks:** `bin/verify --fast` passed (4181 examples, 0 failures, 64 pending without Azurite; Vitest 325 passed); `bin/lint` and `bin/tests-accompany-code` passed; `bin/changed-lines-coverage --only ruby` 22 of 22 lines, 6 of 6 arms; the five touched spec files under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end`, `leap-day`: 400 examples, 0 failures each; `bin/risk-score`: `auto_merge`, no hard stop (now +5 for the route). `bin/e2e` journeys for the season page, the offline form, bite mode offline and spot patterns: 84 passed, desktop and phone (Chromium 1243 in place of 1260).
- `CI gate`: success on this head. PR body updated.
- Not run: a device or simulator. The iOS behaviour is proven against the served rules only.

## Review
Verdict: approve

Round 3 (after the risk scorer's gap 1 and the judge's ruling), 2027-01-01, `832dc738c8c8b35917099d5977527ffca57301f2..2024b4dc235b02169e399db0682879cbd7584b70`, base `becd75faf9e3623eaf127a1aae477fe7a149c8e4` (still the head of main). No blocking findings.

What was checked:
- The change is the judge's ruling and nothing more: both season buttons use `new_season_catch_path`, the route sets `from`, there is no year and no check in the action. `FROM_LINKS`, `from_link`, the hidden field and `create` are unchanged; `configurations_controller.rb`, `ios/`, `docs/feature_flags.yml` and the gate files are untouched.
- Route: `/logbook/catches/new` cannot meet `/logbook/:year` (four digits only), and `catches#new` still generates `/catches/new`.
- Sweeps: the sign-in, terms and action-exists checks are generated per route, so they pick the new address up by themselves. The location privacy and iPhone variant sweeps list it by hand. The ownership sweep has no rule for `catches#new`, as before: the form only builds the angler's own catch, and a `spot_id` of someone else's spot is ignored on both addresses.
- iOS: `/catches/new$` and `/new$` match the new address in the served rules and in the bundled copy. The example takes each button's real `href`, on the full page and a thin year. Not run on a device or simulator.
- Flag off: 200 with the plain form and no marker, whatever the query says.
- Canonical link and `og:url` name the new address without the query. Harmless, as the page is behind sign-in.
- Rate limits: none covers `GET /catches/new`, and no path rule in `rack_attack.rb` matches the new address, so nothing is bypassed. No JavaScript, Swift, log or Sentry code depends on the form's address.
- "links to the other year" leaves out that one exact address; any other `/logbook/` link still fails it, and the log button has its own examples. Not loosened. The QA example for a suspended angler got stricter.
- Red first: `ad6f077d` holds specs only and comes before `d278b909`. With `832dc738`'s route, view and controller in a throwaway copy, 8 of 208 request examples fail, the iOS one included. With the log button shown to a suspended angler, 2 fail.
- Run by the reviewer on this head: the catches, season review and admin request specs and all of `spec/routing`, 1436 examples, 0 failures; `bin/app-map --check` and RuboCop on the changed files pass; `bin/risk-score`: `auto_merge`, no hard stop. Playwright and system specs were not run here.
- `CI gate`: success on `2024b4dc`, Playwright, system specs, Upgrade path, Rollback safety and mutants included.

Review-only principles: 1 ok, 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 ok, 6 n/a, 7 ok, 8 ok (no backfill), 9 ok, 10 n/a (own page and admin counts only), 11 ok, 12 ok

Optional:
1. From round 1, still open: when `spot_patterns` or `season_review` is retired, `FROM_LINKS` in `app/controllers/catches_controller.rb` must be updated too, or the marker stops in production while specs stay green. Worth a line in the retirement card.
2. `public/robots.txt` lists the signed-in areas but not `/logbook`. True since S2F-240 and harmless (crawlers only get the sign-in page); outside this card.

For the releaser: main's `trip_emails` drop (S2F-074) is also newer than `deployed_schema_version` in `db/rollback_safety.yml`. The card says never to release two schema cards in one deploy or one watch, so confirm that drop is released and its watch is over before merging this. QA, Risk and Visual below are for `832dc738`, not this head.

History: round 1, 2026-12-31, `bd096826..f25d8c95`: approve, no blocking findings, two optional notes. Round 2, 2027-01-01, `becd75fa..832dc738` (after the catch-up): approve, no blocking findings; it missed that the iOS rules did not match the button's query string, which the risk scorer found.

## QA
Verdict: pass

Round 3 (the season buttons' new address), 2027-01-01, head `2024b4dc235b02169e399db0682879cbd7584b70`, 0 commits behind main. No findings against the card. Nothing was committed or pushed.

| # | Criterion | Result | Evidence |
| :-- | :-- | :-- | :-- |
| 1 | Opening is recorded, at most once an hour | pass | Named request and unit examples pass. By hand: full page and thin year each recorded, web and iPhone. |
| 2 | Catch from the button is marked; iPhone rules match | pass; not seen on a device or simulator | Named specs and the season journeys pass (desktop and phone). By hand below. Screenshots in `/mnt/project-files/season-review/`: `S2F-241-round3-web-form.png`, `-iphone-form.png`, `-iphone-refused.png`, `-iphone-flag-off.png`. |
| 3 | `/admin` panel | pass | Named specs and the admin journey pass. By hand, the three counts matched separate SQL at both readings (last: 10/4/2, shown with 20%). |
| 4 | Member refused `/admin` | pass | `e2e/pages.spec.ts` "admin pages are refused to a member" and the request examples pass. By hand: a member lands on the home page. |
| 5 | Migration adds one empty column | pass | `spec/migrations` and `spec/upgrade_path`: 177 examples, 0 failures; `bin/migration-guard` passes. Upgrade path and Rollback safety read as green in CI, not run here. |

**Criterion 2 by hand** (real browser in Los Angeles time; web at desktop size, and the iPhone app's user agent at 390 px, in Chromium; both gave the same result unless noted)
- Both buttons, full page (2026) and thin year (2027), open `/logbook/catches/new`. That address matches the modal and no-pull-to-refresh rules, in the served rules and in the copy bundled in the app.
- Refused save (no species): nothing logged; marker, spot and time kept. Corrected and saved: one catch, marked `season_review`. Editing it kept the marker.
- Back from the form, from a refused save and after a save, Forward, and Cancel: every step ended the same as the same walk through plain `/catches/new`. Back never logged a second catch. In the iPhone variant a save answers with the address on which the native shell closes the modal; only the redirect was seen, not the closing.
- `smart_catch_form`, `catch_local_time` and `offline_catch_queue` on: spot and bait filled in, zone `America/Los_Angeles` saved, and the season marker wins over the prefill marker. With all three off: still marked, no zone.
- `season_review` turned off while the page was open: the button answers 200 with the plain form and the catch gets no season marker. The same for a form opened before the flag went off. The season page itself is a 404. At the admins stage only an admin's form is marked.
- Signed out: sent to sign-in, no form shown; after signing in you land on the feed.
- No signal on Save: "Saved on this phone", sent once when the signal is back, without the marker (as the card accepts). Pressing the button without signal gives the browser's own error page, same as the plain address.
- `?from=` on the new address changes nothing. `/logbook/catches` and `/logbook/2026/catches/new` are 404.

**The iOS example fails on the old link:** yes. With `832dc738`'s season page in a throwaway copy, "both log buttons open as a modal without pull-to-refresh under the served iOS rules" fails on `/catches/new?from=season_review`, missing `context: modal` and `pull_to_refresh_enabled: false`. It also fails when only one of the two buttons has the old link, either one. Five other faults (plain link, route without `from`, flag not checked, marker lost on a refused save, modal rule that misses the new address) each failed at least one example.

**What ran**
- `bin/verify --fast`: passed (4181 examples, 0 failures, 64 pending without Azurite; Vitest 325 passed). It includes `bin/spec-for --no-system`; the two mapped browser spec files, run separately, pass: `spec/system/catches_spec.rb` 18 and `spec/system/native_app_variant_spec.rb` 6 examples. The sign-out failure noted in rounds 1 and 2 did not appear; cause still not found.
- The card's request, service, model, migration and sweep specs plus `catch_local_time_spec.rb` under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end`, `leap-day`: 741 examples, 0 failures each.
- `bin/e2e` on port 3043, season review, spot patterns, smart catch form, catch form offline and admin: 41 passed (Chromium 1243 in place of 1260).
- `bin/lint`, `bin/tests-accompany-code`: passed. `bin/mutation-test --subject app/models/catch.rb`: 10 of 10 killed.
- `CI gate`: success on this head.

**Extra tests:** none proposed; every fault above is caught by an example already on the branch.

**Notes, none blocking**
- After a catch is kept on the phone, the form stays open for the next fish but its marker is gone, so a second fish from that form is not marked either, even with signal. The offline form (S2F-203) does this on purpose, and it did so before this round. The panel can read slightly low.
- On the web, Cancel empties the form and leaves the bare "Log a Catch" page. Plain `/catches/new` does the same (outside this card).
- Still true from round 1: turning the flag off does not clear the panel, figures stay until they are 28 days old; admins count as anglers, so start the 4-week reading from the day members get the page; a catch without a species says "Please fix the highlighted fields below." but highlights nothing (outside this card).

History: round 1, 2027-01-01, `f25d8c95`: pass, no findings. Round 2, 2027-01-01, `832dc738` (after the catch-up): pass, no findings; it did not see that the iPhone rules missed the button's query string.

## Conflicts
Verdict: resolved

Round 1, 2027-01-01: merged `origin/main` (`becd75fa`), merge commit `5d4479672b7b1df3e0d85028e91da5481c23d557`, then QA's extra examples as `f51f0a06fcc31773ae06939b57411886564eef09` (new head, pushed).

**Conflicted file: `db/schema.rb` only** (the version line)
- main (S2F-074, PR 488): drops `trip_emails`, version 20261228100000.
- this card: adds `users.season_review_seen_at`, version 20261231100000.
- Combined: main's file, loaded into a recreated test database, with this card's migration run on top. `trip_emails` and its foreign key are gone, the column is there, version 20261231100000. The card's migration is still the newest.

Merged without conflict, both sides changed: `admin_metrics.rb`, `docs/app_map.yml`, `e2e/journeys.spec.ts`, `admin_spec.rb`, `admin_metrics_spec.rb`. `S2F-241-extra-specs.patch` applied unchanged.

**Checks on the new head**
- `bin/verify --fast`: passed (4173 examples, 0 failures, 64 pending; Vitest 325 passed)
- `spec/migrations` and `spec/upgrade_path`: 177 examples, 0 failures, rollback round trip included
- `bin/migration-guard` and `bin/lint`: passed
- `bin/e2e` journeys for season review, spot patterns, bite mode, zones and the admin dashboard: 72 passed, desktop and phone. Run on the machine's Chromium 1243, because Playwright 1.66.1 wants build 1260, which is not installed here. The first run failed for that reason alone.
- Not run here: system specs, `bin/ci-upgrade-path`, Rollback safety. CI runs them.

Catch-up: not clean
- old base `bd096826ba220119f6f39a6777201448964063c9`, old head `f25d8c954707866f33674b7043f0d68821fff8fa`, new main `becd75faf9e3623eaf127a1aae477fe7a149c8e4`, new head `f51f0a06fcc31773ae06939b57411886564eef09`
- merging the old head with the new main conflicts
- main changed `app/services/admin_metrics.rb`, `db/schema.rb`, `e2e/journeys.spec.ts`, `spec/requests/admin_spec.rb` and `spec/services/admin_metrics_spec.rb`, which the card's diff touches
- the card's diff differs after the catch-up in `app/services/admin_metrics.rb`, `db/schema.rb`, `docs/app_map.yml`, `e2e/journeys.spec.ts` and `spec/requests/season_review_marker_qa_spec.rb` (the last is the added QA file)

**For the orchestrator, not changed**
- `script/rollback_safety/migration_roundtrip.rb` asks that a column dropped by a newer migration's `down` be seeded and listed in `droppable_values`. `users.season_review_seen_at` now qualifies (`deployed_schema_version` is 20261228090000) and is not listed. Nothing fails; the comments there and in `rollback_roundtrip_spec.rb` ("the one newer migration") are out of date.

History: none (first round).

## Findings after the catch-up
1. `script/rollback_safety/migration_roundtrip.rb`: its own rule says a column that a newer migration's `down` drops is set in `seed` and listed in `droppable_values`. `users.season_review_seen_at` now qualifies. Follow the rule, update the expectations in `spec/migrations/rollback_roundtrip_spec.rb` (stricter, never looser) and correct the two comments that say "None today". Leave `db/rollback_safety.yml` alone.

## Visual
Verdict: pass

Round 1, 2027-01-01, head `832dc738c8c8b35917099d5977527ffca57301f2` against `origin/main` `becd75fa`, same scratch database, `season_review` on for everyone, comparison run twice with the same result. No breakage.

**Covered**, desktop (1280) and phone (Pixel 7, 412)
- The default list: `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, plus `/logbook/2027`. Light only, within the config's 1% pixel tolerance.
- In light and dark: `/admin`, `/logbook/2026` full (8 catches) and thin (1 catch), `/catches/new` plain and with `from=season_review`. The unmasked screenshots were also compared pixel by pixel.
- The Season review panel alone at 320, 360, 768 and 1280 px, light and dark, with a five-digit figure.

**Differences** (46 of 52 comparisons match; the other 6 are all `/admin`)
- **intended**: `/admin`, both viewports, both themes: the new panel between Personal bests and Bite reports (criterion 3, "`/admin` has a "Season review" panel for the last 28 days"). It pushes the rest down by 247 px on desktop and 383 px on the phone. With the panel taken out of the page, `/admin` is pixel-identical to main in all four combinations.
- **noise**: `/catches/new`: only the minutes in the "When?" field differ, and they differ between the two branch runs as well.
- `/logbook/2026`, full and thin: pixel-identical to main, both viewports, both themes.

**The panel itself:** same tiles, spacing (40 px above and below) and type as its neighbours; four tiles in a row on desktop, two by two on the phone, one column at 360 px and below; nothing clipped; readable in dark. "Anglers who logged from it" wraps to two lines on desktop and at 412 px, so that figure sits one line lower than the others in its row. The "Catches per angler who logged" tile in Personal bests does the same.

**Already on the page without this card, not findings:** `/admin` scrolls sideways at 768 px (app bar) and by 12 px at 320 px (a table), the same with the panel removed; the Trophy Case hint on `/catches/new` breaks into three narrow columns, same on main.

**Not checked:** map tiles and videos (blocked here, masked), the iOS variant, and the panel with the flag off (same markup, figures at zero). Chromium 1243 was used in place of 1260.

Screenshots, in `/mnt/project-files/season-review/`: `S2F-241-visual-admin-{desktop,mobile}-expected-actual-diff.png`, `S2F-241-visual-admin-{desktop,mobile}-diff.png`, `S2F-241-visual-panel-{desktop,mobile}-{light,dark}.png`, `S2F-241-visual-panel-360-large-figures-dark.png`, `S2F-241-visual-{desktop,mobile}-{season-full,season-thin,catch-plain,catch-from}-light.png`.

History: none (first round).

## Risk
Verdict: more_tests

2027-01-01, head `832dc738c8c8b35917099d5977527ffca57301f2`, base `becd75fa`. The script said `auto_merge` (exit 0, no gaps). Raised by the risk scorer for gap 1.

- Tier high, 45 structural points: +15 schema (the migration, `db/schema.rb`), +5 admin (`admin_metrics.rb`, the panel, the dashboard index), +25 size (24 files, 812 lines)
- Changed-line coverage 100.0% (22/22); the tier needs 95%
- Hard stops: none
- Local: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 7619 examples, 0 failures, 64 pending. System specs rest on CI
- `CI gate`: success on `832dc738` (RSpec system, Playwright, mutants, Upgrade path, Rollback safety included; no failed check run)

Gaps:
1. iOS: the season page's new link is not presented as the catch form. `app/views/season_reviews/show.html.erb:78` and `:99` now link to `/catches/new?from=season_review`. The modal rule is `'/catches/new$'` and the no-pull-to-refresh rule is `'/new$'` (`app/controllers/configurations_controller.rb:16` and `:29`; bundled copy `ios/Spot2fish/Spot2fish/Resources/path-configuration.json:5` and `:14`). Hotwire Native iOS at the pinned revision (`595dba37`, 1.2.2) has `matchQueryStrings = true` by default and matches path plus query; the app does not change it. So neither rule matches: in the app the form should be pushed instead of opened as a modal, with pull-to-refresh on, where a pull would discard what was typed. Before this card both buttons linked to plain `/catches/new`, which matched. Read from the library source, not run on a device or simulator.
   - Test to write: a request spec that takes the `href` of both season page buttons (full page and thin year), fetches `/configurations/ios_v1.json`, and asserts that path plus query matches a `context: modal` rule and a `pull_to_refresh_enabled: false` rule, applying the patterns as regexes. Expect it to fail: that is a product bug for the developer (server rules and the bundled JSON), not something a test can close.
   - The same applies on main today to the spot page's `new_catch_path(spot_id:, from: 'spot_patterns')` (`app/views/spots/_patterns.html.erb:36`). Cover it in the same spec and fix.

For the releaser (not a gap): `deployed_schema_version` is 20261228090000, so confirm S2F-074's `trip_emails` drop is released and its watch is over before this schema card merges.

History: none (first round).

## Migrations
Verdict: pass

2027-01-01, head `832dc738c8c8b35917099d5977527ffca57301f2`, base `origin/main` `becd75fa`. One migration: `db/migrate/20261231100000_add_season_review_seen_at_to_users.rb`.

Script: `bin/migration-guard --base origin/main`: "Migration guard: pass (1 migration(s))", exit 0.

Own findings: none. Adds one nullable `users.season_review_seen_at` with no default, index or backfill. Uses `disable_ddl_transaction!`, `with_lock_retries`, `if_not_exists` / `if_exists`, and has a matching `down`. Its version is newer than main's newest (20261228100000).

Round trip (scratch DB `spot2fish_guard_s2f_241`, dropped afterwards):
| Step | Result |
| :-- | :-- |
| load main's schema, `db:migrate` | pass |
| `db/schema.rb` matches the committed one | pass, no diff |
| `db:rollback STEP=1`, dump, compare with main's schema | pass, empty diff |
| migrate again, schema diff | pass, no diff |
| extra: column present but version not recorded (half-done release), migrate | pass |
| extra: another session holding a lock on `users` for 14 s, migrate | pass after retries (12 s) |

Production code on the new schema (old checkout with this branch's `db/schema.rb`; all specs except system, migrations and upgrade_path):
- `becd75fa`: 7404 examples, 0 failures, 64 pending.
- `589b1e78`: 7375 examples, 0 failures, 64 pending.
- A first `becd75fa` run was stopped by my shell's time limit and was rerun in full; only the full run is counted.
- `prepared_statements` is on. A repeated `User.find_by` outside a transaction, with the column added underneath it, succeeded. The inside-a-transaction case was not tested (a running dyno can raise `PreparedStatementCacheExpired` once there, as with any added column).

Note for the releaser, not a finding: `db/rollback_safety.yml` still names `3155ec72`, older than either production candidate, so the green `Rollback safety` run on this head booted that release. The suite runs above cover `589b1e78` and `becd75fa`, but do not replace that workflow's production-mode boot.

## Privacy
Verdict: pass (privacy-auditor, 832dc738 vs becd75fa, static read). No findings (0 high, 0 medium, 0 low): only the signed-in angler's own row is written, `from` is matched against a fixed list, /admin shows counts only.
