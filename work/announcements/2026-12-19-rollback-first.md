---
source: weekly
status: draft
blog: content/blog/2026-12-19-roll-back-first-debug-second.md
images:
  - path: work/announcements/images/2026-12-19-rollback-first/01-failed-release-rolled-back.png
    alt: Card on the Spot2Fish agentic-flow page describing a failed release, rolled back first and fixed second
  - path: work/announcements/images/2026-12-19-rollback-first/02-merge-is-deploy.png
    alt: "Diagram of merge, deploy, gate and Sentry watch, with rollback, freeze, fix and redeploy on failure"
---

# Roll back first, debug second

## Post

On December 13 a tiny release of mine got rolled back in the middle of the night, and the bug wasn't even in the release.

Some context: on Spot2Fish, merging to main deploys to production. After every deploy, a set of browser tests runs against the live site (including a real sign-up), and an agent I built called the release-watcher decides whether the release stays.

That night the release was a new chart on an admin-only page. The sign-up test failed twice in a row, so the release-watcher rolled production back and blocked other merges until there was a fix.

The chart was fine. The test was typing into the sign-up form before the page's JavaScript had set up the custom input fields, so the keystrokes vanished and the browser quietly refused to submit. The fix waits for the fields to be ready and checks the text actually landed. It passed 40 runs in a row and shipped about two hours later.

Two things I took from it. Rolling back first cost me two hours on an admin chart, which is a lot better than leaving a broken sign-up live while I dig. And I had already seen this exact flake in an earlier test and only wrote it down. Now a flake I can't explain gets treated as a bug.

I wrote up the longer version, with the diagrams, on the new Spot2Fish engineering blog: https://www.spot2fish.com/blog/roll-back-first-debug-second

Curious how others handle this. Do you roll back on a red check before you know why?

#softwareengineering #devops #aiagents

## Notes for Scott

- 2026-12-19: rewritten to link the first engineering blog post. Held until that post answers 200 on www.spot2fish.com, then shown to Scott again for "post it".

- Why: a real problem -> fix -> result about the agent workflow (alternates with last week's product story, winter species pages). Not yet posted elsewhere.
- Sources: work/decisions.md 2026-12-13 (release-watcher S2F-004 rolled_back, v136 failed gate to v135; S2F-005 released v138), work/cards/S2F-005-signup-smoke-rerendered-form-race.md (cause: typeInto before Material elements defined; failed twice; same symptom in an existing flake in docs/test_reliability.md), work/releases/2026-12-13.md, and the public /agentic-flow "A failed release" card.
- Numbers: "failed twice" (card Why: first try and retry 1), "40 runs in a row" and "within two hours" (both from the public /agentic-flow card text; I did not recount them in the repo, please confirm). "2 AM" is the card's date label, not used in the post body as a fact beyond the hook, so adjust if you prefer.
- Hook wording "I was sure was fine": my framing as Scott; edit if it does not match your memory.
- Left out on purpose: PR/run ids, Heroku version numbers, hostnames, the rate-limit analysis, the open Scott-dispatch step.
- Privacy check: passed, no user data, locations or secrets. Image check: both are signed-out public /agentic-flow captures (a card and a diagram), no personal content; image 1 cropped to the card text.
