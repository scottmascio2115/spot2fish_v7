---
slug: agents-out-of-each-others-way
title: Keeping a team of AI agents out of each other's way
date: 2026-12-21
summary: Once my agents had all the compute they needed, they started tripping over the things there's only one of, like the test database and the main branch. I gave each agent its own copy where I could, and made them wait in line for the rest.
cover: /blog/agents-out-of-each-others-way/01-only-one-of.jpg
cover_alt: Table of the shared things parallel agents collided on, what went wrong with each and the fix
tags: [ai-agents, releases]
position: 4
published: true
---

Two of my AI agents ran their tests at the same time, and both got failures that looked exactly like real bugs. There was nothing wrong with the code. They were sharing one test database.

Those two are part of a team of agents that builds Spot2Fish, my fishing app. Some write code, some review it, and one releases it, and I call the whole cycle a loop. In [an earlier post](/blog/less-local-compute-for-ai-agents) I moved them off my laptop and into the cloud. That fixed the compute problem, and pretty quickly a different one showed up. They kept getting in each other's way on the few things there's only one of.

## Problem

Most of what an agent needs can be copied. Each one gets its own [git worktree](https://git-scm.com/docs/git-worktree), a separate folder with the code in it, and its own branch. But a few things stay shared however many copies you make, and each of them caused trouble at some point.

The first was the test database from the top of this post. Its name was hard coded in `config/database.yml`, so every worktree pointed at the same Postgres test DB.

The bigger one is `main`. In Spot2Fish a merge to `main` is a deploy, because production picks it up automatically. So every agent that finishes a feature is really asking to change production. Two branches that are each green can still break when they're combined. And if two changes go out ten minutes apart and sign-up stops working, you can't tell which one did it, and nobody can join while you work that out.

Then there are shared files. Nearly every change adds lines to `docs/app_map.yml`, the map of features the agents read before they touch any code. That matters because of what happens while a branch waits its turn. If something else merges first, the branch has to pull in the new `main` and get checked again, which I call a catch-up.

On December 16, 8 of the 9 catch-ups in the loop's log came back "not clean", usually because both sides had added lines to that one file. Each of those meant another round of review and QA for code that was exactly the same as before.

![The shared things my agents collided on, what went wrong and what I did about each](/blog/agents-out-of-each-others-way/01-only-one-of.jpg)

## Solution

The database was the easy fix. `config/database.yml` now names the test database after the worktree folder, so a new worktree gets its own without anyone picking a name. In a Rails app the short version is this:

```yaml
<% folder = Rails.root.basename %>
test:
  adapter: postgresql
  database: myapp_test_<%= folder %>
```

Each new folder has to create its database once, with `RAILS_ENV=test bin/rails db:prepare`.

The problem came back once after that, in a smaller way. A QA agent and the agent that scores risk were running in the same worktree, so they were still sharing a database, and they [deadlocked](https://www.postgresql.org/docs/current/explicit-locking.html). Each one was waiting for the other to let go. Four specs failed, then passed on a rerun.

Ports had the same problem as the database, and they got the same fix. Every agent that starts the app for its browser tests would normally use `localhost:3000`, so each one gets its own port instead.

For `main` I went the other way. Instead of more copies, there's one lane. Every task my agents work on is written up as a card, and only one card merges at a time. A release-watcher agent then confirms production is running it and runs the post-deploy checks. After that it watches the app's errors in [Sentry](https://docs.sentry.io/product/releases/) for 30 minutes, and only then can the next card merge.

If you want a line like this, look at GitHub's [merge queue](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue) first. It didn't fit for me, because it's for repositories owned by an organization and mine is under my own account. It also stops at the merge, and I wanted the line to wait until production had been fine for a while.

So the loop runs [`bin/release-watch slot`](https://github.com/scottmascio2115/spot2fish_v7/blob/main/script/agent_loop/release_watch.rb) before it merges anything, and gets back free or busy. It's busy while any release is still being watched, no matter which of my sessions it came from. A feature flag change or a rollback counts too. I also set a daily cap, so once six code releases have gone out since midnight Eastern, it's busy until the next day.

Counting every session turned out to matter, because I usually have more than one loop going. On Monday morning a feature loop and a test-writing loop were both running, and neither would've known about the other's release from its own work. They worked out between themselves that the feature loop's two pull requests would take the first slots after the daily cap reset. I never told them who goes first. The workflow says to treat another session's merge like your own release, and to tell the others when your watch is over, and they sorted out the order from that.

That left the shared file, and all the repeat reviews it was causing. I wrote [`bin/catch-up-check`](https://github.com/scottmascio2115/spot2fish_v7/blob/main/script/agent_loop/catch_up.rb) to tell me when a branch that caught up with `main` really needs another review. Say an approved branch adds a forecast, and `main` moves because another agent's photo fix went out. The script checks that the two merged without a conflict, that they touched different files, and that the forecast change is still line for line what was approved.

If all of that holds, the review and QA results still count, and only the automated tests and the risk score run again. The feature map gets an exception, since nearly every change touches it. Both sides can add to it, as long as the lines the approved branch added haven't changed, and the automated tests still check the whole map.

I also stopped the loop from catching up every waiting branch after every release. Now only the next one in line does it.

The log looks better since then. On December 16, only one of the 9 catch-ups had come back clean. On December 17 and 18, 7 of 11 did. The other four had real overlaps, and none of them was the feature map. It's two days of one project, so I wouldn't read much into the exact number.

## Product lesson learned

Six releases a day felt like plenty when I picked the number. On Monday my agents had used all six by 5:14 AM, and 11 more pull requests from the test-writing loop sat approved and green for the rest of the day. Adding more agents wouldn't have changed that day at all, because the lane was full by breakfast.

![Monday's releases: six merges by 5:14 AM, each followed by a 30 minute watch, then a queue of 11 approved pull requests](/blog/agents-out-of-each-others-way/02-release-lane.jpg)

I'm keeping the cap for now. Spot2Fish is small, and with only a handful of people using it at once, a bad change might not show up in Sentry for a while. Spacing releases out is how I find out which one caused it. A queue of green pull requests is annoying, but it's a lot cheaper than guessing.

Update, December 26: I lifted the cap on December 22 so that queue could clear, and the changes that only touched tests went out together as one release. Six is still the normal number.

## Technical lesson learned

If you run agents in parallel, it's worth writing down everything they share and deciding, for each thing, whether every agent gets its own copy or whether they line up for it. Copies were right for the database and the ports. `main` needed a line. The shared file needed a cheap check, and a rule that only the next branch in line catches up.

If you're not sure what your agents share, this is how I'd find out and sort it:

1. Make two worktrees and run your full test suite in both at the same time.
2. Write down everything that fails there and passes when it runs alone. The usual ones are the database, a port, Redis and a temp file with a fixed name.
3. Give each worktree its own copy of whatever you can name after the folder.
4. For what's left, decide how they take turns and write that rule where every agent reads it.

There's still one shared thing I haven't fixed, and it's Redis. My app uses it to keep count of how often someone has tried something, so it can slow them down. The tests for those limits fail when two worktrees run them at the same time. So for now, when a test fails only while several agents are running, my first guess is that two of them are sharing something. I look for a bug in the code after that.
