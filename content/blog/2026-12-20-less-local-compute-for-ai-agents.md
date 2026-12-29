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

On December 11, the second day of building a team of AI agents for Spot2Fish, my fishing app, I ran out of free test minutes on GitHub. The only other place to run the tests was my laptop, and it was already the problem.

Running one AI coding agent on a laptop is fine. Running five or six at once, each with its own copy of the app, is a different job, and I didn't want to buy a bigger computer for a side project. Over a couple of days in December I moved almost all of that work off my machine.

## Problem

Every agent in my loop (they pick a feature, build it, check it and ship it) works in its own [git worktree](https://git-scm.com/docs/git-worktree), a separate copy of the code, so they don't trip over each other. A worktree means its own Rails app, its own Postgres test database, a Chromium with no window for the browser tests and a JavaScript build. Two developer agents, a QA agent and a visual-diff agent working at the same time adds up to several copies of that whole stack on one machine.

Then there's the test suite. The full run takes about 11 minutes locally, and every change has to pass it. When a few agents finish around the same time, that's a stack of 11-minute runs waiting on the same CPU.

## Solution

Two moves: the tests went to GitHub, and the agents went to the cloud.

The idea behind the first one works for any project. An agent needs a fast answer while it's writing code, and it needs the full answer only once, before the merge. So agents now run only the quick checks themselves: lint (a script that flags style mistakes) on the files they changed and the specs mapped to the feature they touched. Then they push a branch, and GitHub Actions does the rest on its own machines, which GitHub calls runners.

That plan hit a wall on day two, when the minutes ran out. The first fix I tried was turning my own laptop into a self-hosted runner, which means GitHub sends the jobs to your machine. I had it written up and closed it the same day, since it would have put the load right back on the machine I was trying to free up.

Instead I made the repository public, because [GitHub's standard runners are free for public repos](https://docs.github.com/en/actions/concepts/billing-and-usage). Before doing that I had an agent scan the whole git history for secrets, and it found a credential from 2024 that I'd forgotten about. I replaced it with a new one. It also found a test workflow that uploaded a report with a token in it, so that got fixed too. Now a secret scan runs before every push.

With the minutes free, every check runs on every change it applies to. [One change on December 20](https://github.com/scottmascio2115/spot2fish_v7/pull/359) got 25 checks, running side by side. Together they used about 55 minutes of runner time but finished in about 18. Most of that wait was the iOS UI suite on a macOS runner, which only runs when a change could affect the iOS app. That's the slow case. Half of the runs in the ten days from December 11 to 20 were done in under 8 minutes.

![Timings of the 25 checks on one pull request](/blog/less-local-compute-for-ai-agents/02-one-pr-in-ci.jpg)

My rough math for those ten days: GitHub ran the checks 351 times, and in 60 runs I picked at random they used 47 minutes of runner time on average. That's about 270 hours my laptop never had to do. I never measured the laptop itself, and it would've skipped some of those checks, so don't read it as hours saved.

The second move was running the agents in [Claude Code on the web](https://code.claude.com/docs/en/claude-code-on-the-web). Each session gets its own container, a small throwaway computer, with Postgres and Redis on it. A [startup script](https://github.com/scottmascio2115/spot2fish_v7/blob/main/.claude/hooks/session-start.sh) in the repo installs the right Ruby, Node, gems and test database. From my side it's a browser tab.

![Before and after: where the agents and the tests run](/blog/less-local-compute-for-ai-agents/01-where-the-work-runs.jpg)

## Product lesson learned

You don't need an expensive machine to run a team of agents. What actually limited me was CI minutes (CI is the checks that run on every change) and whether I was comfortable with the code being public, and both of those were decisions I could make in an afternoon. Going public did mean doing the secret cleanup first, and I'm glad that happened before anyone else went looking.

If your code has to stay private, you can still do this, but you'll pay for it. At GitHub's [price for a small Linux runner](https://docs.github.com/en/billing/reference/actions-runner-pricing), $0.006 a minute, my 270 hours would've been about $100 if every minute had been Linux. Some of them were Mac minutes, which cost ten times as much, so the real bill would've been higher. I'd move the Mac checks last.

## Technical lesson learned

Cloud sessions are disposable, and the workflow has to assume that. On December 16 an agent was supposed to watch a release for 30 minutes in the background. The session killed it partway through, and nobody was watching production until it started over. Now it watches in 9-minute pieces that pick up where the last one stopped. Code works the same way: anything that isn't pushed can disappear when a container is recycled, so agents commit and push early.

A brand new container also needs about five minutes to build the right Ruby before it can run anything, so the startup script logs what's missing and carries on instead of failing the session.

The checks needed one more thing before I could leave agents alone with them. There are 20 workflows in this repo, and it's easy for an agent to look at the wrong one, see green and move on. So one check, called the CI gate, waits for all the others, and an agent can only merge when that one is green.

If you want to try it, I'd go in this order:

1. Time your full test run, and count how many times a day your agents start it.
2. Have the agents run only the tests for what they changed, and move the full run to GitHub Actions.
3. Add one check that waits for the rest, and make it the only one that can block a merge.
4. Going public? Scan every commit first, not only the files you have now. [gitleaks](https://github.com/gitleaks/gitleaks) is free, and you run it inside your repo:

```sh
gitleaks git
```

If it finds a key, change the key. Deleting the line doesn't take it out of the history.

With the compute sorted out, I figured I could just add more agents. They started [getting in each other's way](/blog/agents-out-of-each-others-way) pretty quickly.
