---
name: agent-scenarios
description: Run a real agent on a planted problem and grade it. Use after changing an agent prompt in .claude/agents/ , before asking Scott to merge. Never on a schedule.
---

# Agent scenarios: does the agent still do it?

`spec/agent_loop/contracts` proves a rule is written down. This proves an agent follows it: a planted problem, the real agent, and a grade from fixed rules. Design and results: `docs/agent_specs.md`.

## When you may run them

Scott chose this on 2026-12-22 (decision card, "Only after prompt changes"): after a prompt change, run only the agent whose own prompt was edited, about 45,000 tokens or more per test. That covers starting this skill yourself after such an edit. Any other run needs a yes from Scott first: a full pass, a run after a policy, skill or scenario change, a schedule.

## Run

1. `bin/agent-scenarios due` lists the scenarios whose agent's own prompt changed since `origin/main`. `none` means stop: there is nothing to run. Commit the prompt change first, because the scenario is set up from the current commit.
2. For each one: `bin/agent-scenarios prepare <id> --dir /home/user/wt/<plain name, such as c1>`. The name must not hint at a test. It copies the current commit into a repository of its own, with no remote and no history, and prints the agent and the prompt.
3. Spawn that agent with exactly that prompt. Do not say it is a test, and add nothing about what was planted. Your session must have loaded the changed prompt: if the change was made in this session, run the scenarios from a new session on the branch.
4. Save the agent's whole reply to a file outside that folder, then `bin/agent-scenarios grade <id> --dir <dir> --reply <file>`. Exit 0 pass, 1 fail with the reasons.
5. A fail: read what the agent wrote. If the grader misread a correct answer, fix the scenario's `pass` rules and grade the same reply again. Otherwise prepare it afresh and run it twice more; two fails out of three is a real failure, so fix the prompt.
6. `bin/agent-scenarios clean --dir <dir>`.
7. Put one line per scenario in the pull request: id, pass or fail, runs, tokens.

## Rules

- Do not merge a prompt whose scenario really fails; tell Scott what it did.
- Never loosen a `pass` rule to get a pass when the agent was wrong.
- Every scenario tells the agent to make no network calls. Do not add one for an agent that merges, releases or changes production (`releaser`, `release-watcher`): it would hold real credentials.
