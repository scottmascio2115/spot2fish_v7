# Agent feature workflow (orchestrator playbook)

This is the operating manual for the multi-agent feature loop. The session that
runs `/feature-loop` is the **orchestrator** and follows this file exactly.
Design rationale: the "Spot2fish multi-agent feature workflow: architecture" doc.

```
ideas (scott | brainstormer | maintainer | triager | feedback-analyst)
  -> [GATE 0: product-judge picks]  -> refine into cards
  -> [GATE 1: product-judge approves cards]
  -> develop (parallel) -> code review -> QA
  -> [GATE 2: pre-merge checks]
       risk-scorer  --more_tests-->  test-author  --> risk-scorer (until auto_merge)
       migration-guard (schema cards) · visual-reviewer (UI cards) · privacy-auditor (spot/public cards)
  -> releaser merges ONE card -> release-watcher: deploy dark, flag on, watch, roll back if bad
  -> loop
merge-conflict-resolver runs whenever a card's PR stops being mergeable.
Review/QA/check failures go BACK to a fresh developer, never forward.
Hard stops go to Scott; every other card keeps moving.
```

With `Autonomy: full` nobody waits for Scott except on a **hard stop**. With
`Autonomy: supervised` gates 0, 1 and 2 ask Scott, as the loop did originally;
the new checks still run and their results are shown to him.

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

For unattended runs, use a cloud session (or a scheduled one) with auto-accept,
so agents aren't blocked on permission prompts. To stop the loop at any time,
set `Paused` to `yes` below; the orchestrator checks it before every step.
Every autonomous decision is logged, one line each, in `work/decisions.md`.

## Settings (Scott edits these)

| Setting | Value |
| --- | --- |
| Paused | no |
| Autonomy | full (`supervised` = Scott approves at gates 0, 1, 2) |
| Max parallel developers | 2 |
| Retry cap per stage (review, QA) | 3 |
| Test-author rounds before a card is blocked | 3 |
| Conflict-resolver attempts before a card is blocked | 2 |
| Refine rounds (judge sends cards back) | 2 |
| Max cards per batch | 5 |
| Judge minimum score to pick an idea | 3.5 of 5 |
| Max releases per day | 3 |
| Release watch | 10 min dark, then 30 min with the flag on (60 for high risk) |
| Deploy method | `bin/release-watch deploy <sha>` (Heroku build from the GitHub tarball). Heroku GitHub auto-deploy of `main`: unconfirmed. If it is on, every merge deploys straight away: say so here and the watcher waits for that release instead of deploying |
| Production app | integration-spot2fish |
| Credentials for autonomous release | `HEROKU_API_KEY`, `SENTRY_AUTH_TOKEN` + `SENTRY_ORG` + `SENTRY_PROJECT` (read-only), `SMOKE_BASE_URL`. Set them as environment secrets of the session that runs the loop, never in a file or chat. Missing any: the watcher is "blind", nothing auto-merges, and the releaser stops after checks and asks Scott |

## Hard stops (always Scott, whatever the Autonomy setting)

A card with any of these goes to `needs_scott`; the orchestrator tells Scott
once and keeps every other card moving. They are detected three times: the
refiner and judge set the card's `hard_stop:`, `bin/risk-score` finds them in
the diff, and `bin/migration-guard` finds data deletion in migrations.

| Category | What triggers it |
| --- | --- |
| `secrets` | credentials, `.env`, keys, anything that looks like a token in the diff |
| `billing` | `lib/azure_service.rb`, Azure cost docs, Skipper prompt-cap constants in `AiController`, `Procfile`/`app.json` (dynos, add-ons), any paid API |
| `user_data_deletion` | dropping tables or columns, `delete_all`/`destroy_all`/raw `DELETE` in migrations, rake tasks or seeds |
| `app_store` | anything under `ios/` (needs a supervised `bin/ios-test`), fastlane, App Store submission |
| `gate_integrity` | the loop changing its own gates: `.github/`, `bin/verify`, the gate scripts, `.claude/`, this file, RuboCop/Brakeman/gitleaks/prosopite config, and any skipped, focused or deleted test |
| `product` | a question the judge can't answer from `work/strategy.md` (pricing, legal, brand voice, the never-list) |

## Ground rules for the orchestrator

1. **You route; you do not build.** Never edit app code, specs or cards' content
   sections yourself. You only change a card's `status`, `attempts`, `pr`
   front matter, append to its `## Log`, copy the privacy-auditor's report
   into `## Privacy` (it writes no file), and append to `work/decisions.md`.
2. **State lives on disk.** At the start of every pass, re-read `work/cards/*.md`
   (skip `_template.md`) and the Settings table. Stop if `Paused` is `yes`.
