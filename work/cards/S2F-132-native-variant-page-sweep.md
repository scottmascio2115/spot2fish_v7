---
id: S2F-132
title: Every page the iOS app can open is proven to render in the app layout
status: released
idea: I-093
branch: card/S2F-132-native-variant-page-sweep
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-123, S2F-126, S2F-127, S2F-128, S2F-135]   # judge 2026-12-21: docs/app_map.yml; S2F-135 added by refiner 2026-12-21 (split from S2F-128)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, ios, spot-privacy]
attempts: { review: 0, qa: 1, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 371
---

## Why
The iOS app is a first-class client, but every route-level sweep in `spec/routing/`
(route safety net, ownership, location privacy, native CSRF) sends the web user agent
for its page loads. `spec/requests/hotwire_native_spec.rb` checks the `:app` layout on
only a handful of pages (feed, FAQ, public spots, 404, sign-in, configurations). A view,
partial or helper that raises only under `application.html+app.erb` or
`public.html+app.erb` (or a `*.html+app.erb` view override) would pass the whole suite
and reach the App Store build. Idea I-093, Scott's request for a complete test suite.

This card adds tests only. It pins current behaviour; any real failure it finds is
recorded, not fixed (see Design decisions).

## Acceptance criteria
1. Signed in as an angler who owns the records, every app GET route answers 2xx or 3xx
   (never 4xx/5xx other than those listed in `KNOWN_NATIVE_FAILURES`) when requested with
   the Turbo Native user agent.
   Verify: integration: `spec/routing/native_variant_sweep_spec.rb` "<controller#action> renders under the iOS app user agent" (one example per entry in `pages`)
2. Every such response that is HTML rendered in the application or public layout carries
   the native body marker (`<body ... class="... hotwire-native ...">`) and contains none of
   the web chrome: no `class="m3-app-bar"`, no `m3-public-nav`, no `m3-public-footer`.
   Verify: integration: `spec/routing/native_variant_sweep_spec.rb` same per-route examples (the chrome check runs inside them)
3. The sweep covers every app GET route: a GET route added to `config/routes.rb` without an
   entry in `pages` (or in the explicit `NOT_SWEPT` list with a reason) fails the suite, and
   an entry naming a route that no longer exists fails it too.
   Verify: integration: `spec/routing/native_variant_sweep_spec.rb` "covers every GET route of the app"
4. The sweep proves it really runs in the app variant: the feed under the native UA has the
   `hotwire-native` body class and the `bridge--push-token` element, while the same request
   with the web UA has `m3-app-bar` and no `hotwire-native`.
   Verify: integration: `spec/routing/native_variant_sweep_spec.rb` "the sweep itself really switches to the app variant"
5. The sweep's requests do not count toward per-action route coverage.
   Verify: integration: the describe block is tagged `:route_sweep` (checked by review; `spec/support/route_coverage.rb` reads the tag)
6. If `KNOWN_NATIVE_FAILURES` is non-empty, each listed route still fails under the native
   UA (so the list cannot go stale once someone fixes the page), and still succeeds under the
   web UA (so it really is a native-only failure).
   Verify: integration: `spec/routing/native_variant_sweep_spec.rb` "<key> is a known native-only failure" (only generated when the list has entries)

## Design decisions
- New file `spec/routing/native_variant_sweep_spec.rb`, `RSpec.describe '...', :route_sweep, type: :request`,
  modelled on `spec/routing/location_privacy_sweep_spec.rb`: a local `pages` hash of
  `'controller#action' => lambda { [paths] }` built from factory records, plus a completeness
  example over `RouteCoverage.entries.select { |e| e.verb == 'GET' }` minus
  `RouteCoverage.framework?` keys. Keep its own `pages` hash; do not refactor or edit the
  location-privacy sweep or any other existing spec.
- User agent: `CsrfProbe::Sweep::NATIVE_UA` (the same string the CSRF sweep uses), sent as
  the `User-Agent` header on every request.
- Who signs in: one `owner` user who owns a private spot, a public spot, a public catch with
  photo (so its trophy exists), a post, a trip with spots, a comment and a spot report, so
  `show`/`edit` pages of owned records render for real (200) instead of being refused.
  Admin routes (`admin/*`) are requested as a separate `create(:user, :admin)`.
  Devise routes that only answer signed-out (`users/sessions#new`, `users/registrations#new`,
  `users/passwords#new|edit`, `users/confirmations#new|show`) are requested signed in and
  must still be 2xx/3xx (a redirect is the expected answer); do not add a signed-out pass.
- Status rule: `response.status` in 200..399. A 3xx is accepted without following it.
- Chrome rule applies only when `response.media_type == 'text/html'`, status is 200, and the
  page is rendered by the application or public layout. Not applied to: admin pages (the
  `admin` layout has no `+app` variant and renders `layouts/nav_bar` by design today),
  `home` layout pages (`home#*`, `unsubscribes#show`: no nav at all), and non-HTML routes
  (`sitemap#index`, `public_spots#map_data`, `revisions#show`, `readiness#show`,
  `configurations#ios_v1`, `well_known#aasa`). Encode this as a small `NO_CHROME_CHECK` set
  in the spec, each entry with a one-line reason.
- `NOT_SWEPT` (hash, reason per entry) is allowed only for routes that cannot be requested
  meaningfully (expected: `application#sentry_test`, which raises on purpose). Keep it as
  short as possible; every other GET route goes in `pages`.
- When a route fails under the native UA (5xx, or 4xx that the web UA does not also return):
  do NOT fix app code, do NOT skip or `pending` the example. Move it to
  `KNOWN_NATIVE_FAILURES` (`'controller#action' => 'what breaks, seen YYYY-MM-DD'`), which
  generates the criterion-6 example, and write the failure under `## Dev` in this card so the
  orchestrator files a health idea for the fix.
- N+1: prosopite stays on. If a page raises an N+1 only under the native variant, that is a
  real finding: treat it as a known failure as above, never tag `allow_n_plus_one`.
- Add the new spec to the `ios` feature's `specs:` in `docs/app_map.yml` (it is already under
  the `spec/routing/**` glob of the route-safety feature; list it explicitly next to
  `spec/routing/native_csrf_sweep_spec.rb`), so `bin/app-map --check` stays green.
