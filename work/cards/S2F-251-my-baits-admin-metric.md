---
id: S2F-251
title: Admins see how many anglers opened "Your baits" and how many catches were logged from it
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-113
branch: card/S2F-251-my-baits-admin-metric
depends_on: [S2F-241, S2F-250]   # S2F-241 (PR 512) brings FROM_LINKS and link_counts and holds the schema slot; S2F-250 brings the page and the flag
touches_schema: true    # one additive nullable column: users.my_baits_seen_at; waits for a free schema slot
ios: false
flag: my_baits
hard_stop: []           # no docs/feature_flags.yml edit; counts only
overlaps: [S2F-074, S2F-231, S2F-241, S2F-250]   # db/schema.rb, verify_data.rb, catch.rb, catches_controller.rb, admin_metrics.rb, admin dashboard index, app_map, journeys
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 523
---

## Why
The judge picked I-113 on the condition that its number exists before `my_baits` goes past
admins: how many anglers opened the page, and how many catches were logged from its link
(work/decisions.md, 2027-01-01). Nothing records either, so nobody could tell whether the page is
worth keeping.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When an angler opens `/logbook/baits`, that is recorded for them, at most once an hour. The full page and the page without baits both count. A 404 with the flag off records nothing. The angler's `updated_at` does not change and the page looks the same.
   Verify: integration: `spec/requests/my_baits_spec.rb` "records the angler as having opened it", "records the page without baits too", "does not record again within the hour", "records nothing with my_baits off" · unit: `spec/services/my_baits_spec.rb` "mark_shown! leaves updated_at alone and runs one UPDATE"
2. A catch saved after pressing "Log a catch" on the baits page is marked as logged from it, also when the first save failed and was corrected. With the flag off it is not marked. The spot page's and the season page's links keep their own markers.
   Verify: e2e: `e2e/journeys.spec.ts` "my baits: no bait yet, says where to add one" (extended: presses the button, the form carries `from=my_baits`, saves) · integration: `spec/requests/catches_spec.rb` "marks a catch logged from the baits page", "keeps the baits marker through a failed save", "ignores from=my_baits with my_baits off" (existing `spot_patterns` and `season_review` examples unchanged) · unit: `spec/models/catch_spec.rb` "accepts my_baits as logged_via"
