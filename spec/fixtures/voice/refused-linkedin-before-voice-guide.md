## Post

A post-deploy check went red overnight after a small release. The rule I had set for my AI agents: roll back first, find out whose fault it is second.

On Spot2Fish, a merge to main is a production deploy. After each deploy a gate runs real browser journeys against production, including a sign-up. One night a new admin chart went out and the sign-up check failed twice. The release-watcher rolled production back to the previous release and froze other merges.

The chart turned out to be innocent. The diff never touched the sign-up path. The cause was in the test: it typed into the form's fields before the page's scripts had defined the custom input elements, so the keystrokes were lost and the browser's required-field check blocked the submit.

The fix was a helper that waits for the elements to be defined and checks that the typed text arrived, with an error that names the field. The fixed test passed 40 runs in a row, and the fix shipped about two hours after the bad release, together with the chart.

What I learned: a rule that says "red means rollback" is cheap, and it stops me from debugging against live users. What I'd do differently: that flake was already in my reliability notes from an earlier journey test, and I should have fixed the helper the first time.

Spot2Fish is a fishing app, and the whole agent workflow is written up here: https://www.spot2fish.com/agentic-flow

Do you roll back on a red gate before you know the cause, or investigate on live?

#softwareengineering #aiagents #devops #testing #buildinpublic
