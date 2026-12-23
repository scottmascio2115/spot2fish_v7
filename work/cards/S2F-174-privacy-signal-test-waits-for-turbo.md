---
id: S2F-174
title: The post-deploy gate no longer fails when a page's scripts arrive after its heading (privacy signal test)
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/low
pr: https://github.com/scottmascio2115/spot2fish_v7/pull/434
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
- 2026-12-22 developer: PR 434 opened, head `6f0b77eb`; red then green under `bin/e2e`, `CI gate` green
- 2026-12-22 reviewer: approve (round 1) at `6f0b77eb`, 0 findings, `CI gate` green; live failure reproduced in production mode with the old test, new test passes and still fails on 7 injected faults
- 2026-12-22 qa: pass (round 1) on `6f0b77eb`: fixed test 35 of 35, live failure reproduced with the old one; all 72 production-safe tests pass in 5 production-mode runs with up to 3 s of delay; each signal reloads once, no loop. Criterion 3 waits for the release
- 2026-12-22 risk-scorer: `6f0b77eb` against main `87f9f6b2`: auto_merge/low, 0 gaps, no hard stop, `CI gate` success; the whole release from `d7f2b7eb` (with S2F-170 and PR 417) is auto_merge/medium, no hard stop
- 2026-12-22 releaser: **not merged**. Every check passed on `6f0b77eb` (23:35Z), but the Claude Code auto mode classifier denied the merge command ("Destructive or Unwanted Actions"); not retried another way. Rollback target when it merges, if nothing else deploys first: Heroku v276 (rollback to v274), commit `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`
- 2026-12-23 release-watcher: **released** as v277 (2026-12-22T23:55:21Z, merge S2F-174 (PR 434, `27ad1470`)); post-deploy gate 72 of 72 and health checks passed (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51202687671), Sentry healthy for 30 minutes, live signal checks pass. PR 418 not before 2026-12-23T05:55:21Z

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/434, head `6f0b77eb50b0c973936f2907299539913609724d`, on `main` `87f9f6b2`.

**Checks (2026-12-22):** `bin/verify --fast` passed (2310 examples, 0 failures, 63 pending; the pending ones shown at the end of the output need Azurite, which is not running here). `bin/lint`, `bin/test-hygiene` and `bin/tests-accompany-code --base origin/main` passed. `CI gate` is green on the head, including `Playwright e2e`.

**Red first:** (commit 1: the one-second delay, without the wait)
- `bin/e2e e2e/pages.spec.ts -g "switching the privacy signal"`: `pages.spec.ts:331 expect(marked).toHaveCount(1)`: `Expected: 1, Received: 0`, the last assertion, as in the live gate. The first two assertions passed.

**Green:** (commit 2: the wait) `bin/e2e --no-build e2e/pages.spec.ts -g "switching the privacy signal" --repeat-each=5`: 5 of 5 passed, plus the 2 setup tests.

**Files changed:** `e2e/pages.spec.ts` only (13 lines added, 1 removed).

**Judge's limits:**
- The three `toHaveCount` assertions, their order and the two links are not in the diff. `playwright.config.ts` is untouched.
- The wait is a condition on `window.Turbo?.session?.started`.
- The delay carries `sleep-ok: late scripts are the condition under test`.

**For the reviewer:** criterion 3 is open until the release is live. No `SPEC_CLOCK` runs: the test creates no dated records.

## Review
Verdict: approve (round 1). Head `6f0b77eb50b0c973936f2907299539913609724d`, base `87f9f6b2`, PR 434. No blocking findings.
`CI gate`: **success** on this head.

Findings: none.

**Does it hide an app fault?** No fault found, and the new test is stricter than the old one. Each fault below was put into a scratch copy of the app:

