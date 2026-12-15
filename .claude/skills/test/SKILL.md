---
name: test
description: Run and write tests for Spot2Fish (RSpec + Vitest). Use when running the suite, adding specs, or debugging test failures.
---

# Testing

```bash
bin/spec-for                   # only the tests covering your change (test map in docs/app_map.yml)
bin/spec-for --no-system       # same, minus browser specs (fastest inner loop)
bin/spec-for --list app/models/spot.rb   # which specs cover a file, without running them
bin/rspec --only-failures      # re-run just what failed last time (tmp/rspec_examples.txt)
bin/rspec                      # full Ruby suite (models, requests, system, services)
bin/rspec spec/path/to_spec.rb # targeted; append :LINE for one example
yarn test                      # JS unit suite (Vitest)
yarn test:js:watch             # Vitest watch mode
yarn test:coverage             # Vitest + coverage of app/javascript, checked against the JS floor
yarn test:e2e                  # Playwright, against an app you already started
bin/e2e [file] [-g name]       # Playwright the way CI runs it: fresh e2e DB, seed, Puma, stubs (one at a time)
```

## Test-driven, at three levels

New behaviour starts with failing tests, then the code (red, green, refactor):
end to end (Playwright in `e2e/`: read-only pages in `e2e/pages.spec.ts`, which
also runs against production after each deploy; writing flows as journeys in
`e2e/journeys.spec.ts`, CI only), integration (request specs for each action and
refusal) and unit (model/service/job specs, Vitest for Stimulus). A new GET route
goes in `e2e/route_coverage.yml` (`spec/routing/e2e_route_coverage_spec.rb`).
The developer agent's step 2 (`.claude/agents/developer.md`) is the full rule.

## Conventions that will bite you

- **N+1s raise in test.** Prosopite scans every controller action and raises on N+1 queries. Fix by batching (see `CommentPreload`, `AnglerStats`), extend the allowlist in `spec/support/prosopite.rb` only for justified cases, or tag `allow_n_plus_one: true` as a last resort.
- **System specs run at two viewports.** The `across_viewports` macro (`spec/support/viewports.rb`) runs each spec at desktop and mobile — a spec passing on desktop can still fail mobile (hidden elements, clipped controls). Use it for new system specs.
- **Async saves:** wait for the save-completed flash before asserting DB state; never assert on page content that was already rendered before the save.
- **No external HTTP.** WebMock blocks outbound calls; Azure (`spec/support/azure_stub.rb`), geocoding, and photo moderation are all stubbed. Stub new integrations the same way.
- Onboarding tour is disabled in system specs except those tagged `:onboarding`.
- FactoryBot factories in `spec/factories/`; prefer factories over fixtures.
- **New spec file?** Add it to its feature's `specs` in `docs/app_map.yml`, or `bin/app-map --check` (in `bin/verify`) fails. That list is the test map `bin/spec-for` uses.
- Each git worktree gets its own test DB (`spot2fish_test_<folder>`, from `config/database.yml`); run `RAILS_ENV=test bin/rails db:prepare` once in a new worktree.
- `spec/agent_loop/` specs use `spec_helper` only (no Rails); run them alone with `bin/rspec -r rails_helper spec/agent_loop`.

## Reliability: a red check must mean a real problem

Read `docs/test_reliability.md` before adding a wait, a skip or a retry, and when a CI run fails for no clear reason. In short:

- RSpec runs in random order and prints its seed. A failing run prints the exact command that repeats it (same files, same order, same random values); add `--bisect` to that command to find an order dependence.
- No fixed sleeps, no retries, no `skip`/`pending`/`xit`/`test.skip`/`test.fixme` without a written reason (`sleep-ok:`, `retry-ok:`, `test-off: ... | tracking: ...`), and never `fit`/`fdescribe`/`:focus`/`test.only`. `bin/test-hygiene` checks this (Lint workflow, job `ERB lint + migration guard + test hygiene`).
- Never fix a flaky test by skipping, retrying or sleeping. Find the cause; the known ones and their fixes are in the table in that document.
- The suite must pass at any time of day and in any time zone. `SPEC_CLOCK=utc-midnight|month-end|year-end|leap-day|<ISO time>` runs non-system specs as if started then; `bin/flake-detect rspec --runs 5 -- <spec files>` repeats specs with different seeds and reports any that change result.
- The nightly `Flake detection` workflow does that for the whole suite and Playwright; when it is red, it names the test and the seed.

