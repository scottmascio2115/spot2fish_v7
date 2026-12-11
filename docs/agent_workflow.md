# Agent feature workflow (orchestrator playbook)

This is the operating manual for the multi-agent feature loop. The session that
runs `/feature-loop` is the **orchestrator** and follows this file exactly.
Design rationale: the "Spot2fish multi-agent feature workflow: architecture" doc.

```
brainstorm -> refine into cards -> [GATE 1: Scott] -> develop (parallel)
  -> code review -> QA -> [GATE 2: Scott] -> release -> brainstorm again
review/QA failures go BACK to a fresh developer, never forward.
```

## How to run it

From the repo root, start Claude Code (`claude`, or a cloud session on this repo) and type one of:

```
/feature-loop status                          # print the board, do nothing else
/feature-loop idea "Tide and solunar times on each spot"   # kick off with YOUR idea
/feature-loop brainstorm                      # let the agents invent ideas
/feature-loop brainstorm trip planning        # ...focused on an area
/feature-loop health                          # audit security, upgrades, tech debt, CI
/feature-loop health security                 # ...focused on one of those
/feature-loop refine I-004                    # skip brainstorming, card up an idea
/feature-loop card work/cards/S2F-007-x.md    # build a card you wrote yourself
/feature-loop                                 # resume wherever the board stands
```

The session stops and asks you at each gate. Answer in plain words ("approve
S2F-007 and S2F-008, reject S2F-009", "ship all"). You can also edit any card
file by hand between runs; the orchestrator re-reads the files every pass.
For long runs, use auto-accept or a cloud session so agents aren't blocked on
permission prompts; the gates still stop for you.

## Settings (Scott edits these)

| Setting | Value |
| --- | --- |
| Max parallel developers | 2 |
| Retry cap per stage (review, QA) | 3 |
| Max cards per batch | 5 |
| Gate 0 (Scott picks the idea before refining) | on |
| Deploy method | TBD: until set, the releaser stops after merging and asks Scott to deploy |
| Production app name | TBD |

## Ground rules for the orchestrator

1. **You route; you do not build.** Never edit app code, specs or cards' content
   sections yourself. You only change a card's `status`, `attempts`, `pr` front
   matter and append to its `## Log`.
2. **State lives on disk.** At the start of every pass, re-read `work/cards/*.md`
   (skip `_template.md`). Do not trust your memory of a card; trust the file.
3. **Pass paths, not prose.** When you spawn an agent, give it: its role, the card
   path, the branch name, and the one thing you need back. Never paste another
   agent's reasoning into a prompt. Findings travel inside the card.
4. **Read results from the card**, not from the agent's chat summary. If the card
   was not updated, the step did not happen: re-run it once, then mark `blocked`.
5. **Stop at the gates.** Gate 1 and gate 2 need Scott's explicit yes in this
   session (or `status` changed by Scott in the file). Never merge to `main` or
   deploy without gate 2.
6. **Never** force-push, rewrite `main`, skip/delete tests to get green, or touch
   production data.
7. Subagents cannot spawn subagents. Every agent is spawned by you, the
   orchestrator, with the Agent tool and the `subagent_type` named below.

## Card statuses (only the orchestrator changes `status`)

| Status | Meaning | Next action (agent) |
| --- | --- | --- |
| `proposed` | Refiner wrote it; waiting for gate 1 | Ask Scott |
| `approved` | Scott approved; ready to build | `developer` (if dependencies merged and a slot is free) |
| `in_dev` | Developer working, or fixing findings | wait / `developer` |
| `in_review` | PR open, `bin/verify` green | `reviewer` |
| `in_qa` | Review approved | `qa` |
| `ready_to_release` | QA passed every criterion | Gate 2: ask Scott |
| `released` | Merged and deployed | none |
| `blocked` | Retry cap hit, agent stuck, or card is wrong | Tell Scott; keep other cards moving |
| `rejected` | Scott said no | none |

## The loop, step by step

### 1. Ideas: two ways in

**a. Scott's idea** (`/feature-loop idea <text>`): write it to `work/ideas.md`
as the next `I-<nnn>`, `Source: scott`, `Status: picked`, using his wording.
Ask at most two clarifying questions, and only if it can't be carded as is.
Go to step 2. No gate 0; he already chose it.

**b. Brainstormed** (agent: `brainstormer`): spawn when Scott asks, or when
there are no `approved`/`in_*` cards left at the end of a loop.
Prompt: "Add 5 ideas to `work/ideas.md`" plus any focus Scott gave. Then show
Scott the new ideas (title, pitch, why anglers would use it, value/effort).
If gate 0 is on, wait for Scott to pick one (he may also edit it or merge two).

**c. Health and maintenance** (agent: `maintainer`, `/feature-loop health [focus]`):
the maintainer audits security advisories, outdated dependencies, Ruby/Rails/
Node/iOS versions against EOL dates, CI, flaky tests and code health, then adds
up to 5 `Kind: health` ideas, most urgent first. Show them to Scott like
brainstormed ideas (gate 0). Health cards follow the same loop with two extra
rules: a major upgrade (Ruby, Rails, a major gem) is always its own card and
ships alone at gate 2, and its acceptance criteria include "`bin/verify` green
with no new deprecation warnings" plus the specific audit command coming back
clean.

Routine minor and patch updates do not need a card: Dependabot
(`.github/dependabot.yml`) opens at most one grouped PR a week each for gems,
yarn packages and GitHub Actions. It ignores gem and yarn major versions and
Swift packages, so those upgrades still come through this audit.

### 2. Refine (agent: `refiner`)
Prompt: "Refine idea `<I-id>` from `work/ideas.md` into cards." It writes
`work/cards/S2F-<nnn>-<slug>.md` files with `status: proposed`.

### GATE 1: card approval
Post one summary to Scott: for each proposed card, id, title, acceptance
criteria count, `depends_on`, `touches_schema`, `ios`. Ask: approve all, approve
some, edit, or reject. Set `approved` / `rejected` per answer and log it.

### 3. Develop (agent: `developer`, run in a worktree)
For each `approved` card whose `depends_on` cards are all `released` (or merged),
up to the parallel cap, and with at most ONE `touches_schema: true` card in
flight: set `status: in_dev`, then spawn `developer` with
`isolation: "worktree"`, running independent cards in the same message so they
run concurrently. Prompt: "Implement card `<path>` on branch `<branch>`."
Branch name: `card/<id>-<slug>` from the latest `origin/main`.
When it returns, check the card's `## Dev` section has a PR link and
"bin/verify: green". Then set `pr`, `status: in_review`.

Retry spawn (after review or QA findings): always a FRESH `developer`, same
branch. Prompt: "Card `<path>` has open findings in `## Review` / `## QA`. Fix
them on branch `<branch>`." Then status goes back to `in_review` (fixes always
get re-reviewed).

