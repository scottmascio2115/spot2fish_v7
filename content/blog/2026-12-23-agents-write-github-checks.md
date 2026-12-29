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

On Tuesday afternoon, 11 pull requests for Spot2Fish, my fishing app, asked GitHub for checks within a few minutes of each other. That was more than 250 jobs, and at one point 155 of them were waiting in line. My laptop didn't run any of it.

A few posts back I wrote about [running a team of AI agents without a supercomputer](/blog/less-local-compute-for-ai-agents). It's the one people keep following up with me about, so this is the longer answer: how I split the work between Claude Code and GitHub Actions (the part of GitHub that runs your tests when you push), and why that keeps both the compute and the cost down.

## Problem

When I watch people work with AI agents, they usually have plenty of them. They just can't use them all at once. Every agent runs the whole test suite, the linters (scripts that flag style mistakes) and the security scan on the same machine, so the agents collide and most of the computer's power goes to checking code instead of writing it.

It costs tokens too. Those are the small chunks of text an AI company bills you by. A test run doesn't use any while it's running, but the agent has to read what comes back, and it carries that output along for the rest of the session.

I looked at the log of one green test job on GitHub. It's about 180,000 characters, and at roughly four characters to a token that's 45,000 tokens to find out nothing was wrong. An agent running the tests itself sees less than that, but it sees it on every try. I haven't measured a whole session, so take that as a rough size.

Then there's the opportunity cost. While an agent sits there waiting on a test run, it isn't building another feature.

I was doing the same thing. Until December 14 my developer agents were told to run the full set of checks before handing off, about 11 minutes each time, and then GitHub ran the same checks again. I'd moved the tests to GitHub and never told the agents to stop running them. Taking that line out saved 11 minutes on every handoff.

## Solution

I split the work by one question: does this step need judgment? Picking a feature, writing the code, reviewing it and working out why a test failed all do, so Claude Code gets those. Running 25 checks should give the same answer no matter who runs them, so GitHub Actions gets that. If a check gives two different answers for the same code, that's a bug in the check.

![Which steps go to Claude Code and which go to GitHub Actions](/blog/agents-write-github-checks/02-judgment-or-not.jpg)

The code is written in the cloud, in Claude Code on the web, where every session gets its own container, a small throwaway computer, with the repo, Postgres and Redis in it. The full set of checks runs on GitHub's machines.

What kicks it all off is a cron job, which in Claude Code is called a [scheduled task](https://code.claude.com/docs/en/routines). It's really just a schedule and a prompt. Mine is set to `CRON_TZ=America/New_York 53 1 * * 1,3,5`, so 1:53 AM Eastern every Monday, Wednesday and Friday. Without the time zone in front, the hours are read as UTC. The prompt tells Claude to get the latest `main`, finish any work that's still open, and if there isn't any, build one new feature.

Here's one feature from start to finish:

1. The scheduled task starts the loop. One agent brainstorms, another picks an idea, and a third turns it into cards, which are small written tasks.
2. A developer agent writes the tests and the code. It runs only the quick checks: lint on the files it changed and the specs for that feature.
3. It pushes a branch and opens a pull request. That starts GitHub Actions, which runs the full suite, the linters, the security scans, a production boot (does the app start with its live settings?) and the rest.
4. Claude is watching the pull request. If a check goes red, it reads the log for that one check, fixes the problem and pushes again. If everything's green, there's nothing to read.
5. Two more agents look at the change. The reviewer reads the code, and QA tries the feature the way an angler would, signed out and with bad input too. Neither one runs the full set of checks.
6. Once they're both happy and GitHub is green, a releaser agent merges to `main`. Heroku sees the merge and deploys it.
7. GitHub runs one more set of checks against the live site, and Claude watches [Sentry](https://docs.sentry.io/product/releases/), where the app's errors show up, for 30 minutes. If something breaks, it rolls back.

![One feature moving between Claude Code, GitHub Actions and production](/blog/agents-write-github-checks/01-who-does-what.jpg)

GitHub never starts an agent. There's no AI in my workflow files at all. You can put an AI reviewer in there, and plenty of people do, but then the thing that decides if code can merge might answer differently tomorrow. The answer also comes from somewhere other than the agent that wrote the code, so I don't have to take its word that the tests passed.

## Product lesson learned

GitHub runs all of these checks for free because the repository is public. On a private one you get a [monthly allowance](https://docs.github.com/en/actions/concepts/billing-and-usage) and then you pay. Mine started out private, and I ran out on the second day.

Free also doesn't mean unlimited. The free plan runs [20 jobs at a time](https://docs.github.com/en/actions/reference/limits), and the rest wait. That's what happened on Tuesday, and it took about 45 minutes to clear the line. Nine of the 11 came back green, so there was nothing to read. The other two went red, and both were green by 3 that afternoon. Doing the 11-minute run for each of them on my laptop, one after another, would've taken two hours, and I couldn't have done much else with it.

![Tuesday afternoon: 20 jobs running at once while up to 155 waited, cleared in about 45 minutes](/blog/agents-write-github-checks/03-tuesday-afternoon.jpg)

## Technical lesson learned

Give the agents one result to look at. Mine is a check called the [CI gate](https://github.com/scottmascio2115/spot2fish_v7/blob/main/.github/workflows/ci-gate.yml), which waits for all the others and goes green or red. Since I added it on December 11, 206 branches have been through it by [GitHub's count](https://github.com/scottmascio2115/spot2fish_v7/actions/workflows/ci-gate.yml), and 61 of them went red at least once.

I went back through those 61 to see what they had in common. The Ruby linter failed on one of them. A test failed on 38, and on 23 of those it was a browser test, the kind the agents skip because it's slow. The rest were mostly checks an agent never runs, like the production boot and the Heroku build.

So the quick checks catch the easy mistakes before the push, and GitHub finds what's left. Those 61 branches are where I want the tokens to go. What I give up is some time: an agent only hears about a broken browser test after it has pushed.

If you want to try this, start small:

1. Move your full test suite into GitHub Actions, with a workflow file like the one under this list.
2. Tell your agent to run only the tests for what it changed, and to come back when something's red.
3. Try an agent in the cloud. You need a paid Claude plan and a GitHub account. Go to [claude.ai/code](https://claude.ai/code), connect GitHub, pick a repository and describe a small task, like fixing one failing test. Anthropic's [quickstart](https://code.claude.com/docs/en/web-quickstart) walks you through it.
4. Once you're comfortable with that, type `/schedule` in Claude Code to run a prompt on a timer.

For a Ruby project the workflow can be this short, saved as `.github/workflows/tests.yml`:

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
Before you push, run only the tests
for the files you changed.
Don't run the full suite. GitHub Actions
does that on the pull request.
If a check fails, read the log for that
check, fix it and push again.
```

The moral for me is to be deliberate and efficient with your tools and not throw it all at AI. Linters and test runners were already good at their jobs before any of this, so I let them do those jobs.

All of this depends on the checks being good, though. When everything's green the change keeps moving toward production, so a weak test can let a real bug through. That's why the next thing I pointed the agents at was the test suite itself.