- No e2e (Playwright) test: nothing a person sees changes. Browser coverage of the variant
  already lives in `spec/system/native_app_variant_spec.rb`.
- Judge: criterion 5 (`:route_sweep` tag) is accepted as written: the tag exists in spec/support/route_coverage.rb:247, and its Verify names the real spec file. `KNOWN_NATIVE_FAILURES` is not a skip: each entry runs an inverted assertion (still fails native, still passes web), so it is not gate_integrity; it must not be used for a failure the web UA shares.

## Out of scope
- Fixing any page that fails under the native UA (recorded as a note, separate health card).
- An `admin.html+app.erb` layout or any other new view variant.
- Signed-out (guest) native sweep of public pages; `hotwire_native_spec.rb` covers the
  public layout and could be a later card.
- State-changing routes (the CSRF sweep covers them).
- Anything under `ios/`, `.github/`, `bin/`, `script/`, `.claude/`, `spec/coverage/floor.rb`.

## Notes for the developer
- Files: `spec/routing/native_variant_sweep_spec.rb` (new), `docs/app_map.yml` (one line).
  Read first: `spec/routing/location_privacy_sweep_spec.rb` (record set-up and `pages` map to
  copy the paths from), `spec/support/route_coverage.rb` (`Entry`, `entries`, `framework?`),
  `spec/support/csrf_probe.rb` (`NATIVE_UA`), `app/controllers/application_controller.rb`
  (`set_app_variant`), `app/views/layouts/application.html+app.erb`, `public.html+app.erb`.
- Invariants: `ensure_eula!` applies (factory users must have agreed to terms, as in the
  other sweeps); N+1 guard (prosopite raises in test); spot privacy is not asserted here (the
  owner sees exact coordinates legitimately), so do not reuse the leak check.
- `bite_mode#show` needs `spot_id`; `trips#forecast` hits the NWS client (stubbed by
  `spec/support/nws_stub.rb`); `blog#show` expands to every published post; `unsubscribes#show`
  needs a token from `owner.generate_token_for(:unsubscribe)`.
- `ApplicationController` rescues `RecordNotFound` with a redirect, so a wrong id shows up as
  a 302, not a 404: use real records so a 302 means what it should.
- Known today (finding, not a fix): admin pages under the native UA render the web nav bar
  because `layouts/admin.html.erb` has no `+app` variant.
