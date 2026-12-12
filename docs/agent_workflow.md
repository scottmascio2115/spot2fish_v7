# Agent feature workflow (orchestrator playbook)

This is the operating manual for the multi-agent feature loop. The session that
runs `/feature-loop` is the **orchestrator** and follows this file exactly.
Design rationale: the "Spot2fish multi-agent feature workflow: architecture" doc.

```
ideas (scott | brainstormer | maintainer | triager | feedback-analyst | daily Sentry intake)
  -> [GATE 0: product-judge picks]  -> refine into cards
  -> [GATE 1: product-judge approves cards]
  -> develop (parallel) -> code review -> QA
  -> [GATE 2: pre-merge checks]
       risk-scorer  --more_tests-->  test-author  --> risk-scorer (until auto_merge)
       migration-guard (schema cards) · visual-reviewer (UI cards) · privacy-auditor (spot/public cards)
  -> releaser merges ONE card -> deploy (per Settings) -> post-deploy gate
     (fails -> roll back and stop)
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
/feature-loop sentry                          # daily: fix new Sentry issues, resolve shipped ones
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
| Deploy method | TBD. Heroku GitHub auto-deploy of `main` is unconfirmed: if it is on, every merge deploys and the releaser runs the post-deploy gate after it; if it is off, the releaser merges, Scott deploys, and the gate runs once he has |
| Post-deploy gate | `gh workflow run smoke.yml --ref main -f expected_revision=<merge sha>` (`.github/workflows/smoke.yml`): `bin/post-deploy-check`, then the Playwright smoke. A successful run is the only definition of a healthy release; anything else means roll back (`heroku rollback`, run by whoever holds deploy authority) and stop releasing |
| Production app | integration-spot2fish |
| Max Sentry issues taken in per day | 5 (`bin/sentry-sync intake --limit`); the rest wait for the next day, most frequent first |
| Sentry soak before resolving | 12 hours after the post-deploy gate passed (`bin/sentry-sync resolve --soak-hours`) |
| Kill switch for a shipped feature | `heroku config:set FEATURE_<NAME>=off -a integration-spot2fish` (every user-visible card ships behind `FeatureFlag`) |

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
   Never deploy, change Heroku config or roll back yourself.
6. **Never** force-push, rewrite `main`, skip/delete tests to get green, touch
   production data, or change a hard-stop file to unblock a card. Only
   `bin/sentry-sync` writes to Sentry (claim notes and resolving); no agent
   resolves, ignores, assigns or comments on a Sentry issue.
7. Subagents cannot spawn subagents. Every agent is spawned by you, the
   orchestrator, with the Agent tool and the `subagent_type` named below.
8. One release at a time: the next card merges only after the previous one's
   post-deploy gate passed (or, with no auto-deploy, after the releaser
   reported it merged). A failed gate means roll back and stop: no further
   release until the rollback is confirmed and the gate is green again.
9. Parallel agents each get their own test database automatically: in a git
   worktree `config/database.yml` names it `spot2fish_test_<worktree folder>`
   (`TEST_DATABASE_NAME` still overrides). Each also uses its own port (`PORT=30<nn>`).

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
| `released` | Merged (and, with auto-deploy, post-deploy gate passed) | none |
| `blocked` | Retry cap hit or agent stuck | `product-judge` mode blocked |
| `needs_scott` | Hard stop, failed post-deploy gate after release, or the judge needs a human | tell Scott once; keep other cards moving |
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

**e. Sentry, daily** (`/feature-loop sentry`; the daily scheduled session runs
it). Needs `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT` (and `SENTRY_URL`
if the org is not on `https://sentry.io`) and the Sentry host allowed by the
session's network policy. If they are missing, say so once and run the plain
loop instead. Every Sentry write goes through `bin/sentry-sync`:

1. **Resolve what shipped:** `bin/sentry-sync resolve --soak-hours <setting>`.
   Log every `resolved` and `still_firing` line in `work/decisions.md`.
2. **Take in new issues:** `bin/sentry-sync intake --limit <setting> >
   work/triage/<date>-sentry.json`. No issues: skip to step 6.
