---
id: S2F-047
title: Closing the welcome-back card puts keyboard and screen-reader focus on the feed, and the card is no longer a live region
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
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
- For the reviewer: the system spec focuses the close button with JS (`arguments[0].focus()`) and closes it with `send_keys(:enter)`, so it proves the keyboard path at both viewports. The first request example's `role == 'status'` assertion was removed because criterion 2 replaces it. No CSS targets the element type, so changing `div` to `section` should leave the visual diff empty. `#feed_items` gets `tabindex="-1"` at close time, and its focus outline comes from the browser default; focus styling is out of scope.