- Runtime: one example per route keeps failures named; expect ~90 examples, fast (request
  specs only). Run with `bin/rspec spec/routing/native_variant_sweep_spec.rb`.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: approve (gate 1 round 1): 6 observable criteria, all in the new spec/routing/native_variant_sweep_spec.rb with a completeness check over RouteCoverage; failures recorded as findings, never fixed, skipped or allowlisted for N+1; CsrfProbe::Sweep::NATIVE_UA exists (spec/support/csrf_probe.rb:28); flag none, no migration, hard_stop []; invariants named (ensure_eula!, prosopite). Judge filled overlaps [S2F-123, S2F-126, S2F-127, S2F-128] (docs/app_map.yml).

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
Round 2 (2026-12-21), fixing QA round 1.
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/371 (head eb1abd0a492a17a1e0205c2e028e5838125750e5; merged origin/main into the branch first, no rebase)
- Quick checks passed 2026-12-21: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/rubocop` on the spec. Sweep 71 examples, 0 failures; also 71/0 with `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day.
- CI gate on eb1abd0: green (completed success, 2026-12-21).
- Files: `spec/routing/native_variant_sweep_spec.rb` only.

Answer to QA finding 1 (criterion 6: a raising page raised through `native_get`; Devise sign-in lost after a raising request):
- New `native_status(path)`: runs the native request and counts any `StandardError` as 500 (request specs re-raise because `show_exceptions = :rescuable`), with a comment saying why.
- The criterion-6 example signs in again before every native request and before every web request (`signed_in_get`), since a request that raised never writes the Devise session back.
- New `expect_still_signed_in`: the web leg of criterion 6 and every per-route example fail if the response redirects to `new_user_session_url` (this also catches the native terms gate, which signs out and redirects there). This is QA's first optional point too.
- QA's three repro cases, run by hand with a throwaway script (adds `app/views/menu/show.html+app.erb` with `<% raise %>` or a raise in `menu/show.html.erb`, sets `known_native_failures = { 'menu#show' => 'probe' }`, runs `-e "menu#show is a known native-only failure"`, then restores; nothing committed):
  - native-only raise, listed: before the fix `ActionView::Template::Error: native only` (error); after: `1 example, 0 failures` (pass).
  - page fixed but still listed: before and after `menu#show renders in the app now (was: probe); remove it from known_native_failures` (fail, as wanted).
  - raise shared with web, listed: after the fix it fails on the web leg (`ActionView::Template::Error: shared`). With the re-sign-in removed by hand, the web leg gets the 302 to sign-in that QA described, and the new guard fails it: `menu#show: GET /menu sent the requester to sign in (session or terms lost)`. Before the guard that 302 counted as a pass.
- Optional points also done: the chrome markers are now regexes, so `class="m3-app-bar m3-app-bar--x"` still counts as web chrome (checked by hand: nav bar with a modifier class added to `application.html+app.erb` makes `feed#index renders under the iOS app user agent` fail); `native_ua` is a single `let` used everywhere.
- Unchanged from round 1: `known_native_failures` is still empty (no native-only failure found), so no criterion-6 example runs in CI; the I-095 trips#show N+1 finding (shared with web) still stands.

Round 1 (2026-12-21, head 65d4eb4):
- Red first: this card only adds tests and pins today's behaviour, so the spec was green on first run against unchanged code. Each check was shown red by breaking the behaviour by hand (never committed):
  - `request.variant = :app` removed from `ApplicationController#set_app_variant` -> `bin/rspec spec/routing/native_variant_sweep_spec.rb`: `profiles#show: GET /profiles/1 has no hotwire-native body class in the app` (and the same on every app-layout page)
  - extra route `get 'probe_page', to: 'menu#probe'` -> "covers every GET route": `Add to pages (or not_swept with a reason) ...: menu#probe`
  - stale entry `'menu#gone'` in `pages` -> "covers every GET route": `No such GET route, remove from ...: menu#gone`
  - `known_native_failures = { 'menu#show' => 'probe' }` -> "menu#show is a known native-only failure": `menu#show renders in the app now (was: probe); remove it from known_native_failures`
  - round 2 adds: the native-only raise and the lost-session cases above.
- e2e: none (card: no visible change).
- `not_swept` has only `application#sentry_test`. `no_chrome_check` holds the card's list plus `trips#forecast` (a turbo-frame fragment rendered with `layout: false`, so it has no body tag).
- Finding (now I-095, shared with web, NOT native-only): `GET /trips/:id` for the owner of a trip with 2+ spots raises `Prosopite::NPlusOneQueriesError` under the web UA too (`trips/show.html.erb:35` -> `spots/_spot` per spot). So the sweep's trip has one spot, with a comment in the spec saying why.
- Env notes: the worktree needs `yarn build && yarn build:css` (otherwise every layout raises `LoadError sassc`), Ruby from `/opt/rbenv/versions/3.4.13/bin`, and `LANG=C.UTF-8`.