## New JS behavior

Stimulus controllers get Vitest unit tests (`app/javascript/**`), not just system-spec coverage.

## Coverage and the floor

The suite is the only reviewer of a change, so CI measures how much of the app it runs and refuses to let that number fall.

- **What is measured.** Ruby: line and branch coverage of `app/**/*.rb`, `lib/**/*.rb`, `lib/tasks/**/*.rake` and `config/initializers/**/*.rb` (`spec/coverage/profile.rb`). A file no spec loads counts as 0%. JavaScript: line and branch coverage of `app/javascript/**/*.js` (`vitest.config.js`).
- **Where to read it.** On a pull request, open the `RSpec` check (Ruby) or the `Vitest` check (JS) and read its job summary: totals, one row per directory, every critical file, and the files with the most uncovered lines. The full reports are the `coverage-ruby` and `coverage-js` artifacts of the run.
- **Why you cannot get the real number locally.** CI runs RSpec in two legs (`system` and `non-system`); each uploads its raw result and the aggregate `RSpec` job merges them with `bin/coverage-collate`. The number after a local run of a few spec files is only what those files cover.
- **The floor.** `spec/coverage/floor.rb` holds the Ruby minimums: one for the whole app (line and branch) and one per critical file (sign-in and ownership checks, spot location privacy, moderation and blocking, Skipper cost caps, push). `vitest.config.js` (`coverage.thresholds`) holds the JS minimums. The Ruby floor is checked only on the merged result, in the aggregate `RSpec` job, so a single leg or a local run never fails it.

### The floor is raised, never lowered

- Your change added specs and the merged result went up: raise the numbers in `spec/coverage/floor.rb` (and `vitest.config.js` for JS) to just under the new result, in the same pull request. Whole-app numbers: about 0.3 under the result. Per-file numbers: the file's result rounded down to a whole percent.
- Your change made the result fall below the floor: write the missing specs, or delete the dead code. Do not lower a number, do not remove a file from `CRITICAL_FILES`, and do not exclude files from measurement to get a build green.
- New code in a critical area (a controller action, anything that renders spot coordinates, a moderation or blocking rule, a Skipper limit, an email or push sender) needs its file added to `CRITICAL_FILES` at the coverage it has.
- If a line truly cannot run under test, wrap it in `# simplecov:disable` / `# simplecov:enable` with a comment that says why. That is visible in review; a lowered floor is not.

## Gates on the change itself

The floor looks at the whole app, so one new untested method does not move it. Three more checks look only at what a pull request changes. No human reviews the diff: these checks are the review. Satisfy them by writing the test, never by going round them.

### 1. Changed lines are tested (`bin/changed-lines-coverage`)

- **Rule.** Every executable line a pull request adds or edits in `app/**/*.rb`, `lib/**/*.rb`, `lib/**/*.rake` and `app/javascript/**/*.js` must be run by the suite: 100%, not a percentage. So must every arm of a conditional it adds or edits (`if`/`unless`/`case`/ternary/`&.`), and every Ruby method it adds or edits must be called at least once (a one-line `def` runs its line when the file loads, so the line count alone would pass it).
- **Where it runs.** Ruby: the step "Changed-lines coverage gate" of the aggregate `RSpec` check, on both legs' results together. JS: the `Changed JS lines are tested` check (`.github/workflows/pr-gates.yml`). Both print every uncovered file, line and arm in the job summary.
- **Not gated.** Migrations and everything under `db/`, `app/assets/builds/`, `app/javascript/controllers/index.js` (generated), views, and files outside those folders. A file that only moved is ignored; in a file that moved and changed, only the edited lines count.
- **Reproduce.** Commit first (the check reads the diff between commits), then:

  ```bash
  bin/rspec $(bin/spec-for --list | grep _spec.rb)    # or name the spec files; writes coverage/.resultset.json
  bin/changed-lines-coverage --only ruby --base origin/main
  yarn test:coverage                                  # writes coverage/js/coverage-final.json
  bin/changed-lines-coverage --only js --base origin/main
  ```

  A local run only knows the specs you ran, so a line covered only by a system spec shows as uncovered until you run that spec too.