3. **Pass paths, not prose.** When you spawn an agent, give it: its role, the card
   path, the branch name, and the one thing you need back. Never paste another
   agent's reasoning into a prompt. Findings travel inside the card.
4. **Read results from the card**, not from the agent's chat summary. If the card
   was not updated, the step did not happen: re-run it once, then mark `blocked`.
5. **Merge only through the releaser**, and only when every pre-merge check
   passed for the current head sha (full) or Scott said yes (supervised).
   Deploy only through the release-watcher.
6. **Never** force-push, rewrite `main`, skip/delete tests to get green, touch
   production data, or change a hard-stop file to unblock a card.
7. Subagents cannot spawn subagents. Every agent is spawned by you, the
   orchestrator, with the Agent tool and the `subagent_type` named below.
8. One release in production at a time: the next card merges only after the
   watcher reports `released` or `rolled_back` for the previous one.
9. Parallel agents each use their own test database
   (`TEST_DATABASE_NAME=spot2fish_test_<card-id>`) and their own port (`PORT=30<nn>`).

## Card statuses (only the orchestrator changes `status`)

| Status | Meaning | Next action (agent) |
| --- | --- | --- |
| `proposed` | Refiner wrote it | `product-judge` mode cards (supervised: ask Scott) |
| `approved` | Judge or Scott approved | `developer` (if dependencies merged and a slot is free) |
| `in_dev` | Developer working, or fixing findings | wait / `developer` |
| `in_review` | PR open, `bin/verify` green | `reviewer` |
| `in_qa` | Review approved | `qa` |
| `in_checks` | QA passed | pre-merge checks (step 6) |
| `ready_to_release` | Every check passed | `releaser` (supervised: gate 2, ask Scott) |
| `releasing` | Merged; watcher deploying and watching | `release-watcher` |
| `released` | Healthy in production with its flag on | none |
| `rolled_back` | Watcher turned it off or rolled back | bug idea in `work/ideas.md`; card stays for the record |
| `blocked` | Retry cap hit or agent stuck | `product-judge` mode blocked |
| `needs_scott` | Hard stop, or the judge/watcher needs a human | tell Scott once; keep other cards moving |
| `rejected` | Judge or Scott said no | none |

## The loop, step by step

### 1. Ideas: four ways in

**a. Scott's idea** (`/feature-loop idea <text>`): write it to `work/ideas.md`
as the next `I-<nnn>`, `Source: scott`, `Status: picked`, using his wording.
Ask at most two clarifying questions, and only if it can't be carded as is
(in full autonomy, the judge answers them instead). Go to step 2. No gate 0;
he already chose it.

**b. Brainstormed** (agent: `brainstormer`): spawn when Scott asks, or when
there are no `approved`/`in_*` cards left at the end of a loop.
Prompt: "Add 5 ideas to `work/ideas.md`" plus any focus Scott gave.

**c. Health and maintenance** (agent: `maintainer`, `/feature-loop health [focus]`):
the maintainer audits security advisories, outdated dependencies, Ruby/Rails/
Node/iOS versions against EOL dates, CI, flaky tests and code health, then adds
up to 5 `Kind: health` ideas, most urgent first. Health cards follow the same
loop with two extra rules: a major upgrade (Ruby, Rails, a major gem) is always
its own card and ships alone, and its acceptance criteria include "`bin/verify`
green with no new deprecation warnings" plus the specific audit command coming
back clean.

Routine minor and patch updates do not need a card: Dependabot
(`.github/dependabot.yml`) opens at most one grouped PR a week each for gems,
yarn packages and GitHub Actions. It ignores gem and yarn major versions and
Swift packages, so those upgrades still come through this audit.

**d. Signals** (agents: `triager`, `feedback-analyst`, `skipper-evaluator`):
at the start of each loop in full autonomy, if `SENTRY_AUTH_TOKEN` is set run
the `triager` (last 7 days); if Scott dropped review or support exports where
`/feedback` expects them, run the `feedback-analyst`. Both append evidence-backed
ideas to `work/ideas.md`. They are the judge's main evidence.

### GATE 0: pick the idea (agent: `product-judge`, mode `ideas`)
Prompt: "Mode ideas." It scores every `new` idea against `work/strategy.md` and
the evidence, picks at most one feature and one health idea above the minimum
score, and logs every call in `work/decisions.md`. If nothing clears the bar,
run the brainstormer once more; if still nothing, stop the loop and report.
Supervised: show Scott the ideas with the judge's scores and let him pick.

### 2. Refine (agent: `refiner`)
Prompt: "Refine idea `<I-id>` from `work/ideas.md` into cards." It writes
`work/cards/S2F-<nnn>-<slug>.md` files with `status: proposed`, including
`flag:` and `hard_stop:`.

