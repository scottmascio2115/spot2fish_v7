---
id: S2F-131
title: An end-to-end journey walks the iOS app's pages under its Turbo Native user agent
status: released 
idea: I-092
branch: card/S2F-131-ios-app-variant-journey
depends_on: [S2F-130]   # judge 2026-12-21: serialize e2e/journeys.spec.ts and e2e/support/journey.ts edits (129 -> 130 -> 131)
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-129, S2F-130, S2F-125]   # judge 2026-12-21: journeys.spec.ts/journey.ts; hotwire_native_spec.rb (S2F-125)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, ios, run-app]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 390
---

## Why
The iOS shell is a first-class client: Rails switches to the `:app` variant
(`application.html+app.erb`: no web app bar, no bottom nav, the More tab served by `/menu`)
when the user agent says "Turbo Native". In the browser suite that variant is driven only by
`e2e/gates/third_party.spec.ts` (three pages, a timing gate), never as an angler's journey, so a
native-only layout regression is found by Scott on a phone. Idea I-092, part (3). This card only
adds tests: it pins current behaviour, and does not touch `ios/`.

## Acceptance criteria
1. With the Turbo Native user agent, an angler signs in on `/users/sign_in` and lands on `/feed`;
   the page body has the `hotwire-native` class, renders no web app bar (`.m3-app-bar`) and no
   bottom nav (`.m3-bottom-nav`), shows the feed's type filter, and shows the Mark Spot button.
   Verify: e2e: `e2e/journeys.spec.ts` "iOS app variant: with the Turbo Native user agent, sign in, open feed, spots, a spot, the More menu, Account settings and Skipper; no web nav is rendered" (feed step)
2. Under the same user agent, `/spots` lists the angler's own spot, and opening it shows the
   spot's name, with no web app bar or bottom nav and no "Content missing" frame.
   Verify: e2e: same journey (spots step)
3. `/menu` (the More tab) lists Catches, Trips, Edit Profile and Account settings; following
   "Account settings" opens `/users/edit`, which shows the "Delete Account" button (the in-app
   deletion the App Store requires), with no web nav.
   Verify: e2e: same journey (menu step) · integration: already pinned by `spec/requests/hotwire_native_spec.rb` "GET /menu lists the More-tab destinations with a sign-out control" (asserts `edit_user_registration_path` under the native UA; no new request example)
4. Skipper (`/ai/fishing_guide`) opens under the same user agent with its "Ask Skipper" prompt
   field, no web nav and no Mark Spot button. No prompt is sent.
   Verify: e2e: same journey (Skipper step)
5. The same pages opened with the default (web) user agent by the same angler do render the web
   nav (app bar on desktop, bottom nav on a phone), so the "no web nav" assertions cannot pass
   on a page that never renders nav at all.
   Verify: e2e: same journey (control step: one web-UA page, `/feed`)

## Design decisions
- One new test in `e2e/journeys.spec.ts` inside `test.describe('angler journeys')`, titled as in
  criterion 1. It runs in both journey projects; the user agent, not the viewport, picks the
  variant.
- Export `NATIVE_USER_AGENT` from `e2e/support/journey.ts`, with the same string
  `e2e/gates/third_party.spec.ts` uses (`... Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS;`).
  Do not edit `e2e/gates/third_party.spec.ts` in this card (deduplicating it is out of scope).
- Browser: `signedInPage(browser, anglers.angler, { userAgent: NATIVE_USER_AGENT })`. If the
  shared `signIn` helper fails under the native sign-in form, add a small native-aware sign-in in
  the test rather than changing `signIn` for every journey.
- Anglers and data: `seedAnglers(run, [{ key: 'angler' }])` and one private spot via
  `backdoor('spot', { user_id, name: <run-unique>, lat, long, visibility: 'private', city, state })`
  (a city skips geocoding).
- Navigate with `page.goto` between pages: the native tabs are the shell's, not HTML, so there is
  no in-page nav to click. Within `/menu`, click the "Account settings" link.
- One helper in the test asserts the "native chrome" facts for each page:
  `body.hotwire-native`, `.m3-app-bar` count 0, `.m3-bottom-nav` count 0, `expectNoBrokenFrame`.
