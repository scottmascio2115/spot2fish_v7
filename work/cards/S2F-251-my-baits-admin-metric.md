---
id: S2F-251
title: Admins see how many anglers opened "Your baits" and how many catches were logged from it
status: in_checks        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: auto_merge/high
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

## Review
Verdict: approve

Round 1, 2027-01-02, `9bdea3742a97a9e46a33ae3a9486cb1b3fa6a61d..db5886ade0cb395aa26f1a9ed0e64111f56acc59`. No blocking findings.

CI: `CI gate` was still running when this was written (Playwright e2e and RSpec non-system unfinished; nothing red). This verdict covers the code only: the gate must be green on `db5886ad` before merge.

The two questions put to this review:
- **Route `/logbook/baits/catches/new` instead of `?from=my_baits`: accepted.** The card's notes say to follow `main` where PR 512 changed the link, and `main` has exactly this pattern (`new_season_catch`). The reason holds: the served and the bundled iOS rules both end in `/catches/new$` and match path plus query, so the card's link would not open as a modal. It is the same `catches#new` behind the same sign-in and terms checks, reads no id, and is the plain form with the flag off. The route's `from` wins over the query. Both route sweeps (location privacy, native variant) include it, and a spec checks the button against the served rules.
- **`script/rollback_safety/migration_roundtrip.rb`: weakens nothing.** It lists the new column in the three places `season_review_seen_at` already was: a seeded value, `droppable_values`, and the columns that must be gone after `down`. The inline array became the constant `ADDED_COLUMNS`; the old entry is still in it. No comparison, abort or row count changed, and the spec's expectations grew from one column to two, still exact. The script's own comment on `seed` asks for this edit, so the card should have named it. `db/rollback_safety.yml` and the workflow are untouched.

What was checked:
- Run by the reviewer on the head: the specs for every criterion, the round trip, all of `spec/routing` and `hotwire_native_spec`: 1703 examples, 0 failures. `bin/app-map --check` and `bin/migration-guard` pass. Playwright was read, not run.
- Recording: after the flag check, one `update_column`, one-hour edge covered on both sides; nothing recorded on a 404, signed out or before the terms.
- `logbook_page_stats` is the old `season_review_stats` body with the marker and column as arguments, both from literals. Same window, scope and two queries; the season examples are unchanged.
- Edited existing specs, none loosened: panel order still checks each exact next panel; `log_links` matches more links than before; the `LOGGED_VIA` list and `verify_data_spec` gain the value and the column.
- Migration: nullable, no default, lock retries, reversible; `schema.rb` changes only the version and the column.
- Red first: `5118204b` holds tests only, before `34fd2942`.

Review-only principles: 1 ok, 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 ok (failed save re-renders as before), 6 n/a, 7 ok, 8 ok (no backfill), 9 ok, 10 n/a (own page and admin counts only), 11 ok (existing panel markup, journeys run on desktop and mobile), 12 ok (the PR text's only name is the thread attribution header)

Optional:
1. `script/rollback_safety/migration_roundtrip.rb:58`: "One of the two" means the two users, but now sits above two columns. "One of the two users" would be clearer.

## QA
Round 1, 2027-01-02, head `db5886ad`. No tests added, nothing pushed: every criterion already had a named example that would fail if the behaviour broke (judged by reading, not by running mutants).

By hand: the app in development on the branch's schema, seeded QA fixtures, `FEATURE_MY_BAITS=on`, Chromium at 1280 px and as a Pixel 7; a second server with the flag off. Servers stopped, scratch database dropped.

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass | The four named request examples and the `mark_shown!` unit example. By hand: QA Angler opening the page took "Anglers who opened it" from 0 to 1, and reopening it did not add another; flag off gave a 404 and the column stayed NULL. One-hour edge covered on both sides in `my_baits_spec.rb`. |
| 2 | pass | The named request and unit examples; journey "my baits" in CI's Playwright run. By hand: button opens `/logbook/baits/catches/new`, form carries `from=my_baits`; saved directly (desktop) and after a 422 for an empty date (phone and desktop), all three rows `logged_via = my_baits`. The browser blocks an empty date itself, so the script lifted that check to reach the server's refusal. Flag off: no marker in the form at either address. |
| 3 | pass | The named panel and metrics examples (28-day edge on both sides, accounts excluded, 2 queries); admin journey in CI. By hand as QA Admin: 0/0/0/0%, then 1/0/0/0% after an opening, 1/1/1/100% after a catch, 2/2/2/100% (read on the phone), 2/3/2/100%. No sideways scroll on either width; panel also shows with the flag off. Screenshot: `/mnt/project-files/my-baits/admin-panel.png`. |
| 4 | pass | By hand: QA Angler (desktop) and QA Friend (phone) are sent from `/admin` to `/`, no panel; signed out goes to sign-in, as do both baits addresses. Existing request example; `e2e/pages.spec.ts` in CI. |
| 5 | pass | Migration and `verify_data` specs, `bin/migration-guard`; CI "Deployed schema migrates to this commit" and "Old release on the new schema" green. |

Ran: the nine spec files for the criteria at the normal clock and with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day (537 examples, 0 failures each); `bin/verify --fast` passed; `bin/spec-for` over the card's files: 4291 examples, 0 failures, 64 pending (all need Azurite, which is not running here; CI's Azurite jobs are green). `CI gate` is green on `db5886ad`, with Tests accompany code, RSpec (changed-lines coverage) and the mutation shards. Playwright was not rerun locally. The full `bin/verify` was not run.

