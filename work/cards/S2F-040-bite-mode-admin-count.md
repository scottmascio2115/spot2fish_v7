---
id: S2F-040
title: Admins see how many catches are logged from bite mode
status: released                # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-019             # the work/ideas.md entry this came from
branch: card/S2F-040-bite-mode-admin-count
depends_on: [S2F-039]
touches_schema: true    # one additive column: catches.logged_via
ios: false
flag: bite_mode
hard_stop: []
overlaps: [S2F-039]     # app/controllers/bite_mode_controller.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, admin, test]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 295
---

## Why
I-019's measure of success is catches per active angler per week and the share of
catches created from bite mode. Today a bite-mode catch is indistinguishable from a
form catch, so the `bite_mode` flag review (docs/feature_flags.yml metric) has nothing
to read. The judge allowed one additive column for this (work/decisions.md, I-019).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A catch logged from bite mode is stored with `logged_via = 'bite_mode'`; a catch from the normal form is stored with `logged_via` null, and the form cannot set it.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "marks the catch as logged via bite mode" · `spec/requests/catches_spec.rb` "ignores a logged_via param on create"
2. An admin's `/admin` dashboard shows a "Bite mode" panel for the last 7 days: catches logged from bite mode, all catches, the bite-mode share as a whole percent, anglers who used bite mode, and catches per active angler (all catches / distinct anglers with a catch), excluding test and house accounts like the other panels.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading visible) · integration: `spec/requests/admin_spec.rb` "dashboard shows the bite mode panel" · unit: `spec/services/admin_metrics_spec.rb` "bite_mode_stats counts bite-mode catches, share and anglers over 7 days, excluding test and house accounts" and "bite_mode_stats with no catches reports zero share"
3. A member opening `/admin` is still refused.
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing)
4. The migration is additive only and the released code (`db/rollback_safety.yml`) runs against the migrated schema.
   Verify: `bin/migration-guard` and the `Rollback safety` workflow · unit: `spec/models/catch_spec.rb` "logged_via is nil by default"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Migration: `add_column :catches, :logged_via, :string` (nullable, no default, no index, no backfill: older catches stay null and count as form catches). No rename, retype or drop.
