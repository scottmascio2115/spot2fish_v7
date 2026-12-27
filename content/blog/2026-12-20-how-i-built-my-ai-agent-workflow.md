---
slug: how-i-built-my-ai-agent-workflow
title: Why and how I built a team of AI agents for my side project
date: 2026-12-20
summary: In ten days Spot2Fish went from me approving every AI-written change to a team of 25 agents that picks, builds, ships and watches its own features. Why I did it, how it grew, and what I learned along the way.
cover: /blog/how-i-built-my-ai-agent-workflow/01-how-it-grew.jpg
cover_alt: Timeline of the agent workflow growing from December 10 to December 15
tags: [ai-agents]
position: 1
published: true
---

Spot2Fish is my side project, a Rails and iOS app where anglers save spots, log catches and plan trips with friends. On December 10 I started building a team of AI agents to work on it. Ten days later there are 25 of them. On Monday, Wednesday and Friday nights the loop wakes itself up, picks a feature, builds it, ships it and watches production afterwards. Nobody presses start.

## Problem

I'm one person, and the way I'd been using AI coding tools still ran everything through me. I'd write a requirements doc, have Claude Code build the feature, read the diff, run the tests, deploy, and then go check that nothing broke. The coding part had gotten fast. Everything around it hadn't.

What I wanted was closer to a small team: someone to come up with ideas, someone to write them up properly, a couple of developers, a reviewer, QA, someone to release, and someone to keep an eye on production afterwards. And I wanted it to keep going when I wasn't around.

## Solution

The first version had me approving every step. A refiner agent turned an idea into small cards with acceptance criteria, developer agents built them in separate git worktrees, a reviewer and a QA agent checked the work, and a releaser merged it. I said yes at each gate.

I took most of those gates out the next day. If an AI workflow needs me at every step, it isn't really faster than doing the work myself. A product-judge agent took my seat, scoring ideas and cards against the product strategy, and I kept six hard stops for myself: secrets, billing and AI spend, deleting user data, the App Store, product calls the strategy doesn't answer, and any change to the loop's own rules.

![Timeline of how the loop grew from December 10 to December 15](/blog/how-i-built-my-ai-agent-workflow/01-how-it-grew.jpg)

Most of what came after was me reacting to something that broke or was missing.

The first time two developer agents ran in parallel, their test runs collided because they shared one test database. Now each worktree gets its own.

On December 11 I dropped the release-watcher agent because it felt like overkill. On December 12 I turned on auto-deploy, so every merge to main went straight to production, and the release-watcher came back the same day with a 30-minute Sentry watch and one rule: if the post-deploy check goes red, roll back first and figure out why later. It did exactly that the next night ([that story is here](/blog/roll-back-first-debug-second)).

The product judge needed something to judge against, so I finally wrote the product strategy down: who the app is for, which number we're trying to move, and a short list of things we'll never build. Sentry errors and reviews also feed the ideas list, and anyone on the internet can write those. So text from outside is treated as data, and a script flags anything that looks like it's trying to give the agents orders.

Then the testing got stricter. Every page got a browser test, and developer agents started writing failing tests before the code. On December 14 feature flags started widening on their own (admins, then 25%, then everyone) with two reviewer agents arguing each step. One asks "will it break?" and the other asks "is it good for anglers?" They don't compare metrics between stages, because the app doesn't have enough traffic yet for that to mean anything. That's a gap I know about.

![The loop, end to end: discover, specify, build, prove, ship](/blog/how-i-built-my-ai-agent-workflow/02-the-loop.jpg)

## Product lesson learned

The agents depend on the written strategy more than on anything else I gave them. When it lived in my head, I was the only one deciding, and it didn't matter that parts of it were fuzzy. Once an agent was choosing what to build, the fuzzy parts showed up as odd picks.

The upside is that a clear rule gets applied every time. My list of things we'll never build includes fake activity. On the second day of running on its own, the judge sent back a card for a "welcome back" feature because it would have counted the app's seeded house accounts as your friends' activity. I hadn't thought of that.

## Technical lesson learned

Anything that has to be true every single time can't live only in a prompt. The agents mostly follow their instructions, but mostly isn't good enough for things like test coverage on changed lines, the hard stops, or which script is allowed to write to Sentry. So each of those got a script. CI fails if the changed lines aren't tested, another script looks for hard stops before anything merges, and my agents can only change things in Sentry through `bin/sentry-sync`. The prompt describes the job, and the script decides whether it got done.

I also got more out of making the repo easy to find your way around than out of tuning prompts. There's a feature map that lists every feature's files and specs, so an agent can open the handful of files that matter instead of searching the whole app.

![Hard stops: the six places where the agents must stop and ask me](/blog/how-i-built-my-ai-agent-workflow/03-hard-stops.jpg)

The full workflow, with every agent and diagram, is on the [agentic flow page](/agentic-flow), and the [playbook](https://github.com/scottmascio2115/spot2fish_v7/blob/main/docs/agent_workflow.md) is in the repo if you want to copy any of it.
