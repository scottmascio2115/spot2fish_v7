---
id: S2F-112
title: The end of every page scrolls clear of the Mark Spot button, so the ice safety line is readable on phones
status: in_review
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
risk: auto_merge/medium
pr: 364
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

## Dev
- Red first (commit b703fa3): spec/requests/spots_spec.rb "marks the body so the end of the page clears the button, on the web and in the app" (1 failure); e2e journeys "bite reports: post a skunked day and an ice report ..." failed on journeys-mobile (disclaimer bottom 722.3 > button top 715, the exact I-057 overlap), passed on desktop.
- Code: body class `has-mark-spot-fab` from `show_mark_spot_fab?` in both layouts (`class_names`); bottom padding in `components/_fab.scss` = FAB offset + height + 1rem (desktop 5.75rem, phone 5rem, under the bottom nav 9.25rem; + safe-area inset).
- Body class strings: `spec/requests/hotwire_native_spec.rb` and `account_lockout_spec.rb` matched `class="hotwire-native"` exactly; now match the class token on <body> (the `not_to` one too, so it can't pass vacuously).
- Quick checks passed: bin/verify --fast specs except that string match (fixed, 67 examples green), bin/e2e bite-report journeys 6/6 on both viewports, bin/lint, bin/app-map --check, rubocop.

## Visual
- History: 2026-12-20 visual-reviewer: pass (main 61394f64 vs branch c0f4befe).
- Covered: desktop (Desktop Chrome 1280x720) and mobile (Pixel 7), full-page diff on /, /discover, /feed?seed=1&at=1767225600, /spots, /catches, /trophies, /trips, /profiles, /me/edit, /admin, /spots/6 (own spot with a "Slow" bite report, 6.5 in ice, FEATURE_SPOT_BITE_REPORTS=on), /catches/new (no FAB); plus viewport shots scrolled to the very bottom of the FAB pages on desktop, mobile web and the app layout ("Turbo Native" UA) for /spots/6 and /trophies, with the last content's bottom edge measured against the FAB's top edge. Comparison run twice; same results both times.
- Clearance (last content bottom vs FAB top, px): main overlaps on mobile /spots/6 (ice line 722.3 > 715, the I-057 overlap, last words "agency before going out." under the button), /trophies 715.6 > 715, /spots, /catches, /profiles; desktop /spots/6, /trophies, /feed, /spots, /catches, /profiles end 9-20 px under the FAB; app /spots/6 ice line 794.3 > 775. Branch: all clear with ~48-56 px of air (mobile ice line 646.3 vs FAB 715, desktop 575.3 vs 644, app 738.3 vs 775). No horizontal scroll anywhere.
- intended (AC1, "the whole ice disclaimer is above the Mark Spot button... Same on desktop"): every FAB page is taller at the end by the new padding (page-container padding-bottom 24 -> 92 px desktop, 72 -> 148 px mobile web, 24 -> 80 px app); content above the end is pixel-identical on /spots/6, /spots, /catches, /feed (desktop). Shots: branch-{mobile,desktop,app}-spots_6-bottom.png vs main-*-spots_6-bottom.png, fullpage-spots-6-{mobile,desktop}-{main,branch}.png.
- intended side effect: /trophies (empty state) now just overflows the viewport, so the app bar shadow renders a pixel row differently (desktop also gains the scrollbar gutter): cmp-trophies-desktop-top.png, cmp-trophies-mobile-top.png; /feed mobile same 3-row shadow difference. Nothing else moved.
- noise: /profiles card order and names differ (per-login RankingSeed in AnglerRanker; the differing region changes between the two runs): cmp-profiles-desktop-top.png.
- AC3: /catches/new and /me/edit (no FAB) unchanged, padding 24/72 px as on main; /, /discover, /admin, /trips (fits the viewport) unchanged.
- Screenshots: /mnt/project-files/feature-loop-2026-12-20/S2F-112/
- Verdict: pass

## Review
- History: 2026-12-20 code-reviewer round 1: approve (main 61394f64, head b32dd453).
- Verdict: approve
- Diff read on explicit shas: `git diff 61394f64 b32dd453` (merge-base = main 61394f64). Code is identical to c0f4befe; b32dd453 only adds `## Visual`.
- CI gate on b32dd453: success. (The run on c0f4befe was cancelled when b32dd453 was pushed, so it is not used.) Locally: spots_spec + hotwire_native_spec + account_lockout_spec 125 examples, 0 failures; compiled CSS has 5.75rem / 5rem / 9.25rem + safe-area.
- AC1: the e2e assertion in journeys "bite reports: ..." measures the disclaimer bottom against the FAB top after scrolling to the end, on both viewports. The red-first run failed on mobile at 722.3 > 715. AC2: spots_spec covers web and app, with negatives on new_spot_path and for a suspended poster in the app. AC3: the new rules are scoped to `body.has-mark-spot-fab`, and the negative specs check that the class is absent. Specificity: `body.has-mark-spot-fab .page-container` ties with `body.hotwire-native .page-container` (0,2,1) and wins because `fab` is imported after `hotwire_native`. The bottom-nav case uses (0,3,1) to beat `_bottom-nav`'s 4.5rem, which is imported later.
- Changed specs: `include('class="hotwire-native"')` became a regex for that token on `<body>`. This is stricter, not looser, and the `not_to` can no longer pass vacuously.
- TDD: b703fa3 (tests) comes before 8ecca33 (code). `## Dev` has a Red first line per test.
- Findings: none.
- Optional:
  1. app/assets/stylesheets/components/_fab.scss:99-104: under 600px with the bottom nav the FAB is 3rem tall, so 9.25rem leaves 1.5rem of air, not the "+1rem" the comment says. This is harmless. Say so in the comment, or add a phone-width bottom-nav rule at 8.75rem.
  2. docs/app_map.yml `ui_shell`: a note that FAB pages carry `has-mark-spot-fab` for bottom padding would help the next person who changes FAB sizes. No new files, so `--check` is unaffected.
- Review-only principles: 1 ok · 2 n/a (show_mark_spot_fab? is false when signed out) · 3 n/a · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 ok (e2e on journeys-mobile + journeys-desktop; no system spec added) · 12 ok

## QA
- History: 2026-12-20 qa round 1: pass (head 1240db1a + QA test commit).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Ice disclaimer fully above Mark Spot at the very bottom, phone + desktop | pass | `bin/e2e e2e/journeys.spec.ts -g "bite reports: post a skunked day"`: journeys-mobile + journeys-desktop 2/2. Manual run (QA dev DB, `FEATURE_SPOT_BITE_REPORTS=on`, qa-angler, QA Public Pier with a 6.5 in ice report), disclaimer bottom vs FAB top: desktop 575.1 <= 644, Pixel 7 web 646.2 <= 715, app layout ("Turbo Native" UA) 738.2 <= 775; no horizontal scroll. Shots: /tmp/qa112-shots/{desktop,mobile,app}_spots_510-bottom.png (local only). New QA e2e `features.spec.ts` "the end of a Mark Spot page scrolls clear of the button, desktop and phone" (/trophies, /spots, /catches at 1280 and 412 px) passes on the branch. It fails with main's `_fab.scss` + layouts (/trophies 1280px: 664.2 > 644), and it fails with only the bottom-nav rule dropped (/trophies 412px: 743.2 > 715). So the desktop rule and the phone rule are each proven, which the journey alone did not do (on main it passed on desktop). |
| 2 | `has-mark-spot-fab` on every FAB page (web + app), off forms and suspended posters | pass | Dev examples in spots_spec pass. New QA examples in spec/requests/spots_spec.rb "the has-mark-spot-fab body class follows the button" (4). They assert that the class is present exactly when the FAB renders: on /feed, /spots, /spots/:id, /catches, /trophies and /profiles on web + app; off on new/edit spot, new/edit catch, /me/edit and Skipper chat on web + app; off for a suspended poster on the web (dev only covered the app); off when signed out on /public_spots on web + app. With main's layouts the "is on" example fails. With the class forced on in the app layout, the "is off" example fails. |
| 3 | Pages without the button keep their bottom spacing | pass | The CSS is scoped to `body.has-mark-spot-fab`, and the QA negatives above confirm the class is absent on those pages. Measured padding-bottom on /catches/new and /me/edit: 24 px desktop, 72 px phone web, 24 px app, the same as main (see `## Visual`). FAB pages: 92 / 148 / 80 px. |

- Unhappy paths: signed out (no class, no FAB), suspended poster on web and app, form pages and Skipper chat on both layouts, phone width, `:app` variant. `flag: none`. `ios: false`.
- Time: spots_spec + hotwire_native_spec + account_lockout_spec (129 examples) green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
- Test value: on head 1240db1a, `Tests accompany code` and `Changed JS lines are tested` are green, and CI gate on b32dd453 is success. No changed file is in config/mutation.yml.
- Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` over the layouts, `_fab.scss` and spots_spec (739 examples, 0 failures), rubocop and eslint on the changed specs. I did not run the full bin/verify; CI gate covers it.
- Pushed a test-only commit (spots_spec examples + features.spec.ts check), so risk needs re-scoring on the new head.
- Verdict: pass

## Risk
- History: none (first round).
- Verdict: auto_merge
- Tier: medium, 16 structural points (+10 ios_contract: app/views/layouts/application.html+app.erb, +6 size: 9 files, 262 lines). Script exit 0.
- Changed-line coverage: 100.0% (0/0 executable Ruby lines; the change is ERB class attributes, SCSS and specs), tier needs 90%. Both layouts' `has-mark-spot-fab` class is exercised by the request specs in spec/requests/spots_spec.rb (web + app, positive and negative). Full suite: 5477 examples, 0 failures, 63 pending (Azurite not reachable), overall line coverage 97.79%.
- System specs were excluded (cloud session, no Chrome): `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`. System coverage relies on `CI gate`.
- CI gate on 8e573498d9d304c9a4c84c70d1c78627ffc62f08: success (completed).
- Hard stops: none.
- Gaps: none. Sanity check: no coordinates, params, auth, schema or flag surface touched; the body class derives from the existing `show_mark_spot_fab?`. The e2e checks (journeys, features.spec.ts) cover the layout, which the script cannot see.

## Release
- 2026-12-20 merged 1010724eab312e20d908e0bf04fec23d01bf90c5 (PR 364); rollback target Heroku v244 / 61394f64.
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50685901409 (Post-deploy gate 1010724e): success.
- Heroku: v245 (commit 1010724e, succeeded, live 2026-12-20T22:02:30Z); previous v244 / 61394f64. Nothing undone.
- Sentry watch: 30 min from 22:02:30Z, 16 checks, ended 22:41Z: healthy. monitor.yml latest run (2026-12-20 16:18Z) success.
- Status: released