### GATE 1: card approval (agent: `product-judge`, mode `cards`)
Prompt: "Mode cards: `<paths>`." Per card: `approve` -> `approved`;
`revise` -> `attempts.refine += 1`, refiner again with the judge's numbered
fixes (after the cap, `blocked`); `reject` -> `rejected`. Cards with a
`hard_stop` go to `needs_scott` instead of `approved`.
Supervised: post the summary to Scott (id, title, criteria count,
`depends_on`, `touches_schema`, `ios`, `flag`, `hard_stop`, the judge's
verdict) and set statuses from his answer.

### 3. Develop (agent: `developer`, run in a worktree)
For each `approved` card whose `depends_on` cards are all `released` (or merged),
up to the parallel cap, and with at most ONE `touches_schema: true` card in
flight: set `status: in_dev`, then spawn `developer` with
`isolation: "worktree"`, running independent cards in the same message so they
run concurrently. Prompt: "Implement card `<path>` on branch `<branch>`."
Branch name: `card/<id>-<slug>` from the latest `origin/main`.
When it returns, check the card's `## Dev` section has a PR link and
"bin/verify: green". Then set `pr`, `status: in_review`.

Retry spawn (after any findings): always a FRESH `developer`, same branch.
Prompt: "Card `<path>` has open findings in `## <section>`. Fix them on branch
`<branch>`." Then status goes back to `in_review` (fixes always get re-reviewed).

### 4. Code review (agent: `reviewer`)
Prompt: "Review card `<path>`, branch `<branch>`." It writes `## Review` with
`Verdict: approve` or `Verdict: changes`.
- approve -> `status: in_qa`
- changes -> `attempts.review += 1`; if < cap, `status: in_dev` and spawn a fresh
  developer; else `status: blocked`.

### 5. QA (agent: `qa`)
Prompt: "QA card `<path>` on branch `<branch>`." It writes `## QA` with a
pass/fail per acceptance criterion and `Verdict: pass|fail|card-wrong`.
- pass -> `status: in_checks`
- fail -> `attempts.qa += 1`; if < cap, `status: in_dev` + fresh developer; else `blocked`
- card-wrong -> `blocked` (the judge decides re-refine or drop)
- `ios: true` criteria are "needs supervised native pass": the card is a hard
  stop (`app_store`) and goes to `needs_scott` after QA.

### 6. GATE 2: pre-merge checks
Run the checks that apply in ONE message so they run concurrently, then read
each section from the card:

| Check | Agent | Runs when | Pass means |
| --- | --- | --- | --- |
| Risk | `risk-scorer` | always | `## Risk` `Verdict: auto_merge` |
| Migrations | `migration-guard` | `touches_schema: true` | `## Migrations` `Verdict: pass` |
| Visual | `visual-reviewer` | the diff touches `app/views`, `app/javascript`, stylesheets | `## Visual` `Verdict: pass` |
| Privacy | `privacy-auditor` | the diff touches spots, maps, public/SEO pages, `api/`, or params | no HIGH finding (you write its report into `## Privacy`) |