- `Catch::LOGGED_VIA = %w[bite_mode].freeze` with `validates :logged_via, inclusion: { in: LOGGED_VIA }, allow_nil: true`.
- Only `BiteModeController#create` sets `logged_via: 'bite_mode'`. `catch_params` does not permit `logged_via`.
- `AdminMetrics#bite_mode_stats` returns `{ bite_catches:, all_catches:, share_pct:, bite_anglers:, catches_per_active_angler: }` from at most two queries, using the same test/house account exclusion as `trophy_notice_stats`. `share_pct` is 0 when there are no catches.
- Panel `app/views/admin/dashboard/_bite_mode.html.erb`, rendered from `admin/dashboard/index.html.erb` next to the trophy notices panel, same markup style. Shown regardless of the flag stage (admin only; the counts are zero while the flag is off).
- Add the partial and migration to `docs/app_map.yml`.
- Judge: do NOT edit `docs/feature_flags.yml` in this card: it is a `gate_integrity` path in `script/agent_loop/risk_score.rb`, and S2F-039 writes the final metric line, so this card keeps `hard_stop: []`. (Replaces the refiner's metric-line bullet.)
- Judge: label the last number "Catches per angler who logged" in the panel (strategy's "active angler" also counts saved spots; the number is all catches / distinct anglers with a catch, as the criterion says). The key stays `catches_per_active_angler`.
- Judge: `logged_via` is a plain marker, never shown to members; no backfill, older catches count as form catches. Flag on the card stays `bite_mode` (the panel is admin-only and not gated).

## Out of scope
- Per-week charts or history beyond the 7-day panel.
- Any other `logged_via` values (iOS quick log, Skipper): a later card adds them to `LOGGED_VIA`.
- Backfilling older catches.

## Notes for the developer
- Files: `db/migrate/<ts>_add_logged_via_to_catches.rb`, `db/schema.rb`, `app/models/catch.rb`, `app/controllers/bite_mode_controller.rb`, `app/services/admin_metrics.rb`, `app/views/admin/dashboard/{index,_bite_mode}.html.erb`, `docs/app_map.yml`, specs above (not `docs/feature_flags.yml`, see Judge decision).
- Read the `migration` skill; only one migration in flight at a time.
- Invariants: counts only, never emails or coordinates (docs/operations.md signal rule); N+1 (prosopite) on the dashboard; admin gate via `Admin::BaseController`.

## Log
- 2026-12-14 refiner: created
- 2026-12-14 judge: approve (gate 1, round 1). 4 observable criteria with spec paths, one additive nullable column, overlaps filled, depends_on S2F-039; Judge removed the docs/feature_flags.yml edit (gate file) and clarified the panel label. Starts after S2F-039 merges.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/295 (head 9108614e8d4ee69aa34991d403cd31659b962d81 after review round 1; first round head 8d3dd54; branch card/S2F-040-bite-mode-admin-count, from be0b0a6)

CI gate on 9108614: success (`Deployed schema migrates to this commit`: success).

bin/verify: not run as one command (cloud session; docs/agent_workflow.md "Running in a cloud session"). Stages run by hand on 2026-12-14. Round 1 numbers are for 8d3dd54; the round 2 re-run on 9108614 is under "Review round 1 fixes" below:
- `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 4622 examples, 0 failures, 63 pending
- `bin/rubocop`: no offenses · `bin/lint` (erb_lint, ESLint, tsc, migration guard): exit 0 · `bundle exec brakeman`: 0 warnings · `yarn test`: 293 passed · `bin/app-map --check`: OK
- `bin/tests-accompany-code --base origin/main`: pass · `bin/changed-lines-coverage --only ruby --base origin/main`: 12/12 lines, 4/4 arms (no JS changed)
- `bin/migration-guard --base origin/main`: pass (1 migration) · `bin/mutation-test --subject app/models/catch.rb`: 10/10 killed
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day over the 5 touched spec files: 157 examples, 0 failures each
- System specs were not run here (Chrome cannot start). `CI gate` on the head is the proof for them.

Red first (commit 11fda71, before the migration or any code existed):
- `bin/rspec spec/requests/bite_mode_spec.rb:115` "marks the catch as logged via bite mode": NoMethodError: undefined method `logged_via' for an instance of Catch
- `bin/rspec spec/requests/catches_spec.rb:69` "ignores a logged_via param on create": NoMethodError: undefined method `logged_via' for an instance of Catch
- `bin/rspec spec/models/catch_spec.rb:37` "logged_via is nil by default": NoMethodError: undefined method `logged_via' for an instance of Catch
- `bin/rspec spec/models/catch_spec.rb:41` "accepts bite_mode and nil, and rejects any other value": NameError: uninitialized constant Catch::LOGGED_VIA
- `bin/rspec spec/services/admin_metrics_spec.rb:597` "bite_mode_stats counts ... excluding test and house accounts": NoMethodError: undefined method `logged_via=' for an instance of Catch
- `bin/rspec spec/services/admin_metrics_spec.rb:634` "bite_mode_stats with no catches reports zero share": NoMethodError: undefined method `logged_via=' for an instance of Catch
- `bin/rspec spec/services/admin_metrics_spec.rb:618` (rounding) and `:642` (one query): NoMethodError: undefined method `logged_via=' for an instance of Catch
- `bin/rspec spec/requests/admin_spec.rb:325` "dashboard shows the bite mode panel" and `:349` (flag off, zero counts): NoMethodError: undefined method `logged_via=' for an instance of Catch
- `bin/e2e e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"`: with the panel's render line removed, it failed with: Error: expect(locator).toBeVisible() failed, locator('#bite-mode').getByRole('heading', { name: 'Bite mode', exact: true }), element(s) not found. Shown after the code was written, by removing the render temporarily; the e2e assertion was committed in 11fda71.
- `spec/requests/admin_spec.rb` "refuses the dashboard, panel included, to a member" passed from the start: the existing gate already refuses members.

bin/e2e: `e2e/journeys.spec.ts -g "admin: dashboard, analytics, reports queue"`: 2 passed (desktop and mobile). `e2e/pages.spec.ts -g "admin pages are refused to a member"`: 3 passed.

Files changed:
- db/migrate/20261214100000_add_logged_via_to_catches.rb (new), db/schema.rb
- app/models/catch.rb (LOGGED_VIA, inclusion validation), app/controllers/bite_mode_controller.rb (logged_via: 'bite_mode')
- app/services/admin_metrics.rb (#bite_mode_stats, private #bite_mode_counts, BITE_MODE_COUNTS_SQL)
- app/views/admin/dashboard/_bite_mode.html.erb (new), app/views/admin/dashboard/index.html.erb
- docs/app_map.yml (migration added to catches code; catches and admin summary and notes). The partial is already covered by the admin `app/views/admin/**` glob.
- script/upgrade_path/verify_data.rb (`NEW_COLUMNS['catches']` gains `'logged_via' => nil`), spec/upgrade_path/verify_data_spec.rb, spec/migrations/add_logged_via_to_catches_spec.rb (new)
- spec/models/catch_spec.rb, spec/requests/bite_mode_spec.rb, spec/requests/catches_spec.rb, spec/requests/admin_spec.rb, spec/services/admin_metrics_spec.rb, e2e/journeys.spec.ts

For the reviewer:
- The share is computed directly as `(bite * 100.0 / all).round`, an Integer, and not through `percentage_of`, which rounds to 1 decimal and would round twice. The catches-per-angler rate is rounded to 1 decimal; the card does not fix its precision.
- The 7-day window is on `catches.created_at` (when the catch was logged, as in AnglerActivity), not `caught_at`.
- The panel renders on every dashboard load and adds one aggregate query. No new index: the window is bounded by the existing (user_id, created_at) index on catches.
- `docs/feature_flags.yml` is not touched.

### Review round 1 fixes (commits e3b8d13 test, 9108614 fix)
1. Fixed. `script/upgrade_path/verify_data.rb` `NEW_COLUMNS['catches']` is now `{ 'trophy_revoked_at' => nil, 'logged_via' => nil }`, and `spec/upgrade_path/verify_data_spec.rb` adds `add_column(migrated, 'catches', 'logged_via', nil)` to the fixture. Red first: `bin/rspec spec/upgrade_path/verify_data_spec.rb:73` failed with `expected ["catches: unexpected new column(s) logged_via; add them to NEW_COLUMNS with the value existing rows get"].empty? to be truthy` (18 examples in that file red, the same message CI printed). It is green after 9108614. `CI gate` on 9108614: success, and `Deployed schema migrates to this commit`: success. Added to the file list above.
- Optional a, taken: `spec/requests/admin_spec.rb` "shows the bite mode panel with its counts while bite_mode is off" now logs one bite-mode catch with the flag stubbed off and expects 1 / 1 / 100% / 1 / 1.0. It passed from the start because the panel is already ungated, so it guards against a regression and was never a red test.
- Optional b, taken: `spec/migrations/add_logged_via_to_catches_spec.rb` follows S2F-031's spec on a scratch-schema `catches`. It checks that the column is nullable `character varying` with no default, that existing rows are NULL, that the down migration reverses it (run twice), that no index is added, and that the migration runs outside a DDL transaction with a re-run as a no-op. It passed from the start because the migration already exists.

Stages on 9108614 (2026-12-14, cloud session):
- `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 4625 examples, 0 failures, 63 pending
- `bin/rubocop`: 731 files, no offenses · `bin/lint`: exit 0 · `bundle exec brakeman`: 0 warnings · `yarn test`: 293 passed · `bin/app-map --check`: OK
- `bin/tests-accompany-code --base origin/main`: ok · `bin/changed-lines-coverage --only ruby --base origin/main`: 12/12 lines, 4/4 arms · `bin/migration-guard --base origin/main`: pass · `bin/mutation-test --subject app/models/catch.rb`: 10/10 killed (`script/upgrade_path` is not in config/mutation.yml)
- SPEC_CLOCK utc-midnight, month-end, year-end, leap-day over the 7 touched spec files: 182 examples, 0 failures each
- System specs and Playwright were not run locally. `CI gate` success on 9108614 covers them.


## Review
History: round 1 (head 8d3dd54): changes, 1 finding (CI gate red: upgrade-path NEW_COLUMNS missing catches.logged_via). Round 2 (head 9108614): approve.

Verdict: approve
Range: delta `git diff 8d3dd547bb528cb71d8be47b558d4e0f7ec2b354 9108614e8d4ee69aa34991d403cd31659b962d81`; overall `git diff be0b0a6b61d3beafc9a0b7a5490b1a2a02e28299 9108614e8d4ee69aa34991d403cd31659b962d81` (merge-base = current origin/main be0b0a6).

No findings.

Round 1 finding 1 is resolved. `script/upgrade_path/verify_data.rb:36` now has `'logged_via' => nil` in `NEW_COLUMNS['catches']`, and the fixture in `spec/upgrade_path/verify_data_spec.rb:55` matches. The test came first (e3b8d13) and the fix after (9108614). `CI gate` on 9108614 is success, and every check on that sha is success, including `Deployed schema migrates to this commit`, `Old release on the new schema`, RSpec (system and non-system) and Playwright e2e.

Delta, checked:
- `spec/migrations/add_logged_via_to_catches_spec.rb` (new). It runs in an isolated scratch schema, restores the search_path, and checks that cleanup happened. It asserts the column is nullable varchar with no default, that existing rows are NULL, that down is reversible and idempotent, that no index is added, that `disable_ddl_transaction` is set, and that a re-run is a no-op. These assertions match the card's design and the migration.
- `spec/requests/admin_spec.rb:349`. The flag-off test now logs a bite-mode catch and expects non-zero counts, so it really proves the panel shows "regardless of flag stage" (round 1 Optional a).
- Nothing else changed. Round 1's assessment of the rest of the overall diff (criteria 1-4, design, admin gate, app map, test-first history, no gate files touched) still holds. The 17-file overall diff is the round 1 diff plus these 4 files.

Optional: none.

Review-only principles: 1 ok (counts only, no coordinates) · 2 n/a · 3 n/a (no new disables) · 4 n/a · 5 n/a · 6 n/a · 7 ok (query in AdminMetrics) · 8 ok (no backfill; migration fires no callbacks) · 9 ok (upgrade-path spec red before fix; migration and flag-off specs are regression guards, not stubs of the subject) · 10 n/a · 11 ok (journeys e2e at desktop and mobile) · 12 ok

## QA
History: round 1 (head 9108614, QA pushed test-only dbab527): pass.

Head tested: 9108614 + QA test-only commit dbab527 (pushed to the branch; the orchestrator should re-score risk on dbab527). Cloud session: system specs not run here; `CI gate` on 9108614 is green, including RSpec (system), Playwright e2e, Old release on the new schema, Deployed schema migrates to this commit, Tests accompany code, mutants 1-4/4.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Bite-mode catch stored with `logged_via='bite_mode'`; form catch null and the form cannot set it | pass | `spec/requests/bite_mode_spec.rb` "marks the catch as logged via bite mode"; `spec/requests/catches_spec.rb` "ignores a logged_via param on create". QA added: "marks the catch as logged via bite mode from the native app too" (`:app` UA), "a double tap leaves a single bite-mode catch", PATCH "keeps logged_via on a bite-mode catch edited through the form" and "ignores a logged_via param on update of a form catch". Broke it (permitted `:logged_via` in `catch_params`, dropped the marker in `BiteModeController#create`): 7 examples failed. Browser: QA Angler tapped a fish in bite mode on QA Private Honey Hole; the stored row was `logged_via: "bite_mode"`, `public: false`. |
| 2 | `/admin` Bite mode panel: 7-day counts, whole-percent share, anglers, catches per angler who logged; test/house excluded | pass | `spec/services/admin_metrics_spec.rb` "bite_mode_stats counts ... excluding test and house accounts" and "... with no catches reports zero share" (plus rounding and query-count examples); `spec/requests/admin_spec.rb` "dashboard shows the bite mode panel" and "... while bite_mode is off". QA added `admin_spec` "counts a catch a member logs in bite mode and one from the form" (a real POST to each endpoint, then the panel reads 1 / 2 / 50% / 1 / 2.0). Manual mutants all killed: window 7 to 8 days, exclusion dropped, rate divided by bite anglers, share `.round` to `.floor`. Browser on seeded data after one tap: 1 / 63 / 2% / 1 / 3.0 at desktop 1280 and mobile 390 (no horizontal overflow). Screenshots: `/tmp/s2f040qa/admin-bite-mode-desktop.png`, `/tmp/s2f040qa/admin-bite-mode-mobile.png`. e2e journey assertion green in CI (Playwright e2e on 9108614). |
| 3 | A member opening `/admin` is refused | pass | `e2e/pages.spec.ts` "admin pages are refused to a member" (CI green); `spec/requests/admin_spec.rb` "refuses the dashboard, panel included, to a member". Browser: QA Angler on `/admin` was redirected to `/` with no `#bite-mode`; signed out was redirected to `/users/sign_in`. |
| 4 | Additive migration; released code runs on the migrated schema | pass | `bin/migration-guard --base origin/main`: pass (1 migration); CI "Old release on the new schema" and "Deployed schema migrates to this commit": success; `spec/models/catch_spec.rb` "logged_via is nil by default"; `spec/migrations/add_logged_via_to_catches_spec.rb` (nullable varchar, no default, no index, reversible). |

Flag: with `bite_mode` off (dev default) `/catches/bite` returned 404 and the admin panel still rendered with zero bite-mode counts. With `FEATURE_BITE_MODE=on` the tap logged the catch and the panel counted it. The flag-off panel is also covered by `admin_spec` "... while bite_mode is off".
Time: card specs (7 files, 187 examples) pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. Every dated record is made under `travel_to`.
Tests worth the tick: `bin/mutation-test --subject app/models/catch.rb`: 10/10 killed. `bin/tests-accompany-code`: ok. CI "Tests accompany code" and "Changed JS lines are tested": success. The developer recorded changed Ruby lines at 12/12 and arms at 4/4. `admin_metrics.rb` is not a mutation subject, so the manual mutants above stand in.
Gate stages run by hand on dbab527 (cloud session, no `bin/verify`): `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` 4630 examples, 0 failures, 63 pending · `bin/rubocop` no offenses · `bin/lint` exit 0 · `bundle exec brakeman` 0 warnings · `yarn test` 293 passed · `bin/app-map --check` OK · `bin/test-hygiene` clean. Not run here: system specs (Chrome cannot start; CI gate is the proof).
Findings: none. Note for later (not a defect in this card): admins are not excluded from the panel's counts, which matches `trophy_notice_stats` and the card's "same exclusion" decision.

Verdict: pass

## Visual
History: round 1 (head dbab527 vs main be0b0a6): pass.

Head: dbab527 vs origin/main be0b0a6, same scratch dev DB (`spot2fish_visual_s2f_040`, seeded on main, then migrated), port 3042, `playwright.visual.config.ts`.
Pages: guest `/`, `/discover`; angler `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`; admin `/admin`. No extra paths: the diff renders only `admin/dashboard` (the `BiteModeController` change only sets `logged_via` and adds no markup). Viewports: desktop (Desktop Chrome 1280) and mobile (Pixel 7, 412).
Two comparison runs: identical results (the same 2 diffs, byte-identical actual PNGs). 18 of 20 screenshots match main.

Differences:
1. `/admin` desktop: intended. Criterion 2 ("`/admin` dashboard shows a 'Bite mode' panel for the last 7 days..."). The new "Bite mode" section sits between the KPI cards and the New Anglers / AI Prompts charts: heading, hint line, and 5 metric cards in one row (0 / 62 / 0% / 0 / 3.0, labels as the card fixes them, including "Catches per angler who logged"). Everything below moves down by 227px and is otherwise unchanged (page 1594 to 1821px high). Card style, spacing and type match the KPI cards above. Screenshots: `/tmp/s2f040-visual/s2f040v-run1/visual-admin-admin-admin-desktop/admin-{expected,actual,diff}.png`.
2. `/admin` mobile: intended, same criterion. The panel wraps to a 2-column grid (2 + 2 + 1), like the KPI cards. No clipping and no horizontal scroll (width stays 412). Everything below moves down by 520px (page 2648 to 3168px). Screenshots: `/tmp/s2f040-visual/s2f040v-run1/visual-admin-admin-admin-mobile/admin-{expected,actual,diff}.png`, crop `/tmp/s2f040-visual/s2f040v-mobile-panel.png`.

Member pages: no change at either viewport.
Cosmetic note (not breakage): labels that wrap to two lines ("Anglers who used bite mode", "Catches per angler who logged") put their value a line lower than in the cards next to them. The existing KPI cards behave the same way.

Verdict: pass

## Risk
History: round 1 (head dbab527): auto_merge/medium.

Verdict: auto_merge
Tier: medium, 32 structural points (+15 schema: additive migration and schema.rb, +5 admin, +12 size; 17 files, 437 lines).
Hard stops: none. No gate files touched.
Coverage: changed-line coverage 100.0% (12/12), tier needs 90%. Full non-system suite on dbab527: 4630 examples, 0 failures, 63 pending; line coverage 97.54%.
Specs: system specs were not run here (cloud session, no Chrome): `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`; `CI gate` covers them.
CI gate on dbab527: completed, success; every check on the commit is success.
Script exit code: 0. Sanity check: panel shows counts only (no coordinates or emails), admin gate via Admin::BaseController, migration is nullable and additive. No raise.
Gaps: none.

## Privacy
privacy-auditor, 2026-12-14, head dbab527 vs be0b0a6: no findings (0/0/0). No coordinates; panel shows five aggregate numbers inside the existing admin dashboard (no new route); `logged_via` not in `catch_params`, hard-coded in BiteModeController, validated against `LOGGED_VIA`, specs prove the form ignores it on create and update; bite-mode spot lookup still `current_user.spots.find`, catch still `public: false`; no catch JSON serializer; nothing sent to Sentry/analytics/Azure.

## Migrations

History: earlier run passed (section lost to a concurrent write); re-run at dbab527.

Verdict: pass

Script (`bin/migration-guard --base origin/main`): pass (1 migration, exit 0).

Own findings: 0.
- `db/migrate/20261214100000_add_logged_via_to_catches.rb`: nullable string column, no default, no index, no backfill; expand-only so main code runs fine against it and after a code rollback. Uses `disable_ddl_transaction!`, `with_lock_retries`, `if_not_exists`/`if_exists` (idempotent re-run).

Round trip (scratch DB spot2fish_guard_s2f_040_mg, dropped after):
- schema load of main base: ok
- db:migrate: ok; committed schema.rb matches (git diff clean)
- db:rollback STEP=1: ok; dump identical to base apart from version line
- re-migrate: ok; schema.rb clean

## Release
2026-12-14 releaser: merged PR 295 (squash), merge commit 7b6d9e42dcd1ec75681453bd42a34101b93e3bcc. Previous release Heroku v165, be0b0a6b61d3beafc9a0b7a5490b1a2a02e28299. Awaiting release-watcher.

2026-12-14 release-watcher: Heroku v166 released 7b6d9e42dcd1ec75681453bd42a34101b93e3bcc at 09:41:15Z (previous v165, be0b0a6; migration ran in release phase). Post-deploy gate run 49256888368 (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49256888368): success, started by Heroku's deployment_status. Sentry watch 30 min (16 checks, 09:41Z-10:12Z): healthy. monitor.yml last 4 runs: no failure after release. Nothing undone. bite_mode flag stays off in production.
Status: released