## Review
History: round 1 (2026-12-21, head 65d4eb43) approve, 0 findings. Round 2 (2026-12-21, head eb1abd0a) approve, 0 findings (full review below).

Round 3 (2026-12-21), catch-up identity check.
Diff identity: same. Old base 0bb0e761, old head eb1abd0a; new main 9bfd492c, new head 2d786fac (merge commit of origin/main). `bin/catch-up-check`: clean (docs/app_map.yml changed on both sides: allowed). Checked by hand too: `spec/routing/native_variant_sweep_spec.rb` diff byte-identical apart from `index` lines (288 lines added, both sides); `docs/app_map.yml` card lines identical (the single added line `- spec/routing/native_variant_sweep_spec.rb` under `ios` specs, now at line 1112). Same two files, nothing else in the card's diff.
Verdict: approve (earlier verdict kept)

Round 2 detail (2026-12-21), main 0bb0e761, head eb1abd0a, merge-base 0bb0e761. Full review (QA fixes plus a merge, not a catch-up-only identity check).
Round 2 verdict: approve

Findings: none blocking.

Checked:
- Diff against the merge-base is still only `spec/routing/native_variant_sweep_spec.rb` (new) and one `docs/app_map.yml` line under `ios` specs. The merge commit 406535c9 brings in nothing beyond main. No app, CI, bin, script or `.github/` change; no coverage skips, no `config/mutation.yml` change.
- QA finding 1 is fixed. `native_status` (spec:182) counts a raised `StandardError` as 500; RSpec expectation errors are not `StandardError`, so they are not swallowed. The criterion-6 example signs in again before each native and each web request (spec:242, 250), and `expect_still_signed_in` (spec:197) fails a redirect to sign-in. I re-ran QA's three cases in my own worktree (throwaway edits, restored): native-only raise in `menu/show.html+app.erb` listed -> `1 example, 0 failures`; page fixed but listed -> fails with "renders in the app now (was: probe)"; raise shared with web, listed -> fails on the web leg (`ActionView::Template::Error`). Criterion 6 now behaves in all three directions.
- Criteria 1-5 unchanged from round 1 and still hold. The per-route examples also gained the sign-in guard (spec:210). The chrome markers are now regexes that tolerate modifier classes (spec:218).
- `bin/rspec spec/routing/native_variant_sweep_spec.rb`: 71 examples, 0 failures (own test DB spot2fish_test_rev132). `bin/rubocop` on the spec: no offenses. `bin/app-map --check`: OK.
- CI gate on eb1abd0a: completed, success.
- Test-driven: tests-only card; `## Dev` has a red-by-hand line for each check, including the round-2 cases. No e2e needed (card), no new GET route.

Optional:
- spec:266 (`really switches to the app variant`) still uses the exact string `'class="m3-app-bar"'` for the native-side negative check; using the same regex as `expect_app_layout` would keep the two consistent.
- spec:152 says the two-spot N+1 is "recorded on card S2F-132"; naming I-095 would point a reader to the follow-up.

Review-only principles: 1 ok (owner sees own coordinates legitimately; no new coordinate output), 2 n/a, 3 ok (no disabled checks; prosopite stays on), 4 n/a, 5 n/a, 6 n/a (feed only requested), 7 n/a, 8 n/a, 9 ok (each check shown red by hand; the only stub is the external NWS client), 10 n/a, 11 n/a (no UI), 12 ok (fictitious display names; no personal data in commits or comments).

## QA
History: round 1 (2026-12-21, head 65d4eb43) fail on criterion 6 (a page that raised broke the known-failure example; lost Devise session made shared failures pass).

Round 2 (2026-12-21), head eb1abd0a, worktree /home/user/wt/qa2-S2F-132, test DB spot2fish_test_qa132. No tests pushed (card is tests-only; nothing missing found).

