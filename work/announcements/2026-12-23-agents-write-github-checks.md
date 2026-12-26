---
source: blog:agents-write-github-checks
status: posted
urn: urn:li:ugcPost:7541692207465095168
approved_by: scott
blog: content/blog/2026-12-23-agents-write-github-checks.md
images:
  - path: work/announcements/images/2026-12-23-agents-write-github-checks/02-judgment-or-not.jpg
    alt: Two lists, the steps that need judgment go to Claude Code and the steps with the same answer every time go to GitHub Actions
  - path: work/announcements/images/2026-12-23-agents-write-github-checks/01-who-does-what.jpg
    alt: Diagram of one feature moving from Claude Code, which writes it, to GitHub Actions, which checks it, to Heroku, which deploys it
---

# Part 2: A deep dive into running a team of AI agents without a supercomputer

## Post

A lot of people have asked me for more detail on a recent post, "Running a team of AI agents without a supercomputer", so I wrote a part 2.

When I build features, I split the work between Claude and GitHub Actions by whether a step needs judgment. Claude Code writes the code and reviews it in the cloud, so none of it runs on my laptop. GitHub Actions runs the 25 or so checks, free because the repo is public, and Claude only reads a log when something goes red. It's not only about tokens. While an agent waits on a test run, my time and the AI's context are tied up too, and I'd rather spend those on another feature.

I wrote up the whole setup, including the cron job that starts the agents and how to try Claude in the cloud if you haven't.

Part 2: A deep dive into running a team of AI agents without a supercomputer
https://www.spot2fish.com/blog/agents-write-github-checks

Most viewed Spot2Fish Engineering Blog posts

1. Keeping a team of AI agents out of each other's way
2. Running a team of AI agents without a supercomputer
3. Why and how I built a team of AI agents for my side project

#aiagents #githubactions #buildinpublic

## Notes for Scott

- The text is Scott's own rewrite (2026-12-24), with a reworded opening he asked for.
- Most viewed list: production view counts read 2026-12-24, about 01:20Z.
- Goes with the blog post in PR 452. It can't go out until that post is live. Every fact is from that post.
- Both images are diagrams from the post, no user data.
