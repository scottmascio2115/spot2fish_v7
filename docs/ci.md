# CI

CI is the only reviewer of a merge in this repository, so this page says what
each workflow proves, when it runs, and how to read a red result.

**The one signal to merge on is the check named `CI gate`.** Green means every
workflow that applies to the change ran and succeeded. Anything else (red,
still running, absent) means do not merge. Do not read the individual checks
to decide: several workflows are path-filtered, so "no red check" can mean
"the workflow that would have failed never started".

## `CI gate`

Workflow `.github/workflows/ci-gate.yml`, logic `script/ci/gate.rb`, specs
`spec/ci/gate_spec.rb`.

It runs on every pull request event the other workflows run on (`opened`,
`synchronize`, `reopened`, `ready_for_review`) and on every push to `main`,
with no path filter, so the check always exists. It only reads: its token has
`contents`, `actions`, `checks` and `pull-requests` set to `read`, and it uses
neither `workflow_run` nor `pull_request_target`, so a pull request from a
fork gets the same gate.

What it does:

1. Reads every file in `.github/workflows/` from the commit under test and the
   list of files the change touches (the pull request's files, or the compare
   of a push), and works out which workflows GitHub must start: the ones whose
   event, branch filter and `paths` / `paths-ignore` filter select the change.
2. Polls the workflow runs and check runs of the head commit once a minute
   until it has a verdict.
3. Writes a table of every workflow and its result to the job summary and log.

| Row state | Meaning |
| --- | --- |
| `pass` | The workflow's run for this commit and event concluded `success`. |
| `FAIL` | The run failed, was cancelled, timed out, started but skipped every job, or is **missing**: it should have started and no run exists 10 minutes in. A failed check from an app other than GitHub Actions is also a `FAIL`. |
| `wait` | Not finished when the gate stopped (only shown when the gate timed out). |
| `n/a` | The workflow does not run for this event, or its path or branch filter excludes the change. Not waited for and not counted as a pass. |

The verdict:

- **Red** as soon as one row is `FAIL`; it does not wait for the rest.
- **Red** if rows are still unfinished after 110 minutes (the job's own limit
  is 120). An unfinished check is never a pass.
- **Red** if nothing passed at all. It also never concludes in its first 90
  seconds, so runs that have not been created yet cannot be missed.
- **Green** otherwise: every expected workflow has a successful run and no row
  failed.

It cannot wait on itself (its own workflow file is excluded from the rows) and
it cannot wait forever for a path-filtered workflow (those are `n/a`, decided
from the workflow file, before any run exists). An API error is retried and is
never a verdict; if the API stays down the deadline fails the gate.

Things to know:

- **The gate does not re-evaluate by itself.** After re-running a failed
  workflow, re-run the gate (`gh run rerun <gate run id>`), or push.
- **Drafts.** No workflow runs its jobs on a draft pull request, the gate
  included. Marking the pull request ready starts everything.
- **A pull request that conflicts with `main`** gets no pull request runs from
  GitHub at all, so it has no gate either. Resolve the conflict.
- **More than 300 changed files.** GitHub evaluates path filters against the
  first 300 files of a diff only. On such a change the gate can expect a
  workflow GitHub did not start and go red with `MISSING`. That is the safe
  direction; split the change or run the workflow by hand.
- **By hand:** Actions, CI gate, Run workflow, with a pull request number,
  evaluates that pull request with the gate as it is on the chosen branch. Run
  from `main`, it is a verdict the pull request cannot have edited. Its result
  shows on the run page, not on the pull request.
- **A pull request that edits the gate** (`.github/`, `script/ci/`, `bin/ci-*`)
  is judged by its own edited copy. `bin/risk-score` makes such a change a
  `gate_integrity` hard stop for that reason, and `Workflow lint` runs on it.

How it was proved to fail when it should: see "Proof" at the end of this page.

## The workflows

Times are typical wall-clock times of a successful run; the limit is the
job's `timeout-minutes`.