| # | Result | Evidence |
|---|--------|----------|
| 1 | pass | `bin/rspec spec/routing/native_variant_sweep_spec.rb`: 71 examples, 0 failures. The per-route examples now also fail a redirect to sign-in (`expect_still_signed_in`). Round-1 request log (90 requests, none to sign-in/EULA) still applies; only the spec's helpers changed. |
| 2 | pass | Round-1 mutations (nav bar in `application.html+app.erb`, footer in `public.html+app.erb`, body class removed) unchanged; markers are now regexes, so modifier classes are also caught. |
| 3 | pass | "covers every GET route of the app" unchanged since round 1 (throwaway route and stale key both made it fail then). |
| 4 | pass | "the sweep itself really switches to the app variant" passes; unchanged since round 1 (no-op `set_app_variant` made it fail). |
| 5 | pass | Outer describe still tagged `:route_sweep` (`spec/support/route_coverage.rb` reads the tag). |
| 6 | pass | Throwaway probes, `known_native_failures = { 'menu#show' => 'probe' }`, all restored (`git status` clean): (A) `<% raise %>` in `app/views/menu/show.html+app.erb` -> "menu#show is a known native-only failure" 1 example, 0 failures; (B) native-only N+1 (`Spot.limit(3).to_a.each { \|s\| s.users.to_a }` appended in the `+app` view): unlisted, the per-route example fails with `Prosopite::NPlusOneQueriesError`; listed, the known-failure example passes, and the whole file is 71/0 (no prosopite or session leak into later examples); (C) page fixed but listed -> fails "menu#show renders in the app now (was: probe)"; (D) raise shared with web, listed -> fails on the web leg (`ActionView::Template::Error`). The list is empty today, so CI runs no criterion-6 example (as the card allows). |

Other checks: `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day all 71/0; clock frozen in `around`. Flag none; `ios: false`; spec-only diff (`spec/routing/native_variant_sweep_spec.rb`, one `docs/app_map.yml` line), so no app run needed. Unhappy paths (signed out, other user's record, blocked) are out of scope by design. CI gate on eb1abd0a: success; Tests accompany code: success; changed-lines coverage and mutation: n/a (no app/lib lines, no `config/mutation.yml` subject).
Ran: `bin/verify --fast` (green, LANG=C.UTF-8) and `bin/spec-for` (no mapped tests for the 2 changed files). Full `bin/verify` not run (CI gate is the full proof).
Optional, not blocking (same as review): spec:266 still uses the exact string `'class="m3-app-bar"'` on the native side of "really switches"; spec:152 could name I-095.

Verdict: pass

## Risk
Verdict: auto_merge
- Tier low, 6 structural points (size: 2 files, 289 lines). Tests and docs/app_map.yml only; no app code, no hard stops.
- Changed-line coverage: 100% (0/0 executable lines changed), tier needs 80%.
- Ran spec/routing/native_variant_sweep_spec.rb locally: 71 examples, 0 failures (whole suite left to CI gate).
- CI gate on eb1abd0a: success; RSpec, RSpec (system), Playwright, RuboCop, Brakeman all success.
- Gaps: none.
- History: round 1 (eb1abd0a: auto_merge/low). Re-score after clean catch-up (head 2d786fac, main 9bfd492c): auto_merge/low, 6 structural points (2 files, 289 lines), changed-line coverage 100% (0/0), tier needs 80%, no hard stops, no gaps; CI gate green on 2d786fac.

## Conflicts
History: 2026-12-21 catch-up 1 (eb1abd0a -> 2d786fac), resolved, clean.

- Files: none conflicted. `git merge origin/main` was a plain auto-merge (main brought S2F-120 production env spec, boot probe, S2F-126 feed sources specs, onboarding tour/turbo-track specs, account deletion specs, coverage floor, `docs/app_map.yml` registry lines).
- Each side: main added specs + registry entries for other cards; this branch adds `spec/routing/native_variant_sweep_spec.rb` + its registry line. No overlap beyond `docs/app_map.yml`, which auto-merged.
- Quick check: `bin/rspec spec/routing/native_variant_sweep_spec.rb` 71 examples, 0 failures; `bin/verify --fast` passed (2278 examples, 0 failures, 63 pending; vitest 43 passed).
- Catch-up: clean (old base 0bb0e761, old head eb1abd0a, new main 9bfd492c, new head 2d786fac). `bin/catch-up-check` exit 0: "registry docs/app_map.yml changed on both sides: allowed".
- Verdict: resolved

## Release
- 2026-12-21: merged PR 371, merge sha 3cf160cba13aae8fc0e4b2a8e35f85b76b95cd03. Previous release v256 (9bfd492ccc24bc81bf93f33e7cf5efb3fe6a9827). Releaser re-checked: QA pass, risk auto_merge/low with hard_stops [] on 2d786fac, CI gate success, slot free, mergeable, up to date with main. Awaiting release-watcher.

Release watch (2026-12-21): Status: released. Release v257 (3cf160cb, live 09:40:11Z), previous v256 (9bfd492c). Gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50772260589 success. Sentry watch healthy in four windows through 10:12Z. No rollback.
