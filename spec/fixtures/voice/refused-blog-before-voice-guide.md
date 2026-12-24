---
slug: roll-back-first-debug-second
title: Roll back first, debug second
date: 2026-12-19
summary: A post-deploy check failed overnight on a small release. Production was rolled back before anyone knew why, and the bug turned out to be in the test, not the feature.
cover: /blog/roll-back-first-debug-second/01-failed-release-rolled-back.png
cover_alt: The agentic flow page's card about a failed release that was rolled back automatically overnight
published: true
---

On Spot2Fish, a merge to `main` is a production deploy. After every deploy, a gate runs real browser journeys against production, including a full sign-up, and an AI agent (the release-watcher) decides whether the release stays. This is a short note about the first night that gate said no.

## Problem

A small release went out overnight: a new chart on an admin-only page. Minutes later, the post-deploy gate's sign-up check failed against production, on the first try and again on the retry. The test submitted the sign-up form a second time and never saw the "confirmation link has been sent" message.

The release-watcher did what its rule says: it rolled production back to the previous release and froze other merges until a fix shipped. Nobody knew the cause yet.

![The agentic flow page's card describing the failed release, the rollback and the fix](/blog/roll-back-first-debug-second/01-failed-release-rolled-back.png)

## Solution

The diff never touched sign-up, so the agent that wrote the fix started by ruling things out: the rate limiter, the bot check and the mailer. Then it found an older flaky test with the same symptom.

The cause was a race in the test. The sign-up form uses custom Material input elements. After the first, refused submission, the page reloads, and the test started typing as soon as the error text appeared. If the page's scripts had not defined the input elements yet, the keystrokes went nowhere, the password field stayed empty, and the browser's required-field check quietly blocked the second submission.

The fix had two parts:

- A test that reproduces it every time, by holding back the page's scripts for two seconds. It failed on `main` first, then passed with the fix.
- A typing helper that waits for the element to be defined, then checks that the text actually arrived, and fails with a message that names the field if it didn't.

The fixed test passed 40 runs in a row. The fix shipped about two hours after the bad release, the admin chart went back out with it, and the merge freeze lifted.

![Diagram: merge is deploy, then a gate and a Sentry watch; a failure rolls back, freezes merges and sends a fix through the same loop](/blog/roll-back-first-debug-second/02-merge-is-deploy.png)

## Product lesson learned

"Red means roll back" is a cheap rule, and it protects the people using the app more than it protects the code. Rolling back a harmless release cost about two hours of delay on an admin chart. Debugging a real sign-up bug while it was live would have cost new anglers who couldn't get in, and I would never have heard from them.

## Technical lesson learned

A test that interacts with a page has to wait for the page to be ready, not just visible. Text on screen doesn't mean the scripts that make the inputs work have loaded. Checking that typed text arrived is one line, and it turns a vague "message not found" into an error that names the broken field.

I also had a warning I didn't act on: the same symptom was already in my notes as a flaky journey test. If I had fixed the helper then, the release would have passed. The lesson for me: a flaky test with an unexplained symptom is a bug report, not a note.
