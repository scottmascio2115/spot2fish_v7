---
id: S2F-233
title: A quick Back returns the reader to their place in the blog list
status: ready_to_release
idea: I-261
branch: card/S2F-233-blog-filter-keeps-place
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-230, S2F-231]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 499
---

## Why
`e2e/pages.spec.ts:208` ("filtering the blog keeps the reader's place and the keyboard focus") failed in CI on 2 of 4 heads of PR 490, which changes nothing on `/blog`. A failure blocks every branch's `CI gate`.

- CI run 52253124935, head `bf14eef1`: 1,719 px off.
- CI run 52342240867, head `30331125`: 1,394 px off.

The refiner measured the reader's place before Back: 1,719 px with the first head's blog page and 1,394 px with the second's. So both failures landed at the very top of the page. Pressing Back as soon as the post appears did the same in 11 of 11 local tries. A reader who goes Back quickly can lose their place too, so this is a fault in the page, not only in the test.

**Cause reproduced locally** (Turbo 8.0.23; CI's trace could not be downloaded, so the match with CI rests on the two numbers):
1. The post renders and Turbo scrolls it to the top. The browser sends that `scroll` event a frame later.
2. Back arrives first. On `popstate`, Turbo switches at once to the list's history entry.
3. The late `scroll` event arrives. Turbo saves the post's position, 0, as the list's position.
4. The list renders and Turbo "restores" it to 0.

The wait between steps 1 and 3 was 10 to 20 ms on a fast machine and about 270 ms with the CPU slowed 12 times.

## Acceptance criteria
1. Given a reader far down the filtered blog list who opens a post, when they go Back before the post's own scroll event has arrived, then the list returns to within 5 px of where they were.
   Verify: e2e: `e2e/pages.spec.ts` "going back the moment a post opens keeps the reader's place in the blog list" (new; fails on every run before the fix) · unit: `spec/javascript/restore_scroll.test.js` "drops a scroll event that arrives between Back and the restored page"
2. When the reader goes Back at a normal pace, the list still returns to their place, and filtering still keeps the keyboard focus and reads the result out.
   Verify: e2e: `e2e/pages.spec.ts` "filtering the blog keeps the reader's place and the keyboard focus" (unchanged) · unit: `spec/javascript/controllers/blog_list_controller.test.js`
3. After the restored page renders, scrolling is recorded again. A Back or Forward that Turbo does not handle (no `turbo` in the history state) never stops it.
   Verify: unit: `spec/javascript/restore_scroll.test.js`, one example each · e2e: `e2e/turbo.spec.ts` "navigates without full reloads and restores pages on back and forward" (unchanged)
4. Both blog tests pass 20 times in a row, at normal speed and with the CPU slowed 12 times.
   Verify: `bin/e2e e2e/pages.spec.ts -g "reader's place" --repeat-each 20`; for the slowed run, set `Emulation.setCPUThrottlingRate` locally and do not commit it. Put both results in `## Dev`.

## Design decisions
- Reproduce first. Write the criterion 1 test, run it on unchanged code and record the failure (place, landing position) in `## Dev` before changing anything.
- Make the timing certain, not likely: in the page, a one-time `turbo:load` listener calls `history.back()` when the post loads. No sleep.
- Fix the page. New module `app/javascript/restore_scroll.js`, imported by `application.js`:
  - on `popstate` with `event.state?.turbo`, start holding;
  - while holding, stop `scroll` events in a capture listener on `window` (`stopImmediatePropagation`), so Turbo cannot save them;
  - on `turbo:before-render`, stop holding. Turbo then renders, restores the position and saves it as usual.
- The refiner tried exactly this: 0 of 8 quick Backs lost the place, and 0 of 5 normal ones.
- It applies to every page, because the fault is in how Turbo handles Back, not in the blog list. Don't use Turbo's private `history.restorationData`, and don't patch or upgrade Turbo.
- Leave `blog_list_controller.js` and the test at line 208 as they are. Never a longer timeout, a wider tolerance, a retry, a skip or an added wait.
- If the criterion 1 test does not fail on unchanged code, stop and report it. Change only the test only if the page is shown to be right.
- Judge: `flag: none` stands, as an exception (as for S2F-166 and S2F-167): this repairs Back and adds nothing to see, and a flag starting off would keep the fault and the red CI.
- Judge: `application.js` keeps one ceiling, 167,300 B, now for S2F-230, S2F-231 and this card together. A judge's draft of the module added 83 B on main (166,983) and 68 B on PR 490's code (167,160). So if this card merges before S2F-230, leave the limit at 167,100. Whichever of the two merges second raises only that number, to the measured size rounded up to the next 100 B (about 167,200), with the reason in the comment beside it and in the commit. Trim this module first. Above 167,300 B, stop and come back to the judge.

## Out of scope
- Other Turbo scroll problems, and reporting this one to Turbo.
- The iOS app's own back navigation.
- Any change to CI, `playwright.config.ts` or the blog's design.

## Notes for the developer
- Ruled out as the trigger, 0 lost places each: normal speed (25 runs), fonts delayed 1.5 s (8), CPU slowed 12 times (12). Slowness only widens the gap; Back has to land inside it. The page's one image has a fixed size.
- Turbo code, in `node_modules/@hotwired/turbo/dist/turbo.es2017-esm.js`: `History#onPopState`, `ScrollObserver#onScroll`, `Session#scrollPositionChanged`, `Visit#performScroll`.
- No other code in `app/javascript` listens for `scroll`, so holding the event for that moment affects only Turbo.
- `application.js` is close to its size budget: run `yarn budget`. S2F-230 also adds to that bundle, hence the overlap.
- Add the module and its spec to `docs/app_map.yml` beside `app/javascript/application.js`. Add a row to "Known flaky tests" in `docs/test_reliability.md` with the cause and the fix.
- `e2e/pages.spec.ts` also runs against production after a deploy: the new test must only read.
- Invariants (spot privacy, feed seed/anchor, Skipper caps, N+1, `ensure_eula!`): none touched. Feed pages get the same Back fix; their `:seed` and `:at` are not involved.

## Log
- 2026-12-28 refiner: created from I-261; cause reproduced locally
- 2026-12-28 judge: approve (gate 1 round 1). Flag none is an exception; `application.js` ceiling stays 167,300 B for S2F-230, S2F-231 and this card (Judge lines added, overlaps filled in).

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/499, head `3d432b9a`.

Quick checks, 2026-12-28, all passed: `bin/verify --fast` (2,925 examples, 0 failures, 64 pending), `bin/lint`, `bin/tests-accompany-code`, `yarn test:coverage` (560 tests), `bin/changed-lines-coverage --only js` (6 of 6 lines, 4 of 4 branch arms), `yarn budget`. `CI gate`: still running at hand-off.

Red first (unchanged code; the unit tests against an empty `restore_scroll.js`):
- `bin/e2e e2e/pages.spec.ts -g "reader's place" --repeat-each 5`: "going back the moment a post opens keeps the reader's place in the blog list" failed 5 of 5, `Expected: < 5, Received: 1442`. A temporary probe printed place 1442, landed 0. The unchanged line-208 test passed 5 of 5 in the same run.
- `yarn vitest run spec/javascript/restore_scroll.test.js`: "drops a scroll event that arrives between Back and the restored page": `expected "vi.fn()" to not be called at all, but actually been called 2 times`
- same command: "records scrolling again once the restored page renders": `expected "vi.fn()" to be called 1 times, but got 2 times`
- The other three unit examples guard behaviour that must not change, so they passed before the fix too.

After the fix:
- Criterion 4, both blog tests with `--repeat-each 20`: normal speed 40 of 40; CPU slowed 12 times 40 of 40 (throttling not committed).
- `bin/e2e e2e/turbo.spec.ts`: both tests passed.

Size: `application.js` 166,960 B gzipped (166900 B without the module); limit left at 167,100.

Files: `app/javascript/restore_scroll.js` (new), `app/javascript/application.js`, `spec/javascript/restore_scroll.test.js` (new), `e2e/pages.spec.ts`, `script/bundle_budget.mjs`, `docs/app_map.yml`, `docs/test_reliability.md`.

For the reviewer:
- `script/bundle_budget.mjs` has a line the card did not foresee: `restore_scroll.js: 300`. esbuild also builds every top-level file on its own (as for `frame_missing.js`), and `yarn budget` fails on a bundle without a budget. No existing limit changed.
- Holding ends only on `turbo:before-render`, as the card says. From reading Turbo, not tested: if a Back that needs a fetch is replaced by a visit that renders no page (a frame link that also updates the address), scrolling stays unrecorded until the next page render.

Catch-up, 2026-12-28, head `3ba5b0fabea6c5c4cb6530451262c2280be28343`:
- Merged PR 490's branch (S2F-230) at `25e69e2d`, which contains main `f441ef7a`. No conflicts. PR 490 must merge first, with a merge commit.
- `application.js` is 167,146 B gzipped (167,092 B without this module). Its limit goes from 167,100 to 167,200 B, per the Judge line; no other limit changed. This replaces the "Size" line above.
- Passed: `yarn budget`, `bin/verify --fast` (4,824 examples, 0 failures, 64 pending; 452 JS tests), `bin/lint`, `bin/tests-accompany-code`, `bin/app-map --check`, and both blog tests with `bin/e2e e2e/pages.spec.ts -g "reader's place"`. The 20-run and slowed-CPU runs were not repeated.
- `CI gate`: not finished at hand-off.

## Review
Round 2 (catch-up), 2026-12-28. Old range `a7a8b079..3d432b9a`, new range `25e69e2d..3ba5b0fa` (stacked on S2F-230, PR 490).

Diff identity: differs, in one file, so this round is a review of the whole new diff and not a carried-over verdict. `bin/catch-up-check` reports "not clean" for `script/bundle_budget.mjs` only. A line-by-line comparison of the two diffs shows nothing else but moved line numbers in `docs/app_map.yml`. QA and the pre-merge checks need a pass on `3ba5b0fa` too.

Verdict: approve

Findings: none blocking.

The changed file, `script/bundle_budget.mjs`: `application.js` limit 167,100 to 167,200 B, with the reason beside it and in the commit.
- Measured here: 167,146 B, and 167,092 B without the module. So the module adds 54 B and the comment's numbers are right.
- It is the measured size rounded up to the next 100 B, as the Judge line says, and under the judge's 167,300 B ceiling. No other limit changed.

Do S2F-230 and this card interact? No fault found.
- By reading: S2F-230 adds a Stimulus controller that sets the "When?" value and the zone when the catch form connects. It has no scroll, history or Turbo listener, and moves nothing on the page. This card only stops `scroll` events, and only between Back and the next render. On Back, the form connects after that render has started, when the hold is already over.
- By running, both in one bundle on `3ba5b0fa`: S2F-230's four "catch time" journeys on desktop and phone (two of the four go Back to the catch form), both blog tests and the Turbo back/forward test: 13 of 13 with the two sign-in setups, one run. Unit tests of the four files concerned: 87 of 87.

Criteria: 1 to 3 met, tests unchanged since round 1 and passing on this head. 4: the 20-run and slowed-CPU runs were not repeated on this head, by the developer or here.

Before merging:
- `CI gate` on `3ba5b0fa` was still running when this was written (RSpec, Playwright, mutation and XCUITest unfinished; nothing red). This approval does not replace it.
- PR 490 merges first. PR 499 targets `main`, so until then it also carries S2F-230's changes, which this review did not judge.

Optional:
- `app/javascript/restore_scroll.js:13`: the capture listener also stops scroll events from elements inside the page while holding. Nothing in `app/javascript` listens for those today.
- If Back lands while the post is still rendering, that render's `turbo:before-render` could end the hold early and the old fault could return. From reading Turbo, not reproduced; no worse than before this change.

Review-only principles: 1 n/a, 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (the two new-behaviour unit tests and the e2e test failed first per `## Dev`; the three guard examples pass either way, as stated there), 10 n/a, 11 ok (no new UI; the e2e test runs at 390 px), 12 ok

History: round 1, 2026-12-28, `a7a8b079..3d432b9a`: approve, no findings, `CI gate` green. It tried seven ways for the hold to stay on; only a form answered with a turbo stream during a fetched Back did, harmlessly, until the next render.

## QA
2026-12-28, round 1, head `3d432b9a`. No commits pushed. `CI gate` is green on this head, as are `Playwright e2e`, `Tests accompany code` and `Changed JS lines are tested`.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. A quick Back keeps the place on the blog | pass | `e2e/pages.spec.ts` "going back the moment a post opens keeps the reader's place in the blog list": 20 of 20. With the module emptied it failed 3 of 3 (1,442 px off). The unit example passes. |
| 2. Normal Back, focus and status line unchanged | pass | `e2e/pages.spec.ts` "filtering the blog keeps the reader's place and the keyboard focus": 20 of 20. `blog_list_controller.test.js` passes. |
| 3. Scrolling is recorded again; other history entries never stop it | pass | `restore_scroll.test.js`: 5 of 5. `e2e/turbo.spec.ts` "navigates without full reloads...": 20 of 20. In the app, the place was kept after an anchor jump and Back, a Back answered with a 500, and a Back overtaken by a link or a tag filter. |
| 4. 20 runs in a row, normal and slowed 12 times | pass | Both blog tests: 40 of 40 at normal speed, 40 of 40 slowed (throttling not committed). |

Running app (Chromium, signed in, Pixel 7 and desktop sizes, normal speed and CPU slowed 12 times; the same bundle without the module for comparison):
- Blog, feed within its first page, and spots list to spot page: slow and quick Back, slow Forward, and quick Back then Forward all landed on the exact place. Without the module, quick Back landed at 0 on all three.
- Also kept with the module, checked at normal speed: a spot page as the page returned to, a feed filter, a wheel still turning during Back, two Backs in a row, and Back then Forward before anything rendered.
- Feed with a second page loaded by infinite scroll: exact place when Back came 50 ms or more after the next page opened.

Not blocking, not caused by this card:
- Feed with a second page loaded, Back at the very moment the next page opens, or while it is still loading: the reader lands at the end of the first page (phone 17,351 to about 11,976; desktop 11,144 to about 7,942). Turbo has not stored its copy of the feed yet, so it fetches `/feed` again and gets only the first page. Without the module the reader lands at 0, so this card improves it. Worth its own idea.
- If Back has to fetch the page and the reader scrolls the old page meanwhile, they now return to their saved place, not to where they scrolled the old page.
- The developer's worry (a Back overtaken by a tag filter leaves scrolling unrecorded) did not happen: the filter's visit also fires `turbo:before-render`.
- `Cannot read properties of null (reading 'invalidateSize')` appears in the page with and without the module (map code).

Mutations of `restore_scroll.js`: 5 of 6 killed. The survivor, `stopPropagation` for `stopImmediatePropagation`, behaves the same here, because the listener runs first, in the capture phase on `window`.

Ran: `bin/verify --fast` (passed), `bin/spec-for` on `restore_scroll.js` and `application.js`, `bin/app-map --check`, `yarn budget` (`application.js` 167.0 of 167.1 kB).
Not covered: Safari/WebKit (not installed here) and the iOS app (out of scope). `SPEC_CLOCK` runs do not apply: no dated records. No flag. No file from `config/mutation.yml` is touched.

Verdict: pass

### Round 2, 2026-12-28, head `3ba5b0fa` (S2F-233 on top of S2F-230)
No commits pushed; no tests added. History: round 1 `3d432b9a` pass (above).

| Criterion | Result | Evidence on this head |
| --- | --- | --- |
| 1. A quick Back keeps the place on the blog | pass | `e2e/pages.spec.ts` "going back the moment a post opens...": 20 of 20. With the module left out of the bundle: 3 of 3 failed, 1,442 px off. Unit example passes. |
| 2. Normal Back, focus and status line unchanged | pass | "filtering the blog keeps the reader's place...": 20 of 20. `blog_list_controller.test.js` passes. |
| 3. Scrolling is recorded again; other history entries never stop it | pass | `restore_scroll.test.js` passes. `e2e/turbo.spec.ts` "navigates without full reloads...": 20 of 20. |
| 4. 20 runs in a row, normal and slowed 12 times | pass | Both blog tests: 40 of 40 at normal speed, 40 of 40 slowed (throttling not committed). |

- **S2F-230 journeys:** `bin/e2e e2e/journeys.spec.ts -g "catch time|catch form offline"`: 32 of 32, desktop and phone.
- **Size:** `yarn budget` passes, `application.js` 167.1 of 167.2 kB.

Back to a half-filled catch form (throwaway script, not committed; Los Angeles, desktop and Pixel 7, with this bundle and with the module left out; left at 260 px):

| How the angler left | Place after Back | What is in the form |
| --- | --- | --- |
| Turbo visit, quick Back | Phone 260; desktop 185, the bottom of the page now that "Add details" is closed. Without the module: 0 on both | A fresh form; "When?" is the phone's time now |
| Turbo visit, normal Back | 260, same without the module | Species kept; weight, bait and notes empty; "When?" is the phone's time now |
| Full page load, then Back | 260 on the phone, 185 on desktop, same without the module | Species text, weight, bait and notes kept, species pick lost; "When?" see the finding |

So the module changes only the place, never the form's contents. The form had a new UUID each time, and finishing it (setting "When?" again) logged one catch at the right time. After a quick Back, a catch saved offline waited, was sent once, and had the right time.

Finding, from S2F-230, not from this card (same without the module):
- **With `catch_local_time` on, a full-load Back resets a changed "When?" to now, while the other typed fields stay.** Yesterday 8:30 PM became today 12:33 PM, so a catch saved without looking gets the wrong time. With the flag off, 8:30 PM stays.
- Repro: flag on, `/catches/new`, change "When?" and type a weight, load another page in full (not a Turbo link), go Back. 6 of 6 runs with this bundle.
- Likely cause, from reading the code: the browser puts the typed time back without marking the field as typed in, and the hidden zone field is blank again, so `catch_zone_controller.js` sets the `value` attribute and overwrites it. Its comment says a typed time stays.
- Limits: Playwright turns off the browser's own page cache, which may hide this in a real browser. Not tried in Safari or the iOS app. A plain reload empties the whole form with the flag on or off.
- The flag's stage is `off`, so nobody gets this on release. Fix it before the flag goes to admins. No existing test covers it.

Gates: `bin/verify --fast` passed (4,824 examples, 0 failures, 64 pending; 452 Vitest). `bin/spec-for` on the card's JS and budget files passed (2,979 examples, 0 failures, 64 pending; 84 Vitest). `bin/app-map --check` OK. `catch_local_time`, `catch_time` and `catches` specs: 202 examples, 0 failures under each of `utc-midnight`, `month-end`, `year-end`, `leap-day`.

CI: `CI gate` is red; the one failed job is `XCUITest (app + dev server)`, see `## Risk`. RSpec, Playwright, mutation, `Tests accompany code` and `Changed JS lines are tested` are green. The gate must be green before release.

Run in a separate checkout (`S2F-233-qa2`, removed), because other agents were running e2e in and beside this card's worktree.

Verdict: pass

## Visual
2026-12-28, round 1, head `3d432b9a` against its own base `a7a8b079`, same scratch database and port.

Pages, each on desktop (1280 px) and phone (Pixel 7, 412 px): `/` (guest), `/blog`, `/blog/roll-back-first-debug-second`, `/spots/510` (QA Public Pier), `/feed?seed=1` at the suite's fixed anchor (shows only the empty state on this seed data) and again at a current anchor (full of cards). Short list on purpose: the change is a scroll listener. The suite's other default pages were not captured.

Differences: none. The five listed pages passed the comparison twice (10 of 10 each); the full feed was captured on both sides. All 12 base and branch screenshots are identical pixel for pixel, so there are no diff images, and the captures were removed with the worktree.

Branch screenshots looked at: Material buttons, cards and chips are styled, with no horizontal overflow on the phone.

Not caused by this card (same on the base): on the phone spot page at the top of the page, the floating "Mark Spot" button covers the left part of the "Add a comment" field.

Not covered: maps, videos, dates and the onboarding tour card are masked by the suite, and map tiles are blocked in this session. Scroll position after Back is QA's, not checked here.

Verdict: pass

## Risk
Verdict: red

History: round 1 (2026-12-28, head `3ba5b0fa`): red (XCUITest ran no tests, `CI gate` failed; script `auto_merge`).

Head `3ba5b0fabea6c5c4cb6530451262c2280be28343`, main `f441ef7a4b07c48846218ee9f9619825e4ff6d56`. This is the whole diff against main: it is stacked on S2F-230 (PR 490, `25e69e2d`), and merging PR 499 ships both cards.

- **Why red:** `CI gate` completed `failure`. The one failed check is `XCUITest (app + dev server)` ([run 52377367968](https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52377367968/job/162008734747), attempt 1). **XCUITest did not run:** 0 tests total, 0 passed, 0 failed. `bin/ios-test` booted simulator `2842ADE0-EA39-4B18-B79F-3874B9EB5ECE` (iPhone 17, Xcode 26.6), then `xcodebuild` exited with "Unable to find a device matching the provided destination specifier" and listed only placeholder iOS destinations.
- **Reading of it:** a fault on the hosted runner, not in this diff (neither card changes `ios/`, `bin/ios-test` or the workflow; the same workflow passed on main `f441ef7a`). The automatic requeue does not cover it, because it acts only on a job that ran no step.
- **What XCUITest has and has not seen:** last passes were on `3d432b9a` (S2F-233 alone, run 52354331293) and `b7a610a5` (S2F-230, run 52357426825). It has never run on the two together, nor on S2F-230's own head `25e69e2d` (no runner, run 52371806373, attempt 2).
- **What would clear it:** a fresh iOS UI run that really executes the tests (re-run the failed job, then `CI gate`, as `docs/ci.md` describes for a run that got no usable runner; or a new push), then score again. No code or test change is asked for. Nothing was re-run by me.
- **Script:** `auto_merge` (exit 0), tier high, 105 structural points, 50 files, 1,575 lines. It does not read CI.

| Part | Points and factors | Changed lines |
| --- | --- | --- |
| S2F-230 (main to `25e69e2d`) | all 105: auth +20 (`catch_form_from_phone.rb`), spot_privacy +20 (spot form and patterns views), schema +15 (migration, `schema.rb`), config +15 (`filter_parameter_logging.rb`), jobs_mail +5, admin +5, size +25 | the Ruby lines scored below; migration and flag `catch_local_time` |
| S2F-233 (`25e69e2d` to head) | 7 files: `restore_scroll.js` (new, 15 lines), one import in `application.js`, bundle budget, app map, a doc and two specs; no flag, and it applies to every page | JS only: CI "Changed JS lines are tested" green (developer measured 6 of 6 lines, 4 of 4 branches) |

- **Coverage:** changed Ruby lines 100% (50/50); the tier needs 95%. No uncovered lines.
- **Local run:** own worktree and database, `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no system specs here): 7,414 examples, 0 failures, 64 pending. `RSpec (system)` is green in CI on this head.
- **Other checks on this head:** all `success` or `skipped` (`Already passed on its pull request?`), including `RSpec`, `Playwright e2e`, the 4 mutation jobs, `Old release on the new schema` and `Deployed schema migrates to this commit`.
- **Hard stops:** none.
- **Gaps:** none (0). No raise of the script's score.

### Dev, 2026-12-28: S2F-230's Back fix merged in (PR 499, head `255e9de346eee89a1f4d556d66a51ed20da74d73`)
- Merged `23d9b0ab` (PR 490) without conflicts. This card's own code is unchanged; only the numbers in the `script/bundle_budget.mjs` comment changed (55 B added, 3 B left).
- **Size:** `application.js` 167,152 B gzipped; the limit stays 167,200 B.
- **Passed:** `yarn budget`, `yarn test` (586), `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`, and `bin/e2e` for the blog tests, "catch time" and "catch form offline" (47 passed). `bin/verify --fast` was not repeated here. `CI gate`: still running at hand-off.

## Review (round 3, catch-up)
2026-12-28, head `255e9de346eee89a1f4d556d66a51ed20da74d73`, stacked on S2F-230 (PR 490) at `23d9b0ab`. Last approved: `3ba5b0fa` on `25e69e2d`.

Verdict: approve

Findings: none blocking.

Diff identity: differs only as expected. `25e69e2d..3ba5b0fa` and `23d9b0ab..255e9de3` are the same line for line except two numbers in the `script/bundle_budget.mjs` comment (54 to 55 B, 8 to 3 B). `bin/catch-up-check` therefore reports "not clean", for that file only. I read the whole diff again.

- **Merge `f2dda0e1`:** nothing lost. It equals git's own merge of its two parents, and what it brings in is exactly S2F-230's `25e69e2d..23d9b0ab`.
- **Numbers, measured here:** `application.js` is 167,152 B; 167,097 B at `23d9b0ab`, and the same on this head without the module. So the module adds 55 B and S2F-230 alone leaves 3 B under 167,100, as the comment says.
- **Limit:** 167,200 B is the measured size rounded up to the next 100 B and under the judge's 167,300 B. 48 B are left. S2F-231 can raise it by 100 B at most before it goes back to the judge.
- **With S2F-230's new Back fix:** no conflict found. That fix sets field values and has no scroll or history code.
- **Run on this head:** both blog tests, the Turbo back/forward test, and "catch time" and "catch form offline" on desktop and phone: 39 of 39 with the sign-in setups. Vitest 586 of 586. `yarn budget` and `bin/app-map --check` pass.
- **Criterion 4:** the 20-run and slowed-CPU runs were not repeated on this head; QA's last ones were on `3ba5b0fa`.

Before merging:
- `CI gate` was still running on this head when this was written, with nothing red so far. This approval does not replace it.
- PR 490 merges first. Its code is judged in its own review, not here. If its head moves, this approval no longer covers the stack.

Review-only principles: 1 n/a, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (tests unchanged; red first per `## Dev`), 10 n/a, 11 ok (no new UI; the e2e test runs at 390 px), 12 ok

History: round 1 `3d432b9a` approve; round 2 `3ba5b0fa` approve.

## Visual (head 255e9de3, 2026-12-28)
Verdict: pass

History: the `## Visual` section above passed `3d432b9a`. This is head `255e9de346eee89a1f4d556d66a51ed20da74d73`, stacked on S2F-230 (`23d9b0ab`), against main `f441ef7a`: same scratch database and port, browser in Los Angeles.

**Compared (21 page captures x 4: desktop 1280 px and Pixel 7, light and dark):** the suite's default pages, plus a full feed, the catch form, a catch and its edit form, two spots, the spot forms, `/blog`, `/blog?tag=releases` and one post. Twice at 1% tolerance, once at zero.

**Differences: none from this card**
- `/admin` (new Catch times panel) and the "When?" digits on `/catches/new`: **intended**, they come from S2F-230. `/admin` is pixel-identical to S2F-230's head.
- `/profiles` order and "minutes ago" in the feed, zero tolerance only: **noise**. Main differs from itself in the same way.
- `/catches/1`, phone dark, one zero-tolerance run: **noise**. A few pixels at a card corner, one colour step out of 255; the other runs match.
- The three blog pages are pixel-identical to main.

**Walk (desktop light, phone light, phone dark), the same steps on main, S2F-230 and here**
- Filter the blog by Releases, open a post, go Back the moment it opens: main and S2F-230 land at the top (0 px); here the list is back at the reader's place (776 px on desktop, 1,280 px on the phone). **Intended** (criterion 1). `quick-back-phone-230-then-233.png`, `quick-back-desktop-230-then-233.png`
- Back at a normal pace returns to the same place, and Forward returns to the reader's place in the post (900 px). The post opens at its top. `blog-phone-walk.png`
- The catch form, logbook, catch and spot screens match S2F-230's, except the clock digits. No sideways scroll.

**Not looked at:** the iOS app. Map tiles are blocked in this session. The faults already on main are listed in S2F-230's section for `23d9b0ab`.

Screenshots: `/mnt/project-files/feature-loop-2026-12-28/S2F-233/visual/head-255e9de3/`

## QA (round 3, 2026-12-28, head `255e9de3`)
Verdict: pass

Head `255e9de346eee89a1f4d556d66a51ed20da74d73`, on top of S2F-230 at `23d9b0ab`. History: round 1 `3d432b9a` pass; round 2 `3ba5b0fa` pass, with a finding for S2F-230. No tests added, nothing pushed.

| Criterion | Result | Evidence on this head |
| --- | --- | --- |
| 1. A quick Back keeps the place on the blog | pass | "going back the moment a post opens keeps the reader's place in the blog list": 20 of 20. With the module emptied: 3 of 3 failed, 1,442 px off. `restore_scroll.test.js` passes. |
| 2. Normal Back, focus and status line unchanged | pass | "filtering the blog keeps the reader's place and the keyboard focus": 20 of 20. `blog_list_controller.test.js` passes. |
| 3. Scrolling is recorded again; other history entries never stop it | pass | `restore_scroll.test.js` passes. `e2e/turbo.spec.ts`: both tests, 5 of 5 each. |
| 4. 20 runs in a row, normal and slowed 12 times | pass | Both blog tests: 40 of 40 at normal speed, 40 of 40 slowed (throttling not committed). |

- **S2F-230's finding, on this head too: fixed.** The full set of its Back checks (S2F-230's QA round 2) passed with the flag on and off, desktop and phone: 106 of 106 each way. The browser's own page cache keeps the changed time too.
- **S2F-230 journeys here:** "catch time" and "catch form offline", desktop and phone: 34 passed.
- **Run here:** `yarn test` 586 passed; `yarn budget` (`application.js` within 167,200 B); `bin/app-map --check`; `bin/verify --fast` passed (4,824 examples, 0 failures, 64 pending; 459 Vitest). `bin/spec-for` was not run separately. `SPEC_CLOCK` runs: only on S2F-230's head; this card adds no Ruby.
- **CI:** `CI gate` is green on this head, `XCUITest` included.
- **Not covered:** Safari and the iOS app.

