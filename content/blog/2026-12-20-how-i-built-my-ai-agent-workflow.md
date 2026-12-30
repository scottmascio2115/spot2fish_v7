---
slug: how-i-built-my-ai-agent-workflow
title: Why and how I built a team of AI agents for my side project
date: 2026-12-20
summary: I was still the one reading, testing and deploying everything my AI coding tools wrote. So I built a team of agents to do those parts too, and ten days later they pick, build, ship and watch features on their own. This is how it grew, and what broke along the way.
cover: /blog/how-i-built-my-ai-agent-workflow/01-how-it-grew.jpg
cover_alt: Timeline of the agent workflow growing from December 10 to December 15
tags: [ai-agents]
position: 1
published: true
---

At 1:53 AM on Wednesday, December 16, a timer started my AI agents. The feature they picked was a panel for my fishing app that tells you what has worked for you at a spot. By 2:10 there was a [pull request](https://github.com/scottmascio2115/spot2fish_v7/pull/314). At 3:36 it was live in production, behind a switch that was still off, and an agent spent the next 30 minutes watching for errors. Nobody pressed start.

Spot2Fish is my side project, a Rails and iOS app where anglers save spots, log catches and plan trips with friends. On December 10 I started building a team of AI agents to work on it. Ten days later there are 25 of them. I call the whole setup the loop, and it starts itself in the early hours of every Monday, Wednesday and Friday.

## Problem

I'm one person, and before the loop, the way I'd been using AI coding tools still ran everything through me. I'd write a requirements doc, have Claude Code build the feature, read the diff, run the tests, deploy, and then go check that nothing broke. The coding part had gotten fast. Everything around it hadn't.

What I wanted was closer to a small team: someone to come up with ideas, someone to write them up properly, a couple of developers, a reviewer, QA, someone to release, and someone to keep an eye on production afterwards. And I wanted it to keep going when I wasn't around.

## Solution

The first version had me approving every step. A refiner agent turned an idea into small cards, each with a list of what has to be true when it's done. Developer agents built the cards in separate [git worktrees](https://git-scm.com/docs/git-worktree), which are extra copies of the code, each on its own branch. A reviewer and a QA agent checked the work, and a releaser merged it. I said yes at each gate.

I took most of those gates out the next day. If an AI workflow needs me at every step, it isn't really faster than doing the work myself. A product-judge agent took my seat, scoring ideas and cards for me. I kept six hard stops for myself, which are the places where the agents have to stop and ask: secrets, billing and AI spend, deleting user data, the App Store, product calls the strategy doesn't answer, and any change to the loop's own rules.

![Hard stops: the six places where the agents must stop and ask me](/blog/how-i-built-my-ai-agent-workflow/03-hard-stops.jpg)

Most of what came after was me reacting to something that broke or was missing. The panel from the start of this post is a good way to show it, because it went through nearly all of those later steps.

![Timeline of how the loop grew from December 10 to December 15](/blog/how-i-built-my-ai-agent-workflow/01-how-it-grew.jpg)

The product judge picked the panel. It could only do that because I'd finally written the product strategy down: who the app is for, which number we're trying to move, and a short list of things we'll never build.

The ideas it picks from aren't all mine, so the judge has to be careful about what it reads. Some come from app reviews, and some come from [Sentry](https://docs.sentry.io/product/releases/), the service that records the app's errors. Anyone on the internet can put text in either one. So text from outside is treated as data, and a script flags anything that looks like it's trying to give the agents orders.

Then a developer agent built the panel in its own worktree, with its own test database. The separate database is there because the first time two developer agents ran in parallel, they shared one and their test runs collided.

Once the panel was live, an agent called the release-watcher kept an eye on production for 30 minutes. That agent almost didn't exist. On December 11 I dropped it because it felt like overkill. On December 12 I turned on auto-deploy, so every merge to main went straight to production, and the release-watcher came back the same day with one rule: if the post-deploy check goes red, roll back first and figure out why later. It did exactly that the next night ([that story is here](/blog/roll-back-first-debug-second)).

Back on December 16, the panel was live but still switched off, because a feature can work and still annoy people. Every new feature people can see starts behind a switch like that. Since December 14 the switches widen on their own (admins, then 25%, then everyone) with two reviewer agents arguing each step. One asks "will it break?" and the other asks "is it good for anglers?" The panel got past both of them and was on for everyone late that Thursday, less than two days after the timer went off.

The two reviewers don't compare metrics between stages, because the app doesn't have enough traffic yet for that to mean anything. That's a gap I know about.

That's one feature going all the way through. This is the whole loop:

![The loop, end to end: discover, specify, build, prove, ship](/blog/how-i-built-my-ai-agent-workflow/02-the-loop.jpg)

By December 20 the [release notes](https://github.com/scottmascio2115/spot2fish_v7/tree/main/work/releases) in the repo listed more than 50 cards the loop had shipped in ten days, and one of them had been rolled back. I used to do all of that work by hand, but I never timed it, so I can't tell you how many hours the loop saves me.

## Product lesson learned

The agents depend on the written strategy more than on anything else I gave them. When it lived in my head, I was the only one deciding, and it didn't matter that parts of it were fuzzy. Once an agent was choosing what to build, the fuzzy parts showed up as odd picks.

The upside is that a clear rule can catch things I would've missed. My list of things we'll never build includes fake activity. On the second day of running on its own, the judge sent back a card for a "welcome back" feature because it would have counted activity from the app's own starter accounts as if it came from your friends. I hadn't thought of that.

## Technical lesson learned

Anything that has to be true every single time can't live only in a prompt. The agents mostly follow their instructions, but mostly isn't good enough when every merge goes straight to production.

One of my rules is that nothing merges while an earlier release is still being watched. On December 16, the same day the panel shipped, an agent did it anyway. It had looked for recent merges, like it was told to, but the earlier change was a feature switch, so there was no merge to find. Now [a script](https://github.com/scottmascio2115/spot2fish_v7/pull/325) asks Heroku, where the app runs, what went out last and tells the agent whether it has to wait. The prompt describes the job, and the script decides whether it got done.

The other thing I learned is that making the repo easy to find your way around did more than tuning prompts. There's a feature map that lists every feature's files and tests, so an agent can open the handful of files that matter instead of searching the whole app.

### Start with one agent

If you want to try some of this, you don't need 25 agents. I'd start with one that reviews your changes before you merge them. In [Claude Code](https://code.claude.com/docs/en/sub-agents) an agent is one file, and this one goes in `.claude/agents/reviewer.md`:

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

The reviewer has no editing tools, but Bash can still change files, so that last line is only a request. That's fine while you're the one who merges.

Once the file is there, trying it takes two steps:

1. Start a new session and ask Claude to build something small on a branch.
2. Say "use the reviewer agent on this branch" and read what it finds.

When you trust what it finds, pick one rule that has to hold every time, like "the tests pass", and make GitHub refuse the merge without it. Once GitHub is checking that for you, you can stop checking it by hand. Then pick the next rule.

None of this is free. Every agent uses tokens, the small chunks of text an AI company bills you by, and I haven't measured what a feature like the spot panel costs me. If your tests are thin, I'd fix those before adding any agents, because the tests are how you find out an agent got it wrong.

The full workflow, with every agent and diagram, is on the [agentic flow page](/agentic-flow), and the [playbook](https://github.com/scottmascio2115/spot2fish_v7/blob/main/docs/agent_workflow.md) is in the repo if you want to copy any of it.

What I hadn't planned for was where to run them all. Five or six at once was already too much for my laptop, and [that's the next post](/blog/less-local-compute-for-ai-agents).
