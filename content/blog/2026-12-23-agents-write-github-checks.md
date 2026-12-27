---
slug: agents-write-github-checks
title: "Part 2: A deep dive into running a team of AI agents without a supercomputer"
date: 2026-12-23
summary: The question I get most about my AI agents is how I run so many without spending all my tokens and compute on test runs. Claude Code writes the code, GitHub Actions checks it for free, and Claude only looks at the results when something fails.
cover: /blog/agents-write-github-checks/01-who-does-what.jpg
cover_alt: Diagram of one feature moving between Claude Code, GitHub Actions and production
tags: [ai-agents, testing, github-actions]
position: 5
published: true
---

A few posts back I wrote about [running a team of AI agents without a supercomputer](/blog/less-local-compute-for-ai-agents). It's the one people keep following up with me about, so this is the longer answer: how I split the work between Claude Code and GitHub Actions (the part of GitHub that runs your tests when you push), and why that keeps both the compute and the cost down.

## Problem

When I watch people work with AI agents, they usually have plenty of them. They just can't use them all at once. Every agent runs the whole test suite, the linters and the security scan on the same machine, so the agents collide and most of the computer's power goes to checking code instead of writing it.

It costs tokens too. A test run doesn't use any while it's running, but the agent has to read what comes back, and it carries that output along for the rest of the session. With five agents doing that for every check, on every try, it adds up.

Then there's the opportunity cost. While an agent sits there waiting on a test run, my time, my compute and the AI's context are all tied up in it. If I push that to GitHub, I can spend them on something more productive, like another feature.

I was doing the same thing. Until December 14 my developer agents were told to run the full set of checks before handing off, about 11 minutes each time, and then GitHub ran the same checks again.

## Solution

I split the work by one question: does this step need judgment? Picking a feature, writing the code, reviewing it and working out why a test failed all do, so Claude Code gets those. Running 25 checks should give the same answer no matter who runs them, so GitHub Actions gets that. When one doesn't, that's a bug in the check.

![Which steps go to Claude Code and which go to GitHub Actions](/blog/agents-write-github-checks/02-judgment-or-not.jpg)

None of this happens on my laptop. The code is written in the cloud, in Claude Code on the web, where every session gets its own container with the repo, Postgres and Redis in it. Even the quick checks run there. The full set runs on GitHub's machines. My laptop can be closed the whole time.

What kicks it all off is a cron job, which in Claude Code is called a scheduled task. It's really just a schedule and a prompt. Mine is set to `CRON_TZ=America/New_York 53 1 * * 1,3,5`, so 1:53 AM Eastern every Monday, Wednesday and Friday. Without the time zone in front, the hours are read as UTC. The prompt tells Claude to get the latest `main`, finish any work that's still open, and if there isn't any, build one new feature. When it fires it opens a brand new cloud session, and that session starts all the other agents. I get a short summary when it's done.

If you've never used Claude in the cloud, it's easier to try than it sounds. You need a paid Claude plan and a GitHub account. Go to [claude.ai/code](https://claude.ai/code), connect GitHub, pick a repository and describe a small task, like fixing one failing test. Claude copies the repo onto a machine in the cloud, makes the change and pushes a branch for you to look at. It keeps going if you close the tab. Once you're comfortable with that, type `/schedule` in Claude Code to run a prompt on a timer. Anthropic's [quickstart](https://code.claude.com/docs/en/web-quickstart) walks you through the setup, and their [scheduled tasks page](https://code.claude.com/docs/en/routines) covers the cron part.

Here's one feature from start to finish:

1. The scheduled task starts the loop. One agent brainstorms, another picks an idea, and a third turns it into cards, which are small written tasks.
2. A developer agent writes the tests and the code. It runs only the quick checks: lint on the files it changed and the specs for that feature.
3. It pushes a branch and opens a pull request. That starts GitHub Actions, which runs the full suite, the linters, the security scans, a production boot and the rest.
4. Claude is watching the pull request. If a check goes red, it reads the log for that one check, fixes the problem and pushes again. If everything's green, there's nothing to read.
5. Two more agents look at the change, and neither one runs the full set of checks. The reviewer reads the code and checks that it does what the card asked for and doesn't expose anything it shouldn't. QA tries the feature the way an angler would, signed out and with bad input too, and writes any tests the developer missed. It runs the tests for that one feature and leaves the full suite to GitHub.
6. Once they're both happy and GitHub is green, a releaser agent merges to `main`. Heroku sees the merge and deploys it.
7. GitHub runs one more set of checks against the live site, and Claude watches Sentry for 30 minutes. If something breaks, it rolls back.

![One feature moving between Claude Code, GitHub Actions and production](/blog/agents-write-github-checks/01-who-does-what.jpg)

GitHub never starts an agent. There's no AI in my workflow files at all. The agents push code, GitHub answers pass or fail, and Claude decides what to do about it. The answer also comes from somewhere other than the agent that wrote the code, so I don't have to take its word that the tests passed.

Claude also handles the traffic. When `main` moves and a branch conflicts, an agent sorts out the merge. The deploys go out one at a time, and the agents work out the order.

## Product lesson learned

GitHub does this for free because the repository is public. On a private one you get a monthly allowance and then you pay. Mine started out private, and I ran out on the second day.

Free also doesn't mean unlimited. I like to say GitHub can run the checks on 40 pull requests at once, and you really can have 40 open. But every check is at least one job, and the free plan runs 20 jobs at a time. The rest wait in line. On Tuesday afternoon 11 of my pull requests asked for checks within a few minutes of each other. That was more than 250 jobs, with as many as 155 waiting, and it took about 45 minutes to clear the line. Doing the 11-minute run for each of them on my laptop, one after another, would've taken two hours, and I couldn't have done much else with it.

![Tuesday afternoon: 20 jobs running at once while up to 155 waited, cleared in about 45 minutes](/blog/agents-write-github-checks/03-tuesday-afternoon.jpg)

## Technical lesson learned

Give the agents one result to look at. Mine is a check called the CI gate, which waits for all the others and goes green or red. Since I added it on December 11, 206 branches have been through it. Of those, 61 went red at least once, and 54 of them went green later. Those 61 are where I want the tokens to go.

If you want to try this, start small. Move your full test suite into GitHub Actions, tell your agent to run only the tests for what it changed, and have it come back when something's red. For a Ruby project the workflow can be this short, saved as `.github/workflows/tests.yml`:

```yaml
name: Tests
on: pull_request
permissions:
  contents: read
jobs:
  tests:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: ruby/setup-ruby@v1
        with:
          bundler-cache: true
      - run: bundle exec rspec
```

It reads the Ruby version from a `.ruby-version` file, so add one if you don't have it. If your tests need a database, you'll have to add that as a service. Then put something like this in the instructions your agent reads:

```
Before you push, run only the tests for the files you changed.
Don't run the full suite. GitHub Actions does that on the pull request.
If a check fails, read the log for that check, fix it and push again.
```

The moral for me is to be deliberate and efficient with your tools and not throw it all at AI. Linters and test runners were already good at their jobs before any of this, so I let them do those jobs.

All of this depends on the checks being good, though. When everything's green the change keeps moving toward production, so a weak test can let a real bug through. That's why the next thing I pointed the agents at was the test suite itself.
