---
slug: agents-out-of-each-others-way
title: Keeping a team of AI agents out of each other's way
date: 2026-12-21
summary: Once my agents had all the compute they needed, they started tripping over the things there's only one of, like the test database and the main branch. Here's what I copied, what I queued, and what's still on my list.
cover: /blog/agents-out-of-each-others-way/01-only-one-of.jpg
cover_alt: Table of the shared things parallel agents collided on, what went wrong with each and the fix
tags: [ai-agents, releases]
position: 4
published: true
---

Two of my AI agents ran their tests at the same time, and both got failures that looked exactly like real bugs. There was nothing wrong with the code. They were sharing one test database.

I have a team of agents that builds Spot2Fish, my fishing app: some write code, some review it, one releases it. The whole cycle, from an idea to a release, is what I call a loop. In [an earlier post](/blog/less-local-compute-for-ai-agents) I moved the agents off my laptop and into the cloud, so they weren't short of CPU anymore. They kept getting in each other's way on the few things there's only one of.

## Problem

Most of what an agent needs can be copied. Each one gets its own [git worktree](https://git-scm.com/docs/git-worktree), a separate folder with the code in it, and its own branch. But a few things stay shared however many copies you make, and each of them caused trouble at some point.

The first was the test database. Its name was hard coded in `config/database.yml`, so every worktree pointed at the same Postgres test DB. It came back once more later, in a smaller way, when a QA agent and the agent that scores how risky a change is ran in the same worktree and [deadlocked](https://www.postgresql.org/docs/current/explicit-locking.html) on its database, each waiting for the other to let go. Four specs failed, then passed on a rerun.

The bigger one is `main`. In Spot2Fish a merge to `main` is a deploy. Production picks it up automatically. So every agent that finishes a feature is really asking to change production. Two branches that are each green can still break when they're combined, and if two changes go out ten minutes apart and sign-up stops working, you can't tell which one did it. Anglers can't sign up while you work that out.

Then there are shared files. Nearly every change adds lines to `docs/app_map.yml`, the map of features the agents read before they touch any code. When `main` moves under an approved branch, the branch has to catch up and get checked again. On December 16, 8 of the 9 catch-ups in the loop's log came back "not clean", usually because both sides had added lines to that one file. Each of those meant another round of review and QA for code that was exactly the same as before.

![The shared things my agents collided on, what went wrong and what I did about each](/blog/agents-out-of-each-others-way/01-only-one-of.jpg)

## Solution

The database was the easy fix. `config/database.yml` now names the test database after the worktree folder, so a new worktree gets its own without anyone picking a name. Each agent also starts the app on its own port (the number in `localhost:3000`) for browser tests. In a Rails app the short version is this:

```yaml
<% folder = Rails.root.basename %>
test:
  adapter: postgresql
  database: myapp_test_<%= folder %>
```

Each new folder has to create its database once, with `RAILS_ENV=test bin/rails db:prepare`.

For `main` I went the other way. Instead of more copies, there's one lane. One card (a small written task) merges, then a release-watcher agent confirms production is running it, runs the post-deploy checks and watches [Sentry](https://docs.sentry.io/product/releases/), where the app's errors show up, for 30 minutes. Only after that can the next card merge.

Before the loop hands a card to the releaser it runs [`bin/release-watch slot`](https://github.com/scottmascio2115/spot2fish_v7/blob/main/script/agent_loop/release_watch.rb), which answers free or busy. It's busy if any release is still inside its watch, from any of the sessions I have running, and that includes a feature flag change or a rollback. It's also busy once six code releases have gone out since midnight Eastern.

GitHub has a [merge queue](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue) that's worth a look first. It's for repositories owned by an organization, and mine is under my own account. It also stops at the merge, and I wanted the line to wait until production had been fine for a while.

Counting every session turned out to matter more than I expected. I usually have more than one loop going. On Monday morning a feature loop and a test-writing loop were both running. Neither one would've known about the other's release by looking at its own work. They worked out between themselves that the feature loop's two pull requests would take the first slots after the daily cap reset.

I never told them who goes first. The workflow says to treat another session's merge like your own release, and to tell the others when your watch is over, and they sorted out the order from that.

For catch-ups I wrote [`bin/catch-up-check`](https://github.com/scottmascio2115/spot2fish_v7/blob/main/script/agent_loop/catch_up.rb). Say an approved branch adds a forecast card, and `main` moves because another agent's photo fix went out. The script merges the two and asks three things. Did they merge without a conflict? Did they touch different files? Is the forecast change line for line what it was?

If it's yes to all three, the review and QA results still count, and only the automated tests and the risk score run again. The feature map is the one file both sides may change, as long as the branch's own lines are the same, and the automated tests still check the whole map. The loop also stopped catching up every waiting branch after every release. Only the next one in line does it.

I counted the same log after that went in. On December 17 and 18, 7 of 11 catch-ups came back clean. The other four had real overlaps, and none of them was the feature map. It's two days of one project, so I wouldn't read much into the exact number.

![Monday's releases: six merges by 5:14 AM, each followed by a 30 minute watch, then a queue of 11 approved pull requests](/blog/agents-out-of-each-others-way/02-release-lane.jpg)

## Product lesson learned

Six releases a day felt like plenty when I picked the number. On Monday my agents had used all six by 5:14 AM, and 11 more pull requests from the test-writing loop sat approved and green for the rest of the day. Adding more agents wouldn't have changed that day at all, because the lane was full by breakfast.

I'm keeping the cap for now. Spot2Fish is small, and with only a handful of people using it at once, a bad change might not show up in Sentry for a while. Spacing releases out is how I find out which one caused it. A queue of green pull requests is annoying, but it's a lot cheaper than guessing.

Update, December 26: I lifted the cap on December 22 so that queue could clear, and twelve cards that only changed tests went out together as one release. Six is still the normal number.

## Technical lesson learned

If you run agents in parallel, it's worth writing down everything they share and deciding, for each thing, whether every agent gets its own copy or whether they line up for it. Copies were right for the database and the ports. `main` needed a line, and the shared file needed a line plus a cheap check so the line moves faster.

You can find yours in an afternoon:

1. Make two worktrees and run your full test suite in both at the same time.
2. Write down everything that fails there and passes when it runs alone. The usual ones are the database, a port, Redis and a temp file with a fixed name.
3. Give each worktree its own copy of whatever you can name after the folder.
4. For what's left, pick who goes first and write that rule where every agent reads it.

The one I haven't fixed is Redis, a small, fast data store. The tests for my rate limits (how often one person can try something) use it, and they fail when two worktrees run them at the same time. So for now, when a test fails only while several agents are running, my first guess is that two of them are sharing something. I look for a bug in the code after that.