- **How to fix a failure.** Write the spec that runs the line and takes the arm, and assert on what it does. Do not add a coverage skip. A skip (`# :nocov: <reason>` ... `# :nocov:`, `# simplecov:disable <reason>`, `/* v8 ignore next -- <reason> */`) is only for code that cannot run under test; it must give its reason on the same line (the check fails one without), every skip a pull request adds is listed in the job summary, and adding one counts as a behaviour change for the next check.

### 2. Tests accompany code (`bin/tests-accompany-code`)

- **Rule.** A pull request that changes Ruby, rake, ERB or JS source under `app/` or `lib/` must add to or edit at least one test file: `spec/**/*_spec.rb`, `spec/javascript/**/*.test.js`, `e2e/**/*.spec.ts` or an iOS `*Tests/*.swift`. Factories and `spec/support` do not count. Deleting or trimming a test counts only when the change itself only removes code.
- **Needs no test.** A file that only moved; comment and blank-line changes (a comment that switches coverage or lint checking off is not one of these); a view where only the text between tags changed and that has no inline script or style; anything outside `app/` and `lib/` (locale files, docs, styles, config).
- **Where it runs.** The `Tests accompany code` check (`.github/workflows/pr-gates.yml`). Reproduce: `bin/tests-accompany-code --base origin/main`.
- **How to fix a failure.** Write the spec that would fail if the new behaviour were wrong. Touching an unrelated spec file to get the check green is cheating, and the changed-lines check will usually catch it anyway.

### 3. Mutation testing of the critical files (`bin/mutation-test`)

- **Why.** Coverage shows a line ran. It does not show a test would fail if the line were wrong. For the files listed in `config/mutation.yml` (spot location privacy, ownership and visibility rules, blocking, the Skipper caps, the sign-in lock, trip deletion, trophies, the smoke-suite gate) the runner makes one small fault at a time: flips a comparison, negates a condition, removes a guard clause, changes a number by one, flips a boolean, swaps `&&`/`||`, drops the last call of a chain. It then runs the spec files named for that file. If they still pass, the mutant survived: nothing would have noticed that bug.
- **Where it runs.** The `Mutants of the critical files are killed` check (`.github/workflows/mutation.yml`): on pull requests that touch a subject, its specs or the runner; nightly; and on demand. Survivors are listed in the job summary and fail the check. It is our own runner (`script/agent_loop/mutation*.rb`), not the `mutant` gem, whose free licence covers only projects released under an open-source licence, which this repository is not.
- **Reproduce.** `bin/mutation-test --subject app/models/trip.rb` (one file, a minute or so), `--mutant "<id>"` for one mutant, `--list` to print the mutants without running. It runs in copies of the app under `tmp/mutation/` with databases named `spot2fish_mutation_<n>` and removes both afterwards. Run one at a time.
- **When the check is red on your pull request.** Open the failed job's summary (or `gh run view <run id> --log-failed`): under "How to fix" it prints, for each file with a survivor, the spec files to add the example to, the command to rerun that file, and each survivor's line and id. Read the line, ask what input would make the original and the changed code answer differently, write that example, rerun the one file (`--mutant "<id>"` for one mutant in seconds). A change that only moves code can still fail here: the check covers the whole file, so new code merged from `main` without a killing spec shows up on the next pull request that touches the subject. Fix it there; do not wait for someone else.
- **How to fix a survivor.** Write the example that fails when the code is changed that way, in one of the spec files listed for the subject (a boundary value for a flipped `>=`, the other side of a condition, the case a guard exists for). Only when the changed code cannot behave differently, add the mutant to that subject's `equivalent` list with the reason; an entry without a reason, or one whose mutant a spec now kills, fails the run. Never list a mutant as equivalent to get green, and never remove a method from `only` or a file from the subjects.
- **Adding to it.** New code that decides who may see a location, who owns or may delete something, who is blocked, or how much Skipper may spend belongs in `config/mutation.yml` (and its path in the workflow's `paths:`), in the pull request that adds it.

