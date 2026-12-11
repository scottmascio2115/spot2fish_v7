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

## New JS behavior

Stimulus controllers get Vitest unit tests (`app/javascript/**`), not just system-spec coverage.
