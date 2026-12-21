---
source: weekly
status: posted
urn: urn:li:ugcPost:7540552629504970752
approved_by: scott
images:
  - path: work/announcements/images/2026-12-20-blog-launch/01-blog-index.png
    alt: The Spot2Fish engineering blog index listing its first three posts
  - path: work/announcements/images/2026-12-20-blog-launch/02-how-it-grew.jpg
    alt: Timeline of the Spot2Fish AI agent workflow growing from December 10 to December 15
---

# Spot2Fish engineering blog launch

## Post

I started an engineering blog for Spot2Fish, my fishing app side project.

Over the last ten days Spot2Fish moved to a fully agentic workflow. 25 AI agents now pick features, write the tests first, build, review, ship and watch production, and I step in at a handful of hard stops. I've been writing down what I learn as it goes, one problem at a time.

A few of the lessons so far:

1. If the agents need my approval at every step, it isn't faster than doing it myself. I handed the gates to a judge agent on day two and kept only the decisions that can't be undone.
2. Write the product strategy down. Agents can't read your mind, and every fuzzy part of it shows up as an odd pick.
3. Anything that has to hold every time belongs in a script that fails CI. Prompts describe the job.
4. When a release looks broken, roll back first and work out why afterwards.
5. You don't need a powerful computer for this. The tests run in GitHub Actions and the agents run in the cloud.

The first three posts:
- Why and how I built a team of AI agents for my side project
- Running a team of AI agents without a supercomputer
- Roll back first, debug second

They're all here: https://www.spot2fish.com/blog

#softwareengineering #aiagents #buildinpublic

## Notes for Scott

- Announces the blog itself (Scott, 2026-12-20). Lessons come from the three live posts; no new claims.
- Image 1: the live /blog page (signed out). Image 2: the timeline from the agents post.
- Proposed as first in work/announcements/queue.yml, ahead of the three per-post drafts.
