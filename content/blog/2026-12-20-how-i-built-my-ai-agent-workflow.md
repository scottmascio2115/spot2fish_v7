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

At 1:53 AM on Wednesday, December 16, a timer started my AI agents. They picked a feature, a panel that tells you what has worked for you at a fishing spot. By 2:10 there was a [pull request](https://github.com/scottmascio2115/spot2fish_v7/pull/314). At 3:36 it was live in production, behind a switch that was still off, and an agent spent the next 30 minutes watching for errors. Nobody pressed start. I call the whole thing the loop.

Spot2Fish is my side project, a Rails and iOS app where anglers save spots, log catches and plan trips with friends. On December 10 I started building a team of AI agents to work on it. Ten days later there are 25 of them, and they run like that in the early hours of every Monday, Wednesday and Friday.

## Problem

I'm one person, and the way I'd been using AI coding tools still ran everything through me. I'd write a requirements doc, have Claude Code build the feature, read the diff, run the tests, deploy, and then go check that nothing broke. The coding part had gotten fast. Everything around it hadn't. When I stopped, everything stopped.

What I wanted was closer to a small team: someone to come up with ideas, someone to write them up properly, a couple of developers, a reviewer, QA, someone to release, and someone to keep an eye on production afterwards. And I wanted it to keep going when I wasn't around.

## Solution

The first version had me approving every step. A refiner agent turned an idea into small cards, each with a list of what has to be true when it's done. Developer agents built them in separate [git worktrees](https://git-scm.com/docs/git-worktree) (extra copies of the code, each on its own branch), a reviewer and a QA agent checked the work, and a releaser merged it. I said yes at each gate.

I took most of those gates out the next day. If an AI workflow needs me at every step, it isn't really faster than doing the work myself. A product-judge agent took my seat, scoring ideas and cards against the product strategy, and I kept six hard stops for myself: secrets, billing and AI spend, deleting user data, the App Store, product calls the strategy doesn't answer, and any change to the loop's own rules.

![Timeline of how the loop grew from December 10 to December 15](/blog/how-i-built-my-ai-agent-workflow/01-how-it-grew.jpg)

Most of what came after was me reacting to something that broke or was missing. You can see it in that Wednesday feature, because nearly every step it went through is there for a reason.

The product judge picked it, and the judge needed something to judge against. So I finally wrote the product strategy down: who the app is for, which number we're trying to move, and a short list of things we'll never build.

Ideas also come from app reviews and from [Sentry](https://docs.sentry.io/product/releases/), the service that records the app's errors, and anyone on the internet can put text in either one. So text from outside is treated as data, and a script flags anything that looks like it's trying to give the agents orders.

The developer agent built it in its own worktree with its own test database. The first time two of them ran in parallel, their test runs collided because they shared one.

The 30-minute watch almost didn't exist. On December 11 I dropped the release-watcher agent because it felt like overkill. On December 12 I turned on auto-deploy, so every merge to main went straight to production, and the release-watcher came back the same day with a 30-minute Sentry watch and one rule: if the post-deploy check goes red, roll back first and figure out why later. It did exactly that the next night ([that story is here](/blog/roll-back-first-debug-second)).

The panel also went out switched off, because a feature can work and still annoy people. Since December 14 the switches widen on their own (admins, then 25%, then everyone) with two reviewer agents arguing each step. One asks "will it break?" and the other asks "is it good for anglers?" They don't compare metrics between stages, because the app doesn't have enough traffic yet for that to mean anything. That's a gap I know about.

![The loop, end to end: discover, specify, build, prove, ship](/blog/how-i-built-my-ai-agent-workflow/02-the-loop.jpg)

By December 20 the [release notes](https://github.com/scottmascio2115/spot2fish_v7/tree/main/work/releases) in the repo listed 49 cards the loop had shipped, and one of them had been rolled back. I used to do every one of those steps by hand. I never timed that, so I can't tell you how many hours it saves me. The spot panel was switched on for everyone late that Thursday, less than two days after the timer went off.

## Product lesson learned

The agents depend on the written strategy more than on anything else I gave them. When it lived in my head, I was the only one deciding, and it didn't matter that parts of it were fuzzy. Once an agent was choosing what to build, the fuzzy parts showed up as odd picks.

The upside is that a clear rule gets applied every time. My list of things we'll never build includes fake activity. On the second day of running on its own, the judge sent back a card for a "welcome back" feature because it would have counted the app's seeded house accounts as your friends' activity. I hadn't thought of that.

## Technical lesson learned

Anything that has to be true every single time can't live only in a prompt. The agents mostly follow their instructions, but mostly isn't good enough for things like test coverage or the hard stops.

On that same December 16 an agent merged a change while an earlier one was still being watched. It had looked for recent merges, like it was told to, and the earlier change was a feature switch, so there was no merge to find. Now [a script](https://github.com/scottmascio2115/spot2fish_v7/pull/325) asks Heroku what went out last and answers free or busy. The prompt describes the job, and the script decides whether it got done.

![Hard stops: the six places where the agents must stop and ask me](/blog/how-i-built-my-ai-agent-workflow/03-hard-stops.jpg)

I also got more out of making the repo easy to find your way around than out of tuning prompts. There's a feature map that lists every feature's files and specs, so an agent can open the handful of files that matter instead of searching the whole app.

You don't need 25 agents to try this. I'd start with one reviewer. In [Claude Code](https://code.claude.com/docs/en/sub-agents) that's one file, `.claude/agents/reviewer.md`:

```markdown
---
name: reviewer
description: Reviews a branch before I merge
tools: Read, Grep, Glob, Bash
---

Read the diff between this branch and main.
List what could break and what isn't tested.
Name the file and line for each one.
Don't change any files.
```

It has no editing tools, but Bash can still change files, so that last line is only a request. That's fine while you're the one who merges.

1. Add that file, start a new session and ask Claude to build something small on a branch.
2. Say "use the reviewer agent on this branch" and read what it finds.
3. Pick one rule that has to hold every time, like "the tests pass", and make GitHub refuse the merge without it.
4. Hand over one of your own steps, starting with one that a check already covers.

It isn't free. Every agent uses tokens, which is what you pay an AI company for, and I haven't measured what one feature costs. If you ship once a month or your tests are thin, I'd fix the tests first.

The full workflow, with every agent and diagram, is on the [agentic flow page](/agentic-flow), and the [playbook](https://github.com/scottmascio2115/spot2fish_v7/blob/main/docs/agent_workflow.md) is in the repo if you want to copy any of it. What I hadn't planned for was where to run them all. My laptop wasn't going to be enough, and [that's the next post](/blog/less-local-compute-for-ai-agents).