3. `/admin` has a "My baits" panel for the last 28 days: anglers who opened the page, catches logged from its link, anglers who logged one, and that last number as a whole percent of those who opened it (0 when nobody did). Test and house accounts are left out. It shows at every flag stage and holds counts only.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading) · integration: `spec/requests/admin_spec.rb` "dashboard shows the my baits panel", "my baits panel shows zeros with my_baits off", "my baits panel shows counts only" · unit: `spec/services/admin_metrics_spec.rb` "my_baits_stats counts openers and link catches over 28 days, excluding test and house accounts", "my_baits_stats with nobody opening it reports 0%", "my_baits_stats uses at most 2 queries"
4. A member is still refused `/admin`.
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` (existing non-admin redirect)
5. The migration only adds an empty column, existing rows stay NULL, and the release production runs works on the new schema.
   Verify: `bin/migration-guard`, the `Upgrade path` and `Rollback safety` workflows · unit: `spec/migrations/add_my_baits_seen_at_to_users_spec.rb` "adds only a nullable my_baits_seen_at and leaves existing rows NULL" · `spec/upgrade_path/verify_data_spec.rb`

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- **Order:** start once S2F-250 and S2F-241 are merged and no schema card is in flight. Never release this and another schema card in one deploy or one watch. S2F-074 is parked at `needs_scott` and does not hold the slot (judge, 2026-12-28).
- **Migration:** `add_my_baits_seen_at_to_users`, modelled on S2F-241's `20261231100000_add_season_review_seen_at_to_users.rb` (`DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, `with_lock_retries`, `if_not_exists`, matching `down`). Nullable datetime, no default, index or backfill. Give it a version newer than the newest on `main` when you start. Add `'my_baits_seen_at' => nil` to `users` in `NEW_COLUMNS` in `script/upgrade_path/verify_data.rb`; change nothing else there.
- **Recording:** `MyBaits.mark_shown!(user, now: Time.current)`, the same shape as `SeasonReview.mark_shown!`: skip when the stored time is under 1 hour old, else `update_column`. Called only from `MyBaitsController#show`, after the flag check. Only the latest opening is stored, which is enough for the count.
- **The link:** both log buttons on the baits page become `new_catch_path(from: 'my_baits')`.
- **Marker:** add `my_baits` to `CatchesController::FROM_LINKS` and to `Catch::LOGGED_VIA`, and update the comments above both. Nothing else in the controller changes: the list already gates each link by the flag of the same name. There is no database constraint on `logged_via`.
- **`AdminMetrics#my_baits_stats`** returns `{ opened_anglers:, link_catches:, link_anglers:, link_pct: }` over `AnglerActivity.anglers`, in at most 2 aggregate queries, with S2F-241's `link_counts`. Count by the catch's `created_at`, never `caught_at`. Cap nothing. `season_review_stats` and `spot_patterns_stats` keep their figures.
- **28 days:** the same window as the season review panel, so the two can be compared.
- **Panel:** `app/views/admin/dashboard/_my_baits.html.erb`, same markup as `_season_review.html.erb`, id `my-baits`, title "My baits", rendered straight after `season_review`. Hint: "Anglers who opened Your baits, and catches logged from its Log a catch button, in the last 28 days. A catch kept on the phone without signal is not marked. Excludes test and house accounts." No new SCSS.
- **Do not edit `docs/feature_flags.yml`:** S2F-250's entry already names this panel, and editing an existing entry is a `gate_integrity` stop.
- Judge: order, replacing the S2F-074 sentence above: PR 488 (S2F-074) now releases first, then S2F-241, then this card (orchestrator, 2027-01-01). Do not start while either is unmerged, and check for other schema cards then.
- Judge: the order example in `spec/requests/admin_spec.rb` from PR 512 expects bite reports right after season review. Change it to season review, my baits, bite reports, each still checked as the exact next panel.
- Judge: say in the `docs/app_map.yml` note that retiring `my_baits` must also change `FROM_LINKS`, or the marker silently stops (same as `season_review`).

## Out of scope
- Carrying the marker through the offline queue: a catch that waited on the phone is saved without it. Accepted for a rough admin number.
- How many anglers fill in a bait, charts, or a week-by-week table.
- Any change to what members see, or to the flag's stage.

## Notes for the developer
- `spec/requests/admin_spec.rb` checks the order of neighbouring panels; extend it without weakening it.
- If PR 512 changed `FROM_LINKS`, `link_counts` or the panel in review, follow what is on `main`.
- Catches marked `my_baits` stay form catches in every other panel (those exclude only `bite_mode`), as `season_review` ones do.
- Rollback: the previous release does not know `my_baits` as a `logged_via` value, so editing such a catch there would be refused by the inclusion check. Same as when `season_review` was added; turning the flag off stops new ones.
- Freeze time in every Ruby example, with the 28-day edge covered on both sides.
- `docs/app_map.yml`: the migration and its spec go to `catches`; the panel goes into the `admin` notes; add `my_baits` to the `catches` notes on `FROM_LINKS` and `logged_via`.
- Invariants: N+1 (at most 2 queries on `/admin`, one `UPDATE` per hour per angler), counts only on `/admin`, `catch_params` never permits `logged_via`, `ensure_eula!` unchanged. No bait text, coordinates or spot names on the panel.
- Rollout rule: `my_baits` goes no wider than admins until this card is released.

## Log
- 2027-01-01 refiner: created
- 2027-01-01 judge: approve (gate 1 round 1): 5 observable criteria with Verify paths, one additive nullable column, counts only, no registry edit. Starts once S2F-250 and S2F-241 are merged and the schema slot is free; see the `Judge:` lines

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/523 (head db5886ade0cb395aa26f1a9ed0e64111f56acc59, from origin/main 9bdea374)

