# The blog and LinkedIn series

Scott (2026-12-21): every blog post and LinkedIn post builds on the one before it, so the collection reads as one story of building Spot2Fish with a team of AI agents. Read this file before choosing or writing a post, and add the new post's row when its PR is opened.

Each new post opens by picking up where the last one ended (a line or two, in Scott's voice, not a recap), and ends on the problem or question that leads into the next one. `position` in each post's front matter is its number here. /blog lists the newest post first (Scott, 2026-12-21).

| # | Blog post (slug) | Where it leaves off |
|---|---|---|
| 1 | Why and how I built a team of AI agents (`how-i-built-my-ai-agent-workflow`) | The loop exists and runs on its own. Next question: what does it take to run it? |
| 2 | Running a team of AI agents without a supercomputer (`less-local-compute-for-ai-agents`) | Compute solved: tests in GitHub Actions, agents in the cloud. So why not just run more agents? |
| 3 | Roll back first, debug second (`roll-back-first-debug-second`) | Written first (Dec 19), listed third. A failed release is undone before anyone knows why. |
| 4 | Keeping a team of AI agents out of each other's way (`agents-out-of-each-others-way`) | More agents collide on shared things; main is one lane, six releases a day. With agents shipping that fast, the tests are the only thing between them and production. |
| 5 | Part 2: A deep dive into running a team of AI agents without a supercomputer (`agents-write-github-checks`) | Scott asked for this follow-up to post 2 (2026-12-23), the topic people ask him about most. Judgment goes to Claude, repeatable checks go to GitHub Actions. It all depends on the checks being good, so the agents were pointed at the test suite next. |

## Next up

- "Test everything, even your app configurations" (Scott asked 2026-12-21; notes in the project files, `blog/test-everything-notes.md`). Opens from post 5: a green run keeps a change moving toward production, so weak tests matter, and I pointed the loop at the test suite itself, including config and environment variables, and it found real bugs.