3. **Triage** (agent: `triager`): "batch `work/triage/<date>-sentry.json`".
   P1/P2 groups become `Kind: health` ideas with a `- Sentry:` line.
4. **Claim, straight away:** `bin/sentry-sync record --batch
   work/triage/<date>-sentry.json --skip-reason "triaged as noise or P3, see
   work/triage/<date>.md"`. Issues on an idea's `- Sentry:` line get a
   `claimed I-NNN` note; the rest get `skipped`. Claiming before any work
   starts is what stops the next run (or a parallel one) taking them again.
5. **Fix:** set each new idea `Status: picked` (Scott asked for these fixes,
   so there is no gate 0) and go to step 2 for it. Gate 1 and everything after
   are unchanged: the judge approves the cards, hard stops go to Scott, the
   releaser ships one card at a time. The refiner puts the ids in the card's
   `sentry_issues:`, the developer repeats them as `Sentry-Issue: <id>` lines
   in the PR body.
6. Carry on with the plain loop (`resume`) for every other card.

Where the state lives, so an ephemeral session loses nothing: notes on the
Sentry issue (`spot2fish-agent: claimed I-012`, `skipped ...`, `resolved by PR
#n ...`, `reopened: ...`; notes people write are ignored) and the
`Sentry-Issue:` lines in pull request bodies. `work/ideas.md` and the cards
are read too, so an issue an idea or card already names is never taken twice.

| Intake hands an issue back when | `reason` |
| --- | --- |
| no note, no PR, no idea or card names it | `new` |
| we resolved it and Sentry saw it again (Sentry reopens it as a regression) | `regressed` |
| `resolve` found it still firing after the fix went live | `reopened` |
| claimed more than 14 days ago and no PR names it (card dropped or stuck) | `stale_claim` |

An issue is resolved only when all of these hold, checked by `resolve`:
every PR naming it is merged (an open one means wait); a successful
post-deploy gate (`smoke.yml` dispatched with `expected_revision`, titled
`Post-deploy gate <sha>`) started after the merge for a revision that contains
the merge commit; the soak time has passed since that gate finished; and
Sentry's `lastSeen` for the issue is before that gate finished. If Sentry saw it
after the fix went live, it is never resolved: `resolve` notes `reopened` once
and the next intake hands it back to triage. A deploy that is not followed by a
dispatched gate (for example a manual deploy nobody gated) resolves nothing.

Token: an internal integration (Sentry: Settings, Developer Settings, Custom
Integrations, New Internal Integration) with **Issue & Event: Read & Write**
and **Project: Read**, or a personal token with the scopes `event:read`,
`event:write`, `project:read` and `org:read`. Organization tokens cannot
change issues. Reads need `event:read`; claim notes and resolving need
`event:write`.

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

**CI: one signal.** On GitHub the only check to read is `CI gate`
(`docs/ci.md`). It is green only when every workflow that applies to the
change ran and succeeded; it is red when one failed, was cancelled, skipped
all its jobs or never started. The risk scorer and the releaser both require
it to be `success` for the head sha. Never count the individual checks
instead (a path-filtered workflow that did not run shows no red check), and
never re-run a failed test hoping for green. `CI gate` adds to the checks in
the table above and to the hard stops; it replaces none of them.

### 7. Merge conflicts (agent: `merge-conflict-resolver`)
Before checks and before release, look at each card's PR
(`gh api repos/{owner}/{repo}/pulls/<n>`). If `mergeable` is `false` or the
branch is behind `main`, spawn the resolver: "Bring card `<path>`, branch
`<branch>`, up to date with main." `attempts.conflicts += 1`.
- `resolved` -> `status: in_review` (a merge can change behaviour, so it goes
  through review, QA and checks again).
- `needs-decision` -> `blocked` (the judge decides).
At the cap -> `blocked`.