## Risk (head 255e9de3, 2026-12-28)
Verdict: auto_merge

History: round 1 (head `3ba5b0fa`): red (XCUITest ran no tests, `CI gate` failed; script `auto_merge`). The `## Risk` section above is that round.

Head `255e9de346eee89a1f4d556d66a51ed20da74d73`, main `f441ef7a4b07c48846218ee9f9619825e4ff6d56`. This is the verdict for merging PR 499 with a merge commit. It is the whole diff against main, so it ships S2F-233 and S2F-230 (PR 490, `23d9b0ab`) together.

- **CI:** `CI gate` `success`. Every check run is `success` or `skipped` (`Already passed on its pull request?`). `XCUITest (app + dev server)` really ran this time (`bin/ios-test`, full suite, "all checks passed"), on both cards together.
- **Script:** `auto_merge` (exit 0), tier high, 105 structural points, 50 files, 1,683 lines: auth +20 (`catch_form_from_phone.rb`), spot_privacy +20 (spot form and patterns views), schema +15, config +15 (`filter_parameter_logging.rb`), jobs_mail +5, admin +5, size +25. All 105 points are S2F-230's.
- **Coverage:** changed Ruby lines 100% (50/50); the tier needs 95%. No uncovered lines. S2F-233 adds no Ruby.
- **Local run at this head:** `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no system specs here): 7,414 examples, 0 failures, 64 pending. System specs rely on CI, where `RSpec (system)` is green.
- **Hard stops:** none.
- **Gaps:** none (0). No raise of the script's score.
- **Not proven:** S2F-230's own head has a red `CI gate` (its card). Safari and the real iOS app were not walked.

Rollback (production v332, `f441ef7a`):
- Roll the code back to v332. Do not roll the migration back: `catches.caught_at_zone` is nullable, and `f441ef7a` never names it (`git grep`, no hits).
- The `Old release on the new schema` check boots `954fc19c` (`db/rollback_safety.yml`), not v332. For v332 the assurance is the additive column and the grep, not a CI boot.
- Stored catches keep the right moment. v332 shows them on the UTC day.
- `catch_local_time` is at stage `off` in the registry (production settings not read). `flag-off` hides the zone field on new forms only; zoned catches keep their zone display. Where the flag was on, a form opened before a code rollback and sent after it would be read as UTC.
- The blog Back fix (`restore_scroll.js`) has no flag and applies to every page: undo it by rolling back or reverting.

### Catch-up, 2026-12-30 (PR 499, head `ee54cc44836c650bf7f3fdee0016f5e8da43709f`)
Merged main `2df9dcdd` (PRs 502 and 503, blog grades, live as v333). No conflicts. The cards' own added and removed lines are the same as at `255e9de3`. `bin/catch-up-check` says not clean, because main also changed `app/services/admin_metrics.rb` and `app/views/admin/dashboard/index.html.erb` (S2F-230's admin panel sits there too), so review, QA and the pre-merge checks run again. PR 490 stays at `23d9b0ab`, contained in this head.

## Review (round 4, catch-up, 2026-12-30)
Head `ee54cc44836c650bf7f3fdee0016f5e8da43709f` (PR 499), main `2df9dcddd50dfb9f1826ed62d15e21f1643e519d`. Last approved: `255e9de3` on `f441ef7a`.

Verdict: changes

The merge and both cards' code are fine. The one finding comes from main, but it makes this head's `CI gate` fail.

Findings:
1. **Mutation testing cannot run on this head: jobs 2, 3 and 4 of 4 failed; job 1 was still running** ([run 52657911921](https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52657911921)). No mutant survived; the specs failed before any mutant was made.
   - Where: `script/agent_loop/mutation_runner.rb:19` leaves `work/` out of its copy of the app. Since PRs 502 and 503, `/admin` reads `work/announcements/voice_reference.yml` and two posts beside it (`app/services/blog_grade_measures.rb:14` and `:33`, through `script/agent_loop/voice.rb:127`). So the admin specs of `app/controllers/admin/base_controller.rb` fail there with `Errno::ENOENT`.
   - Not from these cards: plain main `2df9dcdd` without `work/` fails 45 admin examples the same way. Main's own checks did not show it, because this workflow runs only on pull requests that touch a listed file (here `app/models/catch.rb`) and nightly. The next nightly run on main should fail too.
   - Production is not affected by this, from reading: there is no `.slugignore`, so `work/` is deployed.
   - Done: a separate PR to main lets the mutation copy keep `work/announcements/`, with a spec; then this branch catches up and `CI gate` is green. Tried here: with only that folder kept and the other skipped folders (`ios`, `e2e`, `docs`, `.claude`, `.github`) removed, the admin and route specs pass, 557 of 557. The runner is a gate script, so that PR is a `gate_integrity` stop for Scott. Do not put it on this branch, and do not get round it by editing `config/mutation.yml`.

**The merge**
- Its tree equals git's own merge of `255e9de3` and `2df9dcdd` (tree `441b14ff`); nothing was edited by hand and nothing is lost from either side.
- Diff identity: every added and removed line is the same as at `255e9de3`, and so are main's. `bin/catch-up-check` says not clean only for `app/services/admin_metrics.rb` and `app/views/admin/dashboard/index.html.erb`, as expected.

**The two changes together on `/admin`** (measured on this head and on main)
- Placement: `catch-times` stays right after `late-catches`; `blog-grades` stays right after `blog-views`. No duplicate ids or section titles, and no skipped heading level.
- Queries: 47, against 46 on main; the extra one is the catch times count. The number stays the same with more catches. The blog grades add none.
- Caching: only the blog grades are kept in memory, in production, from files that change only with a release. The catch times count is read on every load. Neither affects the other.
- Sizes: `application.js` 167,152 of 167,200 B, unchanged. `application.css` 20,994 of 21,000 B, the same on main: 6 B left, so the next style change will need room.

**Run here** (own copy, database and ports): 796 Ruby examples of both changes, 586 Vitest, `yarn budget`, `bin/app-map --check`, RuboCop on the changed files, `bin/lint` and `bin/migration-guard` pass. `bin/e2e`, 41 of 41: both blog tests, Turbo back and forward, "catch time", "catch form offline" and the admin journey, desktop and phone. The 20-run and slowed-CPU runs were not repeated.

**Still running in CI when this was written:** RSpec (non-system), Playwright, XCUITest, mutation job 1 and `CI gate`.

Review-only principles: 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 ok (the count is in `AdminMetrics`), 8 n/a, 9 ok (tests unchanged), 10 n/a, 11 ok, 12 ok

History: round 1 `3d432b9a`, round 2 `3ba5b0fa`, round 3 `255e9de3`: approve.

## Visual (head ee54cc44, 2026-12-30)
Verdict: pass

History: `3d432b9a` pass, `255e9de3` pass. This is head `ee54cc44836c650bf7f3fdee0016f5e8da43709f` (with S2F-230) against main `2df9dcdd`, which has the blog grades and the edited posts: same scratch database and port.

**Compared (26 page captures x 4: desktop 1280 px and Pixel 7, light and dark):** the pages listed in S2F-230's section for this head. Twice at 1% tolerance, once at zero.

**Differences: none is a breakage**
- `/blog`, `/blog?tag=releases`, all six published posts and the learning path: pixel-identical to main outside the masked dates, in all four.
- `/agentic-flow`, zero tolerance only: **intended**, a side effect. Its "Test files" number goes from 507 to 512. `agentic-flow-main-branch.png`
- `/admin` and "When?" on `/catches/new`: **intended**, from S2F-230. The rest is noise that main also shows against itself. Details in that card.

**Walk (desktop, Pixel 7 and a 360 px phone, light and dark), the same steps on main and here**
- Filter the blog by Releases, open a post, go Back the moment it opens: main lands at the top (0 px) every time; here the list is back at the reader's place every time (1,154 px, 1,789 px and 2,094 px). **Intended** (criterion 1). `quick-back-phone-before-main-branch.png`, `quick-back-desktop-main-branch.png`
- Back at a normal pace returns to the same place on both. A post opens at its top. No sideways scroll, no script errors.
- Blog list and posts looked at: titles, chips, buttons and pictures are in order, dark text readable. `blog-pages.png`

**Not looked at:** the iOS app; Forward was not walked again.

Screenshots: `/mnt/project-files/feature-loop-2026-12-28/S2F-233/visual/head-ee54cc44/`

## QA (round 4, 2026-12-30, head `ee54cc44`)
Verdict: pass (all four criteria). **`CI gate` is red on this head, so it cannot merge yet; the cause is on main, not in this card.**

Head `ee54cc44836c650bf7f3fdee0016f5e8da43709f`: main `2df9dcdd` (blog grades) merged in; the cards' own added and removed lines equal `255e9de3`'s (compared). History: rounds 1 to 3 (`3d432b9a`, `3ba5b0fa`, `255e9de3`) pass. No tests added, nothing pushed.

| Criterion | Result | Evidence on this head |
| --- | --- | --- |
| 1. A quick Back keeps the place on the blog | pass | "going back the moment a post opens...": 20 of 20. With the module emptied: 3 of 3 failed, 1,442 px off. `restore_scroll.test.js` passes. |
| 2. Normal Back, focus and status line unchanged | pass | "filtering the blog keeps the reader's place...": 20 of 20. `blog_list_controller.test.js` passes. |
| 3. Scrolling is recorded again; other history entries never stop it | pass | `restore_scroll.test.js` passes; `e2e/turbo.spec.ts`: both tests, one run. |
| 4. 20 runs in a row, normal and slowed 12 times | pass | Both blog tests: 40 of 40 at normal speed, 40 of 40 slowed (throttling not committed). |

**Why `CI gate` is red (needs a fix on main):** 3 of the 4 mutation jobs stop before testing any mutant of `app/controllers/admin/base_controller.rb`: "failed without any mutation".
- Cause: main's new blog grades panel makes `/admin` read `work/announcements/voice_reference.yml`. The mutation sandbox leaves out `work/` (`SKIPPED`, `script/agent_loop/mutation_runner.rb:19`), so `/admin` raises `Errno::ENOENT` there.
- It is not a flake: it failed here on this head and on plain main `2df9dcdd`. A re-run will not help, and main's nightly mutation run should fail the same way.
- Tried in a scratch copy: with `work/` copied into the sandbox, that file's 3 mutants are killed. The runner is one of the loop's gate files, so who may change it is for the orchestrator.
- The deployed app is not affected by this gap as far as the repository shows: it has no `.slugignore`, so `work/` ships. Production was not checked.

**Where main's change meets this card** (Chromium, desktop and Pixel 7, throwaway script):
- `/blog`, `/blog?tag=releases`, `/blog?sort=oldest`, normal speed and slowed 12 times: every post opened, two quick Backs in a row, then a normal Back and Forward. All returned to the exact place. A learning path with a quick Back too.
- The six published posts: 200, images load, no leftover Markdown, no sideways scroll, no dead internal link. The two drafts answer 404.
- From a grade's link on `/admin` to the post, quick and normal Back: exact place. This also holds without the module, so it shows no harm, not the fix.
- Not from this card (same with the module left out): Back from `/agentic-flow`, which loads in full, landed 48 px (desktop) or 69 px (phone) above the place on the Releases list.

**Run here:** `bin/verify --fast` passed (4,829 examples, 0 failures, 64 pending; 459 Vitest). A first run had 2 failures, both caused by my own scratch test file being in the checkout; the passing run is on a clean one. `yarn test` 586 passed. `yarn budget` passes. `bin/spec-for` was not run separately.
**CI:** everything else that ran is green, `XCUITest` included.
**Not covered:** Safari and the iOS app by hand.

### Next catch-up (noted 2026-12-30 08:33Z)
Hold until PR 504 (S2F-240, season page, flag off) is live and Scott has answered the mutation check card. Then in one go: merge main, the check fix if he says yes inside this PR, and the season page's `SeasonReview#day_of` reads the day with `CatchTime.local` and `caught_at_zone`, with two examples (PR 504's description says how). That last part is a real change to S2F-230: review, QA, visual, CI and risk again.

