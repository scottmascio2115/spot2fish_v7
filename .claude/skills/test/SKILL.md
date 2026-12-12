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
yarn test:e2e                  # Playwright
yarn test:coverage             # Vitest + coverage of app/javascript, checked against the JS floor
```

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
- No fixed sleeps, no retries, no `skip`/`pending`/`xit`/`test.skip`/`test.fixme` without a written reason (`sleep-ok:`, `retry-ok:`, `test-off: ... | tracking: ...`), and never `fit`/`fdescribe`/`:focus`/`test.only`. `bin/test-hygiene` checks this (workflow `Test hygiene`).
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

