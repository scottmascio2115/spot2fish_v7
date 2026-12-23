---
id: S2F-136
title: Notices shown after a redirect to the landing page (account deleted, signed out) stay on screen
status: released
idea: I-094
branch: card/S2F-136-flash-survives-landing-redirect
depends_on: []
touches_schema: false
ios: false
flag: none              # judge 2026-12-21 (I-094): restores intended behaviour, like S2F-112
hard_stop: []
overlaps: [S2F-129, S2F-130, S2F-131, S2F-125, S2F-123, S2F-126, S2F-127, S2F-128, S2F-132, S2F-135]   # e2e/journeys.spec.ts (129/130/131); application.html.erb read by S2F-125's specs; docs/app_map.yml (123/126/127/128/132/135)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test, run-app]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 376
---

## Why
When an angler deletes their account (the in-app deletion the App Store requires) they land on
`/` with an empty `#flash`. The "Bye! Your account has been successfully cancelled." notice never
shows. S2F-129's journey found this (PR 370, branch `card/S2F-129-account-deletion-journey`, card
`blocked`). Its Playwright trace shows `DELETE /users` 303, then `GET /` 200, then `GET /` 200 again.

Cause, checked in the code. `app/views/layouts/application.html.erb:9` loads `abraham.js` (the
onboarding-tour runtime) with `data-turbo-track="reload"`. `app/views/layouts/home.html.erb` (the
`/` landing page) does not load it. Turbo compares the tracked head elements
(`trackedElementSignature` in `@hotwired/turbo`). If they differ, it throws away the page it just
fetched and does a full reload. The first `GET /` used up the flash, so the reloaded page has
none. Any redirect from an application-layout page to `/` loses its notice the same way. Signing
out does too: `after_sign_out_path_for` is `/` on the web, so "Signed out successfully." is lost.
The unsubscribe notice the idea names is not affected: `HomeController#email` is posted from
`/email_enroll`, which already uses the home layout. That is why the second proof is sign-out.

The same mismatch makes every move from a signed-in page into `/admin` or a public page
(`layouts/admin.html.erb`, `layouts/public.html.erb`, neither of which loads abraham) a double
request. `admin.html.erb` already has a comment explaining why its `admin.js` tag is not tracked,
for exactly this reason.

Idea I-094. Judge card notes in `work/decisions.md` (2026-12-21, I-094).

## Acceptance criteria
1. An angler who deletes their account from Account settings lands on the signed-out home page
   and sees "Bye! Your account has been successfully cancelled." This is S2F-129's journey, which
   fails on `main` today.
   Verify: e2e: S2F-129's `e2e/journeys.spec.ts` "account deletion: an angler deletes their account from Account settings, is signed out, and cannot sign back in; a dismissed confirm deletes nothing", run with `bin/e2e e2e/journeys.spec.ts -g "account deletion"` on a scratch local merge of `card/S2F-129-account-deletion-journey` into this branch. It must pass in both journey projects. Record the result in `## Dev`; QA re-runs it. The journey is not committed here: it lands with S2F-129 (see Design decisions).
2. An angler who signs out from Account settings lands on the signed-out home page and sees
   "Signed out successfully." The browser loads `/` exactly once (one document request for `/`
   after the sign-out, not two).
   Verify: e2e: `e2e/journeys.spec.ts` "landing-page notices: signing out from Account settings shows \"Signed out successfully.\" on / after a single page load" · integration: `spec/requests/turbo_track_spec.rb` "keeps the sign-out notice for the landing page" (`delete destroy_user_session_path` redirects to `root_path` with `flash[:notice]` "Signed out successfully.")
3. Rule: the head elements Turbo tracks (`data-turbo-track="reload"`) are the same set on a
   signed-in web application-layout page (`/feed` and `/users/edit`), the signed-out landing page
   (`/`), a public-layout page (`/discover`, signed out) and `/admin` (signed-in admin). `/feed`
   still loads the `abraham` script in the head, without `defer` and without `data-turbo-track`,
   before the deferred `application` script.
   Verify: integration: `spec/requests/turbo_track_spec.rb` "tracks the same assets on application, home, public and admin layouts" and "loads the tour runtime on the feed untracked and without defer, ahead of the application bundle"
4. The onboarding tour still works when the feed is loaded in full: a new angler who opens
   `/feed` gets the tour, and every existing example in `spec/system/onboarding_tour_spec.rb`
   still passes unchanged.
   Verify: system: `spec/system/onboarding_tour_spec.rb` (all existing examples, unchanged)
5. An admin who has not finished the tour goes from `/admin` to the feed through the nav bar's
   Feed link. That move is now a Turbo visit, not a full reload. It raises no script error, and
   the feed works (the Feed link is active and the feed cards render). The tour does not open on
   that visit. It opens on the next full load of `/feed`.
   Verify: system: `spec/system/onboarding_tour_spec.rb` "arriving at the feed by a Turbo visit from a page without the tour runtime raises no script error and the tour opens on the next full load"
6. The signed-out landing page looks the same as on `main`, at desktop and mobile width.
   Verify: visual: `playwright.visual.config.ts` guest path `/` (visual-reviewer run, base `main` against this branch). No diff beyond the existing masks.

