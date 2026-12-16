---
id: S2F-047
title: Closing the welcome-back card puts keyboard and screen-reader focus on the feed, and the card is no longer a live region
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-015             # the work/ideas.md entry this came from
branch: card/S2F-047-welcome-back-close-focus
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: welcome_back      # existing flag; the card only renders under it. No new flag.
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # app/views/feed/_welcome_back.html.erb only; feed/index.html.erb and feed_controller.rb are not touched
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 312
---

## Why
The welcome-back card's close button (S2F-024, `dismissible` Stimulus controller) removes the card, and with it the
focused button, so focus drops to `<body>`: a keyboard or screen-reader user is thrown back to the top of the
page. The card is also `role="status"`, a live region, around interactive content (a close button and two links),
for content that is server-rendered on load and never updates. Raised in the S2F-024 review; idea I-015 item 3.

## Acceptance criteria

1. On the home feed, an angler shown the welcome-back card who closes it with the close button (mouse or
   keyboard) ends with focus on the feed list (`#feed_items`), not on `<body>`, at desktop and mobile widths; the
   card is gone and no page load happened (as today).
   Verify: system: `spec/system/feed_welcome_back_spec.rb` "an angler back from a break dismisses the card or taps log a catch" extended to assert `document.activeElement.id == 'feed_items'` after the close (inside `across_viewports`)
2. The rendered card has no `role="status"` (and no other live-region role or `aria-live`); it is a `<section>`
   whose accessible name is its title "Welcome back!" via `aria-labelledby`.
   Verify: integration: `spec/requests/feed_welcome_back_spec.rb` "renders the card as a labelled section, not a live region"
3. The `dismissible` controller, given a focus target, focuses it after removing its element, making a
   non-focusable target focusable with `tabindex="-1"` (an existing `tabindex` is left as is); with no target, or a
   selector that matches nothing, it only removes the element and throws nothing.
   Verify: unit: `spec/javascript/controllers/dismissible_controller.test.js` "close moves focus to the focus target", "close adds tabindex -1 to a non-focusable target", "close keeps an existing tabindex", "close without a focus target only removes the element", "close with a missing target does not throw"

## Design decisions

- Add a Stimulus value to `dismissible_controller.js`: `static values = { focusTarget: String }` (a CSS selector,
  looked up in `document` after the element is removed). Focus with `focus()` (default scrolling, so the focused
  list is in view).
- `_welcome_back.html.erb`: `data-dismissible-focus-target-value="#feed_items"`; the wrapper `<div ... role="status">`
  becomes `<section id="welcome-back-card" class="..." aria-labelledby="welcome-back-title" data-controller="dismissible">`
  and the title `<p>` gets `id="welcome-back-title"`. Keep the `id`, classes, close button (`aria-label="Dismiss
  welcome back"`), copy and links unchanged so the visual diff is nil.
- Do not edit `app/views/feed/index.html.erb`: `#feed_items` gets its `tabindex="-1"` from the controller at close.
- Still client-side only: no request, nothing stored (the card was marked seen when rendered).
- Judge: `docs/app_map.yml` describes the dismissible controller as "only removes its element" in two places (feed notes ~line 322 and ui_shell ~line 914); update both to mention the optional focus target. `#feed_items` is rendered on every feed load (also when empty), so the target always exists on the page that shows the card.

## Out of scope
- The posting-suspended snackbar's `role="status"` in `feed/index.html.erb` and any other live region.
- A "Skip to feed" link, focus styling changes, or any change to when the card is shown.
- A Playwright test: the e2e seed has no angler back after 30 quiet days with `welcome_back` on; the system spec is
  the browser-level proof, as for S2F-024.
- Item 4 of I-015 (`fonts:material_symbols`).

## Notes for the developer
- Files: `app/javascript/controllers/dismissible_controller.js` (update its header comment),
  `app/views/feed/_welcome_back.html.erb` (header comment), `spec/javascript/controllers/dismissible_controller.test.js`,
  `spec/system/feed_welcome_back_spec.rb`, `spec/requests/feed_welcome_back_spec.rb`, `docs/app_map.yml` notes for the
  feed/welcome-back entry if they mention `role=status` or the close behaviour.
- In the system spec, close the card by sending the keyboard (`find(...).send_keys(:enter)` after focusing the
  button) in one viewport or both, so the keyboard path is the one proven.
- `yarn test:coverage` has a JS floor: cover the new branches.
- Invariants: the card shows counts only, never coordinates, spot names or anglers' names (unchanged). Feed
  seed/anchor untouched (no paging change). Turbo hover prefetch stays off.

