---
slug: roll-back-first-debug-second
title: Roll back first, debug second
date: 2026-12-19
summary: A post-deploy check failed overnight on a small release. My agents rolled production back before anyone knew why, and the bug turned out to be in the test itself.
cover: /blog/roll-back-first-debug-second/01-failed-release-rolled-back.jpg
cover_alt: The agentic flow page's card about a failed release that was rolled back automatically overnight
tags: [testing, releases]
position: 3
published: true
---

On Spot2Fish, merging to `main` deploys to production. After every deploy a gate runs real browser tests against the live site, including a full sign-up, and an agent I call the release-watcher decides whether the release stays. On December 13 it decided it shouldn't.

## Problem

The release was tiny: a new chart on an admin-only page, behind a feature flag that was still off. A few minutes after it went out, the sign-up check failed against production. It failed again on the retry. The test had submitted the sign-up form a second time and never got the "confirmation link has been sent" message back.

The release-watcher did what I'd told it to do. About four minutes after the release went live it had rolled production back to the previous one, and it stopped anything else from merging until there was a fix. At that point nobody, me included, knew what was wrong.

![The agentic flow page's card describing the failed release, the rollback and the fix](/blog/roll-back-first-debug-second/01-failed-release-rolled-back.jpg)

## Solution

The chart change didn't go anywhere near sign-up, so the agent working on the fix started by crossing things off: the rate limiter, the bot check, the mailer. All fine. Then it turned up an older flaky test in my notes that failed the same way.

The bug was a race in the test. Our sign-up form uses custom Material input elements. When the first submission gets refused, the page reloads, and the test started typing the moment it saw the error message. If the page's JavaScript hadn't registered those input elements yet, the keystrokes just disappeared. The password field stayed empty, and the browser's own required-field check blocked the second submit without any visible error.

The fix came in two pieces. First, a test that reproduces it on demand by delaying the page's scripts by two seconds. That one failed on `main`, which is what I wanted to see. Second, a small typing helper that waits for the element to be registered, then checks the text actually landed in the field. If it didn't, the failure names the field instead of saying "message not found."

That new test and the old flaky one passed 40 runs in a row, each one 10 times on a desktop screen and 10 on a phone. The fix shipped about an hour and a half after the bad release, the admin chart went back out with it, and merges opened up again once that release had been watched for 30 minutes.

![Diagram: merge is deploy, then a gate and a Sentry watch; a failure rolls back, freezes merges and sends a fix through the same loop](/blog/roll-back-first-debug-second/02-merge-is-deploy.jpg)

## Product lesson learned

I'm glad I made rollback the default before I knew the cause. In this case the release was harmless, and rolling it back cost me two hours where nothing else could ship. If sign-up really had been broken, leaving it up while I investigated would have cost me anglers who tried to join and gave up. I'd never have heard from them.

## Technical lesson learned

A browser test has to wait until the page actually works, and seeing text on the screen isn't proof of that. Custom elements can be visible before their scripts run. So wait for the element, type, and then check that the text is really in the field. This is a short version of my helper, for Playwright:

```js
async function typeInto(page, selector, text) {
  const field = page.locator(selector);
  // Only for custom elements, the ones with a dash in the tag name
  await field.evaluate((element) => customElements.whenDefined(element.localName));
  await field.click();
  await field.pressSequentially(text);
  await expect.poll(() => field.evaluate((element) => element.value)).toBe(text);
}
```

If you think you have the same problem, delay your scripts by two seconds in a test and see if the typing survives. Put this before the page loads:

```js
await page.route('**/*.js', async (route) => {
  await new Promise((done) => setTimeout(done, 2000));
  await route.continue();
});
```

The part I'm less proud of is that I'd already seen this. The same symptom was sitting in my notes as a flaky test from an earlier run, and I'd written it down instead of fixing it. If I'd fixed the helper then, this release would have gone out clean. Now when a test flakes for a reason I can't explain, I treat it as a bug.
