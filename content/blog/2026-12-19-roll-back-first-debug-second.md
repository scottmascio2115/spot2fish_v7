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

On Spot2Fish, the fishing app I build with a team of AI agents, merging to `main` deploys to production. After every deploy a gate runs real browser tests against the live site, including a full sign-up, and an agent I call the release-watcher decides whether the release stays. On December 13 it decided it shouldn't.

## Problem

The release was tiny: a new chart on an admin-only page. It was behind a feature flag that was still off, so nobody could see it yet. A few minutes after it went out, the sign-up check failed against production. It failed again on the retry.

The sign-up check is a browser test that fills in the form twice. The first time it leaves the terms unticked, to make sure the app says no. The second time it fills in everything, and it should get a "confirmation link has been sent" message back. This time the message never came.

The release-watcher did what I'd told it to do. About four minutes after the release went live it had rolled production back to the previous one, and it stopped anything else from merging until there was a fix. At that point nobody, me included, knew what was wrong.

![Diagram: merge is deploy, then a gate and a Sentry watch; a failure rolls back, freezes merges and sends a fix through the same loop](/blog/roll-back-first-debug-second/02-merge-is-deploy.jpg)

## Solution

The chart change didn't go anywhere near sign-up, so the agent working on the fix started by crossing things off: the rate limiter, the bot check, the mailer. All fine. Then it found a note I'd made about an older test that failed the same way. That one was flaky: it passed most of the time and failed now and then.

The bug was a race in the test, between the typing and the page's JavaScript. Our sign-up form uses custom Material input elements, and those don't work until a script has registered them. When the first submission gets refused, the page reloads, and the test started typing the moment it saw the error message. If the script hadn't run yet, the keystrokes just disappeared. The password field stayed empty, and the browser's own required-field check blocked the second submit without any visible error.

The fix came in [two pieces](https://github.com/scottmascio2115/spot2fish_v7/pull/271). First, a test that reproduces it on demand by delaying the page's scripts by two seconds. That one failed on `main`, which is what I wanted to see. Second, a small typing helper that waits for the element to be registered, then checks the text actually landed in the field. If it didn't, the failure names the field instead of saying "message not found."

With the helper in place, the new test and the old flaky one each passed 20 times in a row, 10 on a desktop screen and 10 on a phone. The fix shipped about an hour and a half after the bad release, the admin chart went back out with it, and merges opened up again once that release had been watched for 30 minutes.

![The agentic flow page's card describing the failed release, the rollback and the fix](/blog/roll-back-first-debug-second/01-failed-release-rolled-back.jpg)

## Product lesson learned

I'm glad the default was to roll back without waiting to know the cause. In this case the release was harmless, and rolling it back cost me two hours where nothing else could ship. If sign-up really had been broken, leaving it up while I investigated would have cost me anglers who tried to join and gave up. I'd never have heard from them.

Rolling back isn't always safe, though. It puts the old code back and leaves the database alone. If the release removed a column the old code still reads, going back breaks more than it fixes. In that case I'd leave the new release up and ship a fix on top.

Even with that catch, the rollback is the part I'd copy first. If you want one for your own deploys, this is the order I'd do it in:

1. Pick the one thing people have to be able to do, like signing up, and write a browser test for it.
2. Write down which release is live before you deploy. On Heroku, `heroku releases` lists them.
3. Run the test against the live site after every deploy, and once more if it fails.
4. If it fails twice, go back to the release you wrote down (`heroku rollback v40`). Heroku calls that [a temporary fix](https://devcenter.heroku.com/articles/releases), so stop merging until there's a real one.
5. Try the rollback once on a quiet day, so the first time isn't during a real problem.
6. Once you trust the test, put steps 3 and 4 in a script that runs by itself after a deploy.

## Technical lesson learned

I could have caught the December 13 bug earlier, because I'd already seen it. The same symptom was sitting in my notes as a flaky test from an earlier run, and I'd written it down instead of fixing it. If I'd fixed the helper then, this release would have gone out clean. Now when a test flakes for a reason I can't explain, I treat it as a bug.

What the bug itself taught me is that a browser test has to wait until the page actually works. Seeing text on the screen isn't proof of that. Custom elements can be visible before their scripts run. So [wait for the element](https://developer.mozilla.org/en-US/docs/Web/API/CustomElementRegistry/whenDefined), type, and then check that the text is really in the field. This is a short version of my helper, for [Playwright](https://playwright.dev/docs/network):

```js
async function typeInto(page, selector, text) {
  const field = page.locator(selector);
  const value = () =>
    field.evaluate((el) => el.value);
  // Only for custom elements, the ones
  // with a dash in the tag name
  await field.evaluate((el) =>
    customElements.whenDefined(el.localName)
  );
  await field.click();
  await field.pressSequentially(text);
  await expect.poll(value).toBe(text);
}
```

If you think you have the same problem, delay your scripts by two seconds in a test and see if the typing survives. Put this before the page loads:

```js
await page.route('**/*.js', async (route) => {
  await new Promise((done) =>
    setTimeout(done, 2000)
  );
  await route.continue();
});
```

Update, December 28: the gate has now checked 157 deploys since December 12, going by [GitHub's list of runs](https://github.com/scottmascio2115/spot2fish_v7/actions/workflows/smoke.yml), and failed two. Both got rolled back, and both times the app was fine. [The second one](https://github.com/scottmascio2115/spot2fish_v7/blob/main/work/cards/S2F-174-privacy-signal-test-waits-for-turbo.md), on December 22, was the same mistake somewhere else: a test clicked a link before the page's JavaScript was running. I'd fixed the typing and never looked at the clicking.

Since both of those were the test's fault, I still can't say how well the gate catches a release that's really broken. It hasn't caught one so far.