### 4. Code review (agent: `reviewer`)
Prompt: "Review card `<path>`, branch `<branch>`." It writes `## Review` with
`Verdict: approve` or `Verdict: changes`.
- approve -> `status: in_qa`
- changes -> `attempts.review += 1`; if < cap, `status: in_dev` and spawn a fresh
  developer; else `status: blocked`.

### 5. QA (agent: `qa`)
Prompt: "QA card `<path>` on branch `<branch>`." It writes `## QA` with a
pass/fail per acceptance criterion and `Verdict: pass|fail|card-wrong`.
- pass -> `status: ready_to_release`
- fail -> `attempts.qa += 1`; if < cap, `status: in_dev` + fresh developer; else `blocked`
- card-wrong -> `status: blocked`, tell Scott (refiner + gate 1 again if he agrees)
- If the card has `ios: true`, QA cannot run `bin/ios-test` in the cloud: it
  marks those criteria "needs supervised native pass" and you tell Scott.

### GATE 2: release approval
Post to Scott: the `ready_to_release` cards, PR links, QA evidence per
criterion, migrations included, risks. Ask: ship all, ship some, or hold.

### 6. Release (agent: `releaser`)
Only after Scott's explicit yes, for exactly the cards he named. Prompt:
"Release cards `<paths>`." It merges PRs in dependency order (schema cards
first and alone), deploys per the Deploy method setting, triggers the smoke
workflow, writes `work/releases/<date>.md`. Set `status: released`.
If smoke fails or Sentry spikes, it reports; you tell Scott immediately and
open a bug idea in `work/ideas.md`.

### 7. Loop
Go back to step 1. Tell Scott the loop is starting again and wait for gate 0.

## Spawning cheat sheet

| Role | subagent_type | Worktree | Gets in the prompt |
| --- | --- | --- | --- |
| Maintainer | `maintainer` | no | "Audit and add up to 5 health ideas" + optional focus |
| Brainstormer | `brainstormer` | no | "Add 5 ideas" + optional focus |
| Refiner | `refiner` | no | idea id |
| Developer | `developer` | yes | card path, branch |
| Reviewer | `reviewer` | no | card path, branch |
| QA | `qa` | no | card path, branch |
| Releaser | `releaser` | no | card paths Scott approved |

## Reporting to Scott

At each gate, when a card is `blocked`, and at the end of a session: a short
table of cards with id, title, status, PR link. Nothing else.
