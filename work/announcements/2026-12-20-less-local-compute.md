---
source: weekly
status: draft
blog: content/blog/2026-12-20-less-local-compute-for-ai-agents.md
images:
  - path: work/announcements/images/2026-12-20-less-local-compute/01-where-the-work-runs.jpg
    alt: Before and after diagram of where the AI agents and the test runs happen
  - path: work/announcements/images/2026-12-20-less-local-compute/02-one-pr-in-ci.jpg
    alt: Bar chart of how long each of 25 CI checks ran on one pull request
---

# Running a team of AI agents without a supercomputer

## Post

You don't need a monster laptop to run five or six AI coding agents at once. I run mine from the laptop I already had, and most of the time it's just a browser tab.

Each agent in my Spot2Fish loop works in its own git worktree, which means its own copy of the Rails app, its own Postgres test database and its own headless browser. The full test suite takes about 11 minutes locally. Several agents finishing at once is a lot of 11-minute runs on one machine.

So I moved two things. Agents run only the quick checks, then push a branch and let GitHub Actions run the rest: 25 checks side by side, about 55 runner-minutes, done in about 18. And the agents themselves run in Claude Code on the web, each session in its own container with its own database.

It wasn't smooth. I ran out of Actions minutes on day two, tried turning my Mac into a CI runner, and dropped that the same day. Making the repo public got me free runners, after a full secret scan of the git history turned up an old credential I'd forgotten about.

I wrote up the details, with real CI timings, on the Spot2Fish engineering blog: https://www.spot2fish.com/blog/less-local-compute-for-ai-agents

#softwareengineering #githubactions #aiagents

## Notes for Scott

- Pairs with content/blog/2026-12-20-less-local-compute-for-ai-agents.md. Second in the queue (work/announcements/queue.yml).
- Numbers: check timings from commit 9e99119 (PR 359, Dec 20): 25 successful checks, 55.5 runner-minutes, 17.8 minutes first start to last finish. bin/verify ~11 min (CLAUDE.md). ~250 PRs merged Dec 10-20 (GitHub search). Actions minutes ran out and PR 197 self-hosted runner closed same day: Dec 11. Public repo for free minutes and the history scan: Dec 11.
- Please confirm the hook ("the laptop I already had") matches your setup.
