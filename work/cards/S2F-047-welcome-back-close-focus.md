---
id: S2F-047
title: Closing the welcome-back card puts keyboard and screen-reader focus on the feed, and the card is no longer a live region
status: in_qa        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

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

## QA
- History: round 1 (2026-12-16) on f38139e; pushed test-only commit 75a4342.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Close (mouse or keyboard) focuses `#feed_items`, card gone, no page load, desktop + mobile | pass | `spec/system/feed_welcome_back_spec.rb` "an angler back from a break dismisses the card or taps log a catch" (keyboard path, `across_viewports`) green in CI `RSpec (system)` on f38139e. A manual Playwright run against the app (PORT=3147, FEATURE_WELCOME_BACK=on, returning angler `qa-s2f047@spot2fish.test` with seen_at reset before each run) covered all four combinations: desktop 1280 click, desktop keyboard (Tab x19 to the button, then Enter), mobile 390 tap, mobile keyboard (Tab x12, then Enter). Each ended with activeElement `#feed_items` (tabindex -1), the card detached, the window marker kept, path `/feed`, the list in view, and no console errors. The next Tab goes forward from the list, not back to the top of the page. Screenshots: `/home/user/wt/S2F-047/tmp/qa-s2f047/{desktop,mobile}-{mouse,keyboard}-{before,after}.png` |
| 2 | Labelled `<section>`, no live region | pass | `spec/requests/feed_welcome_back_spec.rb` "renders the card as a labelled section, not a live region" (11/11 green with no SPEC_CLOCK and under utc-midnight, month-end, year-end and leap-day). In the browser: SECTION, no role or aria-live on the card or inside it, and `getByRole('region', {name: 'Welcome back!'})` finds 1. |
| 3 | `dismissible` focus target, tabindex -1, existing tabindex kept, no target or missing target only removes and throws nothing | pass (after QA test) | The 5 named Vitest examples pass. In hand mutants, 6 of 7 were killed: drop the null guard, always set tabindex, drop setAttribute, drop focus(), flip hasAttribute, drop the call. **Survivor:** removing the `if (!this.focusTargetValue) return` guard. `querySelector("")` throws, but through a click Stimulus swallows it, so "close without a focus target only removes the element" stayed green. QA added "close without a focus target does not throw" (calls `close()` directly; it fails with the guard removed, which I checked) and "close focuses the first element matching the focus target". |

- Flag: the card renders only under `welcome_back`. Flag off is covered by the request example "does not show or record the card ... when the flag is off" (green). The app was driven with the flag on.
- Unhappy paths: signed-out redirect without a card, the iOS shell variant, and once-per-return are all covered by existing request examples (green). The empty feed (0 children) still takes focus.
- Gates on f38139e: CI gate, Tests accompany code, Changed JS lines are tested, Vitest, RSpec (system and non-system) all success. `dismissible_controller.js` is not in `config/mutation.yml`.
- Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system` (205 examples, 0 failures; Vitest 86 passed). Not run: full `bin/verify`, and the system spec locally (chromedriver blocked here; CI ran it).
- Test-only commit pushed: 75a4342 (Vitest only). The orchestrator should re-score risk on the new head and wait for CI gate on it.
- Note (not blocking): the system spec now proves only the keyboard path in a browser. The mouse and tap paths were proven manually above.

Verdict: pass

## Visual
- History: round 1 (2026-12-16) on 75a4342 vs origin/main 6596755.
- Coverage: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) at desktop (Desktop Chrome 1280) and mobile (Pixel 7 412). Also a scratch welcome-back spec (not committed) for a returning angler (`visual-s2f047@spot2fish.test`, created 60 days ago, `FEATURE_WELCOME_BACK=on`, `welcome_back_seen_at` reset before each load). It captured the card, the viewport with the card, the viewport after a mouse close and the viewport after a keyboard close (focus the button, then Enter), in light and dark at both viewports. Scratch DB `spot2fish_visual_s2f-047`, port 3271, comparison run twice.
- Differences vs main:
  - Card (`div` -> `section`): **none**. 0 differing pixels across all 8 card and with-card viewport shots (desktop/mobile x light/dark), and it looks the same in the quiet-crew and counts copy variants. Paths: `/tmp/s2f047-visual/{main-baseline,branch-quiet-feed}/{desktop,mobile}/wb-card-{light,dark}.png`.
  - `/profiles` mobile, run 2 only: **noise**. The angler order reshuffled (`AnglerRanker` per-login `RankingSeed`; the scratch spec signs a new user in between runs). Run 1 was clean, and the card does not touch profiles. `/tmp/s2f047-visual/compare-run2/visual-angler-angler-profiles-mobile/profiles-{expected,actual,diff}.png`.
  - Every other default page: identical in both runs.
- After closing, with a populated feed (`/feed`; the fixed-anchor feed is empty for this angler, so `#feed_items` has 0 height and nothing shows):
  - **breakage**: on the home feed, at desktop and mobile, light and dark, mouse and keyboard close, the page jumps down (scrollY 0 -> 364 desktop, 0 -> 336 mobile). `focus()` with default scrolling aligns `#feed_items` top with the viewport top (rect.y = 0), which sits under the sticky app bar (about 66px, `_app-bar.scss` `position: sticky`). The first feed item's title and top border are hidden behind the app bar, and the filter chips and composer scroll out of view. Before the close, the first item was fully visible about 440px down. On main the card simply goes, content shifts up about 90px, and nothing is hidden. Paths: `/tmp/s2f047-visual/branch-crew-feed/desktop/wb-viewport-light.png` (before), `/tmp/s2f047-visual/branch-crew-feed/{desktop,mobile}/wb-after-{mouse,keyboard}-{light,dark}.png` (after). Possible fixes, a refiner call because the card chose "default scrolling": `focus({ preventScroll: true })` (the list is already in view where the card was), or `scroll-margin-top` on `#feed_items` equal to the app bar height (the pattern `_public.scss`/`_agentic-flow.scss` already use).
  - Focus ring on `#feed_items` (keyboard close only; `:focus-visible` true, Chrome's default `outline: auto 1px`, rgb(16,16,16) in light and rgb(238,238,238) in dark): **acceptable on its own**. It is a visible, adequately contrasting indicator, and the card puts focus styling out of scope. It does not show after a mouse close. Because of the scroll above, though, only its two side edges show, as thin full-height lines down the list (its top edge is under the app bar), which reads more like a stray border than a focus ring. It should look right once the scroll is fixed.
- No horizontal scroll at either viewport (scrollWidth equals clientWidth, or less on desktop because of the scrollbar). No console errors.

Verdict: fail

## Risk
- History: round 1 (2026-12-16) on 75a4342.

Verdict: auto_merge

- Tier: medium, 16 structural points (+10 feed `app/views/feed/_welcome_back.html.erb`, +6 size; 6 files, 171 lines).
- Changed-line coverage: 100.0% (0/0 measurable Ruby lines; the only app change is ERB and JS), tier needs 90%. The JS lines are covered by Vitest and the "Changed JS lines are tested" check (success).
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4694 examples, 0 failures, 63 pending (Azurite not reachable). System specs rely on CI.
- CI gate on 75a4342: success (RSpec system and non-system, Vitest, Playwright, XCUITest, Changed JS lines, Tests accompany code and all other checks success).
- Hard stops: none. No schema, ios/, flag or privacy change (card shows counts only, unchanged).
- Gaps: none. No raise from the sanity check.
