---
id: S2F-185
title: Picking trip dates that cross into a new year works on phones and in the e2e journey
status: deploying
idea: I-138
branch: card/S2F-185-trip-dates-across-new-year
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, frontend]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 439
---

## Why
From 2026-12-23 00:00Z, every CI run fails the mobile Playwright test `e2e/journeys.spec.ts` "trips: create with spots, only the creator can delete, invites send nothing" (run 51205902394, job 158160157851). The test picks today+7 and today+9. Since Dec 23, today+9 falls in 2027, and `input._flatpickr.setDate(date, true)` throws `TypeError: Cannot set properties of undefined (setting 'tabIndex') at buildMonthSwitch`. On phones, flatpickr's mobile instance has no month dropdown. The failure blocks the CI gate on main and on every PR until 2027-01-01, so the test-suite batch (PR 438) and all other releases are stuck behind it.

Reviewers disagree on whether real anglers hit this. One thinks a phone user picking a 2027 date may hit the same crash. The risk scorer found no user path: the native picker does not call `setDate` with the change event, and a jsdom run saved a 2027 date fine. Settle it with a test.

## Acceptance criteria
1. The mobile e2e journey creates a trip whose dates cross a year boundary, and passes on any day of the year (also Dec 23-31), on desktop and mobile.
   Verify: e2e: journeys.spec.ts "trips: create with spots…" on journeys-desktop and journeys-mobile, run with the browser clock set to Dec 30 (Playwright `page.clock`), as well as today.
2. If an angler on a phone (native date input) can hit the crash by choosing a date in the next year, the trip form no longer throws and saves both dates. If they can't, a test proves that path is safe.
   Verify: Vitest for the flatpickr/date controller with a year-crossing date in mobile mode, plus the e2e above.
3. The test still goes through the date fields as a person or flatpickr would. It does not fill the hidden value directly or skip the dates.

## Design decisions
- Find the root cause in how the test (or the app's controller) calls flatpickr on the mobile instance. Don't pin the dates to a fixed month to dodge it.
- No flatpickr version change in this card.
- No skips, retries or quarantines.

## Out of scope
Other date pickers.

## History
- 2026-12-23 00:40Z orchestrator: created from batch PR 438's red CI gate (re-review and risk both found it; it isn't caused by the batch). Blocks every release, so it goes first. Health fix, so no judge pick needed (rule: broken gate on main).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/439 (head 57583279)
- Root cause: the test had the bug. The e2e journey called `input._flatpickr.setDate(date, true)`. On a phone UA, flatpickr has no calendar (`monthsDropdownContainer` is undefined), so with `triggerChange=true` and a year change, `jumpToDate` calls `buildMonthSwitch` and throws. Anglers are not affected: the native input's change handler calls `setDate(value, false, ...)`, and the controller never calls `setDate`. No app code changed.
- Fix: `pickTripDate` helper in e2e/journeys.spec.ts. On phones it fills the native `datetime-local` input; on desktop it uses flatpickr `setDate`. Both paths then check the submitted value. Also a new journey "trips: dates that cross into the next year save, on a phone too", with the browser clock at Dec 30 (`page.clock.setFixedTime`).
- Red first:
  - `bin/e2e e2e/journeys.spec.ts -g "trips: (create|dates that cross)"` at 1b1abb74: both tests failed on journeys-mobile with `TypeError: Cannot set properties of undefined (setting 'tabIndex')` (journeys.spec.ts:695, :779). Desktop passed.
  - `npx vitest run spec/javascript/controllers/flatpickr_controller_mobile.test.js` passed straight away. That is expected: it proves the phone path is safe. Sensitivity check: with the scripted `setDate(..., true)` swapped in, 2/3 failed with the same TypeError.
- bin/e2e after the fix: 4 passed. With `--repeat-each 3`: 12 passed.
- Quick checks (2026-12-23): `bin/verify --fast`, `bin/lint`, `yarn test` (317), `bin/tests-accompany-code` and `bin/app-map --check` all pass.
- CI gate on 57583279: green (Playwright e2e included).
- Files: e2e/journeys.spec.ts, spec/javascript/controllers/flatpickr_controller_mobile.test.js (new), docs/app_map.yml
- Reviewer: on desktop the date is still set through flatpickr's API (the calendar can't be typed into). Locally I ran Chromium 1243 under Playwright 1.65.2, because the 1255 download was blocked by the proxy.

## Review
- Round 1 (2026-12-23, reviewer): first review.

Verdict: approve

Diff reviewed: `git diff 27ad1470 57583279` (merge-base = origin/main 27ad1470). Files: docs/app_map.yml, e2e/journeys.spec.ts, spec/javascript/controllers/flatpickr_controller_mobile.test.js. No app code.

