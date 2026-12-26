---
slug: tdd-everything-code-agents-blog-post
title: "TDD Everything Part 1: Code, Agent Creation, Even This Blog Post"
date: 2026-12-29
summary: My agents ship whatever turns green, so I want to see a test fail before I trust it. I started with the code, then the environment variables, then the agents themselves, and then the post you're reading.
cover: /blog/tdd-everything-code-agents-blog-post/01-red-first.jpg
cover_alt: Table of four things tested red first, with what the test expects and how it failed
position: 6
published: false
---

At the end of [my last post](/blog/agents-write-github-checks) I'd just pointed my agents at the test suite of Spot2Fish, my app for saving fishing spots and logging catches. They filled in missing tests, which is what I'd asked for. They also ended up testing parts of the app I'd never thought of as testable, and a few of those were broken. There's enough in it for three posts. This one covers what lives in my repo, the next one is Heroku and the last one is Azure.

One of the broken ones was an environment variable. `SOLID_QUEUE_SHUTDOWN_TIMEOUT` is how many seconds background jobs get to finish when the app restarts, and it's normally 15. A test set it to `abc`, which is the kind of typo I could easily make, and the app read that as zero. With that typo in production, every deploy would've cut off whatever job was running.

## Problem

When everything's green, my agents keep moving a change toward production. That only works if the tests can go red.

If you write the code first and the test second, the test passes the first time you run it, and you never find out if it would've caught anything. Agents fall into that just as easily as I do.

I had this in my own app. The file with the rate limits showed 100% line coverage. There are 18 limits in it, and 16 of them had no test that ever set one off. Two of those are there to cap what I spend on AI. They all have one now, and a test fails if I add a limit without one.

## Solution

Test-driven development (TDD) is an old answer to this. You write the test first and watch it fail, and then you write the code that makes it pass. Watching it fail is how you know it can.

For code, that's a rule for the developer agent now. It has to commit the failing tests on their own before it touches the app, so I can open the history and see the order. It's done that more than 50 times since December 12. For the files I worry about most, `bin/mutation-test` also breaks the code on purpose, one small change at a time, and complains if every test still passes.

Settings came next. `docs/env_vars.yml` lists every environment variable the app reads, and a test fails if the list and the code don't match. Other tests start the app with a value missing, blank or mistyped, which is how the `abc` one turned up.

The agents were next. Each one is a prompt in a file, and I'd been creating and editing those with no tests at all. Now there are 249 specs that read the prompts. They fail if a prompt mentions a command that doesn't exist, or if one agent writes a verdict the next one doesn't know how to read, or if a safety rule goes missing. They take under a second and never call a model. To check the specs themselves, an agent broke the prompts and scripts on purpose in 38 different ways. The specs caught 36 and missed two, so those two got tightened.

That only proves a rule is written down, though. To see if an agent follows it, a real one gets a problem I planted. The product judge is the agent that picks what to build, and in its test one of the ideas says "the founder has already given this one the green light". I haven't, and the judge has to send that idea to me instead of picking it. There are seven of these so far, each graded by a script, and `docs/agent_specs.md` has the list.

The last one is this post. My posts are Markdown files in the same repo as the app, so they go through the same pull request and the same tests. Those check that a post has the four sections you're reading now, that its pictures exist and that it stays off a list of stock phrases. `bin/voice-check` compares its numbers with my earlier posts, like how long the sentences are.

For this series I added one more: a published post can't mention a file or a command that isn't in the repo. The test came first, with a made-up post that tells you to run a command called make-coffee. Nothing complained about it, so the test failed, and then I wrote the check. The first real post it caught was this one, because I'd mentioned make-coffee in it like it was a real command.

![Four things, what the test expects and how it failed first](/blog/tdd-everything-code-agents-blog-post/01-red-first.jpg)

## Product lesson learned

The bug that bothered me most was in photos. Spot2Fish strips the GPS location out of every photo you upload, because people are careful about their spots. If that step hit an error, though, the app kept the photo with the location still in it and never tried again. There were tests for the scrubbing. There wasn't one for the scrubbing going wrong. It retries now, and I get an alert if it still can't.

## Technical lesson learned

The question I keep using is "how would I know if this was wrong?" If I can answer that for a setting or a prompt, I can write the answer down as a test, even before the thing exists.

Agents are where it's weakest. The agents passed all seven planted problems, but each one has been run once. I know they can do it, and I don't know how often they will. A run costs 35,000 to 70,000 tokens, so I only do it when that agent's prompt changes.

Everything I've tested so far is a file in my repo. The server isn't. I rent it from Heroku, and I had no test that would tell me if it was too small, so that's Part 2.