### 8. Release (agent: `releaser`)
Full autonomy: any `ready_to_release` card, oldest first, one at a time, at
most `Max releases per day`. Supervised: only cards Scott named at gate 2.
Prompt: "Release card `<path>`." It re-verifies every check for the head sha,
squash-merges with the sha pinned and writes `work/releases/<date>.md`. The
release step is then always the same: **deploy, run the post-deploy gate, and
on failure roll back and stop.**
- Deploy: per the Settings table (the merge itself, if `main` auto-deploys).
- Gate: the releaser triggers the "Post-deploy gate" from Settings with the
  merge commit as `expected_revision`. The workflow waits for that commit to
  start answering, runs `bin/post-deploy-check` (health, deployed revision,
  HTTPS redirect, security headers, public pages and assets, cache headers,
  robots, sitemap) and then the Playwright smoke (sign-in, signed-in pages,
  sign-out, sign-up). Its conclusion is
  the verdict; nobody looks at the site to decide.
- merged and gate passed (or no auto-deploy) -> `released`.
- gate failed (or could not run) -> roll back and stop: `needs_scott`; tell
  Scott immediately with `ROLLBACK NEEDED`, the run link, the commit to roll
  back to and the card's flag (the kill switch in Settings is the fastest first
  move for a flagged feature; `heroku rollback` restores the previous release),
  and add a `Kind: health` bug idea to `work/ideas.md`. The rollback itself is
  never run by an agent (rule 5). Release nothing further until the rollback is
  confirmed and a gate run against the previous release's commit is green;
  keep developing.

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

## Gate scripts

| Script | What it decides | Exit codes |
| --- | --- | --- |
| `bin/risk-score [--base origin/main] [--json]` | structural tier from size and sensitive areas; changed-line coverage from `coverage/.resultset.json`; required tests per tier; hard stops | 0 auto_merge, 1 more_tests, 2 hard_stop, 3 unknown |
| `bin/sentry-sync intake\|record\|resolve` | which Sentry issues need triage; claims them for ideas; resolves them once the fix is merged, gated, soaked and quiet (step 1e) | 0 ok, 1 usage or missing env, 2 Sentry or GitHub API error |
| `bin/migration-guard [--base origin/main] [--json]` | reversible, expand/contract-safe, non-blocking migrations; schema.rb in step | 0 pass, 1 fail, 2 hard_stop |
| `npx playwright test -c playwright.visual.config.ts` | screenshot diff of key pages, main vs branch | Playwright's |
| `bin/changed-lines-coverage [--only ruby\|js] [--base origin/main]` | CI check: every executable line, branch arm and method a PR adds or edits in `app/`, `lib/`, `app/javascript/` is run by the suite (100%) | 0 pass, 1 uncovered, 2 no data |
| `bin/tests-accompany-code [--base origin/main]` | CI check: a behaviour change in `app/` or `lib/` comes with a test change | 0 pass, 1 fail, 2 error |
| `bin/mutation-test [--subject FILE]` | CI check: every small fault injected into the critical files (`config/mutation.yml`) makes a spec fail | 0 pass, 1 survivor, 2 error |

The last three run on GitHub for every pull request (mutation testing: when a
critical file, its specs or the runner change, and nightly). They are checks,
not advice: a red one blocks the merge like a failing spec. The only honest
way through is to write the test. Coverage skips (`# :nocov:`), entries in the
`equivalent` list and touching an unrelated spec are visible in the job
summary and are a `changes` verdict in review unless the reason holds up.
Details and how to reproduce: `.claude/skills/test/SKILL.md`, "Gates on the
change itself".

Tiers in `bin/risk-score` (tests can't change the tier, only close the gaps):

| Tier | Structural points | Changed-line coverage | Also required |
| --- | --- | --- | --- |
| low | 0 to 15 | 80% | a spec for every new Ruby file |
| medium | 16 to 40 | 90% | + a request spec for every changed controller, a UI test for UI changes |
| high | over 40 | 95% | + request specs updated in this PR |

Points: auth 20, spot privacy 20, raw coordinates outside `Spot` 15, Skipper 15,
schema 15, config 15, feed 10, moderation/blocks 10, iOS contract 10,
dependencies 10, routes 5, jobs/mailers 5, admin 5, plus size (6/12/20 for
more than 120/300/600 lines changed, 5 for more than 20 files).

## Reporting to Scott

Full autonomy: one message when a card hits `needs_scott` (what and why, in
one line), and a short table at the end of each session: id, title, status,
PR link, and any failed post-deploy gate run. Supervised: at each gate as well.