Quick checks, 2027-01-02, all passed: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code`, `bin/app-map --check`, `bin/migration-guard` (pass, 1 migration), `bin/changed-lines-coverage --only ruby` (16 of 16 lines, 4 of 4 branches), `bin/mutation-test --subject app/models/catch.rb` (10 of 10 killed), the added specs under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
`bin/e2e`: journeys "my baits", "season review" and "admin: dashboard" 12 passed (desktop and mobile); pages "admin pages are refused to a member" passed.
`CI gate`: still running at hand-off. Already green on this head: system specs, "Old release on the new schema" (Rollback safety), "Deployed schema migrates to this commit" (Upgrade path), RuboCop, lint, Brakeman. Still running: RSpec (non-system), Playwright e2e, the mutation shards.

**The link: which way and why.** The button opens `/logbook/baits/catches/new` (`new_baits_catch_path`), not `new_catch_path(from: 'my_baits')`. On main S2F-241's season button opens `/logbook/catches/new`, whose route sets `from`, because the iOS path rules (`'/catches/new$'`) match path plus query, so `?from=` would lose the modal. The card says to follow main. The new path ends in `/catches/new`, so the rules served today and those bundled in the app match it; no change in `ios/`. `/catches/new?from=my_baits` still marks too, as for the other links.
The page has one log button on main, shown with and without baits, where the card says both.

Red first (commit 1, before any code):
- `bin/rspec spec/requests/my_baits_spec.rb`, "records the angler as having opened it", "records the page without baits too", "does not record again within the hour", "records nothing with my_baits off": `undefined method 'my_baits_seen_at' for an instance of User`
- `bin/rspec spec/services/my_baits_spec.rb`, "mark_shown! ... one UPDATE": `undefined method 'mark_shown!' for class MyBaits`
- `bin/rspec spec/models/catch_spec.rb`, "accepts my_baits as logged_via": `expected #<Catch ...>` to be valid
- `bin/rspec spec/requests/admin_spec.rb`, "my baits panel shows zeros with my_baits off": `undefined method 'css' for nil`; "counts a member who opened the page and logged a catch from it": no `input[name="from"]` (`undefined method '[]' for nil`); "dashboard shows the my baits panel" and "my baits panel shows counts only": `MissingAttributeError` on `my_baits_seen_at`; panel order: `expected: 13 got: nil`
- `bin/rspec spec/services/admin_metrics_spec.rb`, `#my_baits_stats`: `MissingAttributeError` on `my_baits_seen_at`
- `bin/rspec spec/upgrade_path/verify_data_spec.rb`: `users: unexpected new column(s) my_baits_seen_at`
- `bin/rspec spec/migrations/add_my_baits_seen_at_to_users_spec.rb`: `cannot load such file -- .../20270102100000_add_my_baits_seen_at_to_users.rb`
- `bin/rspec spec/routing/location_privacy_sweep_spec.rb`: `undefined local variable or method 'new_baits_catch_path'`
- `bin/e2e e2e/journeys.spec.ts -g "my baits|admin: dashboard"`: URL pattern `/logbook/baits/catches/new` received `/catches/new`; "My baits" heading `element(s) not found`

Files: migration 20270102100000 and `db/schema.rb`, `my_baits.rb`, `my_baits_controller.rb`, `my_baits/show.html.erb`, `catches_controller.rb`, `catch.rb`, `admin_metrics.rb`, `admin/dashboard/_my_baits.html.erb` and `index.html.erb`, `routes.rb`, `verify_data.rb`, `migration_roundtrip.rb`, `docs/app_map.yml`, specs.

For the reviewer:
- `season_review_stats` and `my_baits_stats` share a private `logbook_page_stats` instead of a copy, and the window constant is now `LOGBOOK_PAGE_WINDOW`. The `season_review_stats` examples are untouched and pass.
- `script/rollback_safety/migration_roundtrip.rb` and its spec also list the new column (not named in the card): that spec pins what `down` destroys.
- `log_links` in `spec/requests/my_baits_spec.rb` now matches any link to a `/catches/new` address, so the suspended-angler example still catches every log button.