Notes, not blocking:
- "Openers who logged" can pass 100%, as the card decided (nothing capped): someone can log from the link without an opening in the window.
- Not from this card: on a phone the "Trophy Case" hint on the catch form breaks into three narrow columns. The form is unchanged here; worth an idea.

Verdict: pass

## Risk
Verdict: auto_merge

Round 1, 2027-01-02, head `db5886ad`, base `origin/main` `9bdea374`. `bin/risk-score` exit 0 (`tmp/risk-S2F-251.json` in the worktree).

- Tier: high, 50 structural points: schema 15 (migration 20270102100000, `db/schema.rb`), routes 5 (`config/routes.rb`), admin 5 (`admin_metrics.rb`, dashboard `_my_baits` and `index`), size 25 (696 lines, 26 files).
- Changed-line coverage: 100% (16/16); the tier needs 95%.
- Gaps: none.
- Hard stops: none.
- Specs: local `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 7724 examples, 0 failures, 64 pending. System specs rest on CI's "RSpec (system)", green on this head.
- CI: `CI gate` success on `db5886ad`; no failed check.
- Raise check: nothing raised. The new address `/logbook/baits/catches/new` is the signed-in `catches#new` form and is in the location privacy and native variant sweeps. The admin panel shows counts only. The edits to `script/rollback_safety/migration_roundtrip.rb` and `script/upgrade_path/verify_data.rb` only list the new column; neither path is in `gate_integrity`.

## Migrations
Verdict: pass

2027-01-02, head `db5886ad`, against origin/main `9bdea374`. One migration, `db/migrate/20270102100000_add_my_baits_seen_at_to_users.rb`.

Script: `bin/migration-guard --base origin/main` exit 0, "pass (1 migration(s))", no findings.

Read by hand: one nullable `users.my_baits_seen_at` datetime, no default, index or backfill; `with_lock_retries`, `disable_ddl_transaction!`, `if_not_exists` / `if_exists`. Its version is newer than main's newest (`20261231100000`). The code on main works on the new schema (expand only; judged by reading). `verify_data.rb` gains only the new column.

Findings (1, not blocking):
1. `db/rollback_safety.yml:12-13`: the baseline is still `3155ec72` / `20261228090000`, while `bin/release-watch current` shows production on `9bdea374` (schema `20261231100000`). So the green "Old release on the new schema" check booted an older release than the one a rollback would return to. Not unsafe here (an extra nullable column does not affect `9bdea374`). Safe pattern: move both values to the live release, as the file's own comment says, and `DEPLOYED_SHA` in `bin/ci-upgrade-path` with it (not checked).