## Review (round 5, catch-up, 2026-12-30)
Head `15e9ecf4110bf4187f8e0135794423225a84cdda` on main `ad1505a4c116ba3b7b593e4e4484c089c82f1c41`. This card's code was last approved up to `ee54cc44`.

Verdict: approve

Findings: none blocking. **This does not make the head mergeable: `CI gate` is red.** The failed jobs it lists are mutation 2, 3 and 4 of 4, all from the known gap on main (the runner leaves out `work/`), which waits for Scott. `XCUITest` was still running at the last look. The gate must be green before release.

- **This card's code is unchanged.** The merge `b482200b` lost nothing from either side: it differs from git's own merge only in the three resolved conflicts (`docs/app_map.yml`, `docs/feature_flags.yml`, `e2e/journeys.spec.ts`), and each keeps both sides.
- **New on this branch since then:** `a72a036c` and `15e9ecf4`, the season page on the catch's own day. That is S2F-230's change, judged in its card, "Review (season page and catch-up through PR 499, 2026-12-30)". It has no JavaScript and does not touch Back or scrolling.
- **Not run here:** the blog tests on this head; QA has them.

Review-only principles: 1 n/a, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (this card's tests unchanged), 10 n/a, 11 ok (no new UI), 12 ok

History: rounds 1 to 3 (`3d432b9a`, `3ba5b0fa`, `255e9de3`) approve; round 4 (`ee54cc44`) changes, for the mutation runner only.

## Visual (head 15e9ecf4, 2026-12-30)
Verdict: pass

History: `3d432b9a`, `255e9de3` and `ee54cc44` pass. This is head `15e9ecf4110bf4187f8e0135794423225a84cdda` (with S2F-230) against main `ad1505a4`, which adds the season page: same scratch database and port.

**Compared (25 pages x 4: desktop 1280 px and Pixel 7, light and dark):** the pages listed in S2F-230's section for this head. Twice at 1% tolerance, once at zero.

**Differences: none is a breakage**
- `/blog`, `/blog?tag=releases` and all six published posts: pixel-identical to main outside the masked dates, in all four. `blog-list.png`
- `/agentic-flow`, zero tolerance only: **intended**, a side effect. "Test files" goes from 510 to 515. `agentic-flow-main-branch.png`
- The season page, logbook dates, `/admin` and "When?" on `/catches/new`: **intended**, from S2F-230. The rest is noise that main also shows against itself. Details in that card.

**Walk on this head (desktop and Pixel 7, light and dark):** filter the blog by Releases, open a post, go Back the moment it opens. The post opens at its top and the list is back at the reader's place every time (1,413 px on desktop, 2,095 px on the phone; criterion 1). No script errors. Main was not walked again: its jump to the top is recorded for `ee54cc44`.

**Not looked at:** Forward, Back at a normal pace, the learning path page, the iOS app.

Screenshots: `/mnt/project-files/feature-loop-2026-12-28/S2F-233/visual/head-15e9ecf4/`

## QA (round 5, 2026-12-30, head `15e9ecf4`)
Verdict: pass (all four criteria). `CI gate` is red on this head, only from the known mutation problem.

Head `15e9ecf4110bf4187f8e0135794423225a84cdda` on main `ad1505a4`. History: rounds 1 to 4 (`3d432b9a`, `3ba5b0fa`, `255e9de3`, `ee54cc44`) pass. No tests added, nothing pushed.

| Criterion | Result | Evidence on this head |
| --- | --- | --- |
| 1. A quick Back keeps the place on the blog | pass | "going back the moment a post opens...": 20 of 20. With the module emptied: 3 of 3 failed, 1,442 px off. `restore_scroll.test.js` passes. |
| 2. Normal Back, focus and status line unchanged | pass | "filtering the blog keeps the reader's place...": 20 of 20. `blog_list_controller.test.js` passes. |
| 3. Scrolling is recorded again; other history entries never stop it | pass | `restore_scroll.test.js` passes; `e2e/turbo.spec.ts` "navigates without full reloads...", one run. |
| 4. 20 runs in a row, normal and slowed 12 times | pass | Both blog tests: 40 of 40 at normal speed, 40 of 40 slowed (throttling not committed). |

**Run here:** `bin/verify --fast` passed (4,896 examples, 0 failures, 64 pending; 459 Vitest). `yarn test` 586 passed. `yarn budget` passes, `application.js` at 167.2 of 167.2 kB. `bin/spec-for` was not run separately.
**CI:** 3 of 4 mutation jobs fail for the reason given in round 4 (the runner's copy lacks `work/`); every other check is green.
**Not covered:** Safari and the iOS app by hand. The blog was not walked by hand again on this head.
The season page checks are in S2F-230's section for this head.

## Dev (safety check change, 2026-12-30, head `7e4f69ac`)
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/499, head `7e4f69ac77aca7320b43be2d7c3b67d42393c0d1`, pushed without force. Answers finding 1 of Review round 4. Scott approved this gate change on 2026-12-30, on a decision card, inside this PR; the PR body says so near the top.

**Changed (two files):**
- `script/agent_loop/mutation_runner.rb`: the check's copy of the app keeps `work/announcements/`. The rest of `work/` is still skipped. No other gate file, threshold or `config/mutation.yml` entry changed.
- `spec/agent_loop/mutation_spec.rb`: "copies work/announcements/, which /admin reads, and nothing else from work/". It builds a small repository and runs the runner's real copy step.

**Red first:** `bin/rspec -r rails_helper spec/agent_loop/mutation_spec.rb`: `expected: ["app/models/spot.rb", "work/announcements/voice_reference.yml", "work/announcements/2026-12-20-post.md"] got: ["app/models/spot.rb"]`; 35 examples, 1 failure (commit `b65b2b93`). After the change: 0 failures. The file run alone without `-r rails_helper` stops at `uninitialized constant DatabaseCleaner`; it did so before this change too.

**Mutation check, run here:** no survivor, no new equivalent entry.
- `app/controllers/admin/base_controller.rb`: 3 of 3 killed.
- The failed CI parts, 2, 3 and 4 of 4, one after another with 4 workers: 255 mutants each, 765 in all. 727 killed by a spec, 1 timeout, 37 already listed as equivalent. All 24 subjects passed unmutated.
- The timeout is `app/models/concerns/sign_in_lock.rb:53`, drop `.super_method`. It timed out again when run alone (32 s against 2.5 s for the unmutated specs), so it is not load. The check counts a timeout as killed.
- Part 1 was not run here; it passed in CI on `15e9ecf4`.

**Quick checks:** `bin/verify --fast` (4,897 examples, 0 failures, 64 pending; 459 Vitest), `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code --base origin/main`: pass. `bin/e2e` not run: nothing a browser shows changed.

**CI gate:** not waited for; it started with this push.

**For the orchestrator:** `main` moved to `c0485d97` (PR 487, blog post Part 2) during this work. It is not merged into this branch; git reports no conflict.

## Review (round 6, safety check change and catch-up, 2026-12-30)
Head `a3c321f2295bfb0806538dca430f7627ea498822` (PR 499) on main `c0485d97944c04a59368638c89a89ab6b27ec12f`. Last approved: `15e9ecf4` on `ad1505a4`.

Verdict: approve

Findings: none blocking. **Not mergeable until `CI gate` is green:** when this was written the four mutation jobs, both RSpec jobs, Playwright and XCUITest were unfinished, with nothing red.

**Diff identity: same.** `ad1505a4..7e4f69ac` and `c0485d97..a3c321f2`; `bin/catch-up-check` says clean, and so does a direct comparison without `index` lines. The merge is git's own merge of its two parents, unedited. Apart from the two mutation runner files, the diff is also the one approved at `15e9ecf4`.

**The gate change (`b65b2b93`, `7e4f69ac`) does what the approval quoted in the review request says, and nothing wider.** I did not see the decision card itself. It stays a `gate_integrity` stop, so the releaser confirms the approval.
- **Pattern, `script/agent_loop/mutation_runner.rb:20`:** old and new compared on every path in the repository's history (2,234) and 1,292 made-up ones. They differ only for paths under `work/announcements/`, which are now kept. Nothing that was copied before is skipped now. The `x` flag drops only the line break; the escapes are intact.
- **The check is no weaker:** mutants, specs, time limits, how results are counted and `config/mutation.yml` are untouched. Specs must still pass unmutated first. The copy gains 20 small files (0.9 MB).
- **Run here on `app/controllers/admin/base_controller.rb`:** old runner stops with `Errno::ENOENT`, "failed without any mutation"; new runner kills 3 of 3. The other subjects were not run here; the developer reports parts 2 to 4 without a survivor.
- **Test, `spec/agent_loop/mutation_spec.rb:222`:** committed first, runs the real copy step, and fails with the old pattern. It also fails when all of `work/` is kept, when the lookahead loses its last slash or its anchor, and when `.github` is no longer skipped.
- **PR body:** describes the change plainly near the top: what, why, test, proof, and Scott's approval.

Run on this head, in my own copy and databases: `mutation_spec.rb` 35 examples, 0 failures; blog, admin, season page and catch time request specs 182, 0 failures; RuboCop on both files and `bin/app-map --check` clean. Not run: the blog browser tests (QA has them) and `bin/verify --fast`.

Optional:
- `spec/agent_loop/mutation_spec.rb:203`: the comment "What the weekly mutation-tester agent starts from" belongs to the block at line 231; the new block was put between them.
- PR body, "What": "no other gate file, threshold ... changes" is true of the gate change, but the same PR raises the `application.js` limit by 100 B (explained under "Bundle"). "In this change" would avoid a misreading.

Review-only principles: 1 n/a, 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (failed first, and again here with the old pattern), 10 n/a, 11 n/a, 12 ok

History: rounds 1 to 3 and 5 (`3d432b9a`, `3ba5b0fa`, `255e9de3`, `15e9ecf4`) approve; round 4 (`ee54cc44`) changes, for the mutation runner only, now answered.

## QA (round 6, 2026-12-30, head `a3c321f2`)
Verdict: pass (all four criteria, and the mutation check change). `CI gate` was still running at 14:36Z, waiting for XCUITest; every other check that applies is green, all 4 mutation jobs among them.

Head `a3c321f2295bfb0806538dca430f7627ea498822` on main `c0485d97`. History: rounds 1 to 5 (`3d432b9a`, `3ba5b0fa`, `255e9de3`, `ee54cc44`, `15e9ecf4`) pass. No file in `app/`, `config/`, `lib/`, `db/` or `e2e/` changed since `15e9ecf4`. No tests added, nothing pushed.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. A quick Back keeps the place on the blog | pass | Run again: "going back the moment a post opens...", 5 of 5 as committed, 5 of 5 on desktop, 5 of 5 on Pixel 7. The run with the fix taken out carries over from `15e9ecf4`. |
| 2. Normal Back, focus and status line unchanged | pass | Run again: "filtering the blog keeps the reader's place...", the same 15 of 15. |
| 3. Scrolling is recorded again; other history entries never stop it | pass | Vitest ran again in `bin/verify --fast`. `e2e/turbo.spec.ts` carries over from `15e9ecf4`. |
| 4. 20 runs in a row, normal and slowed 12 times | pass | Carries over from `15e9ecf4` (40 of 40 each). Not repeated: 5 runs per size here, none slowed. |

The committed blog tests always use a 390x844 window. For the desktop (1280x720) and Pixel 7 runs, that line was taken out in a scratch copy. The new Part 2 post is published, so it was in the list.

**Mutation check change (`b65b2b93`, `7e4f69ac`):**
- `bin/mutation-test --subject app/controllers/admin/base_controller.rb` works: 3 of 3 killed, exit 0.
- With `mutation_runner.rb` as on main, in a scratch copy: the new example fails (`got: ["app/models/spot.rb"]`; 35 examples, 1 failure), and the same mutation command stops at "failed without any mutation", exit 2. Without `work/announcements/`, the admin example it stopped at fails on the missing `voice_reference.yml`.
- On this head `mutation_spec.rb` passes, 35 examples.

**Run here:** `bin/verify --fast` passed (4,897 examples, 0 failures, 64 pending; 459 Vitest). It includes `bin/spec-for --no-system`.
**Small, not blocking:** in `mutation_spec.rb` the comment "What the weekly mutation-tester agent starts from" now sits above the new `Worker` block, not the block it describes.
**Not covered:** Safari and the iOS app by hand.

## Risk (head a3c321f2295bfb0806538dca430f7627ea498822, 2026-12-30)
Verdict: hard_stop (pending on CI: `CI gate` and `XCUITest` still running at 14:54Z; a failure there makes this red)

History: round 1 (`3ba5b0fa`) red (XCUITest ran no tests); round 2 (`255e9de3`) auto_merge; round 3 is this one.

Main `c0485d97`. Whole diff of PR 499: S2F-233, S2F-230 (PR 490, `23d9b0ab`, an ancestor, with its season page change) and the mutation runner change.

- **Script:** `hard_stop` (exit 2), tier high, 105 structural points, 55 files, 1,848 lines: auth +20 (`app/controllers/concerns/catch_form_from_phone.rb`), spot_privacy +20 (spot form and patterns views), schema +15, config +15 (`config/initializers/filter_parameter_logging.rb`), jobs_mail +5, admin +5, size +25.
- **Coverage:** changed Ruby lines 100% (52/52); the tier needs 95%. No uncovered lines. Changed JS: CI "Changed JS lines are tested" green.
- **Local run:** `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no system specs here): 7,515 examples, 0 failures, 64 pending. `RSpec (system)` is green in CI on this head.
- **Gaps:** none (0). No raise of the script's score.
- **Hard stop 1 (the only one):** `gate_integrity`, `script/agent_loop/mutation_runner.rb` (the check's copy of the app now keeps `work/announcements/`). Scott approved it on a decision card, 2026-12-30 13:49Z ("Yes, inside PR 499", `work/decisions.md`), and presses Merge himself. The verdict is not lowered for that.
- **Other hard stops:** none. `docs/feature_flags.yml` only adds the `catch_local_time` entry (no existing entry changes), so it is not a stop.
- **For Scott, not a script stop:** the PR also raises the `application.js` size limit in `script/bundle_budget.mjs` from 167,100 to 167,200 B (the judge's ruling on this card, under the 167,300 B ceiling) and adds a 300 B entry for `restore_scroll.js`.
- **CI:** at 14:54Z every other check run on this head is `success` or `skipped` (`Already passed on its pull request?`), the 4 mutation jobs included. `XCUITest (app + dev server)` (started 14:36Z) and `CI gate` are in progress.
- **Migration:** `db/migrate/20261228090000_add_caught_at_zone_to_catches.rb` (blob `d9fab939`) and `db/schema.rb` (`0a262940`) are byte-identical to the audited `30331125`; `db/`, `script/upgrade_path`, `spec/migrations` and `spec/upgrade_path` have no diff from it. `bin/migration-guard --base origin/main`: pass.
- **Privacy (season page):** no zone in any output. `SeasonReview` plucks `caught_at_zone` into a private row and uses it only to pick the day; the view prints counts, names and `%b %-d, %Y` dates.

Rollback (read from `work/decisions.md` and GitHub's deployment records; production was not touched):
- Last release recorded as healthy: v334, `ad1505a4`. GitHub shows main `c0485d97` (PR 487, blog only) deployed successfully at 14:25:35Z; its Heroku release number and watch result are unknown here (no `work/releases` file for it). Roll the code back to whatever release of `c0485d97` is current at merge time.
- Do not roll the migration back: `catches.caught_at_zone` is nullable, and neither `ad1505a4` nor `c0485d97` names it (`git grep`, no hits).
- `Old release on the new schema` boots `954fc19c` (`db/rollback_safety.yml`), not v334. For v334 the assurance is the additive column and the grep.
- Stored catches keep the right moment; old code shows them, on the season page too, on the UTC day.
- `flag-off catch_local_time` only hides the zone field on new forms; zoned catches keep their zone display, the season page included. A form opened with the flag on before a code rollback and sent after it would be read as UTC.
- The blog Back fix (`restore_scroll.js`) and the mutation runner change have no flag: undo by rolling back or reverting.
- Merge with a merge commit (PR 490 is contained in this head).

## Review (round 7, catch-up, 2026-12-31)
Head `939ff40f78f27f6471d3e2ec68bab913a35840d6` (PR 499) on main `61b2d645a3ad4d20bfdea7f84116859d1bca54fa` (PR 509, the Total row in the admin blog views table). Last approved: `a3c321f2` on `c0485d97`.

Verdict: approve

Findings: none blocking. **Not mergeable until `CI gate` is green:** at 20:56Z the four mutation jobs, both RSpec jobs, Playwright and XCUITest were still running, with nothing red.

**Diff identity: differs, in one file.** `bin/catch-up-check` (`c0485d97..a3c321f2` against `61b2d645..939ff40f`) says "not clean" for `spec/requests/admin_spec.rb` only, because of the conflict. So this verdict is a review of the resolution, not a carried-over one, and QA and risk need their own pass on this head.
- **Against git's own merge:** the only difference is in that spec. The three conflict markers are gone, and an `end` and a blank line now separate the two tests. `docs/app_map.yml` is git's own merge.
- **Both tests are whole:** the "catch times section" block (`spec/requests/admin_spec.rb:1269`, 40 lines) is byte-identical to `a3c321f2`, and "ends the blog views table with a row totalling every page" (`:1310`, 14 lines) to `61b2d645`. Both sit directly in `context 'as an admin'`, as before.
- **Everything else is the same:** the card diffs match line for line except three lines of surrounding context in that spec. What the head adds to `a3c321f2` is PR 509's three files, with the same line counts. The mutation runner change is unchanged and stays a `gate_integrity` stop.

Run on this head, in my own copy and database: `admin_spec.rb` 102 examples, 0 failures; all non-browser admin specs plus `mutation_spec.rb` 298, 0 failures. With the view from before PR 509 the Total test fails (`got: []`). RuboCop on the spec, ERB lint on the view and `bin/app-map --check` clean. Not run: browser tests and `bin/verify --fast`.

Review-only principles (merge only): 1 n/a, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 ok (the Total row adds up rows `AdminMetrics` already returned), 8 n/a, 9 ok, 10 n/a, 11 n/a (PR 509's view, already on main), 12 ok

History: rounds 1 to 3, 5 and 6 (`3d432b9a`, `3ba5b0fa`, `255e9de3`, `15e9ecf4`, `a3c321f2`) approve; round 4 (`ee54cc44`) changes, since answered.

## QA (round 7, 2026-12-31, head `939ff40f`)
Verdict: pass (all four criteria, and the mutation check change).

Head `939ff40f78f27f6471d3e2ec68bab913a35840d6` on main `61b2d645`. History: rounds 1 to 6 (`3d432b9a`, `3ba5b0fa`, `255e9de3`, `ee54cc44`, `15e9ecf4`, `a3c321f2`) pass. Since `a3c321f2` only PR 509 (Total row in the admin blog views table) came in from main. Nothing on `/blog` changed. No tests added, nothing pushed.

| Criterion | Result | Run again on this head | Carried over |
| --- | --- | --- | --- |
| 1. A quick Back keeps the place on the blog | pass | "going back the moment a post opens...", once; Vitest | 5 of 5 per screen size (`a3c321f2`); fails with the fix taken out (`15e9ecf4`) |
| 2. Normal Back, focus and status line unchanged | pass | "filtering the blog keeps the reader's place...", once; Vitest | 5 of 5 per screen size (`a3c321f2`) |
| 3. Scrolling is recorded again; other history entries never stop it | pass | Vitest | `e2e/turbo.spec.ts` (`15e9ecf4`) |
| 4. 20 runs in a row, normal and slowed 12 times | pass | not repeated | 40 of 40 each (`15e9ecf4`) |

**Mutation check change:** `mutation_spec.rb` passed inside `bin/verify --fast`. The mutation runs carry over from `a3c321f2`.
**Run here:** both blog journeys passed, no retries, in their fixed 390x844 window. `bin/verify --fast` passed (4,898 examples, 0 failures, 64 pending; 459 Vitest).
`blog_list_controller.test.js` is not in the fast set; it ran separately with `restore_scroll.test.js` and passed.
**Dates:** neither blog journey failed on Dec 31; they were not run with the clock moved. The New Year runs and the `/admin` check with the Total row are in S2F-230's section for this head.
**Not covered:** Safari and the iOS app by hand.
**CI:** `CI gate` green on this head (21:11Z), XCUITest and Playwright included.

## Risk (head 939ff40f78f27f6471d3e2ec68bab913a35840d6, 2026-12-31)
Verdict: hard_stop

History: round 1 (`3ba5b0fa`) red (XCUITest ran no tests); round 2 (`255e9de3`) auto_merge; round 3 (`a3c321f2`) hard_stop, pending CI; round 4 is this one.

Main `61b2d645` (PR 509). Whole diff of PR 499: S2F-233, S2F-230 (PR 490) with its season page change, and the mutation runner change. New since `a3c321f2`: only the merge of main; the one conflict, in `spec/requests/admin_spec.rb`, is reviewed in round 7.

- **Script:** `hard_stop` (exit 2), tier high, 105 structural points, 55 files, 1,848 lines: auth +20, spot_privacy +20, schema +15, config +15, jobs_mail +5, admin +5, size +25 (files as in round 3).
- **Coverage:** changed Ruby lines 100% (52/52); the tier needs 95%. No uncovered lines. CI "Changed JS lines are tested": success.
- **Local run at this head:** own worktree and database, `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no system specs here): 7,516 examples, 0 failures, 64 pending. `RSpec (system)` is green in CI on this head.
- **CI:** `CI gate` `success` (21:11Z). 38 check runs: 30 `success`, 8 `skipped`, none failed. `XCUITest`, Playwright, both RSpec jobs and the 4 mutation jobs are green.
- **Gaps:** none (0). No raise of the script's score.
- **Hard stop 1 (the only one):** `gate_integrity`, `script/agent_loop/mutation_runner.rb` (the check's copy of the app keeps `work/announcements/`). Scott approved it on a decision card, 2026-12-30 13:49Z ("Yes, inside PR 499", `work/decisions.md`), and presses Merge himself. The verdict is not lowered for that.
- **Migration:** `db/migrate/20261228090000_add_caught_at_zone_to_catches.rb` (blob `d9fab939`) and `db/schema.rb` (`0a262940`) are still byte-identical to the audited `30331125`, as are the trees of `db/`, `script/upgrade_path`, `spec/migrations` and `spec/upgrade_path`. `bin/migration-guard --base origin/main`: pass.
- **For Scott, not a script stop:** the `application.js` size limit goes from 167,100 to 167,200 B and `restore_scroll.js` gets a 300 B entry. `docs/feature_flags.yml` only adds `catch_local_time`.

Rollback: main `61b2d645` shows a successful deployment at 20:55Z (GitHub record; its Heroku release number and watch result were not read, production not touched). Roll the code back to whatever release is current at merge time. Do not roll the migration back: `catches.caught_at_zone` is nullable and `61b2d645` does not name it in `app`, `lib`, `config` or `db`. The rest of round 3's rollback notes still apply. Merge with a merge commit.