| Injected fault | New test |
| --- | --- |
| Signal tag missing on the landing layout | fails, last assertion |
| Another tracked tag differs on the landing layout | fails, last assertion |
| Signal tag differs on every request (every visit reloads) | fails, last assertion |
| Signal tag not tracked (no reload) | fails, second assertion |
| Endless reload once Turbo starts | fails |
| One extra reload once Turbo starts | fails; the old test passed |
| One extra reload before Turbo starts | failed here, but by timing; the old test passed |

The last one is not certain to be caught. Turbo cannot cause it, because it only reloads from a visit.

**The live failure, reproduced:** production mode with precompiled assets, HTTPS, a made-up analytics id and 80 ms added per request. The old test failed 1 of 3 runs on the live gate's assertion, after 11.2 s (live: 11.5 s and 11.6 s). The new test passed 3 of 3. A copy of it that counts page loads saw exactly two each time: the first `/faq` and the one reload. The three tracked tags were identical on `/`, `/faq` and `/fishing-spot-finder`. That this race is what happened live is still an inference: the live site was not driven.

**Judge's limits:**
- The three `toHaveCount` assertions (1, 0, 1), their order and the two links are unchanged. `playwright.config.ts` is not in the diff.
- The wait is a condition with the test's own timeout; if Turbo never starts, the test fails.
- The delay carries `sleep-ok: late scripts are the condition under test`.

**The delay on the live site:** no `asset_host` is set, so the bundle comes from the site itself as `/assets/application-<digest>.js`, which the pattern matches (precompiled and run here). `route.fallback()` hands the request on to the read-only guard, which still sees it and allows it as a GET. If the pattern ever stopped matching, only the delay would be lost, not an assertion. The route is on that test's own `page`, so it ends with the test.

**Test first:** the delay alone is `8a2d268a`, the wait is `6f0b77eb`. Only `e2e/pages.spec.ts` changes.

If the same assertion fails again live, follow the judge's line: revert S2F-170, no second patch.

Optional (not now, the release waits on this):
- Count the main-frame page loads in this test, so "once" is asserted directly and an extra reload before Turbo starts is always caught.

Review-only principles: 1 n/a, 2 n/a, 3 n/a (no check disabled; the `sleep-ok` reason is true), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 n/a, 12 ok

## QA
Verdict: pass (round 1, 2026-12-22, head `6f0b77eb50b0c973936f2907299539913609724d`). No findings. Criterion 3 can only be proven by the release itself.

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass | `bin/e2e`, 15 of 15. With the gate's settings on a production boot, 20 of 20: 5 each with nothing added, 80 ms and 300 ms per request, and 80 ms plus 1.5 s on every script. No retry was used |
| 2 | pass | The diff leaves the three `toHaveCount` assertions (1, 0, 1) and both links alone. By hand: one full load when the signal comes on, then Turbo visits |
| 3 | open until the release; rehearsed here | All 72 production-safe tests passed in each of 5 full runs, no retries |

**How the gate was rehearsed**
- Production mode, precompiled assets, HTTP caching, a made-up Google Analytics id, Turnstile test keys. An HTTPS proxy in front adds the delay. The `https://` address makes `playwright.config.ts` treat it as the live site (one retry, no traces).
- The workflow's own command, with 2 workers as on the runner. A wrapper config accepts the local certificate and sends every outside host (Google, Turnstile, maps, tiles, YouTube) to an empty local stand-in.

**The live failure, reproduced:** the old test at 80 ms per request failed on the live gate's assertion after 11.2 s (live: 11.5 s and 11.6 s). Of 4 repeats, 2 failed twice, 1 passed on its retry and 1 passed. With `application.js` 400 ms later still, 4 of 4 failed twice. That this is what happened live is still an inference.

**The full set on a slow connection**

| Added delay | Result | Slowest tests |
| --- | --- | --- |
| none | 72 passed | sign-up 13 s |
| 80 to 140 ms per request | 72 passed | sign-up 15 s |
| 300 ms per request | 72 passed | sign-up 21 s |
| 80 ms, every script 1.5 s late | 72 passed | sign-up 24 s, Mark Spot scroll 13 s |
| 80 ms, `application.js` 3 s late | 72 passed | sign-up 27 s, Mark Spot scroll 21 s |

