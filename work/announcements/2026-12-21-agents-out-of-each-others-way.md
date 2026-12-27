---
source: blog:agents-out-of-each-others-way
status: posted
urn: urn:li:ugcPost:7541125712968302592
approved_by: scott
blog: content/blog/2026-12-21-agents-out-of-each-others-way.md
images:
  - path: work/announcements/images/2026-12-21-agents-out-of-each-others-way/02-release-lane.jpg
    alt: Timeline of Monday's six releases by 5:14 AM, each with a 30 minute watch, then 11 approved pull requests waiting
  - path: work/announcements/images/2026-12-21-agents-out-of-each-others-way/01-only-one-of.jpg
    alt: Table of the shared things parallel AI agents collided on, what went wrong and the fix for each
---

# Keeping a team of AI agents out of each other's way

## Post

In my last post I moved my AI agents for Spot2Fish, my fishing app side project, off my laptop. The tests went to GitHub Actions and the agents went to the cloud. With compute solved, I figured I could just run more agents. Instead they started getting in each other's way on the few things there's only one of. Two agents sharing a test database produced failures that looked exactly like real bugs. And since a merge to main is a deploy, every finished feature is really a change to production.

So I gave each agent its own copy of anything that can be copied, and put a single lane in front of main: a card merges, an agent watches production for 30 minutes, then the next one goes, six a day. On Monday all six were out by 5:14 AM, and 11 more approved pull requests waited for the rest of the day. More agents wouldn't have changed that, and I'm fine with it. When a test fails only while several agents are running, my first guess now is that two of them are sharing something.

The full write-up: https://www.spot2fish.com/blog/agents-out-of-each-others-way

Most viewed Spot2Fish Engineering Blog posts

1. Running a team of AI agents without a supercomputer
2. Why and how I built a team of AI agents for my side project
3. Roll back first, debug second

#aiagents #rubyonrails #buildinpublic

## Notes for Scott

- Most viewed list: production view counts read 2026-12-21 22:25Z.
- Goes with the blog post merged 2026-12-21 (PR 393). Every fact is from that post.
- Image 1: Monday's release timeline. Image 2: the shared-things table. Both are diagrams from the post, no user data.
