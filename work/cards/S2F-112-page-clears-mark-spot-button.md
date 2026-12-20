---
id: S2F-112
title: The end of every page scrolls clear of the Mark Spot button, so the ice safety line is readable on phones
status: in_dev
idea: I-057
branch: claude/project-thread-4atlvo
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
I-057: on a phone (Pixel 7) at the bottom of a spot page, the fixed "Mark Spot"
button covers the end of the bite report's state-agency ice line ("Not a safety
guarantee. Check ice conditions with your state agency before going out.").
Safety copy must be readable. Scott asked for this fix before `spot_bite_reports`
moves from off to admins (2026-12-20). The same overlap was seen on /trophies
(the first card's like button), so the fix is page-wide, not bite-report only.

Cause: `.page-container` keeps 4.5rem at the bottom for the mobile bottom nav,
but the Mark Spot button sits above that nav (4.75rem up, 3rem tall), so the
last ~3rem of every page can never scroll out from under the button. In the iOS
app the page keeps 1.5rem while the button is 4rem from the bottom.

## Acceptance criteria
1. Given a member with an ice report on a spot, when they open that spot on a
   phone and scroll to the very bottom, then the whole ice disclaimer is above
   the Mark Spot button (its last line's bottom edge is at or above the
   button's top edge). Same on desktop.
   Verify: e2e: journeys "bite reports: post a skunked day and an ice report on a public spot, see them in your own list, delete one" (journeys-mobile + journeys-desktop)
2. Every page that shows the Mark Spot button marks its body with
   `has-mark-spot-fab` (web and app layouts); pages without the button (form
   pages, suspended posters) do not.
   Verify: integration: spec/requests/spots_spec.rb "Mark Spot FAB" examples
3. Pages without the button keep their current bottom spacing.
   Verify: integration: spec/requests/spots_spec.rb "stays off form pages" (no body class) · visual: visual-reviewer

## Design decisions
- One body class, `has-mark-spot-fab`, set by both layouts from the existing
  `show_mark_spot_fab?`; the bottom padding lives next to the FAB rules in
  `components/_fab.scss`, sized from the FAB's own offset + height + 1rem.
- No change to the button's position, size or behaviour, and no change to the
  bite report markup or copy.

## Out of scope
- Moving or hiding the button while scrolling.
- The empty-state New Spot icon (I-066).

## Notes for the developer
- `app/views/layouts/application.html.erb`, `application.html+app.erb`,
  `app/assets/stylesheets/components/_fab.scss`, `_bottom-nav.scss`, `_hotwire_native.scss`.
- Specificity: `body.hotwire-native .page-container` sets padding-bottom; the
  app rule must beat it.

## Log
- 2026-12-20 orchestrator (thread "Turn on bite reports for admins"): created from I-057 on Scott's yes; Scott picked the idea, so gates 0/1 are his.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
