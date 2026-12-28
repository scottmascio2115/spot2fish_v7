---
id: S2F-233
title: A quick Back returns the reader to their place in the blog list
status: in_checks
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
risk: null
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

## Review
Round 1, 2026-12-28. Range `a7a8b079..3d432b9a` (`git diff` on the merge base with `main` at `27c683c8`). `CI gate` on `3d432b9a`: completed, success.

Verdict: approve

Findings: none blocking.

Criteria:
1. Met. Own probe (place 900 px): landed 0 with the module left out of the bundle, 900 with it.
2. Met. The line-208 test is unchanged. Both blog tests passed 5 of 5 each here.
3. Met. Unit examples for the render, for no state and for another script's state.
4. Not repeated at 20 or with the CPU slowed; the developer's 40 of 40 twice is taken from `## Dev`.

Does the hold ever fail to end? Each case was run in Chromium against this head's bundle and one without the module, then checked for whether a listener added after Turbo's still heard scrolls:

| Case | Result with the module |
| --- | --- |
| Back needs a fetch, reader clicks a tag filter (frame link that advances the address) | Ends; place kept (900, and 1,100 after more scrolling). Same as without |
| Back's fetch fails, or is stopped (`window.stop()`) | Turbo reloads the page, which resets the module |
| Back answered with a 500 | Ends: the error page renders through `turbo:before-render` |
| Back over an in-page `#` link | Ends |
| Back to a non-Turbo page (`/up`), then Forward | Ends |
| Two Backs 5 ms apart, then Forward | Ends; both places kept |
| Back needs a fetch, reader submits a form outside a frame that answers with a turbo stream (simulated form) | Stays held until the next page render |

- The last row is the only one found that stays held, and it does no harm: Turbo has cancelled the Back, so the old page is on screen under the list's address, and the dropped positions belong to the wrong page. Leaving and coming back landed at 900, the right place; without the module it landed at 350.
- The frame-link worry in `## Dev` ("For the reviewer") does not happen: a frame link that updates the address also makes Turbo send `turbo:before-render`, with `willRender` false.
- iOS shell: read, not run. Nothing in `ios/Spot2fish` or `app/javascript` drives web history, so native back does not go through `popstate` and the hold does not start. XCUITest passed in CI.

Optional:
- `app/javascript/restore_scroll.js:13`: the capture listener also stops scroll events from elements inside the page while holding. Nothing in `app/javascript` listens for those today; `event.target === document` would limit it to the page's own scroll, but would let through the synthetic event `blog_list_controller.js:28` sends on `window`.
- If Back lands while the post is still rendering, that render's `turbo:before-render` could end the hold early and the old fault could return. From reading Turbo, not reproduced; no worse than before this change.

Review-only principles: 1 n/a, 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (the two new-behaviour unit tests and the e2e test failed first per `## Dev`; the three guard examples pass either way, as stated there), 10 n/a, 11 ok (no new UI; the e2e test runs at 390 px), 12 ok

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

## Visual
2026-12-28, round 1, head `3d432b9a` against its own base `a7a8b079`, same scratch database and port.

Pages, each on desktop (1280 px) and phone (Pixel 7, 412 px): `/` (guest), `/blog`, `/blog/roll-back-first-debug-second`, `/spots/510` (QA Public Pier), `/feed?seed=1` at the suite's fixed anchor (shows only the empty state on this seed data) and again at a current anchor (full of cards). Short list on purpose: the change is a scroll listener. The suite's other default pages were not captured.

Differences: none. The five listed pages passed the comparison twice (10 of 10 each); the full feed was captured on both sides. All 12 base and branch screenshots are identical pixel for pixel, so there are no diff images, and the captures were removed with the worktree.

Branch screenshots looked at: Material buttons, cards and chips are styled, with no horizontal overflow on the phone.

Not caused by this card (same on the base): on the phone spot page at the top of the page, the floating "Mark Spot" button covers the left part of the "Add a comment" field.

Not covered: maps, videos, dates and the onboarding tour card are masked by the suite, and map tiles are blocked in this session. Scroll position after Back is QA's, not checked here.

Verdict: pass