## Design decisions
- The fix is to stop tracking `abraham.js`. In `app/views/layouts/application.html.erb`, remove
  `"data-turbo-track": "reload"` from the `javascript_include_tag "abraham"` line. Keep it where
  it is: non-deferred, ahead of the deferred `application` bundle. Replace its comment with one
  that also says why it is untracked. Model it on the `admin.js` comment in
  `layouts/admin.html.erb`: a tracked tag that exists in one layout only forces a full reload and
  a second request for the page, which consumes the flash.
- Do not change `app/views/layouts/home.html.erb`, `public.html.erb` or `admin.html.erb`. Do not
  load Shepherd or abraham on signed-out pages just to make the layouts match (judge's note).
  Do not change the stylesheet or `application` script tags.
- Do not change `app/views/layouts/application.html+app.erb` (native). It tracks abraham only on
  pages that have a tour, and that is tied to the iOS XCUITest field reads its comment describes.
  Native deletion and sign-out go to `/users/sign_in`, not `/`. Any change there is a separate
  card with `ios: true` (see Out of scope).
- Guard the tour against the new Turbo path. With abraham untracked, a Turbo visit into `/feed`
  from a page that never loaded abraham (`/admin` today, a public page later) makes Turbo append
  `abraham.js` to the head. It loads asynchronously (`activateScriptElement` in Turbo), so the
  body-end inline tour script runs before `Abraham`/`Shepherd` exist. That throws
  `Abraham is not defined`. In `app/views/application/_abraham.html.erb`, wrap everything the
  partial's `<script>` does in `if (window.Abraham && window.Shepherd) { ... }`. Keep it one
  guard: do not queue or retry, and do not change `app/javascript/abraham.js`. On that rare visit
  the tour is skipped, and it opens on the next full load (criterion 5). The fixed choice is to
  skip, not to force a reload.
- Criterion 5's script-error check is done in the page, not through driver logs. Before clicking
  Feed, run `execute_script` to install `window.__errors = []` and a `window` `error` listener
  that pushes the message. A Turbo visit keeps the same document, so the listener survives.
  After the visit, assert `evaluate_script('window.__errors')` is empty. Then `visit feed_path`
  and assert the tour's first step appears. Do not change `spec/support/capybara.rb`. The admin
  is a `create(:user, admin: true)` with no `AbrahamHistory`. The spec runs under the file's
  existing `:onboarding` tag.
- Criterion 2's journey goes in `e2e/journeys.spec.ts`, inside `test.describe('angler journeys')`,
  with the title given. It uses its own angler from `seedAnglers(runId(testInfo), [{ key: 'signout' }])`
  and signs in with `signedInPage`. It `goto`s `/users/edit` and clicks the "Sign out" button
  (the same control the account-security journey uses). It asserts the URL is `/` and calls
  `expectFlash(page, 'Signed out successfully.')`. It counts document requests for path `/`
  (`page.on('request')` filtered to `resourceType() === 'document'`, same origin) from just
  before the click until after the flash assertion, and expects exactly 1. On `main` this test
  fails both ways: no flash, and 2 requests. Do not edit the existing account-security journey.
- Criterion 1 is proved with S2F-129's own journey, not a copy. This card does not add an
  account-deletion journey. The developer and QA run PR 370's journey against a local merge
  (never pushed) and record the command and result. S2F-129 must wait for this card to land:
  the orchestrator sets S2F-129's `depends_on: [S2F-136]`, and S2F-129 then goes green unchanged.
- `spec/requests/turbo_track_spec.rb` is new. Parse each response with `Nokogiri::HTML`. Collect
  `head [data-turbo-track="reload"]` as the `src`/`href` values (sorted) and compare the sets
  across the four layouts. Pages: `/feed` and `/users/edit` (signed in, web user agent), `/` and
  `/discover` (signed out), `/admin` (admin). The angler and admin are factory users with
  `agreed_to_terms: true` (`ensure_eula!`). If `/feed` composes a page that prosopite flags, give
  it a minimal feed (no extra posts). Do not use `allow_n_plus_one`.
- Add `spec/requests/turbo_track_spec.rb` to `ui_shell`'s `specs` in `docs/app_map.yml`.
  Update the `onboarding` feature's `notes`: the runtime is untracked, and on a Turbo visit from
  a page without it the tour waits for the next full load. `bin/app-map --check` must pass.
- `flag: none` (judge). This restores the notice the code already sets. Nothing new is gated.
- Judge: the guard in `_abraham.html.erb` is upheld (2026-12-21). Untracking abraham is the
  minimal fix the idea asked for; the only new path it opens is a Turbo visit into `/feed` from a
  layout without the runtime, and skipping the tour on that visit costs one deferred tour start,
  while forcing a reload there would bring back the double request this card removes. After that
  visit `abraham.js` stays in the head, so later Turbo visits to `/feed` register the tour normally.
  Its late-loading `turbo:load` handlers find an empty registry and do nothing.

## Out of scope
- The deletion cascade, `Users::RegistrationsController#destroy`, Devise configuration and its
  locale strings. Any change there makes the card `user_data_deletion` and sends it back to the judge.
- S2F-129's journey and request specs (they land with S2F-129).
- `application.html+app.erb` / `public.html+app.erb` (native variant). DEFERRED note for the
  orchestrator: in the app variant, moving into or out of the feed also changes the tracked set,
  because abraham is tracked only on tour pages. If that is worth fixing, it is a separate idea
  needing an `ios: true` card and a supervised `bin/ios-test` run.
- Other redirect-to-root notices from the terms gate (`ensure_eula!`) and Turnstile
  (`/?auth=login`). They are fixed by the same change, but this card proves only the two notices
  above.
- `app/javascript/abraham.js`, tour steps (`config/tours/**`), `config/initializers/abraham.rb`.
- `.github/`, `bin/verify`, gate scripts, `.claude/`.

## Notes for the developer
- Files: `app/views/layouts/application.html.erb` (one attribute and its comment),
  `app/views/application/_abraham.html.erb` (one guard), `e2e/journeys.spec.ts` (one journey),
  `spec/requests/turbo_track_spec.rb` (new), `spec/system/onboarding_tour_spec.rb` (one
  example), `docs/app_map.yml`.
- Red first. Criteria 1 and 2 fail on `main` (no flash; two `GET /`). Criterion 3's set
  comparison fails on `main` (abraham is in the `/feed` and `/users/edit` sets only). Criterion 5
  fails once abraham is untracked and before the guard exists. That order shows the guard is
  needed. Criteria 4 and 6 are regression checks.
- Helpers in `e2e/support/journey.ts`: `seedAnglers`, `signedInPage`, `expectFlash`, `runId`.
  Journeys run only under `E2E_JOURNEYS=1` (`bin/e2e`). Do not add the sign-out journey to
  `e2e/pages.spec.ts`, `e2e/smoke.spec.ts` or any spec the production smoke run collects. It
  writes a session, and the smoke account has its own sign-out test.
- Rack::Attack limits sign-ins per address. The new journey uses its own seeded angler, so it
  does not take from the account-security journey's budget.
- `ensure_eula!`: seeded and factory users agree to terms, so no terms page gets in the way.
- N+1: the request spec renders `/feed` and `/admin` under prosopite (it raises in test). Keep
  the data minimal. The change itself adds no queries.
- Untouched invariants: spot privacy (`display_lat/long`), feed seed/anchor (criterion 5 opens
  `/feed` with no `:seed`/`:at`, which is a fresh load), Skipper prompt caps.
- Side effect worth noting in the PR: moving from a signed-in page to `/admin` or a public page
  stops costing a second request.
- Visual check: the signed-out landing `/` is in the visual config's `GUEST_PATHS`. The
  visual-reviewer compares it with `main`. `home.html.erb` does not change, so any diff is a
  finding.

## Log
- 2026-12-21 refiner: created from I-094 following the judge's card notes. The minimal untrack
  opens a Turbo path into `/feed` from `/admin` where the inline tour script would run before
  its runtime loads. The guard in `_abraham.html.erb` (criterion 5) is the fix chosen. The judge
  may overrule it at gate 1. Orchestrator: set S2F-129 `depends_on: [S2F-136]`.
- 2026-12-21 judge: approve (gate 1 round 1): 6 observable criteria with real or card-created Verify paths, one PR, no migration, overlaps filled; refiner's `window.Abraham && window.Shepherd` guard upheld (Judge: line in Design decisions); flag none (restores intended behaviour, like S2F-112); hard_stop [] (no change to the deletion cascade, Devise or native layouts; any such change returns it to the judge as user_data_deletion or ios). Orchestrator: set S2F-129 `depends_on: [S2F-136]`.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/376 (branch `card/S2F-136-flash-survives-landing-redirect`, head `c1378923`), assigned to Scott.
- Quick checks, 2026-12-21: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check` and `bin/test-hygiene` all passed. The new and changed request specs passed under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. They create no dated records. No `app/javascript/` change, so no `yarn test` run (it passed anyway inside `--fast`).
- `CI gate` on `c1378923`: **green**, including `RSpec (system)`, which runs criteria 4 and 5.
- Red first:
  - `bin/rspec spec/requests/turbo_track_spec.rb`, "tracks the same assets ...": `expected: {account: ["/assets/application-….css" ...]} got: {account: ["/assets/abraham-….js", ...]}` (abraham was in the `/feed` and `/users/edit` sets only).
  - `bin/rspec spec/requests/turbo_track_spec.rb`, "loads the tour runtime on the feed untracked ...": `expected ["src", "data-turbo-track"] not to include "data-turbo-track"`.
  - `bin/rspec spec/requests/turbo_track_spec.rb`, "keeps the sign-out notice for the landing page": passed on `main` too. It is an integration pin: the server always set the notice, and the loss happened in the browser.
  - `bin/e2e e2e/journeys.spec.ts -g "landing-page notices"`: failed in both projects with `expected flash Signed out successfully. is not on the page (... element(s) not found)`. A scratch run (not committed) that skipped the flash wait printed `Received array: ["GET fetch", "GET document"]`, so `/` was loaded twice.
  - `bin/rspec spec/requests/onboarding_tour_spec.rb -e "only once the tour runtime"` (unit pin for the guard): `expected "window.abrahamVisible = ..." to start with "if (window.Abraham && window.Shepherd) {"`.
  - Criterion 5 system example: system specs cannot run in this cloud. The installed ChromeDriver 147 does not support the installed Chrome 158 (`SessionNotCreatedError`), and no matching driver can be downloaded. Instead I reproduced the same steps in a scratch Playwright test (not committed: admin with `tour: false`, `/admin`, then the app-bar Feed link, with a window error listener). With abraham untracked and no guard it printed `SCRATCH errors: ["Uncaught ReferenceError: Abraham is not defined"]`. With the guard it printed `[]`, there was no tour on the Turbo visit, and the tour showed on the next `page.goto('/feed')`. CI's `RSpec (system)` ran the real example green.
- `bin/e2e` results after the fix:
  - `-g "landing-page notices"`: passed in journeys-desktop and journeys-mobile.
  - `-g "new angler: sign up"` (which walks the tour): passed in both projects.
  - Criterion 1: `bin/e2e e2e/journeys.spec.ts -g "account deletion"` on a local merge of `origin/card/S2F-129-account-deletion-journey` (`ced9eca4`) into this branch, in a scratch worktree that was removed afterwards and never pushed. **2 passed** (journeys-mobile and journeys-desktop).
- Files: `app/views/layouts/application.html.erb`, `app/views/application/_abraham.html.erb`, `e2e/journeys.spec.ts`, `spec/requests/turbo_track_spec.rb` (new), `spec/requests/onboarding_tour_spec.rb` (one example), `spec/system/onboarding_tour_spec.rb` (one example, outside `across_viewports` because the admin layout's app-bar Feed link is the desktop nav), `docs/app_map.yml` (`ui_shell` specs, `onboarding` notes).
- For the reviewer: two places where I departed from the card's wording:
  1. Criterion 3's public-layout page is `/faq`, not `/discover`. Signed out, `/discover` answers 302 to sign-in, and signed in it renders the application layout. `/faq` is a `BasePublicController` page.
  2. Criterion 2's journey counts loads of `/` whose resource type is `document` **or** `fetch`, and expects exactly one. Turbo follows the sign-out redirect inside its form fetch and renders that response, so the fixed branch makes 0 document requests and `main` makes 1 fetch plus 1 document. Counting documents only, as the card said, would pass on `main` and fail after the fix. The count still means what the criterion asks: `/` is loaded exactly once.

## Review
History: Round 1 (2026-12-21) approve on c1378923 (diff 0bb0e761..c1378923; QA later added test-only e88048e1).
Round 2 (2026-12-21), reviewer: diff-identity check after the clean catch-up merge of S2F-120.

Diff identity: same. Old base 0bb0e761, old head e88048e1, new main 63ef4573, new head dc4dfbd0. `bin/catch-up-check` reports "Catch-up: clean" (exit 0); `git merge-base 63ef4573 dc4dfbd0` = 63ef4573. Both ranges touch the same 7 files with the same counts (217+, 4-): `_abraham.html.erb`, `layouts/application.html.erb`, `docs/app_map.yml`, `e2e/journeys.spec.ts`, `spec/requests/onboarding_tour_spec.rb`, `spec/requests/turbo_track_spec.rb`, `spec/system/onboarding_tour_spec.rb`. S2F-120 changed only `spec/config/*` and `spec/support/boot_probe.rb`, none of them in this card.
`CI gate` on dc4dfbd0: completed, success.

Verdict: approve (round 1 verdict kept)

Findings: none.

Review-only principles: unchanged from round 1: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok

## Visual
Run 1 (2026-12-21), visual-reviewer. Base `origin/main` 0bb0e761 vs branch c1378923. Separate detached worktrees (`/home/user/wt/vis-S2F-136-{main,branch}`), one scratch dev DB `spot2fish_visual_s2f-136` (seeded on main, migrated on branch: no migrations), the same port (3301) for both runs. Screenshots: `/mnt/project-files/feature-loop-2026-12-21/S2F-136/visual/`.

Pages × viewports (desktop Chrome 1280 and Pixel 7): guest `/`, `/discover`; angler `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, plus `VISUAL_PATHS=/faq,/users/edit`; admin `/admin`. That is 24 shots per side.
- `playwright.visual.config.ts` compared the branch against the main baseline twice. **24/24 passed in both runs**, with no diffs. Criterion 6 holds: `/` desktop and mobile match `main`.
- I also checked every shot pixel by pixel (main `main-baseline/` vs branch `branch-capture/`, the branch captured after I added 4 scratch users). Results:
  - 18 shots are identical.
  - **noise**: `/` (both viewports, "Trusted by N anglers" and the stats tile), `/admin` (both, the Total Anglers KPI) and `/profiles` (both, a longer page) show 23 on main and 27 on the branch. Those are my 4 scratch tour users, created between the two captures (`count-noise-montage.png`, main on top, branch below). The pre-scratch Playwright runs had no diff on these pages.
  - **noise**: mobile `/users/edit` has a 50×50 px bbox on the app-bar logo, with no visible difference. It is image decode, and that page passed both Playwright runs.
- Extra, unmasked checks: the main pass masks `.shepherd-element`, so I wrote a scratch spec (not committed) and ran it on both sides (`extra-main/`, `extra-branch/`):
  - The tour on a full load of `/feed` for a new user (`*-feed-tour.png`) is pixel-identical on main and the branch at both viewports. The Shepherd card is centred, with Later/Continue, the M3 filled button and the scrim intact.
  - Sign out from `/users/edit` (`*-signout-landing.png`). **intended** (criterion 2): on the branch the M3 snackbar "Signed out successfully." shows on `/`, desktop and mobile, with one fetch load of `/`. On main there is no notice and the page loads twice (fetch + document). The snackbar sits fixed at the bottom over the form, which is the app's existing flash component and placement (the same as "Signed in successfully." on the feed). Not a breakage.
  - Admin `/admin` to the app-bar Feed link, desktop (`desktop-admin-to-feed.png`). **intended** (criterion 5): on the branch this is a Turbo visit with `window` errors `[]`. The Feed link is active, the feed cards render and there is no tour. The next full load of `/feed` shows the tour (`desktop-admin-feed-fullload.png`). On main the same click full-reloads and the tour opens.
  - Guest `/faq` (public layout) and `/users/edit` are identical on main and the branch.

Breakages: none.

Verdict: pass

## QA
Round 1 (2026-12-21), QA, worktree `/home/user/wt/qa-S2F-136`, branch head `c1378923` (CI gate green), then pushed test-only commit `e88048e1` (orchestrator: re-score risk on the new head).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Account deletion shows "Bye! ..." on `/` | pass | Scratch local merge of `origin/card/S2F-129-account-deletion-journey` (`ced9eca4`) into `c1378923` (merge commit never pushed, reset away afterwards). `bin/e2e e2e/journeys.spec.ts -g "account deletion"`: **2 passed** (journeys-desktop, journeys-mobile). Control: the same merge with `application.html.erb` + `_abraham.html.erb` reverted to `origin/main` fails in both projects (`expected flash Bye! Your account has been successfully cancelled. is not on the page`). |
| 2 | Sign-out shows "Signed out successfully." after one load of `/` | pass | `bin/e2e ... -g "landing-page notices"`: passes both projects; on main views fails both (no flash). `spec/requests/turbo_track_spec.rb` "keeps the sign-out notice" passes (integration pin only; it passes on main too, as the dev says). Manual on dev server (dev login, `/users/edit`, Sign out): one `/` load (`["fetch"]`), flash shown; screenshots `tmp/qa/signout-desktop.png`, `tmp/qa/signout-mobile.png` in the QA worktree. |
| 3 | Same tracked set on application, home, public and admin layouts; abraham untracked, non-deferred, before `application` | pass | `turbo_track_spec.rb` (both named examples) green; 3 of 4 examples fail with views reverted to main. QA added "tracks the landing page set on every other web page a visitor or angler moves between" (sign-in, terms, email_enroll, blog, fish, public spots, spot finder, FAQ, spots index and `/feed?type=public_spots` with the Google Maps script, logbook); it is red on main. Card wording: `/discover` signed out is a 302 to sign-in, so `/faq` stands in (accepted at review). |
| 4 | Tour still works on a full feed load; existing system examples unchanged | pass (CI) | System specs cannot run here; `RSpec (system)` green on `c1378923`. Existing examples in `spec/system/onboarding_tour_spec.rb` are untouched in the diff. Locally `bin/e2e -g "new angler: sign up"` (walks the tour) passed for the dev; QA's journey below shows the tour opening on a full load of `/feed`. |
| 5 | `/admin` -> Feed is a Turbo visit, no script error, tour on the next full load | pass | System example green in CI. QA added the same flow as a Playwright journey at both widths (mobile goes through the nav drawer, which the desktop-only system example does not cover): `e2e/journeys.spec.ts` "landing-page notices: an admin with the tour pending goes from /admin to the feed by a Turbo visit without a script error, and the tour opens on the next full load". Passes both projects. Proven red: guard reverted -> `pageerror` captured (both projects); main views -> a document request for `/feed` (full reload) (both projects). |
| 6 | Landing page `/` unchanged, desktop and mobile | pass | `playwright.visual.config.ts` `guest /` against a dev server on port 3236: baseline captured with main's two views, compared with the branch's: 2 passed, no diff. `home.html.erb` and `home/` views untouched; `/` does not render `_abraham`. |

Unhappy paths: signed out (the guard partial only renders for signed-in users; signed-out pages checked in the tracked-set example), mobile width (both journeys run at mobile), `:app` variant untouched (`application.html+app.erb` not in diff; request spec "also renders the tour in the native app variant" still green). No flag. No dated records in the new specs; `turbo_track_spec.rb` + `onboarding_tour_spec.rb` green under `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day. No file from `config/mutation.yml` in the diff. `Tests accompany code` and `Changed JS lines are tested` green on `c1378923`.

Observation (not this card): `app/views/agentic_flows/show.html.erb` adds a tracked `agentic_flow.css`, so moves into or out of `/agentic-flow` still reload in full and would lose a redirect flash. Possible idea for the orchestrator.

Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system <card files>` (2208 examples, 0 failures; Vitest 89 passed), `bin/test-hygiene`, `bin/rubocop` on the changed spec, ESLint + `tsc` over e2e, and the `bin/e2e` runs above. Full `bin/verify` not run (CI gate on the new head is the full proof).

Verdict: pass

## Risk
Round 2 (2026-12-21), risk-scorer, head `dc4dfbd0` (clean catch-up merge of main 63ef4573).

Verdict: auto_merge
- Tier low, 6 structural points (size only: 7 files, 221 lines). `bin/risk-score` exit 0.
- Changed-line coverage: 100% (0/0 measurable Ruby lines; ERB views, specs, e2e, app_map.yml). Tier needs 80%.
- Ran `bin/spec-for --no-system` (mapped specs): 2232 examples, 0 failures; Vitest 89 passed. System specs not run locally (no matching Chrome driver in this cloud); relied on CI.
- `CI gate` on `dc4dfbd0`: completed, success.
- Hard stops: none. Gaps: none. Diff identity with the round 1 head was confirmed by review.
- History: round 1 (head `e88048e1`): auto_merge/low, no gaps.

## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/376 (branch `card/S2F-136-flash-survives-landing-redirect`, head `c1378923`), assigned to Scott.
- Quick checks, 2026-12-21: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check` and `bin/test-hygiene` all passed. The new and changed request specs passed under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. They create no dated records. No `app/javascript/` change, so no `yarn test` run (it passed anyway inside `--fast`).
- `CI gate` on `c1378923`: **green**, including `RSpec (system)`, which runs criteria 4 and 5.
- Red first:
  - `bin/rspec spec/requests/turbo_track_spec.rb`, "tracks the same assets ...": `expected: {account: ["/assets/application-….css" ...]} got: {account: ["/assets/abraham-….js", ...]}` (abraham was in the `/feed` and `/users/edit` sets only).
  - `bin/rspec spec/requests/turbo_track_spec.rb`, "loads the tour runtime on the feed untracked ...": `expected ["src", "data-turbo-track"] not to include "data-turbo-track"`.
  - `bin/rspec spec/requests/turbo_track_spec.rb`, "keeps the sign-out notice for the landing page": passed on `main` too. It is an integration pin: the server always set the notice, and the loss happened in the browser.
  - `bin/e2e e2e/journeys.spec.ts -g "landing-page notices"`: failed in both projects with `expected flash Signed out successfully. is not on the page (... element(s) not found)`. A scratch run (not committed) that skipped the flash wait printed `Received array: ["GET fetch", "GET document"]`, so `/` was loaded twice.
  - `bin/rspec spec/requests/onboarding_tour_spec.rb -e "only once the tour runtime"` (unit pin for the guard): `expected "window.abrahamVisible = ..." to start with "if (window.Abraham && window.Shepherd) {"`.
  - Criterion 5 system example: system specs cannot run in this cloud. The installed ChromeDriver 147 does not support the installed Chrome 158 (`SessionNotCreatedError`), and no matching driver can be downloaded. Instead I reproduced the same steps in a scratch Playwright test (not committed: admin with `tour: false`, `/admin`, then the app-bar Feed link, with a window error listener). With abraham untracked and no guard it printed `SCRATCH errors: ["Uncaught ReferenceError: Abraham is not defined"]`. With the guard it printed `[]`, there was no tour on the Turbo visit, and the tour showed on the next `page.goto('/feed')`. CI's `RSpec (system)` ran the real example green.
- `bin/e2e` results after the fix:
  - `-g "landing-page notices"`: passed in journeys-desktop and journeys-mobile.
  - `-g "new angler: sign up"` (which walks the tour): passed in both projects.
  - Criterion 1: `bin/e2e e2e/journeys.spec.ts -g "account deletion"` on a local merge of `origin/card/S2F-129-account-deletion-journey` (`ced9eca4`) into this branch, in a scratch worktree that was removed afterwards and never pushed. **2 passed** (journeys-mobile and journeys-desktop).
- Files: `app/views/layouts/application.html.erb`, `app/views/application/_abraham.html.erb`, `e2e/journeys.spec.ts`, `spec/requests/turbo_track_spec.rb` (new), `spec/requests/onboarding_tour_spec.rb` (one example), `spec/system/onboarding_tour_spec.rb` (one example, outside `across_viewports` because the admin layout's app-bar Feed link is the desktop nav), `docs/app_map.yml` (`ui_shell` specs, `onboarding` notes).
- For the reviewer: two places where I departed from the card's wording:
  1. Criterion 3's public-layout page is `/faq`, not `/discover`. Signed out, `/discover` answers 302 to sign-in, and signed in it renders the application layout. `/faq` is a `BasePublicController` page.
  2. Criterion 2's journey counts loads of `/` whose resource type is `document` **or** `fetch`, and expects exactly one. Turbo follows the sign-out redirect inside its form fetch and renders that response, so the fixed branch makes 0 document requests and `main` makes 1 fetch plus 1 document. Counting documents only, as the card said, would pass on `main` and fail after the fix. The count still means what the criterion asks: `/` is loaded exactly once.

## Review
History: Round 1 (2026-12-21) approve on c1378923 (diff 0bb0e761..c1378923; QA later added test-only e88048e1).
Round 2 (2026-12-21), reviewer: diff-identity check after the clean catch-up merge of S2F-120.

Diff identity: same. Old base 0bb0e761, old head e88048e1, new main 63ef4573, new head dc4dfbd0. `bin/catch-up-check` reports "Catch-up: clean" (exit 0); `git merge-base 63ef4573 dc4dfbd0` = 63ef4573. Both ranges touch the same 7 files with the same counts (217+, 4-): `_abraham.html.erb`, `layouts/application.html.erb`, `docs/app_map.yml`, `e2e/journeys.spec.ts`, `spec/requests/onboarding_tour_spec.rb`, `spec/requests/turbo_track_spec.rb`, `spec/system/onboarding_tour_spec.rb`. S2F-120 changed only `spec/config/*` and `spec/support/boot_probe.rb`, none of them in this card.
`CI gate` on dc4dfbd0: completed, success.

Verdict: approve (round 1 verdict kept)

Findings: none.

Review-only principles: unchanged from round 1: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok

## Visual
Run 1 (2026-12-21), visual-reviewer. Base `origin/main` 0bb0e761 vs branch c1378923. Separate detached worktrees (`/home/user/wt/vis-S2F-136-{main,branch}`), one scratch dev DB `spot2fish_visual_s2f-136` (seeded on main, migrated on branch: no migrations), the same port (3301) for both runs. Screenshots: `/mnt/project-files/feature-loop-2026-12-21/S2F-136/visual/`.

Pages × viewports (desktop Chrome 1280 and Pixel 7): guest `/`, `/discover`; angler `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, plus `VISUAL_PATHS=/faq,/users/edit`; admin `/admin`. That is 24 shots per side.
- `playwright.visual.config.ts` compared the branch against the main baseline twice. **24/24 passed in both runs**, with no diffs. Criterion 6 holds: `/` desktop and mobile match `main`.
- I also checked every shot pixel by pixel (main `main-baseline/` vs branch `branch-capture/`, the branch captured after I added 4 scratch users). Results:
  - 18 shots are identical.
  - **noise**: `/` (both viewports, "Trusted by N anglers" and the stats tile), `/admin` (both, the Total Anglers KPI) and `/profiles` (both, a longer page) show 23 on main and 27 on the branch. Those are my 4 scratch tour users, created between the two captures (`count-noise-montage.png`, main on top, branch below). The pre-scratch Playwright runs had no diff on these pages.
  - **noise**: mobile `/users/edit` has a 50×50 px bbox on the app-bar logo, with no visible difference. It is image decode, and that page passed both Playwright runs.
- Extra, unmasked checks: the main pass masks `.shepherd-element`, so I wrote a scratch spec (not committed) and ran it on both sides (`extra-main/`, `extra-branch/`):
  - The tour on a full load of `/feed` for a new user (`*-feed-tour.png`) is pixel-identical on main and the branch at both viewports. The Shepherd card is centred, with Later/Continue, the M3 filled button and the scrim intact.
  - Sign out from `/users/edit` (`*-signout-landing.png`). **intended** (criterion 2): on the branch the M3 snackbar "Signed out successfully." shows on `/`, desktop and mobile, with one fetch load of `/`. On main there is no notice and the page loads twice (fetch + document). The snackbar sits fixed at the bottom over the form, which is the app's existing flash component and placement (the same as "Signed in successfully." on the feed). Not a breakage.
  - Admin `/admin` to the app-bar Feed link, desktop (`desktop-admin-to-feed.png`). **intended** (criterion 5): on the branch this is a Turbo visit with `window` errors `[]`. The Feed link is active, the feed cards render and there is no tour. The next full load of `/feed` shows the tour (`desktop-admin-feed-fullload.png`). On main the same click full-reloads and the tour opens.
  - Guest `/faq` (public layout) and `/users/edit` are identical on main and the branch.

Breakages: none.

Verdict: pass

## QA
Round 1 (2026-12-21), QA, worktree `/home/user/wt/qa-S2F-136`, branch head `c1378923` (CI gate green), then pushed test-only commit `e88048e1` (orchestrator: re-score risk on the new head).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Account deletion shows "Bye! ..." on `/` | pass | Scratch local merge of `origin/card/S2F-129-account-deletion-journey` (`ced9eca4`) into `c1378923` (merge commit never pushed, reset away afterwards). `bin/e2e e2e/journeys.spec.ts -g "account deletion"`: **2 passed** (journeys-desktop, journeys-mobile). Control: the same merge with `application.html.erb` + `_abraham.html.erb` reverted to `origin/main` fails in both projects (`expected flash Bye! Your account has been successfully cancelled. is not on the page`). |
| 2 | Sign-out shows "Signed out successfully." after one load of `/` | pass | `bin/e2e ... -g "landing-page notices"`: passes both projects; on main views fails both (no flash). `spec/requests/turbo_track_spec.rb` "keeps the sign-out notice" passes (integration pin only; it passes on main too, as the dev says). Manual on dev server (dev login, `/users/edit`, Sign out): one `/` load (`["fetch"]`), flash shown; screenshots `tmp/qa/signout-desktop.png`, `tmp/qa/signout-mobile.png` in the QA worktree. |
| 3 | Same tracked set on application, home, public and admin layouts; abraham untracked, non-deferred, before `application` | pass | `turbo_track_spec.rb` (both named examples) green; 3 of 4 examples fail with views reverted to main. QA added "tracks the landing page set on every other web page a visitor or angler moves between" (sign-in, terms, email_enroll, blog, fish, public spots, spot finder, FAQ, spots index and `/feed?type=public_spots` with the Google Maps script, logbook); it is red on main. Card wording: `/discover` signed out is a 302 to sign-in, so `/faq` stands in (accepted at review). |
| 4 | Tour still works on a full feed load; existing system examples unchanged | pass (CI) | System specs cannot run here; `RSpec (system)` green on `c1378923`. Existing examples in `spec/system/onboarding_tour_spec.rb` are untouched in the diff. Locally `bin/e2e -g "new angler: sign up"` (walks the tour) passed for the dev; QA's journey below shows the tour opening on a full load of `/feed`. |
| 5 | `/admin` -> Feed is a Turbo visit, no script error, tour on the next full load | pass | System example green in CI. QA added the same flow as a Playwright journey at both widths (mobile goes through the nav drawer, which the desktop-only system example does not cover): `e2e/journeys.spec.ts` "landing-page notices: an admin with the tour pending goes from /admin to the feed by a Turbo visit without a script error, and the tour opens on the next full load". Passes both projects. Proven red: guard reverted -> `pageerror` captured (both projects); main views -> a document request for `/feed` (full reload) (both projects). |
| 6 | Landing page `/` unchanged, desktop and mobile | pass | `playwright.visual.config.ts` `guest /` against a dev server on port 3236: baseline captured with main's two views, compared with the branch's: 2 passed, no diff. `home.html.erb` and `home/` views untouched; `/` does not render `_abraham`. |

Unhappy paths: signed out (the guard partial only renders for signed-in users; signed-out pages checked in the tracked-set example), mobile width (both journeys run at mobile), `:app` variant untouched (`application.html+app.erb` not in diff; request spec "also renders the tour in the native app variant" still green). No flag. No dated records in the new specs; `turbo_track_spec.rb` + `onboarding_tour_spec.rb` green under `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day. No file from `config/mutation.yml` in the diff. `Tests accompany code` and `Changed JS lines are tested` green on `c1378923`.

Observation (not this card): `app/views/agentic_flows/show.html.erb` adds a tracked `agentic_flow.css`, so moves into or out of `/agentic-flow` still reload in full and would lose a redirect flash. Possible idea for the orchestrator.

Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system <card files>` (2208 examples, 0 failures; Vitest 89 passed), `bin/test-hygiene`, `bin/rubocop` on the changed spec, ESLint + `tsc` over e2e, and the `bin/e2e` runs above. Full `bin/verify` not run (CI gate on the new head is the full proof).

Verdict: pass

## Risk
Round 1 (2026-12-21), risk-scorer, head `e88048e1`.

Verdict: auto_merge
- Tier low, 6 structural points (size only: 7 files, 221 lines). `bin/risk-score` exit 0.
- Changed-line coverage: 100% (0/0 measurable Ruby lines; the changes are two ERB views, specs, e2e and app_map.yml). Tier needs 80%.
- Ran the 99 mapped non-system specs (`bin/app-map specs` for the two views, incl. `turbo_track_spec`, `onboarding_tour_spec`): 0 failures. System specs not run locally (no matching Chrome driver in this cloud); relied on CI.
- `CI gate` on `e88048e1`: success (completed; RSpec, RSpec (system), Playwright e2e, XCUITest, Vitest, lint, brakeman, runtime smoke all part of it).
- Hard stops: none. No schema, auth/Devise, deletion-cascade, spot-coordinate, AI or native-layout file touched.
- Gaps: none. Sanity check: the guard in `_abraham.html.erb` and the untracked tag are each pinned by a request spec, a system example and a Playwright journey, all shown red without the fix.
- History: first scoring round.

## Conflicts
Round 1 (2026-12-21), conflict-resolver. Worktree `/home/user/wt/cu-S2F-136` (detached; `/home/user/wt/S2F-136` holds the branch). Merged `origin/main` 63ef4573 (S2F-120) into e88048e1 with `git merge --no-edit origin/main`, no rebase and no force push. Pushed merge commit `dc4dfbd0` (parents e88048e1, 63ef4573).
- Conflicted files: none. Main changed `spec/config/boot_probe_spec.rb`, `spec/config/production_environment_spec.rb` and `spec/support/boot_probe.rb` (S2F-120: production environment spec). None of them is in this card's diff. No hand edits.
- Quick checks on dc4dfbd0's tree: `bin/rspec spec/requests/turbo_track_spec.rb spec/requests/onboarding_tour_spec.rb spec/config/boot_probe_spec.rb spec/config/production_environment_spec.rb` 38 examples, 0 failures. `bin/verify --fast` passed. `bin/lint` was not needed (no view or JS file conflicted). System and e2e Verify paths were not re-run here (the merge did not touch them). `CI gate` on the new head is the full run.
- Catch-up: clean. Old base 0bb0e761, old head e88048e1, new main 63ef4573, new head dc4dfbd0 (`bin/catch-up-check` exit 0).
- Verdict: resolved

## Release
- 2026-12-21 merged PR 376 as c112038eee7e07169ea358981cc66b07f8f5ed9d; previous release v252 (63ef4573); awaiting release-watcher.
- 2026-12-21 release-watcher: Heroku released c112038e as v253 at 2026-12-21T06:42:06Z (previous v252, 63ef4573); CI gate on the merge commit green at 06:40:39Z.
- Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50745104776 success.
- Sentry watch since 06:42:06Z, windows of 8, 5 and 5 minutes (06:50, 06:59, 07:14), all `healthy`, covering 32 minutes. monitor.yml latest run 2026-12-20 green (before release). No uptime issue reported.
- Undone: nothing. Status: released
