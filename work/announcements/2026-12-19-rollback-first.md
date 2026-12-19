---
source: weekly
status: draft
images:
  - path: work/announcements/images/2026-12-19-rollback-first/01-failed-release-rolled-back.png
    alt: Card on the Spot2Fish agentic-flow page describing a failed release, rolled back first and fixed second
  - path: work/announcements/images/2026-12-19-rollback-first/02-merge-is-deploy.png
    alt: "Diagram of merge, deploy, gate and Sentry watch, with rollback, freeze, fix and redeploy on failure"
---

# Roll back first, debug second

## Post

A post-deploy check went red overnight after a small release. The rule I had set for my AI agents: roll back first, find out whose fault it is second.

On Spot2Fish, a merge to main is a production deploy. After each deploy a gate runs real browser journeys against production, including a sign-up. One night a new admin chart went out and the sign-up check failed twice. The release-watcher rolled production back to the previous release and froze other merges.

The chart turned out to be innocent. The diff never touched the sign-up path. The cause was in the test: it typed into the form's fields before the page's scripts had defined the custom input elements, so the keystrokes were lost and the browser's required-field check blocked the submit.

The fix was a helper that waits for the elements to be defined and checks that the typed text arrived, with an error that names the field. The fixed test passed 40 runs in a row, and the fix shipped about two hours after the bad release, together with the chart.

What I learned: a rule that says "red means rollback" is cheap, and it stops me from debugging against live users. What I'd do differently: that flake was already in my reliability notes from an earlier journey test, and I should have fixed the helper the first time.

Spot2Fish is a fishing app, and the whole agent workflow is written up here: https://www.spot2fish.com/agentic-flow

Do you roll back on a red gate before you know the cause, or investigate on live?

#softwareengineering #aiagents #devops #testing #buildinpublic

## Notes for Scott

- Why: a real problem -> fix -> result about the agent workflow (alternates with last week's product story, winter species pages). Not yet posted elsewhere.
- Sources: work/decisions.md 2026-12-13 (release-watcher S2F-004 rolled_back, v136 failed gate to v135; S2F-005 released v138), work/cards/S2F-005-signup-smoke-rerendered-form-race.md (cause: typeInto before Material elements defined; failed twice; same symptom in an existing flake in docs/test_reliability.md), work/releases/2026-12-13.md, and the public /agentic-flow "A failed release" card.
- Numbers: "failed twice" (card Why: first try and retry 1), "40 runs in a row" and "within two hours" (both from the public /agentic-flow card text; I did not recount them in the repo, please confirm). "2 AM" is the card's date label, not used in the post body as a fact beyond the hook, so adjust if you prefer.
- Hook wording "I was sure was fine": my framing as Scott; edit if it does not match your memory.
- Left out on purpose: PR/run ids, Heroku version numbers, hostnames, the rate-limit analysis, the open Scott-dispatch step.
- Privacy check: passed, no user data, locations or secrets. Image check: both are signed-out public /agentic-flow captures (a card and a diagram), no personal content; image 1 cropped to the card text.
