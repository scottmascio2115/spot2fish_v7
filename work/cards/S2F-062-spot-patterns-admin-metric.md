---
id: S2F-062
title: Admins see how many anglers were shown "What works here" and how many catches came from its link
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 1, conflicts: 0, refine: 0 }
risk: auto_merge/high
pr: 318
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
History: round 1 (head 6411aea): more_tests/high, 1 gap (spots_spec request example), CI gate green.

Verdict: red
Head: edfc2f78e4c24731e3fd15d54129dbc0819113f4 (PR 318). Tier: high (65 structural points: spot_privacy +20, schema +15, admin +5, size +25; 24 files, 1001 lines). Script verdict alone: auto_merge (exit 0).
Changed-line coverage: 100.0% (25/25), tier needs 95%. Full suite `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud, no Chrome): 4826 examples, 0 failures, 63 pending; overall line 97.57%, branch 89.49%. Round 1 gap closed (spots_spec now covers `show`).
CI gate on edfc2f7: completed/failure. Failed workflow: CI, check "Playwright e2e": `e2e/journeys.spec.ts:796` [journeys-mobile] "skipper: a stubbed answer arrives in the chat, then the daily cap refuses the next prompt" (2.0m, "locator.click: Test ended"). All other checks success (RSpec, RSpec (system), mutants 3/4 and 4/4, rollback safety, upgrade path, runtime smoke). The failing journey is the Skipper chat, not touched by this PR (looks like a timeout flake), but a failed check makes the verdict red; re-run the CI workflow and re-score.
Hard stops: none.
Gaps: none from the script; sanity check found no raise.

## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
### 2026-12-16 finding: CI gate red on edfc2f7 (check "Playwright e2e")
Not caused by this PR. Nothing pushed, CI not re-run; head stays edfc2f78e4c24731e3fd15d54129dbc0819113f4 and `CI gate` on it stays red until the next push or a fix to the shared helper lands on main.

Evidence (CI run 49789996281, job 153394819536 log, fetched with `gh api .../actions/jobs/<id>/logs`; the playwright-report artifact could not be downloaded from this session because its storage host is blocked):
- Only failure: `[journeys-mobile] e2e/journeys.spec.ts:796` timed out after 2.0m. Call log: `waiting for locator('.app-menu a[href="/ai/fishing_guide"]')` at `e2e/support/journey.ts:230` (`navigate`), called from journeys.spec.ts:803, the journey's first step after `signedInPage`. The same test passed on `[journeys-desktop]` in the same run (8.6s); 176 others passed.
- `/menu` (`app/views/menu/show.html.erb`) has no Skipper link: on a phone Skipper lives only in the bottom bar (`shared/_bottom_nav.html.erb`). So the hang means `navigate` took its "More page" branch, which it does only when `await page.locator('.m3-bottom-nav a[href="/ai/fishing_guide"]').count()` returned 0. `count()` is a snapshot and does not wait.
- Why it could be 0: `signIn` ends with `expect(page).toHaveURL(/\/feed$/)`. The sign-in form is `data-turbo: false` (`home/_login_form.html.erb`), so it is a full document load, and Playwright's URL changes when the /feed navigation commits, before the body has been parsed down to the bottom bar (rendered at the end of `<body>`, only when signed in). `fontsReady` does not close the window: before the new document has parsed its stylesheet, `document.fonts.check('24px "Material Symbols Outlined"')` returns true (no matching face declared yet) and `status` is `loaded`. Then `count()` sees no bottom bar, the next click on "More" auto-waits until the page has rendered, opens `/menu`, and the wait for a Skipper link there can never succeed. That fits the log exactly (the "More" click succeeded; only the app-menu wait hung).
- This PR does not touch any of that: edfc2f7 changes only `spec/requests/spots_spec.rb`. The branch's diff against main does not touch `e2e/support/journey.ts`, the feed, sign-in, the layout, the bottom bar, `/menu` or `AiController`. In `e2e/journeys.spec.ts` the only changes are the spot-patterns URL regexes. The Skipper journey never opens a spot page or the catch form, so the hourly UPDATE in `SpotsController#show` and the hidden `from` field cannot reach it. It seeds its own `asker` through the backdoor, so state from an earlier test in the worker cannot remove a link from the bottom bar either.
- The same journey passed on 6411aea (whose app code is the same as edfc2f7). In the last 10 failed CI runs (S2F-060, S2F-023, S2F-030, S2F-004 and others) this signature never appears, which fits a rare timing window rather than something that breaks every run.
- Where the race can hit: `navigate` to a bottom-bar href on a phone, right after `signIn`. In `e2e/` that is journeys.spec.ts:803 (Skipper) and :318 (`/spots`, which `/menu` does not list either). Either can hang the same way when /feed paints slowly.
- Not fixed here: the fix belongs to the shared e2e helper, outside this card (`navigate` should wait for the page to finish loading, for example `await page.waitForLoadState('load')`, or `expect(page.locator('.m3-bottom-nav')).toBeVisible()`, before choosing the bottom bar or More). That tightens the wait and does not loosen any assertion. Proposed as a health idea for the orchestrator. There is no open health idea for it in `work/ideas.md` (I-013 is the sign-up release journey, a different signature).

- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/318 (branch `card/S2F-062-spot-patterns-admin-metric`, from origin/main cba8cdd)
- Quick checks (2026-12-16, all pass): `bin/verify --fast`, `bin/lint` (erb_lint, ESLint, tsc, migration guard), `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby` (25/25 lines, 10/10 branch arms), `bin/mutation-test --subject app/models/catch.rb` (10/10 killed), `bin/migration-guard` (pass), full `bin/rubocop` (no offenses), `spec/agent_loop/flag_registry_spec.rb` + `spec/routing` green, `bin/rails db:rollback` + `db:migrate` reversible. No `app/javascript/` change.
- SPEC_CLOCK: all touched spec files (244 examples) green under utc-midnight, month-end, year-end, leap-day.
- CI gate on head a63d79a: green (2026-12-16; Playwright e2e, RSpec, Old release on the new schema, Deployed schema migrates to this commit, mutants all success).
- Red first (commit 6cd4fe0, before any code):
  - `bin/rspec spec/services/spot_patterns_spec.rb` "mark_shown! writes seen_at ... without touching updated_at": `NoMethodError: undefined method 'spot_patterns_seen_at' for an instance of User`
  - same file `.visible_to?` example: `undefined method 'visible_to?' for class SpotPatterns`; "writes nothing for a non-owner ..." / "writes with a single UPDATE ...": `undefined method 'mark_shown!' for class SpotPatterns`
  - `bin/rspec spec/requests/spot_patterns_spec.rb` "records an owner as shown when the panel renders", "records the empty state as shown too", "never records a non-owner ...", "records nothing when spot_patterns is off", "records nothing for a signed-out visitor ...": `undefined method 'spot_patterns_seen_at' for an instance of User`; "shows the empty state with the log-a-catch link ..." (link href now carries from=spot_patterns): `expected nil.present? to be truthy`
  - `bin/rspec spec/requests/catches_spec.rb` "marks a catch from the spot patterns link as logged via spot_patterns" and "a logged_via inside catch[...] is still ignored next to from": `expected: "spot_patterns" got: nil`; "keeps the marker through a failed save" and "new carries from=spot_patterns in a hidden field": `expected: ["spot_patterns"] got: []`; "marks it whatever spot is finally chosen": `got: [[19, nil], [nil, nil]]`
  - `bin/rspec spec/models/catch_spec.rb` "accepts bite_mode, spot_patterns and nil ...": `expected: ["bite_mode", "spot_patterns"] got: ["bite_mode"]`
  - `bin/rspec spec/services/admin_metrics_spec.rb` spot_patterns_stats examples: `undefined method 'spot_patterns_stats' for an instance of AdminMetrics` (or the missing column)
  - `bin/rspec spec/requests/admin_spec.rb` "dashboard shows the what works here panel", "... shows counts only", "... shows zeros with spot_patterns off": `undefined method 'css' for nil` (no #spot-patterns section) / missing column
  - `bin/rspec spec/migrations/add_spot_patterns_seen_at_to_users_spec.rb`: `LoadError: cannot load such file -- db/migrate/20261216100000_add_spot_patterns_seen_at_to_users.rb`
  - `bin/rspec spec/upgrade_path/verify_data_spec.rb` "passes when exactly the documented rows are gone ...": failures included `users: unexpected new column(s) spot_patterns_seen_at; add them to NEW_COLUMNS` (after the migration, before NEW_COLUMNS was updated)
  - Guards that were already green before the code (they pin the unchanged behaviour): "ignores an unknown from value", "ignores from when spot_patterns is off", "update never sets logged_via from from", "edit renders no from field even when asked", "a failed save of a plain form catch renders no from field", member refusal.
- bin/e2e: not runnable in this cloud session (no browser/server); the two extended journeys ("spot patterns: log a catch here preselects the spot", "admin: dashboard, analytics, reports queue; everyone else is refused") run in CI's e2e workflow. `bin/lint`'s tsc over e2e/ passed.
- Files changed: `db/migrate/20261216100000_add_spot_patterns_seen_at_to_users.rb`, `db/schema.rb`, `app/models/catch.rb`, `app/services/spot_patterns.rb`, `app/controllers/spots_controller.rb`, `app/controllers/catches_controller.rb`, `app/views/spots/show.html.erb`, `app/views/spots/_patterns.html.erb`, `app/views/catches/_form.html.erb`, `app/services/admin_metrics.rb`, `app/views/admin/dashboard/index.html.erb`, `app/views/admin/dashboard/_spot_patterns.html.erb` (new), `script/upgrade_path/verify_data.rb` (NEW_COLUMNS), `docs/app_map.yml`, `e2e/journeys.spec.ts`, specs: `spec/services/spot_patterns_spec.rb`, `spec/requests/spot_patterns_spec.rb`, `spec/requests/catches_spec.rb`, `spec/models/catch_spec.rb`, `spec/services/admin_metrics_spec.rb`, `spec/requests/admin_spec.rb`, `spec/migrations/add_spot_patterns_seen_at_to_users_spec.rb` (new), `spec/upgrade_path/verify_data_spec.rb`.
- For the reviewer:
  1. The hourly write empties Rails' per-request query cache, so on a writing request the view's `owned_by?` EXISTS check (already cached by `mark_shown!`) is sent once more: +1 UPDATE and +1 repeated SELECT, once an hour per owner. "adds at most one UPDATE to the spot page" asserts exactly one UPDATE and no new statement kinds besides it. Avoiding the re-read would mean writing after render (an `after_action`), which departs from the card's `def show` design, so I kept the design.
  2. `CatchesController#new` sets `@from` from `from_spot_patterns?`; `create` calls a private `mark_from_spot_patterns` (sets `@from` and `@catch.logged_via`) only so `create` stays within Metrics/MethodLength. Same behaviour as the design.
  3. `AdminMetrics#spot_patterns_stats` is split into the count plus a private `spot_patterns_link_counts` (one `pick`) for Metrics/AbcSize. Still 2 queries.
  4. The empty-state link's URL is now `/catches/new?from=spot_patterns&spot_id=N` (Rails sorts query keys); the S2F-060/S2F-061 journeys' URL regexes were updated to match.
  5. `docs/feature_flags.yml` not edited. Its `spot_patterns.metric` line says "none yet; /admin What works here panel (...) is the I-018 metric card"; the panel title matches ("What works here"), but the "none yet" wording is now stale. Leave it for the flag-rollout step.
  6. The spec "keeps the marker through a failed save" reads `Catch.where(user: user)` rather than `user.catches`: in request specs the signed-in `user` object is the same Ruby object as `current_user`, so its association still holds the failed in-memory build.

## Review
Round 1 (2026-12-16, reviewer): range main cba8cdd1bb64c3c07e07c010ac72a6ba5a23e69f (merge base) .. head a63d79a09d92f9b5072cc866c005798ecba09250, PR 318.

Verdict: approve

No blocking findings.

Checked:
- Criteria 1-5 each implemented and covered by the named specs; the named examples exist and assert on the result (seen_at value, no updated_at bump, UPDATE statement text, logged_via values, tile values, migration column shape and NULL rows). Existing "ignores a logged_via param on create" and "keeps logged_via on a bite-mode catch edited through the form" are unchanged. No test deleted, skipped or loosened; the two S2F-060 link assertions were updated for the new href (the negative one widened to `a[href*=/catches/new]`, which is stricter, not looser).
- Test-first: 6cd4fe0 (specs + e2e only) precedes 5812b36 (code) and a63d79a (rubocop split); `## Dev` has `Red first:` lines per test.
- Correctness: `from` is read top-level, compared to the exact string (an array or other casing is ignored, spec covers it), flag-gated, never via `catch_params`; `update`/`edit` never read it. `mark_shown!` goes through `visible_to?`, which is S2F-060's condition moved unchanged; `show.html.erb` uses the same method. `set_viewable_spot`, `authenticate_user!`, `ensure_eula!` untouched (signed-out and no-terms spec).
- Invariants: no coordinates or names reach the admin panel (counts-only spec); `AdminMetrics#spot_patterns_stats` is 2 queries (counter spec); spot page adds one UPDATE once an hour per owner. Dev note 1 (one repeated `owned_by?` SELECT after the write clears the query cache) accepted: it is not an N+1, happens at most hourly, and the card fixed the `def show` design.
- Migration: additive nullable column, `with_lock_retries`, `disable_ddl_transaction!`, `if_not_exists`/`if_exists`, reversible (spec runs down twice). `script/upgrade_path/verify_data.rb` NEW_COLUMNS update is the counterpart of criterion 5's verify_data_spec line, so in scope.
- app_map: migration and migration spec listed under spots, partial covered by `app/views/admin/**`, admin notes carry the card's sentence, spots and catches notes updated.
- docs/feature_flags.yml untouched as the card requires; `spots_controller.rb` reads no flag, so no registry line needed. Dev note 5 (stale "none yet" in the `spot_patterns.metric` line) is for the flag-rollout step, not this card.
- Security/untrusted input: no new route, host, env var, permitted param or public surface. Hand-added `from=spot_patterns` only marks the angler's own catch, as the card accepts.
- CI: `CI gate` on a63d79a is `completed/success` (check-runs API). Diff does not touch `.github/`, `script/ci/` or `bin/ci-*`.
- Gates: no coverage skip, no `config/mutation.yml` change, no new `rubocop:disable`.

Optional:
- `spec/requests/spot_patterns_spec.rb` "adds at most one UPDATE": the `<= 2` allowance is explained by a comment; naming the repeated `user_spots` EXISTS in it would make the allowance self-explaining.
- The e2e journey checks the hidden field and a successful save but not the stored `logged_via`; the Ruby end-to-end example in `spec/requests/admin_spec.rb` covers that, so no gap.

Review-only principles: 1 ok (only a timestamp and counts; no coordinates, distances or street text) · 2 n/a (no signed-out surface) · 3 ok (no new disabled check) · 4 n/a (no AzureService call) · 5 ok (catch form failure path unchanged, 422 re-render keeps `from`) · 6 n/a (no feed code) · 7 ok (aggregation in `AdminMetrics#spot_patterns_stats`, view only renders) · 8 ok (no backfill; migration fires no callbacks, mail, moderation or geocoding) · 9 ok (each new test fails without the change per Red first; `FeatureFlag` stubs only set the off case, never the subject) · 10 n/a (no new way to see or act on content; admin counts only, catches stay `Reportable`) · 11 ok (admin panel reuses `admin-metric-grid` markup from `_bite_mode`, no new SCSS; no new member UI, so no system spec required) · 12 ok (no names, emails or account details in commits, comments or logs; spec fixtures use example.com/example.test)

## QA
History: 2026-12-16 QA round 1 (head a63d79a -> 6411aea, test-only commit): pass.

Worktree `/home/user/wt/S2F-062`, branch synced to a63d79a, own test DB. Chrome/Playwright cannot run here: the e2e journeys named in criteria 2-4 are proven by CI's e2e workflow (`CI gate` on a63d79a: success; `Tests accompany code`: success).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Owner/co-owner recorded as shown, hourly, no `updated_at` bump; non-owner, flag off, signed out record nothing | pass | `spec/requests/spot_patterns_spec.rb` the five named examples + "adds at most one UPDATE", "signed-out visitor or a user without terms"; `spec/services/spot_patterns_spec.rb` "mark_shown! ..." (59:59 no write, 1:00:00 writes). QA added: "opening a second own spot within the hour writes nothing; viewing another angler spot never refreshes it", "at the admins stage counts only the admin owner ..." (real `FEATURE_SPOT_PATTERNS=admins`, member owner gets no seen_at) |
| 2 | Catch from the link stored `logged_via = 'spot_patterns'`, also after a failed save; plain form, other `from`, edit, flag off unchanged; `catch[logged_via]` ignored | pass | `spec/requests/catches_spec.rb` "from the spot patterns link" block (all named examples, plus array/uppercase/empty `from`); existing "ignores a logged_via param on create" and bite-mode edit examples green; `spec/models/catch_spec.rb` LOGGED_VIA example; e2e journey extended (CI). QA added: "a bite-mode catch keeps bite_mode even with from=spot_patterns", "the native catch form carries the hidden from field", "records and marks from the native app variant too", "a signed-out post with from=spot_patterns saves nothing" |
| 3 | `/admin` "What works here" panel, 7 days, 4 tiles, whole %, test/house excluded, shown whatever the flag, zeros while off | pass | `spec/services/admin_metrics_spec.rb` (7-day edge at exactly 7 days in / 1 s out, smoke/official/founder excluded, 33% rounding, Integer, 0 when none shown, <= 2 queries); `spec/requests/admin_spec.rb` named examples + Ruby end-to-end. Finding (minor, closed by QA): the developer's "shows zeros with spot_patterns off" seeds no data, so it would pass with any code; QA added "with the flag off the same journey records nothing and the panel stays at zeros" (real `FEATURE_SPOT_PATTERNS=off`, full open-spot -> link -> save journey, then admin tiles all 0) |
| 4 | Member refused; panel counts only | pass | `spec/requests/admin_spec.rb` "what works here panel shows counts only" (no name, email, profile/spot link, spot name, coordinates; no a/table/li), "refuses the dashboard ... to a member"; e2e "admin pages are refused to a member" (CI) |
| 5 | Additive nullable column; old release on new schema; existing users NULL | pass | `spec/migrations/add_spot_patterns_seen_at_to_users_spec.rb`, `spec/upgrade_path/verify_data_spec.rb` green; CI "Old release on the new schema" + "Deployed schema migrates" success on a63d79a (dev + review) |

Checks run:
- New QA examples: `spec/requests/spot_patterns_spec.rb` describe "admin metric (QA)" (7 examples, put in the mapped spec file so `docs/app_map.yml` needed no edit). Proven against main's app code (`git checkout origin/main -- <9 app files>`): 5 of 7 fail; the bite-mode and signed-out examples are guards of unchanged behaviour and pass on both, as expected.
- Mental mutations: dropping the flag check in `from_spot_patterns?` fails the admins-stage QA example and "ignores from when spot_patterns is off"; `>` to `>=` in the throttle fails the exact-hour step of the mark_shown! unit example; dropping the 7-day window fails the out-of-window rows in the metrics example; dropping `visible_to?` in mark_shown! fails "never records a non-owner".
- `bin/mutation-test --subject app/models/catch.rb`: 10/10 killed.
- SPEC_CLOCK default, utc-midnight, month-end, year-end, leap-day over all 9 touched spec files: 297 examples, 0 failures each. All dated records are created under `travel_to`.
- `bin/verify --fast`: passed. `bin/spec-for --no-system`: 2583 examples, 0 failures (63 pending, pre-existing); Vitest 68 passed. Full `bin/verify` not run (CI gate is the full run).
- Not run here: Playwright / browser UI (no Chrome); iOS n/a (`ios: false`).
- Pushed test-only commit 6411aea: orchestrator should re-score risk on the new head and wait for `CI gate` on it.

Verdict: pass

## Migrations
Verdict: pass (2026-12-16, head 6411aea, 0 findings)
- Script: `bin/migration-guard --base origin/main`: pass (1 migration).
- Manual read of `db/migrate/20261216100000_add_spot_patterns_seen_at_to_users.rb`: additive nullable datetime on users, no default, no index, no backfill. `disable_ddl_transaction!` + `with_lock_retries` + `if_not_exists`/`if_exists`, matching `down`. Old code ignores the new column, so expand/contract holds across release and rollback. No findings.
- Round trip on scratch DB `spot2fish_guard_s2f_062`: schema load of main's schema ok; `db:migrate` ok; committed `db/schema.rb` matches migrate output; `db:rollback STEP=1` ok and schema dump equals base (ignoring version); re-migrate ok and schema.rb unchanged; scratch DB dropped.

## Visual
History: 2026-12-16 visual round 1 (main e5b7982 vs branch 6411aea): pass.

Scratch DB `spot2fish_visual_s2f-062` (seeded, plus 3 catches for the dev user at spot 11 so the panel's data state renders; dropped afterwards), port 3081, `FEATURE_SPOT_PATTERNS=on` for both runs. main differs from the branch only by `work/` records.
Covered at desktop (Desktop Chrome) and phone (Pixel 7): the default list (`/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) plus `/spots/10` (empty state with the Log a catch here link), `/spots/11` (panel with data), `/spots/7` (1 catch), `/catches/new`, `/catches/new?spot_id=10&from=spot_patterns`. Ran the comparison twice; both runs gave the same 2 diffs, 28 of 30 identical.

Differences:
- `/admin` desktop + mobile: new "What works here" section between Bite mode and the charts. **intended** (criterion 3: "An admin's `/admin` dashboard shows a "What works here" panel for the last 7 days with..."). The markup and grid match Bite mode (tile borders and radius, label and value type, hint text). Phone uses a 2-column grid with no horizontal scroll. Page grows by 227 px on desktop and 383 px on phone. Files: `/mnt/project-files/feature-loop-2026-12-16/S2F-062/compare-admin-{desktop,mobile}-{expected,actual,diff}.png`
- `/admin` mobile, Background jobs/Tools below the new section: sub-pixel anti-aliasing only after the 383 px shift (same text and layout side by side). **noise**
- Spot pages and catch form: pixel-identical to main. The link href change and the hidden `from` input have no visible effect. The hidden field is present only on `?from=spot_patterns` and the empty-state link carries `from=spot_patterns`; I checked both in the DOM.

Panel states captured on the branch for both viewports: zeros (`zeros-admin-*`, all 0 / 0%) and with data (`withdata-admin-*`, 3 / 3 / 2 / 67%), in `/mnt/project-files/feature-loop-2026-12-16/S2F-062/`. Both are readable and consistent with Bite mode. When a label wraps to 2 lines, its value sits lower than its neighbour's, as in Bite mode. Counts only: no names or links.
Seen on main as well, not caused by this card (follow-up candidates): on the phone `/catches/new` the Trophy Case hint splits into narrow columns around the inline link. In full-page captures the fixed Mark Spot FAB and the phone bottom nav sit over content (an artefact of full-page capture of fixed elements).

Verdict: pass

## Risk
History: round 1 (6411aea): more_tests, 1 gap (request spec for spots#show), closed in edfc2f7. Round 2 (edfc2f7): auto_merge/high, 100.0% (25/25).

Verdict: auto_merge (carried from edfc2f7; see the limit below)
Head: a0dd36e34ffb0f8f3fdab85d404bda711e7b92ca (PR 318), a catch-up merge of origin/main (1c67ded) into edfc2f7.
Tier: high (65 structural points: spot_privacy +20, schema +15, admin +5, size +25; 24 files, 1001 lines). `bin/risk-score` on a0dd36e gives the identical structure to edfc2f7.
Catch-up is mechanical: `git merge-tree edfc2f7 1c67ded` yields tree 51d3358, equal to a0dd36e's tree (no conflict resolution, no hand edits). The only non-`work/` files the merge brought are `app/views/home/privacy_policy.html.erb`, `spec/requests/home_spec.rb` and `e2e/support/journey.ts`, none of them in the card's 24 changed files; every file the card changes is byte-identical to edfc2f7.
Changed-line coverage: 100.0% (25/25) at edfc2f7, tier needs 95%; unchanged because the card's code and specs are identical.
LIMIT: this session's Ruby is 3.3.6 and the Gemfile requires 3.3.14, so `bin/rspec` could not run and no fresh `coverage/.resultset.json` exists for a0dd36e (`bin/risk-score` there prints "unknown: no coverage"). The verdict rests on the unchanged card files plus `CI gate` on a0dd36e being success (orchestrator verified: CI gate on a0dd36e completed success, every check green).
Hard stops: none. Gaps: none. Sanity check: no raise.

## Tests
History: 2026-12-16 risk gaps round 1 (head 6411aea -> edfc2f7, test-only commit): gap 1 closed, no bug.

Gaps closed: 1 of 1 (`request_spec_not_updated`, `app/controllers/spots_controller.rb#show`). Remaining: none.

Added to `spec/requests/spots_spec.rb`, describe "GET /spots/:id" (8 examples, clock frozen at 2026-06-16 12:00 with `travel_to`):
- "renders for the owner with exact coords and records them as shown" (200, exact `26.71234` in `.m3-spot-card__coords`, seen_at = now)
- "records a co-owner as shown too"
- "renders a public spot to a non-owner with rounded coords and records nothing" (coords `26.71`, exact string absent from the body, viewer and owner seen_at nil)
- "renders a shared spot to its shared viewer with exact coords and records nothing"
- "answers another angler's private spot as not found and records nothing" (HTML not-found is the app's redirect to /spots with "Record not found")
- "answers a public spot of an angler who blocked the viewer as not found and records nothing"
- "refreshes an owner marker older than an hour without bumping updated_at" (a first request absorbs Devise trackable, which itself stamps updated_at on sign-in, so the example isolates `show`)
- "renders and records nothing for the owner with spot_patterns off" (page still 200 with exact coords)

Proven to fail without the change (`git checkout origin/main -- app/controllers/spots_controller.rb app/services/spot_patterns.rb app/views/spots/show.html.erb`): the owner, co-owner and refresh examples fail (seen_at stays nil); the other five pin unchanged privacy/block/flag behaviour and pass on both, as expected. Mental mutations: dropping `visible_to?` from `mark_shown!` fails the public/shared non-owner examples; `update` instead of `update_column` fails the updated_at example.

Bugs found: none.

Runs: `bin/rspec spec/requests/spots_spec.rb` 53/0 under default, utc-midnight, month-end, year-end, leap-day; rubocop clean; `bin/spec-for --no-system` 2591 examples, 0 failures (63 pending, pre-existing), Vitest 68 passed. Pushed edfc2f7 (no force); `CI gate` on edfc2f7 is the full run.

`bin/risk-score` (edfc2f7): `Risk: auto_merge (tier high, 65 structural points, 24 files, 1001 lines)`, changed-line coverage 100.0% (25/25).

## Privacy
privacy-auditor, 2026-12-16, head 6411aea vs main e5b7982: 0 findings (0 HIGH / 0 MEDIUM / 0 LOW). users.spot_patterns_seen_at written only by SpotPatterns.mark_shown! for owners with the flag on, read only by AdminMetrics as an aggregate; `from` compared to a literal, never stored or echoed; logged_via set server-side and still not permitted in catch_params; admin panel shows four counts only behind Admin::BaseController; no coordinates, routes or external services.

## Release
2026-12-17: merged PR 318 (squash, head a0dd36e) as 7b5335be787e27fd734b0cd2172b71107d12959e. Previous release (rollback target): Heroku v196, commit 4f3575419b36, "Set FEATURE_WINBACK_EMAIL config vars". Heroku v197 released 2026-12-17T02:52:46Z (succeeded). Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49962999344 success. Sentry watch 30 min: healthy (16 checks), monitor.yml green. Status: released.