Round trip (scratch database `spot2fish_guard_s2f_251`, base = main's `schema.rb`):

| Step | Result |
| --- | --- |
| drop, create, load main's schema | pass |
| `db:migrate` | pass |
| committed `schema.rb` matches | pass (no diff) |
| `db:rollback STEP=1` | pass |
| rolled-back dump against main's (version line aside) | pass (empty diff) |
| `db:migrate` again, `schema.rb` clean | pass |
| extra: version row deleted, migrate again with the column present | pass (no-op, no diff) |

Also: the migration, rollback round-trip and `verify_data` specs, 44 examples, 0 failures (`spot2fish_guard_s2f_251_spec`). Both scratch databases and the worktree are removed.

## Visual
Round 1, 2027-01-02, head `db5886ad` against main `9bdea374`. Own worktree, scratch database and port 3061, all removed.

Covered: `/admin` and `/logbook/baits` (QA Angler with two baits, QA Friend with none), at 1280 px and as a Pixel 7 (412 px), light; the new panel also in dark at both widths. `FEATURE_MY_BAITS=on`. Only these pages, as asked: the default page list was not run. Compared with zero pixels of tolerance; main against itself was identical, and the two branch runs gave the same result. Map tiles are blocked here and charts are masked, so neither was compared.

| Page | Difference | Class |
| --- | --- | --- |
| `/logbook/baits`, with baits and without, both widths | none, pixel identical (criterion 1, "the page looks the same") | none |
| `/admin`, both widths | the new "My baits" panel between Season review and Bite reports; the page is 246 px longer on desktop, 383 px on the phone | intended: criterion 3, "`/admin` has a \"My baits\" panel for the last 28 days" |
| `/admin` with the new panel hidden, both widths | none, pixel identical: everything below the panel only moved down | none |

The panel, looked at with zeros and with filled-in numbers (23 / 21 / 7 / 30%): its tiles have the same positions and sizes as Season review's (four in a row on desktop, two by two on the phone), no clipped text, no sideways scroll, and a text contrast of at least 5.9:1 in light and 8.9:1 in dark. On both baits pages "Log a catch" keeps its filled button style and opens the catch form.

Not from this card, not blocking: on a phone "Anglers who logged from it" wraps with "it" alone on the second line, as in Season review. The "Trophy Case" hint on the catch form breaks into three columns, on desktop too (QA noted it on the phone); the form is unchanged here.

Screenshots: `/home/user/spot2fish_v7/tmp/visual/S2F-251/` (`desktop-` and `mobile-` `panel-light.png`, `panel-dark.png`, `baits-qa-angler.png`, `baits-qa-friend.png`, `form-qa-angler.png`, `form-qa-friend.png`; expected, actual and diff for `/admin` under `results/`).

Verdict: pass

## Privacy
Verdict: pass, 0 findings (0/0/0). privacy-auditor, range 9bdea374..db5886ad, read only, no specs run.
- New route `/logbook/baits/catches/new`: the existing `catches#new`, same sign-in and terms; `spot_id` still looked up only among the angler's own spots; `from` comes only from the `FROM_LINKS` list with its flag on; `catch_params` does not permit `logged_via`.
- `users.my_baits_seen_at`: written only for the signed-in angler, after the flag check; read only by the throttle and the admin count.
- Admin panel: counts only, no names, emails, spots, coordinates or bait text.

## Conflicts
Verdict: resolved

Round 1, 2027-01-02: merged main `50152003` into `db5886ad`; git merged everything, no conflicts and no hand edits. New head `44ef642b0bb37d62241841066d4244d89e3d3cb4`, pushed without force.

Files changed on both sides, each diff read against both parents:
- `docs/app_map.yml`: main added the Mark Spot bite mode files and notes (PR 525) and the feature-video notes (PR 524); this card added its route, migration, spec and the `catches` and `admin` notes. All entries from both sides are there.
- `e2e/journeys.spec.ts`: main added the "mark spot" journey; this card extended "admin: dashboard" and "my baits". Separate tests, all kept.

Quick checks on the new head: test DB migrated, `db/schema.rb` unchanged; `bin/migration-guard` and `bin/app-map --check` pass; the card's specs, `spec/routing` and main's `mark_spot_bite_mode` specs 1692 examples, 0 failures; `bin/lint` passes; `bin/verify --fast` passes (4283 examples, 0 failures, 64 pending; its first run was cut off by a 590 s limit set by the resolver, so it was rerun in full); `bin/e2e` journeys "my baits", "season review" and "admin: dashboard" 12 passed (desktop and mobile). Main's new "mark spot" journey was not run here.

Catch-up: not clean
- old base `9bdea3742a97a9e46a33ae3a9486cb1b3fa6a61d`, old head `db5886ade0cb395aa26f1a9ed0e64111f56acc59`, new main `5015200382bb76c09a2ad1ad8dd81fb38396ec19`, new head `44ef642b0bb37d62241841066d4244d89e3d3cb4`
- main changed e2e/journeys.spec.ts, which the card's diff touches
- the card's diff of e2e/journeys.spec.ts differs after the catch-up
- (registry docs/app_map.yml changed on both sides: allowed)

For information: the `e2e/journeys.spec.ts` difference is only the line numbers in the three `@@` headers, shifted by main's 31 new lines; the added and removed lines are identical.