| Workflow (file) | Checks | Runs on | Typical / limit | Proves | Red means |
| --- | --- | --- | --- | --- | --- |
| CI (`ci.yml`) | RuboCop; Brakeman + bundle-audit; Production boot; Vitest; RSpec (system), RSpec (non-system), RSpec; Playwright e2e | PR and push to main, except changes only under `**/*.md`, `docs/`, `.claude/`, `work/`; on main only when not already green on its PR (below) | 5 to 11 min / 20 | Style, static security scan and gem advisories, the app eager-loads in production mode, JS unit tests, the Ruby suite with the merged coverage floor, the browser journeys against a booted app | A test, lint or scan failed, or coverage fell under the floor. Read the failed job. |
| Secret scan (`secrets.yml`) | gitleaks | every PR and push to main; by hand | under 2 min / 10 | No secret in the commits of the change | A credential-shaped string was committed. Rotate it, then remove it; never allowlist a real one. |
| Runtime smoke (`runtime-smoke.yml`) | Runtime smoke (production boot behind Puma); Redis integration specs (real Redis) | as CI | 1 to 5 min / 20 | The production configuration serves real HTTP behind Puma; cache, throttling and locks work against a real Redis | The app does not boot or answer as deployed, or a Redis-backed feature is broken. |
| Queue in Puma (`queue-in-puma.yml`) | Jobs run inside Puma (single mode / cluster mode / supervisor off must fail) | as CI | 1 to 4 min / 15 | Background jobs run inside the web process, in both Puma modes, and the check itself fails when the supervisor is off | Jobs would not run in production. |
| Storage (`storage-azurite.yml`) | Storage specs (Azurite); Storage production mode (Azurite) | as CI | 1 to 4 min / 20 | Active Storage against an Azure Blob emulator, in test and production mode | Uploads, variants or blob URLs are broken on the production storage service. |
| Heroku build (`heroku-build.yml`) | Heroku buildpacks build, release and web | as CI | 2 to 6 min / 25 | The slug builds with the platform's buildpacks, the release command runs, the built image serves | The next deploy would fail to build or boot. |
| Post-deploy gate test (`post-deploy-check.yml`) | Post-deploy gate (healthy and broken releases) | PR and push to main touching the gate and monitor scripts, `script/runtime_smoke/`, the readiness, revision and smoke-signup controllers, `lib/smoke_gate.rb`, `lib/structured_log.rb`, `config/`, `Gemfile*`, `Procfile`, `.ruby-version`, the workflow | 1 to 3 min / 20 | `bin/post-deploy-check` passes a healthy release and fails each deliberately broken one | The post-deploy gate can no longer be trusted, or a header, redirect or asset it checks is gone. |
| Rollback safety (`rollback-safety.yml`) | Old release on the new schema | PR and push to main touching `db/`, `config/`, `Gemfile*`, `Procfile`, `.ruby-version`, its scripts or the workflow | 1 to 3 min / 30 | The release production runs (`db/rollback_safety.yml`) works on this commit's schema | This change could not be rolled back after deploy. Do not merge. |
| Upgrade path (`upgrade-path.yml`) | Deployed schema migrates to this commit | PR and push to main touching `db/`, `config/`, `lib/`, `Gemfile*`, `Procfile`, its own scripts | 1 to 7 min / 20 | The deployed schema, with dirty data, migrates to this commit through the release command | The deploy's migration step would fail or damage data. |
| iOS (`ios.yml`) | Swift unit tests | PR and push to main touching `ios/`, `bin/ios-test`, the workflow; by hand | about 9 min / 30 | The iOS shell compiles and its unit tests pass | The native app is broken. |
| iOS UI (`ios-ui.yml`) | XCUITest (app + dev server) | PR and push to main touching `ios/`, `app/javascript/`, layouts, the lockfiles and a few controllers (see the file); by hand | 16 to 21 min / 60 | The app in a simulator against a live dev server: tabs, bridge components, login | A web change broke the native shell, or the reverse. |
| Lint (`lint.yml`) | ERB lint + migration guard + test hygiene (and the agent contracts); ESLint + tsc | every PR and push to main | about 1 min each / 10 | The rules in `docs/engineering_principles.md` that RuboCop cannot check: view safety and house view rules, JavaScript lint, types in the Playwright suite, safe migrations; and no test focused, skipped, slept through or retried without a written reason (`bin/test-hygiene`, `docs/test_reliability.md`); the agent prompts, the playbook and the gate scripts agree (`docs/agent_specs.md`), here because CI skips prompt-only changes | A principle is broken. The message names the rule; `bin/lint` reproduces it locally. A migration that deletes data is red on purpose: that decision is the owner's. |
| PR gates (`pr-gates.yml`) | Tests accompany code; Changed JS lines are tested | every PR (not on push: both read a pull request's diff) | under 1 min / 5 and 10 | A behaviour change in `app/` or `lib/` comes with a test change; every JS line, and branch arm, the PR adds or edits in `app/javascript/` is run by Vitest. The Ruby half of the changed-lines check is the last step of the `RSpec` check in CI | The diff has code no test accompanies or runs. Write the test (`.claude/skills/test/SKILL.md`, "Gates on the change itself"). |
| Load test (`load-test.yml`) | Load test (5,000 anglers, slow Azure) | nightly; PR touching the load test, `config/puma.rb`, `config/database.yml`, Skipper, the feed, Discover or the Anglers directory; by hand | 5 to 8 min / 20 | One production-mode process with 5,000 anglers and 10,000 spots answers 95 of 100 pages within 500 ms at 10 pages a second, inside 512 MB, also while Azure hangs or answers 429 (`script/load_test/goals.yml`). Runs only against the server it starts on the runner. | A page got slower as tables grow, or a slow dependency holds up the whole app. The log lists every page's median and p95; run `ruby script/load_test.rb evening` to reproduce. |
| Mutation testing (`mutation.yml`) | Mutants of the critical files are killed (1/4 to 4/4) | PR touching a file in `config/mutation.yml`, the runner or `Gemfile.lock` (not specs: nearly every PR touches `spec/`, and the nightly run catches a spec change that lets a mutant live); nightly; by hand | 4 to 6 min each / 20 | Every small fault injected into the privacy, ownership, blocking and Skipper-cap code makes a named spec fail | A surviving mutant: a bug of that shape would pass CI. Write the spec that kills it. |
| Workflow lint (`workflow-lint.yml`) | actionlint + zizmor + workflow policy | PR and push to main touching `.github/`, `bin/ci-*`, `script/ci/` | under 1 min / 10 | The workflows are valid, their shell passes shellcheck, the security audit is clean, the house rules below hold | A workflow change is invalid or weakens CI. Fix it, or silence the one finding inline with the reason. |
| CI gate (`ci-gate.yml`) | CI gate | every PR and push to main; by hand for a PR number | as long as the slowest workflow / 120 | Everything above that applies succeeded | See the table in its job summary. |
| Requeue unacquired macOS jobs (`requeue-unacquired.yml`) | (none on the pull request) | when an iOS or iOS UI run completes as a failure on its first attempt | seconds / 5 | Nothing. It re-runs, once, a run whose jobs no runner ever picked up | It could not re-run; re-run the iOS workflow by hand. |
| Production smoke tests (`smoke.yml`) | Post-deploy gate | by itself when Heroku reports a release of `main` live (GitHub `deployment_status`), by hand after a deploy that made no GitHub deployment (`docs/deploy_runbook.md`), and daily | 3 to 10 min / 60 | The release that is live is healthy | Roll back (`docs/deploy_runbook.md`). Not part of `CI gate`: it tests production, not a commit. |

"As CI" means the same triggers and the same `paths-ignore` list, and the
same skip on main (below). A change that touches only documentation therefore
runs Secret scan, Lint and the gate, and the gate lists the rest as `n/a`.

## No second run on main

CI, Heroku build, Runtime smoke, Queue in Puma, Storage, Post-deploy gate
test, Rollback safety and Upgrade path each start with a small job, `Already
passed on its pull request?` (`script/ci/tested_on_pr.rb`, specs
`spec/ci/tested_on_pr_spec.rb`). On a pull request it is skipped and every
job runs. On a push to `main` it lets the rest of the workflow skip only when
all of these hold, and otherwise the workflow runs in full:

- the pushed commit is the merge of a merged pull request into `main`;
- its tree is identical to the pull request head's tree, and that head
  contained the commit `main` was at before the merge (so the merge ref the
  pull request run tested had the same tree);
- the push changes no `Gemfile`, `Gemfile.lock`, `package.json`, `yarn.lock`,
  `.ruby-version`, `.node-version` or `.tool-versions` (a full run on `main`
  is what saves the caches pull requests restore);
- this workflow's newest `pull_request` run for that head succeeded.

So the run on `main` still exists and still succeeds (one green job, the rest
skipped), the gate counts it as passed, and Heroku's "wait for CI" releases
the deploy minutes sooner. Any API error or missing data is a full run, never
a red check. A merge of a branch that was behind `main` runs everything.

Lint, Secret scan, Workflow lint and the gate itself always run on `main`.

## Transient failures

- **Package mirrors.** `bin/ci-retry` runs a command up to three times with a
  doubling delay. It wraps the network installs only (apt, Homebrew, the
  Playwright browser and its libraries). The tool downloads (gitleaks, pack,
  actionlint, zizmor) use curl's bounded retry and are checksum-verified.
  Never wrap a test, a build or a migration in it.
- **No macOS runner.** GitHub sometimes fails a macOS job after about 15
  minutes with "The job was not acquired by Runner of type hosted" and no step
  executed. `requeue-unacquired.yml` re-runs the failed jobs of such a run
  once (`script/ci/requeue_unacquired.rb`). It acts only on a first attempt,
  so it cannot loop; a job that executed any step, or that lacks GitHub's "not
  acquired" annotation, is left alone, so it cannot hide a real failure. The
  gate waits up to 7 minutes for that re-run before counting the run as
  failed. It uses `workflow_run`, which always runs the default branch's copy
  of the workflow and script, so it starts working once it is on `main`. If
  the second attempt also gets no runner the run stays red: re-run it by
  hand, then re-run the gate.
- **Anything else red** is a result. Do not re-run a failed test hoping for
  green; a flaky test is a bug to fix or quarantine in its own change.

## Rules for workflows

`Workflow lint` enforces these (`script/ci/workflow_policy.rb`, specs
`spec/ci/workflow_policy_spec.rb`), on top of actionlint and zizmor:

- Every action is pinned to a full commit SHA with the version in a trailing
  comment: `uses: owner/action@<40 hex> # v1.2.3`. Dependabot
  (`.github/dependabot.yml`, `github-actions`) moves both together.
- A top-level `permissions:` block that lists each scope and grants no write.
  A job that needs a write gets it on the job.
- No `pull_request_target`. `workflow_run` only in `requeue-unacquired.yml`.
- A workflow that runs on `pull_request` references no `secrets.*`, and uses
  exactly the types `opened, synchronize, reopened, ready_for_review` (the
  gate starts on the same events; other types would leave it nothing to
  evaluate).
- A `concurrency:` group on every pull request or push workflow. Use
  `cancel-in-progress: ${{ github.event_name == 'pull_request' }}` so a
  superseded pull request run is cancelled and runs on `main` never are.
- `timeout-minutes` on every job; a pinned runner image (`ubuntu-24.04`,
  `macos-26`, never `-latest`); service and container images with a full
  version or a digest.
- Exactly one job in the repository is named `CI gate`.
- Values from the event (titles, branch names, bodies, inputs) reach a `run:`
  script through `env:`, never by `${{ }}` inside the script (zizmor's
  `template-injection`).
- Caches are keyed on what they hold: gems on `Gemfile.lock`, packages on
  `yarn.lock`, the Playwright browser on the resolved Playwright version, the
  buildpack cache on both lockfiles and the runtime versions.

Adding a workflow: follow the rules above and run `actionlint`,
`zizmor .github` and `ruby script/ci/workflow_policy.rb` locally. Nothing
else is needed: the gate reads the workflow files, so a new workflow is
expected, waited for and required from the commit that adds it. A job that is
skipped inside a run that otherwise succeeds does not fail the gate; a run in
which every job is skipped does.

Not updated by Dependabot, bump by hand: the tools pinned by version and
checksum (gitleaks in `secrets.yml`, pack and the builder image in
`heroku-build.yml`, actionlint and zizmor in `workflow-lint.yml`), the service
images (`postgres`, `redis`, `azurite`) and the runner images.

## Recommended branch protection for `main`

Not applied by any agent; these are repository settings for the owner.

- Require a pull request before merging; required approvals: 0 (no human
  review is the point; the gate is the reviewer).
- Require status checks to pass before merging, with exactly one required
  check: **`CI gate`**, source "GitHub Actions". Do not add the individual
  checks: a path-filtered check that is required and never starts blocks the
  pull request forever.
- Require branches to be up to date before merging (strict). The gate's
  verdict is for the merge of the branch with `main` as it was when the run
  started; this makes it current.
- Do not allow bypassing the above (include administrators); no force pushes;
  no deletions.
- Optional: require linear history, which fits the squash merges the loop
  uses.
- Actions settings: default `GITHUB_TOKEN` permissions "Read repository
  contents"; do not allow Actions to create or approve pull requests; require
  approval for fork pull request workflows from all outside collaborators.

## Proof

The logic is unit-tested in `spec/ci/gate_spec.rb` (failed, cancelled, timed
out, all-skipped and missing runs; path-filtered workflows; the gate's own
run; API errors; the deadline), `spec/ci/workflows_spec.rb` (GitHub's trigger
and path-filter matching) and `spec/ci/requeue_unacquired_spec.rb`.

It was also shown on the pull request that introduced it, with a temporary
workflow whose job hung on its first attempt, failed on its second and would
have passed on its third (commit `ee7c459`, since removed):

| Step | What was done | Gate result |
| --- | --- | --- |
| 1 | The temporary run was cancelled by hand while every other workflow was still running or green | Gate run 48904267693, attempt 1: `CI gate: FAILED`, row `FAIL, Gate proof (temporary), CANCELLED (attempt 1)`, about three minutes in, without waiting for the rest |
| 2 | The temporary run was re-run (it failed), then the gate was re-run | Same gate run, attempt 2: `CI gate: FAILED`, row `FAIL, Gate proof (temporary), FAILURE (attempt 2)` |
| 3 | The commit before it, without the temporary workflow | Gate run 48901081692: `CI gate: PASSED` after waiting 22 minutes for the slowest workflow (iOS UI) |

The gate expected the temporary workflow from the commit that added it, with
no change to the gate: a new workflow is required as soon as it exists.
