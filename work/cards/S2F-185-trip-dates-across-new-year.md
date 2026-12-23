---
id: S2F-185
title: Picking trip dates that cross into a new year works on phones and in the e2e journey
status: approved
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
pr: null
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