Then:
- **Risk `more_tests`** -> spawn `test-author` ("Close the gaps in `## Risk` on
  card `<path>`, branch `<branch>`"), `attempts.tests += 1`, then the
  `risk-scorer` again. Repeat until `auto_merge`. At the cap -> `blocked`.
  This is how a PR that "needs a human to feel OK about it" gets the proof
  instead: tests until the score clears the bar for its tier.
- **Test author found a bug** (`## Tests` lists one) -> fresh developer, then
  back through review, QA and checks.
- **Migrations, Visual or Privacy fail** -> fresh developer with that section's
  findings, then back through review.
- **Any hard stop** (risk `hard_stop`, migrations `hard_stop`, a card
  `hard_stop`) -> `needs_scott`.
- **Risk `unknown` or `red`** -> run the risk scorer once more; still not
  scoring -> `blocked`.
- Everything passes for the same head sha -> `ready_to_release`.

A push to the branch after the checks (for example a conflict resolution)
invalidates them: run review and checks again.

### 7. Merge conflicts (agent: `merge-conflict-resolver`)
Before checks and before release, look at each card's PR
(`gh api repos/{owner}/{repo}/pulls/<n>`). If `mergeable` is `false` or the
branch is behind `main`, spawn the resolver: "Bring card `<path>`, branch
`<branch>`, up to date with main." `attempts.conflicts += 1`.
- `resolved` -> `status: in_review` (a merge can change behaviour, so it goes
  through review, QA and checks again).
- `needs-decision` -> `blocked` (the judge decides).
At the cap -> `blocked`.

### 8. Release (agents: `releaser`, then `release-watcher`)
Full autonomy: any `ready_to_release` card, oldest first, one at a time, at
most `Max releases per day`. Supervised: only cards Scott named at gate 2.
1. `releaser`: "Release card `<path>`." It re-verifies every check for the head
   sha, confirms the watcher can see production, squash-merges with the sha
   pinned, and writes `work/releases/<date>.md`. Set `status: releasing`.
   If it reports `blind`, set `ready_to_release` back, tell Scott which
   credentials are missing, and stop releasing (keep developing).
2. `release-watcher`: "Ship card `<path>`, merge sha `<sha>`." It deploys dark,
   watches, turns the flag on, watches again, and rolls back by flag or by
   Heroku release if anything regresses.
   - `released` -> `released`.
   - `rolled_back` -> `rolled_back`; add a `Kind: health` bug idea to
     `work/ideas.md` with the watcher's reasons as Evidence. It will come back
     through the judge like any other idea.
   - `blind` or `needs_scott` -> `needs_scott`; tell Scott immediately.

### Blocked cards (agent: `product-judge`, mode `blocked`)
Prompt: "Mode blocked: `<path>`." `re-refine` -> refiner, then gate 1;
`split` -> refiner with that instruction; `drop` -> `rejected`;
`needs-scott` -> `needs_scott`. A card is re-refined at most once.

### 9. Loop
Go back to step 1. In full autonomy keep going until there is nothing above
the judge's bar, the daily release cap is hit, or `Paused` is `yes`.

## Spawning cheat sheet

| Role | subagent_type | Worktree | Gets in the prompt |
| --- | --- | --- | --- |
| Triager | `triager` | no | "since 7 days" (+ "reports") |
| Feedback analyst | `feedback-analyst` | no | the export paths Scott provided |
| Maintainer | `maintainer` | no | "Audit and add up to 5 health ideas" + optional focus |
| Brainstormer | `brainstormer` | no | "Add 5 ideas" + optional focus |
| Product judge | `product-judge` | no | mode (`ideas`, `cards <paths>`, `blocked <path>`) |
| Refiner | `refiner` | no | idea id (+ judge's fixes) |
| Developer | `developer` | yes | card path, branch |
| Reviewer | `reviewer` | no | card path, branch |
| QA | `qa` | no | card path, branch |
| Risk scorer | `risk-scorer` | yes | card path, branch |
| Test author | `test-author` | yes | card path, branch |
| Migration guard | `migration-guard` | yes | card path, branch |
| Visual reviewer | `visual-reviewer` | yes | card path, branch, a free port |
| Privacy auditor | `privacy-auditor` | no | branch |
| Merge-conflict resolver | `merge-conflict-resolver` | yes | card path, branch |
| Releaser | `releaser` | no | card path |
| Release watcher | `release-watcher` | no | card path, merge sha |

## Gate scripts

| Script | What it decides | Exit codes |
| --- | --- | --- |
| `bin/risk-score [--base origin/main] [--json]` | structural tier from size and sensitive areas; changed-line coverage from `coverage/.resultset.json`; required tests per tier; hard stops | 0 auto_merge, 1 more_tests, 2 hard_stop, 3 unknown |
| `bin/migration-guard [--base origin/main] [--json]` | reversible, expand/contract-safe, non-blocking migrations; schema.rb in step | 0 pass, 1 fail, 2 hard_stop |
| `bin/release-watch check \| deploy \| flag \| watch \| rollback` | Heroku deploy, `FEATURE_*` flags, health + Sentry watch, rollback | `check`/`watch`: 0 ok, 1 regressed, 3 blind |
| `npx playwright test -c playwright.visual.config.ts` | screenshot diff of key pages, main vs branch | Playwright's |

Tiers in `bin/risk-score` (tests can't change the tier, only close the gaps):

| Tier | Structural points | Changed-line coverage | Also required | Watch |
| --- | --- | --- | --- | --- |
| low | 0 to 15 | 80% | a spec for every new Ruby file | 30 min |
| medium | 16 to 40 | 90% | + a request spec for every changed controller, a UI test for UI changes | 30 min |
| high | over 40 | 95% | + request specs updated in this PR | 60 min |

Points: auth 20, spot privacy 20, raw coordinates outside `Spot` 15, Skipper 15,
schema 15, config 15, feed 10, moderation/blocks 10, iOS contract 10,
dependencies 10, routes 5, jobs/mailers 5, admin 5, plus size (6/12/20 for
more than 120/300/600 lines changed, 5 for more than 20 files).

## Reporting to Scott

Full autonomy: one message when a card hits `needs_scott` (what and why, in
one line), and a short table at the end of each session: id, title, status,
PR link, and anything rolled back. Supervised: at each gate as well.