- Criterion 5 uses a second, web-UA context for the same angler (`signedInPage` without
  `userAgent`) and asserts `.m3-app-bar__nav` (desktop) or `.m3-bottom-nav` (mobile, `isMobile`)
  is visible.
- Writes: sign-in and Skipper's first open (which creates a chat row) write to the database, so
  this is a journey, CI e2e database only (`E2E_JOURNEYS=1`); never in `e2e/pages.spec.ts`,
  `e2e/smoke.spec.ts` or other read-safe specs run against production. No Azure call is made
  (no prompt), and the stub server would answer one anyway.
- If any criterion fails against current code, do not change app code and do not skip or weaken
  the step: record it under `## Dev` as a finding, set the card to `blocked`, and the refiner writes
  a fix card. Never delete or skip an existing test.

## Out of scope
- Anything under `ios/` (Swift, XCUITest, path configuration): `app_store` hard stop, and
  `bin/ios-test` needs Scott's machine.
- Bridge components' behaviour (geolocation, map picker, push token): they need the shell.
- Account deletion under the native user agent (S2F-129 covers the web deletion journey; the
  native redirect is pinned in `spec/requests/account_deletion_spec.rb`).
- The request-level sweep of every signed-in page under the native UA (idea I-093, its own card).
- `e2e/route_coverage.yml`, `.github/`, `bin/verify`, gate scripts, `.claude/`, any `app/` change.

## Notes for the developer
- Files: `e2e/journeys.spec.ts`, `e2e/support/journey.ts`; possibly
  `spec/requests/hotwire_native_spec.rb` (feature `ios` in `docs/app_map.yml`).
- Code facts: `application.html+app.erb` renders no `layouts/nav_bar` or `shared/bottom_nav`,
  puts `hotwire-native` on `<body>`, renders `spots/mark_spot_fab` when
  `show_mark_spot_fab?` (hidden on Skipper, `controller_path == 'ai'`, and on new/edit/create/update);
  `app_aware_frame_tag` drops Turbo frames in the app variant; `after_sign_in_path_for` is `/feed`
  for both variants; `MenuController#show` renders `app/views/menu/show.html.erb`.
- The onboarding tour is pre-completed by `seedAnglers` (tour defaults on), so its overlay does not
  cover the feed.
- Third-party traffic (map tiles, Google Maps) is refused by `newVisitor`; `google_maps_needed?` is
  already false for native spots pages.
- Invariants: spot privacy (the angler views their own spot; assert the name, never coordinates),
  feed seed/anchor (a single fresh `/feed` load; no paging), Skipper prompt caps (no prompt sent),
  `ensure_eula!` (seeded angler has agreed to terms).

## Log
- 2026-12-21 refiner: created from I-092 (3)
- 2026-12-21 judge: approve (gate 1 round 1): 5 observable criteria with real Verifies (e2e/journeys.spec.ts, existing spec/requests/hotwire_native_spec.rb example); web-UA control step stops vacuous 'no nav' passes; nothing under ios/ (ios: false correct), no Skipper prompt sent, journey projects only; flag none, no migration, hard_stop []; invariants named (spot privacy, seed/anchor, Skipper caps, ensure_eula!). Judge set depends_on [S2F-130] and added overlap S2F-125.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/390 (branch `card/S2F-131-ios-app-variant-journey` from origin/main 88bf2926; head d9b05ce1)
- Quick checks passed 2026-12-21: `bin/verify --fast`, `bin/lint` (ERB lint, ESLint, tsc over e2e, migration guard), `bin/tests-accompany-code --base origin/main` (no behaviour change in app/ or lib/), `bin/app-map --check`.
- CI gate on d9b05ce1: green (completed success, 2026-12-21).
- e2e: `bin/e2e e2e/journeys.spec.ts -g "iOS app variant"`: 2 passed (journeys-desktop, journeys-mobile), and 10/10 with `--repeat-each 5 --retries 0`. This was run with a copy of bin/e2e patched for the worktree path and the stub port, with PORT=3131, E2E_STUB_PORT=4530 and E2E_BACKDOOR_PORT=4531.
- Red first: this card only adds tests and pins today's behaviour, so the journey passed on its first run against unchanged code. To show that each step can fail, I broke the behaviour by hand (never committed; `git checkout -- app` after each run) and ran `bin/e2e e2e/journeys.spec.ts -g "iOS app variant" --project journeys-desktop --retries 0`:
  - `request.variant = :app` removed (ApplicationController) -> `Error: /feed: body has the hotwire-native class` (received `"has-bottom-nav has-mark-spot-fab"`)
  - `shared/bottom_nav` rendered in `application.html+app.erb` -> `Error: /feed: no web bottom nav` (Expected: 0, Received: 1)
  - "Delete Account" renamed in `devise/registrations/edit` -> `expect(app.getByRole('button', { name: /delete account/i })).toBeVisible()`: element(s) not found
  - `controller_path == 'ai'` guard removed from `show_mark_spot_fab?` -> Skipper step `expect(markSpot(app)).toHaveCount(0)`: Expected 0, Received 1
  - `layouts/nav_bar` removed from the web layout -> control step `expect(web.locator('.m3-app-bar__nav')).toBeVisible()`: element(s) not found
