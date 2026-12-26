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

In [an earlier post](/blog/less-local-compute-for-ai-agents) I moved my agents off my laptop and into the cloud. That fixed the compute problem, and pretty quickly a different one showed up. The agents weren't short of CPU anymore. They kept getting in each other's way on the few things there's only one of.

## Problem

Most of what an agent needs can be copied. Each one gets its own git worktree and its own branch. But a few things stay shared however many copies you make, and each of them caused trouble at some point.

The first was the test database. Its name was hard coded in `config/database.yml`, so every worktree pointed at the same Postgres test DB. Two agents running specs at the same time collided, and the failures looked exactly like real bugs. It came back once more later, in a smaller way, when a QA agent and the risk-scoring agent ran in the same worktree and deadlocked on its database. Four specs failed, then passed on a rerun.

The bigger one is `main`. In Spot2Fish a merge to `main` is a deploy. Production picks it up automatically. So every agent that finishes a feature is really asking to change production. Two branches that are each green can still break when they're combined, and if two changes go out ten minutes apart and something breaks, you can't tell which one did it.

Then there are shared files. Nearly every change adds lines to `docs/app_map.yml`, the map of features the agents read before they touch any code. When `main` moves under an approved branch, the branch has to catch up and get checked again. On December 16 most of the catch-ups in the loop came back "not clean", usually because both sides had added lines to that one file. Each of those meant another round of review and QA for code that was exactly the same as before.

![The shared things my agents collided on, what went wrong and what I did about each](/blog/agents-out-of-each-others-way/01-only-one-of.jpg)

## Solution

The database was the easy fix. `config/database.yml` now names the test database after the worktree folder (`spot2fish_test_<folder>`), so a new worktree gets its own without anyone setting it up. Each agent also starts the app on its own port for browser tests.

For `main` I went the other way. Instead of more copies, there's one lane. One card merges, then a release-watcher agent confirms production is running it, runs the post-deploy checks and watches Sentry for 30 minutes. Only after that can the next card merge. Before the loop hands a card to the releaser it runs `bin/release-watch slot`, which answers free or busy. It's busy if any release is still inside its watch, from any thread, and that includes a feature flag change or a rollback. It's also busy once six code releases have gone out since midnight Eastern.

The "from any thread" part turned out to matter more than I expected. I usually have more than one loop going. This morning a feature loop and a test-writing loop were both running, and they worked out between themselves that the feature loop's two pull requests would take the first slots after the daily cap reset. I never told them who goes first. The workflow says to treat another thread's merge like your own release, and to tell the other threads when your watch is over, and they sorted out the order from that.

For catch-ups I wrote `bin/catch-up-check`. It looks at the branch before and after `main` was merged in and says whether the catch-up was clean: the merge had no conflicts and no hand edits, `main` didn't touch any file the card touches, and the card's own diff is line for line what it was. If all of that holds, the review, QA and visual results carry over, and only CI and the risk score run again. The feature map is the one file allowed on both sides, as long as the card's own lines are the same, and CI still checks the whole map. The loop also stopped catching up every waiting branch after every release. Only the next one in line catches up. The rest wait their turn.

![Monday's releases: six merges by 5:14 AM, each followed by a 30 minute watch, then a queue of 11 approved pull requests](/blog/agents-out-of-each-others-way/02-release-lane.jpg)

## Product lesson learned

Six releases a day felt like plenty when I picked the number. On Monday my agents had used all six by 5:14 AM, and 11 more pull requests from the test-writing loop sat approved and green for the rest of the day. Adding more agents wouldn't have changed that day at all, because the lane was full by breakfast.

I'm keeping the cap for now. Spot2Fish is small, and with only a handful of people using it at once, a bad change might not show up in Sentry for a while. Spacing releases out is how I find out which one caused it. A queue of green pull requests is annoying, but it's a lot cheaper than guessing.

Update, December 26: I lifted the cap the next day so that queue could clear, and twelve cards that only changed tests went out together as one release. Six is still the normal number.

## Technical lesson learned

If you run agents in parallel, it's worth writing down everything they share and deciding, for each thing, whether every agent gets its own copy or whether they line up for it. Copies were right for the database and the ports. `main` needed a line, and the shared file needed a line plus a cheap check so the line moves faster.

The one I haven't fixed is Redis. The rate-limit specs use it, and they fail when two worktrees run them at the same time. So for now, when a test fails only while several agents are running, my first guess is that two of them are sharing something. I look for a bug in the code after that.
