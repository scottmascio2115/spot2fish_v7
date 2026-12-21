---
source: weekly
status: draft
blog: content/blog/2026-12-21-agents-out-of-each-others-way.md
images:
  - path: work/announcements/images/2026-12-21-agents-out-of-each-others-way/02-release-lane.jpg
    alt: Timeline of Monday's six releases by 5:14 AM, each with a 30 minute watch, then 11 approved pull requests waiting
  - path: work/announcements/images/2026-12-21-agents-out-of-each-others-way/01-only-one-of.jpg
    alt: Table of the shared things parallel AI agents collided on, what went wrong and the fix for each
---

# Keeping a team of AI agents out of each other's way

## Post

By 5:14 Monday morning my AI agents had shipped all six of the day's releases for Spot2Fish, my fishing app side project. Eleven more pull requests sat approved and green for the rest of the day.

That queue is on purpose. Once I moved the agents into the cloud, compute stopped being the problem. What they ran into instead was each other, on the few things there's only one of.

The test database was the first. Every worktree pointed at the same one, and two agents running specs at once produced failures that looked exactly like real bugs. Now each worktree names its own. The main branch was the big one, because a merge is a deploy. So there's one lane: a card merges, an agent watches production for 30 minutes, and only then can the next one go, six a day. A shared feature map file made every catch-up merge look dirty until a small script started checking whether a catch-up actually changed anything.

Redis is still on my list. When a test fails only while several agents are running, my first guess now is that two of them are sharing something.

The full write-up: https://www.spot2fish.com/blog/agents-out-of-each-others-way

#aiagents #rubyonrails #buildinpublic

## Notes for Scott

- Goes with the blog post merged 2026-12-21 (PR 393). Every fact is from that post.
- Image 1: Monday's release timeline. Image 2: the shared-things table. Both are diagrams from the post, no user data.
