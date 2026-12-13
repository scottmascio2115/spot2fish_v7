---
id: S2F-024
title: Anglers can dismiss the welcome-back card on the feed with a close button
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-008             # the work/ideas.md entry this came from
branch: card/S2F-024-welcome-back-dismiss
depends_on: [S2F-021]   # adds the close button to its partial
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # web view rendered by the iOS shell too; no Swift
flag: welcome_back      # same flag as the card (the partial only renders when it is on)
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-021]     # app/views/feed/_welcome_back.html.erb; hot file app/javascript/controllers/index.js (serialize with any other card adding a Stimulus controller)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, feed, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
Idea I-008 asks for a dismissible welcome-back card. S2F-021 renders the card (marked seen on render, so it never
comes back on reload); this card lets the angler close it on the spot instead of scrolling past it. Split from
S2F-021 at gate 1.

## Acceptance criteria

1. In a browser, an angler back after 30 quiet days sees the welcome-back card on `/feed`, clicks its close
   button (labelled "Dismiss welcome back") and the card disappears without a page load; in a second run,
   clicking "Log a catch" on the card opens the new-catch form.
   Verify: spec/system/feed_welcome_back_spec.rb "an angler back from a break dismisses the card or taps log a catch"
2. The dismiss behaviour is a reusable Stimulus controller: `dismissible#close` removes its element.
   Verify: spec/javascript/controllers/dismissible_controller.test.js "close removes the controller element"

## Design decisions

- **JS:** new `app/javascript/controllers/dismissible_controller.js` (`close() { this.element.remove() }`), no
  targets or values, registered via `bin/rails stimulus:manifest:update` (updates `controllers/index.js`).
- **Partial** `app/views/feed/_welcome_back.html.erb`: add `data-controller="dismissible"` to the wrapper and a
  close button `m3-btn m3-btn--text`, icon `close`, `type="button"`, `aria-label="Dismiss welcome back"`,
  `data-action="dismissible#close"`, placed at the card's top-right using the existing `m3-next-step` layout
  (no new SCSS file).
- Dismiss is purely client-side: no route, no request, nothing stored. The card was already marked seen when
  rendered (S2F-021).

## Out of scope
- Server-side "dismissed" state or a "don't show again" setting.
- Any change to when the card shows, its copy, counts or the controller (S2F-021, S2F-023).
- Native Swift changes.

## Notes for the developer
- Files: `app/views/feed/_welcome_back.html.erb`, new `app/javascript/controllers/dismissible_controller.js`,
  `app/javascript/controllers/index.js`, new `spec/system/feed_welcome_back_spec.rb` (matches the feed
  `spec/system/feed_*_spec.rb` glob), new `spec/javascript/controllers/dismissible_controller.test.js`. Add the
  new files to `docs/app_map.yml` (the Stimulus controller to `ui_shell` if that is where shared controllers
  live; `bin/app-map --check` tells you).
- System spec: set up eligibility with `travel_to`/explicit `created_at` as in S2F-021's request spec; the
  onboarding tour is off in system specs (no `:onboarding` tag needed).
- Invariants: feed seed/anchor untouched (no controller change); `ensure_eula!` untouched; Turbo hover prefetch
  stays off.

## Log
- 2026-12-12 refiner: created (split from S2F-021 per judge fix 1, its criteria 7-8)
- 2026-12-12 judge: approve (round 2, new card from the S2F-021 split). 2 criteria, system + Vitest specs; client-side only, no route.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