## Log
- 2026-12-16 refiner: created
- 2026-12-16 judge: approve (gate 1 round 1); judge added a Judge design note (ui_shell app_map note). Wave 2, in parallel with S2F-044.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
- History: round 1 (2026-12-16) on 75a4342: auto_merge/medium. Round 2 (this one) on 1ae0344.

Verdict: auto_merge

- Tier: medium, 16 structural points (+10 feed `app/views/feed/_welcome_back.html.erb`, +6 size; 6 files, 215 lines).
- Changed-line coverage: 100.0% (0/0 measurable Ruby lines; the app changes are ERB and JS), tier needs 90%. The JS lines are covered by Vitest and the "Changed JS lines are tested" check (success).
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4703 examples, 0 failures, 63 pending. System specs rely on CI.
- CI gate on 1ae0344: success (RSpec system and non-system, Vitest, Playwright, XCUITest, Changed JS lines, Tests accompany code and all other checks success; skipped "Already passed" entries are not failures).
- Hard stops: none. No schema, ios/, flag or privacy change (card shows counts only, unchanged).
- Gaps: none. No raise from the sanity check.
- Re-score on 9244d18: medium (16), changed-line coverage 100% (no Ruby app lines), no hard stops. Verdict: auto_merge.
- 2026-12-16 09:25Z orchestrator: caught up onto 1d2cec3 (9244d18, not clean); full re-review approve, QA pass, visual pass, risk auto_merge, CI gate green -> ready_to_release.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/312 (branch `card/S2F-047-welcome-back-close-focus`, head f38139e)
- Quick checks (2026-12-16, all pass): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` (ok), `yarn test` (298 passed), `yarn test:coverage` (lines 100%, branches 99.09%, over the floor), `bin/app-map --check`. The request spec passes under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. `dismissible_controller.js` is not in `config/mutation.yml`.
- CI gate on f38139e: green (2026-12-16). RSpec (system), which runs the extended feed_welcome_back system spec, passed; so did Vitest, changed-JS-lines coverage and Playwright.
- Red first:
  - `npx vitest run spec/javascript/controllers/dismissible_controller.test.js` "close moves focus to the focus target" -> `AssertionError: expected <body><main>…(1)</main></body> to be <div id="feed_items">…(1)</div>`
  - same, "close adds tabindex -1 to a non-focusable target" -> `AssertionError: expected null to be '-1'`
  - same, "close keeps an existing tabindex" -> `AssertionError: expected <body>… to be <div id="feed_items" tabindex="0">…`
  - same, "close without a focus target only removes the element" and "close with a missing target does not throw" passed before the code: they guard the existing remove-only behaviour, which did not change.
  - `bin/rspec spec/requests/feed_welcome_back_spec.rb:109` "renders the card as a labelled section, not a live region" -> `expected: "section" got: "div"`
  - `spec/system/feed_welcome_back_spec.rb` (closes by keyboard, then checks `document.activeElement.id == 'feed_items'`): not run locally because the chromedriver download is blocked here. Before the code it would fail on `<body>` (empty id); CI runs it in the system leg.
- bin/e2e: not used. The card rules out a Playwright test because the e2e seed has no returning angler.
- Files: `app/javascript/controllers/dismissible_controller.js`, `app/views/feed/_welcome_back.html.erb`, `docs/app_map.yml`, `spec/javascript/controllers/dismissible_controller.test.js`, `spec/requests/feed_welcome_back_spec.rb`, `spec/system/feed_welcome_back_spec.rb`.
- Round 2 (2026-12-16, fixing `## Visual` round 1; head 1ae0344 = 166d48d tests, 663d76b fix, merge of origin/main 0dce2da):
  - Visual finding (breakage: the page jumps and the first feed item sits under the sticky app bar after close): fixed with `target.focus({ preventScroll: true })` in `dismissible_controller.js`, the reviewer's first option. The list is already in view where the card was, so the page no longer scrolls; filter chips and composer stay put, and the focus ring now shows in full. This changes the design note "default scrolling" (a design decision, not a criterion); criteria 1-3 are unchanged. I chose it over `scroll-margin-top` because that would still scroll the chips and composer out of view. The header comment and both app_map dismissible notes now say "without scrolling".
  - Red first: `npx vitest run spec/javascript/controllers/dismissible_controller.test.js` "close focuses the target without scrolling the page" -> `AssertionError: expected "focus" to be called with arguments: [ { preventScroll: true } ]  Received: []`. `spec/system/feed_welcome_back_spec.rb` now gives the angler 8 own posts (so the feed scrolls) and, after the keyboard close, asserts `window.scrollY == 0` and that the first `#feed_items` child's top is at or below the `.m3-app-bar` bottom. That spec cannot run locally (chromedriver 147 vs Chrome 158, download host blocked), so the same measurement was taken with a scratch Playwright script (not committed) against the dev server (PORT 3047, FEATURE_WELCOME_BACK=on, keyboard close). Before the fix: desktop `scrollY 364, clearance -66`, mobile `scrollY 370, clearance -66`. After: desktop `scrollY 0, clearance 298`, mobile `scrollY 0, clearance 304`, focus on `feed_items` both times. The scratch user was deleted afterwards. CI's system leg is the proof of record.
  - Quick checks (2026-12-16, all pass): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` (ok), `yarn test` (301 passed), `yarn test:coverage` (lines 100%, branches 99.09%), `bin/app-map --check`.
  - CI gate on 1ae0344: green (2026-12-16; RSpec (system), which runs the extended welcome-back spec, Vitest and XCUITest all success).
- For the reviewer: the system spec focuses the close button with JS (`arguments[0].focus()`) and closes it with `send_keys(:enter)`, so it proves the keyboard path at both viewports. The first request example's `role == 'status'` assertion was removed because criterion 2 replaces it. No CSS targets the element type, so changing `div` to `section` should leave the visual diff empty. `#feed_items` gets `tabindex="-1"` at close time, and its focus outline comes from the browser default; focus styling is out of scope.