Sign-up has a 120-second limit of its own. The Mark Spot scroll test would be the first to near its 30-second limit, but only at delays far above the live site's (2.6 s there).

**One reload, no loop** (Chromium with its cache on, signed out; Do Not Track by the browser's own setting, Sec-GPC as an added header; fast, and with `application.js` 1 s late): 68 checks, all as expected.
- Signal switched on: exactly one page load at the next link, no analytics after it. Then 5 s idle, six more links and Back: no page load.
- Switched off: one page load, analytics back, then Turbo visits.
- Pages opened with the signal already on load once. `/feed` adds only its redirect to sign-in.

**Also:** `bin/verify --fast` passed. `CI gate` on this head: success. No `SPEC_CLOCK` runs: no dated records. No tests added, nothing pushed. Scripts and logs: `/tmp/qa174-evidence/`.

**Not tested**: the live site, the real Google and Turnstile scripts, the gate's first half (`bin/post-deploy-check`, which passed on v275), Safari, Firefox, the reload count while signed in.

## Risk
Round 1, 2026-12-22, head `6f0b77eb50b0c973936f2907299539913609724d`, base `origin/main` `87f9f6b296f01441b917320ab5036e1f4314d8a1`. No earlier rounds.

Verdict: auto_merge

- Tier low, 0 structural points: one file, `e2e/pages.spec.ts`, 14 lines. No app code, so changed-line coverage is 0/0.
- Gaps: none. Hard stops: none. No raise: the three `toHaveCount` assertions are not in the diff.
- CI on the head: `CI gate` success, `Playwright e2e` included (22 check runs succeeded, none failed).

The release this merge starts also carries S2F-170 (PR 427) and S2F-180 (PR 417). It does not change the verdict:
- Scored from `d7f2b7eb` (the code the card says production runs) to this head: auto_merge, tier medium, 32 points (auth: `application_controller.rb`, `concerns/privacy_signal.rb`; size), 17 files, changed lines 14/14, branch arms 4/4, no hard stops, no migration.
- Local run of those three changes' specs on this head: 264 examples, 0 failures.
- Undo is a code rollback to the release running now. Criterion 3 is open until the post-deploy gate and Sentry watch pass. If the same assertion fails again, the judge's line applies: revert S2F-170, no second patch.
- S2F-165's six-hour wait starts when this release is live.

## Release
- 2026-12-22 merged: PR 434, `27ad14706293970f24788fd3f1f220c846f847e7`, 23:51:40Z.
- Heroku: v277, commit `27ad14706293970f24788fd3f1f220c846f847e7`, created **2026-12-22T23:55:21Z**. Previous and rollback target: v276, code `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`. It carries S2F-174 (PR 434), S2F-170 (PR 427) and PR 417.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51202687671 (curl checks 26 of 26; Playwright 72 passed, including "switching the privacy signal on reloads the next page once" and the no-analytics tests).
- Sentry watch: healthy from release to 00:27:35Z, no regression reasons. Foreground windows with the same `--since`: 9 min (6 checks, ended 00:06:12Z), 8 min (5, 00:14:36Z), 9 min (6, 00:24:47Z), 2 min (2, 00:27:35Z). `monitor.yml` did not run inside the watch. `/up/ready` ok at the end.
- Live, read-only, `https://www.spot2fish.com` (at 23:55Z and 00:27Z): `/`, `/faq`, `/users/sign_in`, `/privacy-policy` each load Google's script with no signal and not with `DNT: 1` or `Sec-GPC: 1`; `Vary` names `DNT` and `Sec-GPC` on all 12 responses.
- Undone: nothing.
- S2F-165 (PR 418): not before **2026-12-23T05:55:21Z**.
- Status: released.