Checked:
- Root cause holds. In flatpickr 4.6.13 (`node_modules/flatpickr/dist/flatpickr.js`), `setDate` calls `jumpToDate(undefined, triggerChange)`. That function calls `buildMonthSwitch()` only when `triggerChange && currentYear !== oldYear`, and `buildMonthSwitch` writes `self.monthsDropdownContainer.tabIndex`, which is undefined on the mobile instance because it has no calendar. The native input's change handler (`setupMobile`, line ~2477) calls `self.setDate(value, false, mobileFormatStr)`, and `flatpickr_controller.js` never calls `setDate`. So only the old test's scripted `setDate(date, true)` reached the crash.
- The Vitest proves the phone path is safe. It runs real flatpickr with a Pixel UA, asserts `isMobile` and a `datetime-local` native input, then dispatches `change` on the native input with year-crossing dates and asserts the hidden values and that no `window` error was raised. I checked that it can fail: a temporary copy that forced `triggerChange=true` through the instance's `setDate` failed 2 of 3 tests with the same TypeError. The copy was deleted afterwards and the worktree is clean.
- The e2e uses the visible date fields. On phones `pickTripDate` fills the visible native `input.<field>.flatpickr-mobile`, which is what a person does, and then asserts the submitted hidden value. On desktop it still uses flatpickr's own `setDate`, because the calendar has no typing. That matches criterion 3. Nothing is skipped, retried, quarantined or pinned to a fixed month. The new journey fixes the browser clock to Dec 30 of the current year and checks the saved show-page dates on both sides of New Year, on journeys-desktop and journeys-mobile. Trip has no future-date validation, so the server's real clock can't fail it. The original journey still runs with today's date, which has crossed the year on CI since Dec 23.
- Test-first order: 1b1abb74 (tests) comes before 57583279 (fix), and `## Dev` has a `Red first:` line for each test.
- CI gate on 57583279 is `success`, with Playwright e2e and Vitest each `success`, not skipped.
- docs/app_map.yml lists the new spec. No new route or mutation/coverage entries, and nothing out of scope.

Findings: none.

Optional:
- Criterion 1's Verify line asks for the existing "trips: create with spots…" journey under a Dec 30 clock. The dev added a separate Dec 30 journey instead. That covers the same thing, but the card could say so.
- Front matter still has `pr: null`. It could be set to 439.

Review-only principles: 1 ok (the test uses no coordinates beyond the existing backdoor seed, and its spot is private) · 2 n/a · 3 n/a (no disables) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (e2e red at 1b1abb74 on mobile; the Vitest uses real flatpickr, not a stub, and the mutant check fails it) · 10 n/a · 11 n/a (no new UI; mobile journey covered) · 12 ok

## QA
- History: 2026-12-23 QA #1 on 57583279: pass.

QA ran in /home/user/wt/S2F-185 at head 57583279 (PR 439) on 2026-12-23, with TEST_DATABASE_NAME=spot2fish_test_s2f185qa and Chromium 1255 from /tmp/pw-s2f185. QA added no commits.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Year-crossing trip journey passes on any day, desktop and mobile | pass | `bin/e2e e2e/journeys.spec.ts -g "trips:"`: 4/4 passed ("create with spots…" and "dates that cross into the next year…" on journeys-desktop and journeys-mobile). "create with spots" used today's real date (Dec 23, end date Jan 1 2027), so it crossed the year with no fixed clock. The year-crossing journey passed with its Dec 30 `page.clock`. I then edited the file locally (reverted afterwards) to use a Jun 15 clock with expected dates from `daysFrom`, and it passed 2/2 on desktop and mobile. Check that the test can fail: with the phone branch disabled, so mobile goes back to `setDate(…, true)`, journeys-mobile failed with `TypeError: Cannot set properties of undefined (setting 'tabIndex')`. |
| 2 | Phone (native input) path with a next-year date is safe, or fixed | pass (path proven safe; no app change needed) | `npx vitest run spec/javascript/controllers/flatpickr_controller_mobile.test.js`: 3/3 pass, using real flatpickr with a phone user agent and a Dec 30 2026 clock. The angler's native-input change saves 2026-12-31 / 2027-01-02 and 2027-01-05 / 2027-01-06 with no errors. The existing flatpickr_controller.test.js also passes, 8/8 across both files. Check that the test can fail: I ran a temporary copy that set the dates by script with `setDate(v, true)`, and the 2 year-crossing examples failed. The mobile e2e above also passes. |
| 3 | Test goes through the date fields as a person or flatpickr would | pass | `pickTripDate` fills the visible `input.<field>.flatpickr-mobile` (datetime-local) on a phone. On desktop it calls flatpickr's `setDate`. Both paths then assert the value of `#trip_<field>`. Neither fills the hidden input directly or skips the dates, and the show page asserts both saved dates. |

Other checks: CI checks on 57583279 are CI gate, Playwright e2e and Tests accompany code, all success. Changed-lines coverage and mutation do not apply because no app code changed, and no file in config/mutation.yml is touched. SPEC_CLOCK does not apply: the card adds no RSpec files, and the dated e2e journey freezes its browser clock. `bin/verify --fast` passed. `bin/spec-for --list` maps 133 RSpec + 9 Vitest + 5 Playwright files (because docs/app_map.yml changed). I did not run those RSpec files on their own: verify --fast ran the mapped non-browser specs, and the card's Vitest and Playwright files were run directly.

Verdict: pass