- SPEC_CLOCK: not applicable. No RSpec was added, and the journey creates no dated records.
- Files: `e2e/journeys.spec.ts` (new journey + `NATIVE_USER_AGENT` import), `e2e/support/journey.ts` (exports `NATIVE_USER_AGENT`), `docs/app_map.yml` (feature `ios`: `e2e/journeys.spec.ts` in specs, plus a note).
- Criteria: 1 to 5 are the feed, spots, menu, Skipper and control steps of the one journey. Criterion 3's integration check is the existing `spec/requests/hotwire_native_spec.rb` example; no request example was added, as the card says.
- App bugs found: none. Every criterion passes against current code.
- For the reviewer: the backdoor spot uses visibility `private_spot` (the enum value; the card's "private" is shorthand). The spot is opened by clicking its card's `a[href="/spots/<id>"]`. The page is asserted by name only, never by coordinates. Sign-in uses the shared `signedInPage` with `{ userAgent: NATIVE_USER_AGENT }`, which worked unchanged under the native UA, so no native-aware sign-in was needed. Skipper's first open creates a chat row; no prompt is sent.

## Review
Verdict: approve

Reviewed `git diff 88bf2926 d9b05ce1` (merge-base = main 88bf2926, head d9b05ce1): `docs/app_map.yml`, `e2e/journeys.spec.ts`, `e2e/support/journey.ts`. Nothing under `ios/`, `.github/`, `script/ci/` or `bin/ci-*`; no `app/` change. CI gate on d9b05ce1: completed/success (Playwright e2e, which runs with `E2E_JOURNEYS=1`, succeeded).

Findings: none.

- Criteria 1-5 each map to a step of the one journey with real assertions: `body.hotwire-native`, `.m3-app-bar`/`.m3-bottom-nav` count 0 and `expectNoBrokenFrame` on every page; feed filter (`aria-label='Filter feed by type'`) and `.m3-fab--mark-spot` on /feed; own private spot listed and opened by name (no coordinates asserted); /menu items + Account settings -> /users/edit "Delete Account" button; Skipper `md-outlined-text-field#prompt-input[label="Ask Skipper"]` with no FAB, no prompt sent; web-UA control asserts `.m3-app-bar__nav` (desktop) / `.m3-bottom-nav` (mobile) visible and no `hotwire-native`. Selectors match the views at d9b05ce1.
- `NATIVE_USER_AGENT` is byte-identical to `NATIVE_AGENT` in `e2e/gates/third_party.spec.ts`; that file is untouched, as the card requires. `signedInPage` already accepts `userAgent` via `VisitorOptions`.
- Red first: tests-only card that pins current behaviour; `## Dev` lists a hand-made break per step and the resulting failure, which is the honest form for a pin. No route added (route_coverage n/a), no request/unit spec required.
- Writes (sign-in, Skipper's first-open chat row) stay in the journeys project (CI e2e DB only). Idea source: maintainer (check 7 n/a).
- `docs/app_map.yml`: `e2e/journeys.spec.ts` added to the `ios` feature's specs, with an accurate note.

Optional: the two browser contexts opened by `signedInPage` are not closed explicitly (matches the other journeys in the file).

Review-only principles: 1 ok (name only, no coordinates in assertions or URLs beyond the spot id path); 2 n/a; 3 n/a (no disabled checks); 4 n/a (no AzureService path, no prompt sent); 5 n/a; 6 ok (single fresh /feed load, no paging); 7 n/a; 8 n/a; 9 ok (each step shown to fail under a hand-made break; no stubs replace what is under test); 10 n/a; 11 ok (runs in journeys-desktop and journeys-mobile; no new UI); 12 ok.

## QA
History: 2026-12-21 QA round 1 on d9b05ce1 -> pushed 47876836 (tests only); CI gate on 47876836 completed/success (Playwright e2e success).

Worktree `/home/user/wt/S2F-131`, branch head d9b05ce1 at start. e2e via a copy of bin/e2e pointed at this worktree (PORT=3132, E2E_STUB_PORT=4630, E2E_BACKDOOR_PORT=4631).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Native UA sign-in lands on /feed; `hotwire-native`, no app bar / bottom nav, type filter, Mark Spot | pass | `e2e/journeys.spec.ts` "iOS app variant: with the Turbo Native user agent, sign in, ..." feed step, journeys-desktop + journeys-mobile, 6/6 with `--repeat-each 3 --retries 0` |
| 2 | /spots lists own private spot; opens to its name; no web nav, no "Content missing" | pass | same journey, spots step (asserts name only, no coordinates) |
| 3 | /menu lists Catches, Trips, Edit Profile, Account settings; Account settings -> /users/edit with "Delete Account"; no web nav | pass | same journey, menu step; `spec/requests/hotwire_native_spec.rb` "lists the More-tab destinations with a sign-out control" 1 example, 0 failures |
| 4 | Skipper opens with "Ask Skipper" field, no web nav, no Mark Spot; no prompt sent | pass | same journey, Skipper step (no prompt submitted in the test) |
| 5 | Web UA control for same angler renders web nav (app bar desktop, bottom nav mobile) | pass | same journey, control step in both projects |

Added by QA (independent unhappy paths, commit 47876836, tests only): `e2e/journeys.spec.ts` "iOS app variant: signed out goes to sign-in, another angler's private spot stays hidden, and the More menu has no Admin entry". It checks that a signed-out native visitor to /feed lands on /users/sign_in in the app layout; that another angler's private spot is not listed on /spots under the native UA; that `/spots/<private id>` and `/spots/<missing id>` both redirect to /spots with "Record not found" and never show the name; that a plain angler's /menu has no `/admin` link but does have Sign Out; and that the owner, with the same UA, opens the spot. 6/6 passed (both projects, `--repeat-each 3`). I checked that it can fail by breaking the app by hand (each change reverted, nothing committed): with `if true` in place of the menu's `admin?` guard it failed (Admin link Expected 0, Received 1), and with the `viewable_by?` raise removed it failed (`/spots/:private goes back to the list`). Note: a refused spot redirects (302 to /spots) and does not return 404. That is `ApplicationController#record_not_found` working as intended, not a bug.

Flag: none. iOS: false (no native criteria). SPEC_CLOCK: no RSpec added. `hotwire_native_spec.rb` passed under `utc-midnight` and `leap-day` (29 examples, 0 failures each). The journeys create no dated records.
Mutation: no file in `config/mutation.yml` touched (e2e and docs only).
Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (passed), eslint + `tsc -p e2e` on the journey file (clean). Full `bin/verify` not run (CI gate is the full run).

Verdict: pass

## Risk
History: none (first round).

Verdict: auto_merge
Tier: low. Structural points: 6 (size only: 3 files, 144 lines). Hard stops: none. Gaps: 0.
Changed-line coverage: 100% (0 of 0 executable Ruby lines; the diff is `e2e/journeys.spec.ts`, `e2e/support/journey.ts` and `docs/app_map.yml`, no Ruby), tier needs 80%. No Ruby was changed, so `bin/rspec` coverage was not regenerated.
CI gate: success on 47876836 (Playwright e2e success, per QA round 1).
Sanity check: tests and a map line only; no app code, routes, schema, privacy or AI surface touched. No raise.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 390), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
