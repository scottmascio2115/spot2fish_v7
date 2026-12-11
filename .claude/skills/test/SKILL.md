---
name: test
description: Run and write tests for Spot2Fish (RSpec + Vitest). Use when running the suite, adding specs, or debugging test failures.
---

# Testing

```bash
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

