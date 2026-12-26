---
slug: less-local-compute-for-ai-agents
title: Running a team of AI agents without a supercomputer
date: 2026-12-20
summary: Five or six coding agents, each with its own copy of the app and its own test runs, is a lot to ask of one laptop. I moved the tests to GitHub Actions and the agents to Claude Code in the cloud, and my laptop is now mostly a browser tab.
cover: /blog/less-local-compute-for-ai-agents/01-where-the-work-runs.jpg
cover_alt: Before and after diagram of where the agents and the test runs happen
tags: [ai-agents, github-actions]
position: 2
published: true
---

Running one AI coding agent on a laptop is fine. Running five or six at once, each with its own copy of the app, is a different job, and I didn't want to buy a bigger computer for a side project. Over a couple of days in December I moved almost all of that work off my machine. The laptop I already had turned out to be plenty.

## Problem

Every agent in my Spot2Fish loop works in its own git worktree so they don't trip over each other. A worktree means its own Rails app, its own Postgres test database, a headless Chromium for the browser tests and a JavaScript build. Two developer agents, a QA agent and a visual-diff agent working at the same time adds up to several copies of that whole stack on one machine.

Then there's the test suite. The full run takes about 11 minutes locally, and every change has to pass it. When a few agents finish around the same time, that's a stack of 11-minute runs waiting on the same CPU.

## Solution

Two moves: the tests went to GitHub, and the agents went to the cloud.

Agents now run only the quick checks themselves: lint on the files they changed and the specs mapped to the feature they touched. Then they push a branch, and GitHub Actions does the rest. One change on December 20 got 25 checks, running side by side. Together they used about 55 minutes of runner time but finished in about 18. Most of that wait was the iOS UI suite on a macOS runner, which only runs when a change could affect the iOS app, so a lot of changes finish sooner. One check, called the CI gate, waits for all the others and is the only thing the loop looks at before it merges. Over the roughly 250 pull requests merged in those ten days, my rough math says that's more than a hundred hours of test time my laptop never had to do.

![Timings of the 25 checks on one pull request](/blog/less-local-compute-for-ai-agents/02-one-pr-in-ci.jpg)

That plan hit a wall on day two, when I ran out of GitHub Actions minutes. The first fix I tried was turning my own laptop into a self-hosted runner. I had it written up and closed it the same day, since it would have put the load right back on the machine I was trying to free up. Instead I made the repository public, because GitHub's standard runners are free for public repos. Before doing that I scanned the whole git history for secrets and found a credential from 2024 that I'd forgotten about. I rotated it, stopped a test workflow from uploading an artifact that carried a token, and added a secret scan that runs before every push. If you're thinking about doing the same, [gitleaks](https://github.com/gitleaks/gitleaks) is free, and `gitleaks git` run inside your repo checks every commit, not only the files you have now.

The second move was running the agents in Claude Code on the web. Each session gets its own container with Postgres and Redis, and a startup script in the repo installs the right Ruby, Node, gems and test database. From my side it's a browser tab.

![Before and after: where the agents and the tests run](/blog/less-local-compute-for-ai-agents/01-where-the-work-runs.jpg)

## Product lesson learned

You don't need an expensive machine to run a team of agents. What actually limited me was CI minutes and whether I was comfortable with the code being public, and both of those were decisions I could make in an afternoon. Going public did mean doing the secret cleanup first, and I'm glad that happened before anyone else went looking.

## Technical lesson learned

Cloud sessions are disposable, and the workflow has to assume that. Anything that isn't pushed can disappear when a container is recycled, so agents commit and push early. A brand new container also needs about five minutes to build the right Ruby before it can run anything, so the startup script logs what's missing and carries on instead of failing the session.

The other thing that made this work was having a single merge signal. There are 20 workflows in this repo, and it's easy to look at the wrong one. Everything waits on the CI gate, and nothing merges on anything else.
