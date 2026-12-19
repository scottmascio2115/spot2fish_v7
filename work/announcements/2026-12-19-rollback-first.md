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

A post-deploy check went red overnight after a small release. The rule I had set for my AI agents: roll back first, find out whose fault it is second.

On Spot2Fish, a merge to main is a production deploy, and a gate then runs real browser journeys against production, including a sign-up. One night a new admin chart went out and the sign-up check failed twice. The release-watcher agent rolled production back and froze other merges.

The chart was innocent. The bug was in the test: it typed into the sign-up form before the page's scripts had defined the custom input elements, so the keystrokes were lost. The fix waits for the elements and checks that the text arrived. It passed 40 runs in a row and shipped about two hours after the bad release.

Product lesson: "red means roll back" is a cheap rule, and it protects the people using the app more than the code.
Technical lesson: I'd already seen this flake in an earlier test and only made a note. A flaky test with an unexplained symptom is a bug report.

I wrote up the full story, with the diagrams, on the new Spot2Fish engineering blog: https://www.spot2fish.com/blog/roll-back-first-debug-second

Do you roll back on a red gate before you know the cause, or investigate on live?

#softwareengineering #aiagents #devops #testing #buildinpublic

## Notes for Scott

- 2026-12-19: rewritten to link the first engineering blog post. Held until that post answers 200 on www.spot2fish.com, then shown to Scott again for "post it".

- Why: a real problem -> fix -> result about the agent workflow (alternates with last week's product story, winter species pages). Not yet posted elsewhere.
- Sources: work/decisions.md 2026-12-13 (release-watcher S2F-004 rolled_back, v136 failed gate to v135; S2F-005 released v138), work/cards/S2F-005-signup-smoke-rerendered-form-race.md (cause: typeInto before Material elements defined; failed twice; same symptom in an existing flake in docs/test_reliability.md), work/releases/2026-12-13.md, and the public /agentic-flow "A failed release" card.
- Numbers: "failed twice" (card Why: first try and retry 1), "40 runs in a row" and "within two hours" (both from the public /agentic-flow card text; I did not recount them in the repo, please confirm). "2 AM" is the card's date label, not used in the post body as a fact beyond the hook, so adjust if you prefer.
- Hook wording "I was sure was fine": my framing as Scott; edit if it does not match your memory.
- Left out on purpose: PR/run ids, Heroku version numbers, hostnames, the rate-limit analysis, the open Scott-dispatch step.
- Privacy check: passed, no user data, locations or secrets. Image check: both are signed-out public /agentic-flow captures (a card and a diagram), no personal content; image 1 cropped to the card text.
