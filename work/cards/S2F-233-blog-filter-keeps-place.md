---
id: S2F-233
title: A quick Back returns the reader to their place in the blog list
status: in_dev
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
pr: null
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