## Review
- History: round 1 (2026-12-16) on f38139e: approve, 0 findings. Round 2 (this one).
- Range: main 0dce2da1 (merge base 0dce2da1), head 1ae03441. Diff identity: differs from round 1 (65967552..f38139e8), as expected: `dismissible_controller.js` (`focus({ preventScroll: true })` and its header comment), `docs/app_map.yml` (both dismissible notes), `spec/javascript/controllers/dismissible_controller.test.js` (QA's 2 examples and the new no-scroll example), `spec/system/feed_welcome_back_spec.rb` (full feed, scrollY and app-bar clearance asserts). So this round is a full review, and the card still needs QA, Visual and checks on the new head.

Verdict: approve

Findings: none blocking.

Checks:
- Departure from the design note ("default scrolling"): acceptable. It is a design decision, not a criterion, and Visual round 1 recorded real breakage from it: the list scrolled under the sticky app bar and the first item was hidden. `preventScroll` was one of the two fixes Visual offered. The focus target sits where the removed card was, so it is already in view, and criteria 1-3 are unchanged. The header comment and both app_map notes now describe "without scrolling", so the docs match the code.
- Tests: the new Vitest example "close focuses the target without scrolling the page" spies on the real `focus` and passes it through (no stub of the thing under test), and it was red first with the recorded message. The system spec now seeds 8 own posts (posts are not activity per `WelcomeBack`/`AnglerActivity`, so the angler stays eligible) and asserts `scrollY == 0` and first-item clearance >= 0 inside `across_viewports`. It was not run red locally (chromedriver), but the Dev's scratch Playwright numbers (scrollY 364/370 and clearance -66 before the fix) show it would fail without it. No test was deleted or loosened. QA's 75a4342 examples were kept.
- History: 166d48d (tests only) comes before 663d76b (code), then a clean merge of main 0dce2da. The diff against main touches only the card's six files.
- CI gate on 1ae0344: success (RSpec system and non-system, Vitest, Tests accompany code, Changed JS lines all success).
- Scope, security, invariants: unchanged from round 1. Client-side only: no route, request, flag, coordinates or N+1 surface.

Review-only principles: 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 ok, 12 ok

Optional:
- (carried over) Tabbing to the close button in the system spec, rather than focusing it with JS, would also prove the button can be reached by keyboard.
- Round 3 (full re-review after a catch-up that was not clean): range main 1d2cec3, head 9244d18. Verdict: approve. Findings: none. Diff identical apart from two app_map hunk-header offsets; S2F-060 entries kept.

## QA
- History: round 1 (2026-12-16) on f38139e: pass, pushed test-only 75a4342. Round 2 (this one) on 1ae0344.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Close (mouse or keyboard) focuses `#feed_items`, card gone, no page load, desktop + mobile | pass | `spec/system/feed_welcome_back_spec.rb` "an angler back from a break dismisses the card or taps log a catch" (keyboard path, `across_viewports`, now also `scrollY == 0` and first-item clearance >= 0 below `.m3-app-bar`) green in CI `RSpec (system)` on 1ae0344. Without `preventScroll` it fails on `scrollY` (Dev and Visual measured 336-370). Manual Playwright run (own server on PORT 3148, because 3147 was held by a puma I did not start and that did not render the card; FEATURE_WELCOME_BACK=on; returning angler `qa-s2f047@spot2fish.test` with 8 own posts, `welcome_back_seen_at` reset after login): desktop 1280x800, Pixel 7 and 360x640 phone, each with mouse/tap and keyboard (Tab x20/x13/x13, then Enter). All 6 runs: scrollY 0 before and after, activeElement `feed_items` (tabindex -1), card detached, window marker kept, path `/feed`, first item 298/270/304 px below the app bar bottom (fully visible), `:focus-visible` only after the keyboard close, with all four edges of the ring showing. The next Tab goes to the first link inside the feed, with no scroll. No console errors. Screenshots: `/home/user/wt/S2F-047/tmp/qa-s2f047/r2/{desktop,mobile,phone-small}-{mouse,keyboard}-{before,after}.png` |
| 2 | Labelled `<section>`, no live region | pass | `spec/requests/feed_welcome_back_spec.rb` "renders the card as a labelled section, not a live region": 11/11 with no SPEC_CLOCK and under utc-midnight, month-end, year-end and leap-day. Unchanged since round 1. |
| 3 | `dismissible` focus target, tabindex -1, existing tabindex kept, no or missing target only removes and throws nothing | pass | `spec/javascript/controllers/dismissible_controller.test.js`: 9/9, including the 5 named examples, QA's 2 from round 1 and the new "close focuses the target without scrolling the page" (spies on the real `focus`; asserts it is called once with `{ preventScroll: true }`, so dropping the option fails it). |

- Flag: as in round 1, flag-off behaviour is covered by the request example (green). I drove the app with the flag on.
- Design note: "default scrolling" was replaced by `preventScroll`, which fixes the Visual round 1 breakage. This is a design decision, not a criterion, so no card change is needed. The app_map notes and the header comment match the code.
- Unhappy paths: unchanged from round 1 (signed out, iOS shell variant, once per return, empty feed).
- Time: the new system helper creates posts inside `freeze_time`. The request spec passes under all four SPEC_CLOCK values.
- Gates on 1ae0344 (REST check-runs): CI gate, RSpec (system and non-system), Vitest, Playwright e2e, Tests accompany code, Changed JS lines are tested all success. `dismissible_controller.js` is not in `config/mutation.yml`.
- Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system` (205 examples, 0 failures; Vitest 87 passed). Not run: full `bin/verify`, and the system spec locally (chromedriver blocked; CI ran it).
- No test commits this round. Head is unchanged at 1ae0344.

Verdict: pass
- Round 3 on 9244d18: pass, all 3 criteria (manual Playwright desktop + Pixel 7, mouse and keyboard close; request 11/11, Vitest 9/9, bin/verify --fast, spec-for --no-system 205/0). CI RSpec (system) green.

## Visual
- History: round 1 (2026-12-16) on 75a4342 vs main 6596755: fail (focus() scrolled the list under the sticky app bar). Round 2 (this one).
- Range: origin/main 0dce2da vs head 1ae0344. Scratch DB `spot2fish_visual_s2f-047` (dropped), port 3281, own worktree `/home/user/wt/S2F-047-visual` (removed), `FEATURE_WELCOME_BACK=on`. Comparison run twice.
- Coverage: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`), plus a plain `/feed` (`VISUAL_PATHS=/feed`), at desktop (Desktop Chrome 1280) and mobile (Pixel 7 412). Also a scratch welcome-back spec (not committed) on a populated plain `/feed`: a returning angler `visual-s2f047@spot2fish.test` (created and confirmed 60 days ago, following QA Friend, 8 own posts, `welcome_back_seen_at` reset before each load). For each of light/dark x mouse/keyboard close (keyboard: focus the button, then Enter), at both viewports, it captured the card, the viewport with the card and the viewport after close, and measured focus, scroll and app-bar clearance.
- Differences vs main:
  - Card (`div` -> `section`): **none**. 0 differing pixels in all 4 card shots (`wb-card-{light,dark}`, desktop/mobile).
  - After close, the round-1 breakage is **fixed**. On main and the branch, for every scheme/close/viewport combination: `scrollY` stays 0, and the first feed item's top is 364px (desktop) or 336px (mobile), well below the app bar's 66px bottom. Filter chips and composer stay in view, no page load, `activeElement` is `#feed_items` (tabindex -1) on the branch (BODY on main), and there is no horizontal scroll.
  - Keyboard close only: a focus ring around `#feed_items` (`:focus-visible`, Chrome's default `auto 1px`, rgb(16,16,16) light / rgb(238,238,238) dark): **intended** (criterion 1, "ends with focus on the feed list (`#feed_items`)"). It now shows in full (top edge below the app bar, both sides), with clear contrast in both themes. Focus styling is out of scope. Mouse close shows no ring (`:focus-visible` false), so it looks the same as main. Paths: `/tmp/s2f047-visual-r2/branch-run1/{desktop,mobile}/wb-after-keyboard-{light,dark}.png` vs `/tmp/s2f047-visual-r2/main/...`. Saved: `/mnt/project-files/tech-debt-2026-12-16/S2F-047/visual-r2-{phone,desktop}-after-keyboard-close-light.png`.
  - A small patch (about 8x13px) at the post title's number in the with-card and after-close shots: **noise**. The 8 scratch posts share one timestamp and the plain feed reshuffles on every load ("post 1" vs "post 6"). The same patch differs between the two branch runs.
  - Plain `/feed` (dev user), desktop and mobile, both runs: **noise**. The per-load random `feed_seed` reorders items, and the page height also differs between the two branch runs (desktop 8594/8614, mobile 12779/12679). The header and chips are unchanged. `/tmp/s2f047-visual-r2/results-run{1,2}/visual-angler-angler-feed-{desktop,mobile}/feed-{expected,actual,diff}.png`.
  - Every default page: identical in both runs (the round-1 `/profiles` reshuffle did not recur).
- No console errors in the scratch runs. No horizontal scroll at either viewport.

Verdict: pass
- Round 3 on 9244d18 vs main 1d2cec3: pass. Card pixel-identical; focus ring on #feed_items after keyboard close is intended (criterion 1); /feed differences are seed noise.

## Risk
- History: round 1 (2026-12-16) on 75a4342.

Verdict: auto_merge

- Tier: medium, 16 structural points (+10 feed `app/views/feed/_welcome_back.html.erb`, +6 size; 6 files, 171 lines).
- Changed-line coverage: 100.0% (0/0 measurable Ruby lines; the only app change is ERB and JS), tier needs 90%. The JS lines are covered by Vitest and the "Changed JS lines are tested" check (success).
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4694 examples, 0 failures, 63 pending (Azurite not reachable). System specs rely on CI.
- CI gate on 75a4342: success (RSpec system and non-system, Vitest, Playwright, XCUITest, Changed JS lines, Tests accompany code and all other checks success).
- Hard stops: none. No schema, ios/, flag or privacy change (card shows counts only, unchanged).
- Gaps: none. No raise from the sanity check.

## Conflicts
- History: round 1 (2026-12-16) merged origin/main 64864d2 into PR 312, no conflicts.

- Files: none conflicted. `docs/app_map.yml` changed on both sides and git merged it automatically. Main (S2F-045 email prefs/unsubscribe, S2F-044 photo spec fixtures) edited other features' entries. This branch edits the feed welcome-back notes and the ui_shell summary (dismissible focus target). Both sides' entries are kept.
- Quick check: `bin/app-map --check` OK; `spec/requests/feed_welcome_back_spec.rb` passed; Vitest `dismissible_controller.test.js` 9/9; `bin/verify --fast` passed. `spec/system/feed_welcome_back_spec.rb` could not run locally: ChromeDriver does not match the local Chrome, so no browser started. CI covers it.
- Catch-up: not clean (no conflicts, but `docs/app_map.yml` is in both main's change since the old base and the card's diff). Old base 0dce2da1763127529b51f1beca72f999c3989c84, old head 1ae03441d22669647aae5ce82d8d1727bbc4c73d, new main 64864d29c5543a1d1918dd207ffec15d6a11389a, new head 346f59a49061d3ef481de11790a781d2ccc84234. The card's diff is identical apart from `index` lines and one hunk-header line offset in `docs/app_map.yml` (@@ -920 to @@ -924).

Verdict: resolved
- Catch-up 2 (09:0xZ): merged main 1d2cec3 (S2F-060) into the branch, no conflicts, not clean (docs/app_map.yml on both sides, hunk offsets only). Old head 346f59a, new head 9244d1839e8fa3300fcedf2ec1e2e3fe7923445d. Checks: app-map --check, request spec 11/0, Vitest 9/9.

## Release
- Merge sha: 6453105e7669cc1b0b6fc2caac852567d917773d (PR 312)
- Heroku release: v189 (live 2026-12-16T09:47:39Z); previous v188 (1d2cec3)
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49767794413 success
- Watch: healthy, 32 minutes, no regression reasons
- Undone: nothing
- Status: released
