---
id: S2F-174
title: The post-deploy gate no longer fails when a page's scripts arrive after its heading (privacy signal test)
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-174-privacy-signal-test-waits-for-turbo
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-171]   # e2e/pages.spec.ts, other lines
fixes_release: S2F-170
release_attempt: 1      # first fix round after a deploy; I-130 (attempt 1) was a CI runner fault with no deploy and no card
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
v275 (`87f9f6b2`, with S2F-170) was rolled back because one Playwright test failed twice in the
post-deploy gate: `e2e/pages.spec.ts` "switching the privacy signal on reloads the next page once",
last assertion. The app is right and the test races it. After the full reload the heading shows
before the deferred `application.js` has run. The test then marks the page and clicks "Get started"
before Turbo has started, so the browser follows the link as an ordinary page load and the mark is
gone. Every release waits on this.

**Proof (refiner, 2026-12-22, on `87f9f6b2`)**

| Run | Turbo started when the heading showed | "Get started" was | Result |
| --- | --- | --- | --- |
| `bin/e2e`, as it is, 5 runs | not in one of the 5 | a Turbo visit | 5 pass |
| `bin/e2e`, `application.js` 2 s late after the reload, 2 runs | no | a page load | 2 fail, same assertion as live |
| the same, but waiting for Turbo, 2 runs | waited for | a Turbo visit | 2 pass |
| Production mode, only 80 ms added per request | no | a page load | fails, same assertion |
| the same, but waiting for Turbo | waited for | a Turbo visit | pass |

**Not an app fault.** The production-mode boot had precompiled assets, HTTPS, a (made-up) analytics
id, Turnstile and HTTP caching on. In a browser with its cache on, each signal gave exactly one
reload when switched on, one when switched off, and Turbo visits otherwise. There was no second
reload and no loop, and analytics was absent while the signal was on. The live site itself was not
driven: v276 does not have the change.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. "switching the privacy signal on reloads the next page once" passes when `application.js` arrives a second after the reloaded page. It fails with that delay and without the wait.
   Verify: e2e: `e2e/pages.spec.ts` "switching the privacy signal on reloads the next page once" (the delay is part of the test; `## Dev` shows the red run with the delay alone)
2. The test asserts as much as today: a Turbo visit with nothing changed (mark kept), one full load when the signal comes on (mark gone), then a Turbo visit to the landing page (mark kept).
   Verify: e2e: the same test; its three `toHaveCount` assertions are unchanged in the diff
3. The post-deploy gate and Sentry watch pass for its release.
   Verify: `.github/workflows/smoke.yml` on the release, then `bin/release-watch`

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One file, `e2e/pages.spec.ts`, one test. No app code, no revert of S2F-170.
- `mark` first waits until `window.Turbo?.session?.started === true` (the condition `e2e/gates/third_party.spec.ts` uses), then sets the mark. No sleep, no longer timeout, no extra retry.
- Just before the signal is switched on, a `page.route` holds `application-*.js` back for 1 second and then calls `route.fallback()`, so `e2e/guard.ts` still sees the request. It stays in the test: a fast CI machine would otherwise never show the race again. It only delays a file in the test's own browser, so it is safe against production.
- The change the refiner ran:

```diff
-    const mark = () => page.evaluate(() => { document.documentElement.dataset.sameDocument = 'yes'; });
+    // A page shows before its deferred bundle runs, and a link followed before
+    // Turbo has started is an ordinary page load: mark only once it has (S2F-174).
+    const mark = async () => {
+      await page.waitForFunction(() =>
+        (window as unknown as { Turbo?: { session?: { started?: boolean } } }).Turbo?.session?.started === true);
+      await page.evaluate(() => { document.documentElement.dataset.sameDocument = 'yes'; });
+    };
```
```diff
+    // The bundle arrives late for the reloaded page, as it can on the live site.
+    await page.route(/\/assets\/application-[^/]*\.js$/, async (route) => {
+      await new Promise((resolve) => { setTimeout(resolve, 1000); });
+      await route.fallback();
+    });
     await page.setExtraHTTPHeaders({ DNT: '1' });
```

- No flag and no migration: nothing in the app changes.
- Judge: the test is not weakened, and must not become so. The three `toHaveCount` assertions (1, 0, 1), their order and the two links they follow stay as they are, and `retries` and the timeouts in `playwright.config.ts` are not touched. The wait is a condition: if Turbo never starts, the test times out and fails. The 1-second hold is an injected fault, not a wait for the app; its comment carries `sleep-ok: late scripts are the condition under test`, as `docs/test_reliability.md` requires. The refiner's sketch lacks that line.
- Judge: if the same assertion fails again on the live site, the race was not the whole cause. Do not patch the test a second time: the next card reverts S2F-170, and Scott is told.

## Out of scope
- The other production-safe specs. They have no such race: with the change above, all 72 tests the post-deploy gate runs passed with `application.js` 1.5 s late on every page. `turbo.spec.ts` starts from `page.goto`, which waits for the deferred scripts, and stays in one document after that.
- The CI-only journeys and gates, which never run against production.

## Notes for the developer
- With the change, on the refiner's machine: 5 of 5 passed under `bin/e2e` and 5 of 5 in production mode with 80 ms added per request. With the delay kept and the wait removed, it failed on the last assertion. ESLint and `tsc` were clean.
- Command: `bin/e2e e2e/pages.spec.ts -g "switching the privacy signal"`.
- This release also carries S2F-170 and PR 417, which are on `main` but not live. S2F-165's six-hour wait starts when this release is live.

## Log
- 2026-12-22 refiner: created after v275 was rolled back; cause reproduced on `87f9f6b2` and an app fault ruled out in production mode
- 2026-12-22 judge: approve (gate 1 round 1): test-only, one file, three criteria with Verify lines, no hard stop, no app or gate-config change. Same three assertions and a condition for a wait, so the check is as strict as before, and stricter about late scripts. The failed gate log (run 51186337065) fits the diagnosis: both tries got past the first two assertions and failed only on the last one, 71 others passed. That the race is what happened live is still an inference: the gate keeps no trace. No tests run by the judge

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
