---
id: S2F-184
title: The Sentry test error lives at /admin/sentry_test behind the admin gate, not as an action every controller inherits
status: ready_to_release
idea: I-117             # sentry_test half only; the top-users half stays unpicked
branch: card/S2F-184-sentry-test-behind-admin
depends_on: []
touches_schema: false
ios: false
flag: none              # admin-only diagnostic endpoint; no angler-visible change
hard_stop: [gate_integrity]  # edits script/runtime_smoke/sentry_stage.rb (CI runtime-smoke stage), config/mutation.yml, .github/workflows/mutation.yml and route-safety specs; Scott approved 2026-12-22T14:34Z
overlaps: [S2F-181]     # config/mutation.yml and .github/workflows/mutation.yml; hot files also touched: config/routes.rb, docs/app_map.yml, app/controllers/application_controller.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 422
---

## Why
`ApplicationController#sentry_test` (`app/controllers/application_controller.rb:44-48`, routed
`GET /sentry_test` at `config/routes.rb:163`) is a public method on the base class, so every
controller inherits it as an action method, and it does its own admin check instead of living under
`Admin::BaseController`, where the `Spot2fish/AdminBaseController` cop and the route safety net's
admin sweep cover it. A refactor of that one `head(:not_found)` line could expose a deliberate 500 to
anyone. Scott approved moving it 2026-12-22T14:34Z ("Put the public `sentry_test` action behind
admin").

Evidence: work/ideas.md I-117 (first bullet is out of scope; second bullet is this card).

## Acceptance criteria
1. A signed-in admin who opens `GET /admin/sentry_test` gets the deliberate
   `RuntimeError` "This is a test error for Sentry.", and Sentry records it with transaction
   `Admin::SentryTestsController#show`, with the request's `lat`/`lng` query values filtered as today.
   Verify: integration: `spec/requests/admin_spec.rb` "still raises the Sentry test error for an admin" (path updated) · `spec/sentry/request_reporting_spec.rb` (transaction and URL expectations updated to the new action and path) · `spec/sentry/error_context_spec.rb` (path updated) · `spec/requests/structured_log_spec.rb` (route `admin/sentry_tests#show`)
2. A signed-in member who is not an admin is refused the way every admin page refuses: redirected to
   the root page with "Admin: Access Denied", and no error is raised or sent to Sentry.
   Verify: integration: `spec/requests/admin_spec.rb` "refuses the Sentry test endpoint to a non-admin like every admin page" · `spec/routing/route_safety_net_spec.rb` admin sweep "is refused by GET /admin/sentry_test" (generated from `RouteAccess.admin_entries`)
3. A signed-out visitor is sent to sign in; nothing is raised.
   Verify: integration: `spec/requests/admin_spec.rb` "sends a guest hitting the Sentry test endpoint to sign in" (path updated) · `spec/sentry/request_reporting_spec.rb` "still traces 404 and redirect responses" (uses `/admin/sentry_test`)
4. The old address `GET /sentry_test` answers a 301 to `/admin/sentry_test` for everyone, raises
   nothing itself, and has no controller action behind it.
   Verify: integration: `spec/requests/admin_spec.rb` "redirects the old /sentry_test address to /admin/sentry_test"
5. No controller inherits a `sentry_test` action: `ApplicationController.action_methods` does not
   include it, and the new controller inherits `Admin::BaseController`.
   Verify: unit: `spec/requests/application_guards_spec.rb` "leaves no sentry_test action on ApplicationController" · lint: `Spot2fish/AdminBaseController` (CI `RuboCop`)
6. The production-mode runtime smoke still proves Sentry end to end through the new action:
   signed-out request not reachable (302/303/404), admin gets a 500, the event and the transaction
   arrive as `Admin::SentryTestsController#show`, coordinates absent.
   Verify: CI: workflow `runtime-smoke.yml` green on the PR (`ruby script/runtime_smoke.rb`, Sentry stage checks renamed to the new path and transaction)
7. Route bookkeeping follows the move: `e2e/route_coverage.yml` lists `admin/sentry_tests#show`
   (public: false, `other:` reason) instead of `application#sentry_test`; `RouteAccess`,
   `native_variant_sweep_spec.rb` and `location_privacy_sweep_spec.rb` name the new key;
   `docs/app_map.yml` lists the new controller and route.
   Verify: unit: `spec/routing/e2e_route_coverage_spec.rb` · `spec/routing/native_variant_sweep_spec.rb` · `spec/routing/location_privacy_sweep_spec.rb` · CI: `bin/app-map --check`
8. Mutation testing keeps covering the admin check for this endpoint: the "Controller guards"
   subject no longer lists `#sentry_test` (the method is gone), and a new subject "Admin gate"
   (`app/controllers/admin/base_controller.rb`, `only: ["#authorize_admin!"]`, specs
   `spec/requests/admin_spec.rb`, `spec/routing/route_safety_net_spec.rb`) has every mutant killed;
   its path is in `.github/workflows/mutation.yml`.
   Verify: unit: `spec/agent_loop/mutation_spec.rb` "parses the real config, and every subject and spec file in it exists" · "runs the workflow on a pull request that touches any subject" · CI: "Mutants of the critical files are killed" green

## Design decisions
- New controller `Admin::SentryTestsController < Admin::BaseController` in
  `app/controllers/admin/sentry_tests_controller.rb` with one action `show` that does
  `raise 'This is a test error for Sentry.'` (same message: runbooks and alert rules match on it). No
  view.
- Route inside `namespace :admin`: `get :sentry_test, to: 'sentry_tests#show'` (helper
  `admin_sentry_test_path`). Replace the old line with `get 'sentry_test', to: redirect('/admin/sentry_test')`
  (301, query string dropped). No controller handles `/sentry_test` any more.
- Non-admins get `Admin::BaseController`'s refusal (redirect to root, "Admin: Access Denied") instead
  of today's bare 404. Accepted: this route is not secret, and one refusal shape for every admin
  surface is what the route safety net checks. Rewrite the examples that pinned the 404 (`admin_spec.rb`
  "hides the Sentry test endpoint from a non-admin", `route_safety_net_spec.rb` "gets a plain 404 from
  GET /sentry_test") to the new behaviour; do not delete them.
- `RouteAccess::ADMIN_ONLY_OUTSIDE_NAMESPACE` stays, empty (`{}.freeze`), with its comment, so a
  future exception has a home; `admin_only?` is unchanged.
- In `native_variant_sweep_spec.rb` the `not_swept` entry moves to the new key with the reason
  "raises on purpose for admins; everyone else is refused by the admin gate".
- Runtime smoke (`script/runtime_smoke/sentry_stage.rb`): change the path in both requests, the
  header comment, and the transaction name in both checks; keep every other check and its wording.
- `config/mutation.yml`: remove `"#sentry_test"` from the "Controller guards" `only:` list (an `only`
  entry that matches nothing is silent) and drop `spec/requests/admin_spec.rb` from that subject only
  if no remaining method needs it; add the "Admin gate" subject at the end. A survivor in
  `#authorize_admin!` gets a killing spec, not an `equivalent:` entry.
- Tests first: the updated request/sentry/routing specs are committed before the move and fail on
  the current code.

## Out of scope
- The top-users half of I-117 (`AdminMetrics#top_spot_owners`).
- Any Sentry configuration, alert rule or `bin/release-watch` change.
- An admin-dashboard link or button to the endpoint.

## Notes for the developer
- Every reference on main ffd1bca8 (`git grep sentry_test`, excluding `setup_sentry_test`):
  `app/controllers/application_controller.rb:44`, `config/routes.rb:163`, `config/mutation.yml:99`,
  `docs/app_map.yml:1321` (platform routes), `e2e/route_coverage.yml:248`,
  `script/runtime_smoke/sentry_stage.rb:15,153-161,194-196,216`, `spec/requests/admin_spec.rb:21-38`,
  `spec/requests/structured_log_spec.rb:162-164`, `spec/routing/location_privacy_sweep_spec.rb:105`,
  `spec/routing/native_variant_sweep_spec.rb:107`, `spec/routing/route_safety_net_spec.rb:165-166`,
  `spec/sentry/error_context_spec.rb:79`, `spec/sentry/request_reporting_spec.rb:32,52,74,216`,
  `spec/support/route_access.rb:117`. Records under `work/` are history; leave them.
- Add `app/controllers/admin/sentry_tests_controller.rb` to the `platform` feature's `code:` in
  `docs/app_map.yml` and `/admin/sentry_test` to its `routes:` (keep `/sentry_test` there too, it
  still routes).
- `application_controller.rb` is a mutation subject: the PR runs the mutation check anyway.
- `Admin::BaseController#set_sidebar_counts` runs one count before the raise; harmless.
- Invariants: `ensure_eula!` and `authenticate_user!` run through the base controllers as for every
  admin page; nothing logs coordinates (the Sentry filtering specs prove it); no feed, Skipper or N+1
  change.
- Hard stop note: gate_integrity, Scott approved 2026-12-22T14:34Z.

## Log
- 2026-12-22 refiner: created from I-117, sentry_test half (Scott approved 2026-12-22T14:34Z); references read on origin/main ffd1bca8. Added the "Admin gate" mutation subject so the admin check of this endpoint keeps the mutation coverage `#sentry_test` had. Status approved per orchestrator.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/422 (branch `card/S2F-184-sentry-test-behind-admin`, worktree `/home/user/wt/S2F-184`)
- Quick checks 2026-12-22: `bin/lint` pass; `bin/tests-accompany-code --base origin/main` pass; `bin/app-map --check` pass; `bin/rubocop` on changed files pass; `bin/rspec -r rails_helper spec/agent_loop/mutation_spec.rb` 29/0; `bin/mutation-test --subject app/controllers/admin/base_controller.rb` 3/3 killed; `bin/mutation-test --subject app/controllers/application_controller.rb` (without admin_spec.rb) 29 killed, 3 equivalent, 0 survived. `bin/verify --fast`: all green except one pre-existing order-dependent example (see "For the reviewer"). SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: 585 examples, 0 failures each.
- CI gate: green on head caf35e21 (2026-12-22). The first head 4323a29a was red only on "Mutants of the critical files are killed (1/4)": a survivor in `app/models/spot.rb:95` (`scope :near` with `.order` dropped), in a file this PR does not touch. The kill was intermittent: main's nightly and two other PRs that day killed it. Fixed in commit caf35e21 (see the last reviewer note).
- Red first (commit 2463b379, specs only, run against main's code):
  - `bin/rspec spec/requests/admin_spec.rb` "still raises the Sentry test error for an admin": `expected RuntimeError with "This is a test error for Sentry." but nothing was raised`
  - same file "redirects the old /sentry_test address...": `expected the response to have status code :moved_permanently (301) but it was :found (302)`
  - same file "refuses the Sentry test endpoint to a non-admin...": `Failure/Error: expect(response).to redirect_to(root_path)` (404)
  - same file "sends a guest hitting the Sentry test endpoint to sign in": `Failure/Error: expect(response).to redirect_to(new_user_session_path)` (404)
  - `bin/rspec spec/requests/application_guards_spec.rb` "leaves no sentry_test action on ApplicationController": `expected #<Set: {... "sentry_test"}> not to include "sentry_test"`
  - `bin/rspec spec/requests/structured_log_spec.rb:159`: `expected RuntimeError but nothing was raised`
  - `bin/rspec spec/sentry/request_reporting_spec.rb` (16 examples): `expected RuntimeError with "This is a test error for Sentry." but nothing was raised`; "still traces 404 and redirect responses": `expected ... :found (302) but it was :not_found (404)`
  - `bin/rspec spec/sentry/error_context_spec.rb:76`: `expected RuntimeError but nothing was raised`
  - `bin/rspec spec/routing/route_safety_net_spec.rb:165`: `Failure/Error: expect(response).to redirect_to('/admin/sentry_test')`
  - `bin/rspec spec/routing/e2e_route_coverage_spec.rb`: `expected ["admin/sentry_tests#show"].empty? to be truthy` (and the stale/missing pair)
  - `bin/rspec spec/routing/native_variant_sweep_spec.rb:275` and `location_privacy_sweep_spec.rb` "covers every GET route": missing/stale `admin/sentry_tests#show` vs `application#sentry_test`
- bin/e2e: no Playwright spec added (no page a person reads; the route is `other:` in `e2e/route_coverage.yml`, never opened against production).
- Files: `app/controllers/admin/sentry_tests_controller.rb` (new), `app/controllers/application_controller.rb`, `config/routes.rb`, `config/mutation.yml`, `.github/workflows/mutation.yml`, `script/runtime_smoke/sentry_stage.rb`, `docs/app_map.yml`, `e2e/route_coverage.yml`, `spec/support/route_access.rb`, `spec/requests/{admin,application_guards,structured_log}_spec.rb`, `spec/routing/{route_safety_net,native_variant_sweep,location_privacy_sweep}_spec.rb`, `spec/sentry/{error_context,request_reporting}_spec.rb`.
- For the reviewer:
  - `route_safety_net_spec.rb` "gets a plain 404 from GET /sentry_test" was rewritten (not deleted) to "is sent from the old GET /sentry_test to /admin/sentry_test and refused there, with no error"; the generated admin sweep now also has "is refused by GET /admin/sentry_test".
  - `config/mutation.yml`: `spec/requests/admin_spec.rb` dropped from "Controller guards" because no remaining method needed it (verified by a full mutation run of that subject without it). The "Admin gate" subject is appended at the end; S2F-181 also edits this file and the workflow `paths:` (one line added after `app/models/spot_report.rb`).
  - Pre-existing order dependence, not caused by this change: with `bin/verify --fast`'s file set and `--seed 61375`, `spec/sentry/request_reporting_spec.rb:138` ("a failing form post...") sees 2 Sentry events. The extra event is a `Redis::CannotConnectError` to a dead `127.0.0.1:<port>` left behind by an earlier Redis-outage example, raised during the sign-in POST (confirmed with a temporary, uncommitted print). It passes alone and in its own file under that seed. Worth a health idea (spec/redis/* leaves a broken Redis client behind for later `:sentry_capture` examples); not fixed here (out of scope).
  - Out-of-card spec change: `spec/models/spot_near_spec.rb` gains "orders every spot by distance, whatever order they were saved in". The only ordering example saved two spots farthest-first, so the `drop .order` mutant of `Spot.near` survived whenever Postgres returned rows in another storage order. The new example saves five spots in an order that is neither nearest-first nor its reverse. It only adds a test; it weakens nothing. `bin/mutation-test --mutant` killed it locally, and CI's mutation run on caf35e21 is green.

## Review
History: round 1, head caf35e21 (approve, 0 findings). Round 2 (this one), catch-up re-review after a merge that was not clean.

Verdict: approve

Diff identity: same for every file. Old base ffd1bca8, old head eeef5e41, new main 5fca45fa, new head 1ebd9a33. `bin/catch-up-check` says "not clean" only because merging the old head with the new main conflicts in `docs/app_map.yml`, a registry file that both sides changed, which the check allows. I compared the diffs myself. `git diff ffd1bca8 eeef5e41` and `git diff 5fca45fa 1ebd9a33` match, ignoring `index` lines: the same 19 files, 167 insertions and 46 deletions. Outside `docs/app_map.yml` the two diffs are byte-identical. Inside it, the card's added and removed lines are identical too (the routes, the new controller, the new spec entry and the notes paragraph). The resolved hunk keeps main's env_vars paragraph first and adds the card's Admin::SentryTestsController paragraph after it, so both notes are true.

Findings: none.

What I checked this round:
- QA's commit eeef5e41, added after my round-1 review at 72a67141, contains only tests: the new `spec/requests/admin/sentry_tests_spec.rb` and one `docs/app_map.yml` line that registers it under `platform` specs. It removes, skips and loosens nothing. Its 4 examples are sound:
  - the exact `RuntimeError` message for an admin;
  - a terms-withdrawn admin is redirected and signed out, and nothing is raised (pins `ensure_eula!` ahead of the raise);
  - a non-admin with a JSON Accept header gets the "Admin: Access Denied" redirect;
  - POST, PATCH, PUT and DELETE each give 404 for an admin.
  They contain no stubs of the code under test. QA's mutation evidence in `## QA` (3 of 4 examples fail on main's app code, and the verb example fails on a `via: :all` route) holds up when read against the routes.
- Locally on 1ebd9a33, run in /home/user/wt/S2F-184: `spec/requests/admin/sentry_tests_spec.rb`, `spec/requests/admin_spec.rb` and `spec/sentry/request_reporting_spec.rb` gave 112 examples, 0 failures. `bin/app-map --check` passed.
- `CI gate` on 1ebd9a3327ab03ca7711c22234d412d3c54e4a99: completed, success.
- `.github/workflows/mutation.yml` is unchanged from round 1: it adds one trigger path and loosens nothing. The gate_integrity hard stop still applies (Scott approved it 2026-12-22T14:34Z, as recorded in `## Risk`).

Optional:
- As in round 1, file a health idea for the order-dependent `spec/sentry/request_reporting_spec.rb:138` (a dead Redis client left behind) and for the `Spot.near` ordering flake.

Review-only principles: 1 ok (fixed test coordinates only, filtered in Sentry specs) · 2 n/a · 3 n/a (no disabled checks) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (QA's spec has no stub of the code under test, and each example fails against a named mutation) · 10 n/a · 11 n/a (no UI) · 12 ok

## QA
History: round 1, head caf35e21, pushed 72a67141 (pass); risk gaps round (this update), QA pushed test-only commit eeef5e41 (re-score risk on the new head).

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Admin gets the RuntimeError; Sentry transaction `Admin::SentryTestsController#show`; lat/lng filtered | pass | `admin_spec.rb` "still raises the Sentry test error for an admin"; `request_reporting_spec.rb` (transaction, URL without query, secrets absent); `error_context_spec.rb`; `structured_log_spec.rb` (route `admin/sentry_tests#show`). Dev (PORT 3047, dev-login admin): `GET /admin/sentry_test` -> 500, log `RuntimeError (This is a test error for Sentry.)` from `Admin::SentryTestsController#show` |
| 2 | Non-admin redirected to root with "Admin: Access Denied", nothing raised or sent to Sentry | pass | `admin_spec.rb` "refuses the Sentry test endpoint to a non-admin..."; route safety net admin sweep. NEW (QA): `request_reporting_spec.rb` "sends no error event when a signed-in non-admin tries the Sentry test endpoint, old or new address" (301 then refusal, transaction recorded, zero error events); it fails against main's app code (404, not 301). Dev (dev-login user): 302 to `/`, root shows "Admin: Access Denied" |
| 3 | Guest sent to sign in, nothing raised | pass | `admin_spec.rb` "sends a guest..."; `request_reporting_spec.rb` "still traces 404 and redirect responses" (no error events). Dev: guest -> 302 `/users/sign_in` |
| 4 | Old `/sentry_test` 301 to `/admin/sentry_test` for everyone, no controller | pass | `admin_spec.rb` "redirects the old /sentry_test address..." (guest, member, admin; query dropped); `route_safety_net_spec.rb` follows it to the refusal. Dev: `/sentry_test?lat=27.95` -> 301 `Location: /admin/sentry_test` for guest, user and admin; `config/routes.rb` uses a routing-level `redirect` |
| 5 | No inherited `sentry_test` action; new controller inherits `Admin::BaseController` | pass | `application_guards_spec.rb` "leaves no sentry_test action on ApplicationController"; `bin/rubocop` clean; CI RuboCop green |
| 6 | Production-mode runtime smoke proves Sentry end to end via the new action | pass | Local run of `ruby script/runtime_smoke.rb sentry` (RAILS_ENV=production, scratch DB, precompiled assets): every check ok, including "/admin/sentry_test is not reachable signed out", admin 500, "RuntimeError raised by Admin::SentryTestsController#show", transaction, no coordinates. CI "Runtime smoke" green on caf35e21 |
| 7 | Route bookkeeping (route_coverage, RouteAccess, sweeps, app map) | pass | `e2e_route_coverage_spec.rb`, `native_variant_sweep_spec.rb`, `location_privacy_sweep_spec.rb` green; `bin/app-map --check` green in CI |
| 8 | Mutation: "Admin gate" subject, every mutant killed; `#sentry_test` dropped from Controller guards | pass | `spec/agent_loop/mutation_spec.rb` 29/0; `bin/mutation-test --subject app/controllers/admin/base_controller.rb` 3/3 killed; `--subject app/controllers/application_controller.rb` reported only the 3 listed equivalents; CI "Mutants of the critical files are killed" 1/4 to 4/4 green |

Other checks: card specs 1118 examples, 0 failures, plus 27/0 in `request_reporting_spec.rb` with the new example. SPEC_CLOCK utc-midnight, month-end, year-end and leap-day each gave 626 examples, 0 failures. Flag: none, so no flag-off check. `ios: false`. On caf35e21, CI gate, Tests accompany code and Changed JS lines are all green.
Gates: `bin/spec-for --no-system` passed (3140 examples, 0 failures, 63 pending). `bin/verify --fast` did not finish: it hit the 9-minute command limit and was killed, so no result. CI gate on the new head is the full proof.

Risk gaps (2026-12-22, head 72a67141 -> eeef5e41, test-only commit pushed): both gaps are closed by the new file `spec/requests/admin/sentry_tests_spec.rb`, which is registered under `platform` specs in `docs/app_map.yml` so that `bin/app-map --check` stays green. It has 4 examples: "raises the exact message alert rules match on, for an admin"; "signs out an admin who has not agreed to the terms instead of raising"; "refuses a non-admin before the action runs, whatever format is asked for" (JSON Accept); "has no route for any other verb, even for an admin" (POST/PATCH/PUT/DELETE -> 404, no raise). The guest, member and old-address examples stay in `admin_spec.rb`, which the new file's header references; nothing was removed. Proven: with the app files reverted to main, 3 of 4 fail. The 4th, the verb example, fails against a `via: :all` route mutation. Further hand mutations: the message (drop the final '.'), `skip_before_action :ensure_eula!`, and `authorize_admin!` allowing any signed-in user each fail one example. Green under SPEC_CLOCK utc-midnight and year-end. `bin/spec-for --no-system`: 3144 examples, 0 failures, 63 pending; Vitest 98/98. Gap check (`confidence_gaps`, past the hard-stop short-circuit): 2 gaps on 72a67141, 0 on eeef5e41. `bin/risk-score` is still `hard_stop` (mutation config, Scott-approved). Changed-line coverage is 100%. The untracked `bun.lock` was left alone.

Verdict: pass

## Risk
Verdict: hard_stop (gate_integrity, Scott-approved). Apart from it: NOT auto_merge yet, because `CI gate` has never run on eeef5e41.
History: round 1, head 72a67141: hard_stop, 2 gaps behind the stop. Round 2 (this one), head eeef5e41 scored against origin/main 5fca45fa: hard_stop, 0 gaps, no CI.

- Tier high, 51 structural points: auth +20 (`app/controllers/application_controller.rb`), config +15 (`config/mutation.yml`), routes +5, admin +5, size +6 (19 files, 213 lines). Script exit 2.
- Changed-line coverage 100% (4/4), tier needs 95%.
- Gaps: none. The script computes no gaps once a stop is found; its gap checks, run separately on this head, return 0.
- Hard stops, gate_integrity only: `.github/workflows/mutation.yml`, `config/mutation.yml`. Scott approved 2026-12-22T14:34Z. The card's stop also names `script/runtime_smoke/sentry_stage.rb` and the route-safety specs, which the script does not flag.
- CI: no check runs and no workflow runs on eeef5e41, more than an hour after the commit. PR 422 is `dirty` (not mergeable): `docs/app_map.yml` conflicts with main. The conflict already exists against 7d1dca60 (merged 17:21Z, before this commit at 18:13Z), and GitHub does not run `pull_request` workflows on a conflicted PR. Actions works (PR 420 has its runs), so the "no CI; local green" fallback does not apply. Waiting will not help. Needs a catch-up merge of main resolving `docs/app_map.yml`, then `CI gate` green on the new head and a re-score. The last green gate was on 72a67141.
- Coverage run: `bin/rspec` without system specs (no Chrome in a cloud session), 5829 examples, 0 failures, 63 pending. This is the branch head alone, not merged with current main. Own SimpleCov name (`risk-s2f184-eeef5e41`), only that entry scored. The untracked `bun.lock` was left alone.

## Conflicts

- 2026-12-22: merged origin/main (5fca45fa, blog sort PR 416) into card/S2F-184-sentry-test-behind-admin with a normal merge commit 1ebd9a33. Conflicted file: `docs/app_map.yml` (1 hunk, same feature's `notes`): main added the docs/env_vars.yml / env_vars_inventory_spec paragraph, this side added the Admin::SentryTestsController paragraph; kept both, main's first. Card Verify specs (admin, request_reporting, error_context, structured_log, route_safety_net, application_guards, e2e_route_coverage, native_variant_sweep, location_privacy_sweep, agent_loop/mutation) plus spec/config/env_vars_inventory_spec.rb: 1143 examples, 0 failures. `bin/app-map --check` pass; `bin/verify --fast` pass. Untracked bun.lock left alone. Pushed.
- Catch-up: not clean (old base ffd1bca8, old head eeef5e41, new main 5fca45fa, new head 1ebd9a33). Reasons from bin/catch-up-check: merging the old head with the new main conflicts (registry docs/app_map.yml changed on both sides: allowed).
- Verdict: resolved
- CI gate on 1ebd9a33: green (2026-12-22 20:10Z).
