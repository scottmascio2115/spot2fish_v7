---
id: S2F-122
title: A spec pins the development-environment settings bin/dev relies on (in-process jobs, SOLID_QUEUE_IN_DEV, local mail and storage)
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-129             # the work/ideas.md entry this came from
branch: card/S2F-122-development-environment-spec
depends_on: [S2F-120]   # judge 2026-12-21: reuses spec/support/boot_probe.rb from S2F-120
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # card ids touching the same hot files (orchestrator serializes them)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check, run-app]   # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 382
---

## Why
I-129 names `config/environments/development.rb` as having the same blind spot as production and test: nothing reads back what it sets. `bin/dev`, the QA agents' local runs and the passwordless dev login depend on it. Jobs run in-process unless `SOLID_QUEUE_IN_DEV` is set, mail never leaves the machine with errors swallowed, uploads go to local disk, and the dev login route is drawn. This card pins those values in a spec, so a merge or `app:update` that changes them shows up as a named failure. It adds tests only.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

The levels: this card changes nothing a person sees and adds no action, so there is no e2e or request-level test. Every criterion is a unit-level example in the new file `spec/config/development_environment_spec.rb`, which reads a fresh `RAILS_ENV=development` boot in a subprocess.

1. With `SOLID_QUEUE_IN_DEV` unset, Active Job's adapter in development is `async`. With `SOLID_QUEUE_IN_DEV=1` it is `solid_queue`.
   Verify: unit: spec/config/development_environment_spec.rb "runs jobs in-process unless SOLID_QUEUE_IN_DEV is set"
2. Development mail is local and quiet: `raise_delivery_errors` is false, `default_url_options` is `{ host: 'localhost', port: 3000 }`, and `preview_paths` includes `spec/mailers/previews`.
   Verify: unit: spec/config/development_environment_spec.rb "builds mail links for localhost:3000 and swallows delivery errors"
3. Development uses `ActiveSupport::Cache::MemoryStore` and the `:local` Active Storage service.
   Verify: unit: spec/config/development_environment_spec.rb "caches in memory and stores uploads on local disk"
4. `enable_reloading` is true, `eager_load` is false, `consider_all_requests_local` is true, `active_support.deprecation` is `:log`, `active_record.migration_error` is `:page_load`, and `raise_on_missing_callback_actions` is true.
   Verify: unit: spec/config/development_environment_spec.rb "reloads code, shows full errors and logs deprecations"
5. The passwordless dev login is mounted in development: `Rails.application.routes.recognize_path('/dev/login', method: :post)` resolves to `dev_sessions#create`.
   Verify: unit: spec/config/development_environment_spec.rb "mounts the dev login route"
6. Prosopite logs N+1s to its log and the Rails log in development: after boot, `Prosopite.rails_logger` and `Prosopite.prosopite_logger` are both true.
   Verify: unit: spec/config/development_environment_spec.rb "logs N+1 warnings in development"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One new file, `spec/config/development_environment_spec.rb`, already covered by the `platform` feature's `spec/config/**` glob in `docs/app_map.yml`.
- Same subprocess pattern as `spec/config/puma_config_spec.rb` and S2F-120: `Open3.capture2e` running `bin/rails runner`, with the results printed as one `PROBE_JSON:` line that the spec finds by its prefix. Raise with the output on a non-zero exit.
- Two boots, memoized once per run: `default` (criteria 1-unset, 2-6) and `solid_queue_in_dev` (`SOLID_QUEUE_IN_DEV=1`, criterion 1).
- Subprocess environment. Inherit the parent's, explicitly unset `RAILS_ENV RACK_ENV SOLID_QUEUE_IN_DEV CI`, and set `RAILS_ENV=development`. Set `DATABASE_URL` to the current test database (built as in `spec/migrations/rollback_roundtrip_spec.rb`), so the spec never needs or touches the developer's `spot2fish_clone_development` database. The probe must not run queries that write. It must not call `rails dev:cache`, and it must not create or delete `tmp/caching-dev.txt`.
- Do not assert `perform_caching`. It depends on whether `tmp/caching-dev.txt` exists on the developer's machine, so the result would vary by machine.
- Pin today's values exactly. If an observed value differs, record it in the card's Dev section and stop. Do not edit `development.rb`.
- Add no `skip`, `pending`, retry or sleep.
- Judge: use `spec/support/boot_probe.rb` from S2F-120 (this card depends on it) instead of a local copy of the pattern.
- Judge: this card owns the SOLID_QUEUE_IN_DEV boot check; S2F-124 drops its duplicate.
- Judge: if a development boot cannot run in the RSpec CI job (a development-only gem missing), do not skip or drop an example: set the card to `blocked` with the error, as S2F-124 says for the same case.

## Out of scope
- Any change to `config/environments/development.rb`, `config/routes.rb` or `DevSessionsController`. The dev login route's absence in test is already pinned by `spec/controllers/dev_sessions_controller_spec.rb`, and its absence in production is criterion 6 of S2F-120.
- Production and test (S2F-120, S2F-121).
- `.github/`, `bin/verify`, gate scripts, `.claude/` and `spec/coverage/floor.rb`.

## Notes for the developer
- Files: new `spec/config/development_environment_spec.rb`. Read `config/environments/development.rb`, `config/routes.rb` line 31 (`post 'dev/login' ... if Rails.env.development?`) and `spec/config/puma_config_spec.rb`.
- A development boot does not eager-load, so each boot should take a couple of seconds.
- When `SOLID_QUEUE_IN_DEV` is set, `development.rb` also sets `config.solid_queue.logger`. Reading the adapter name is enough; do not start the supervisor.
- Prosopite's flags are set in `after_initialize`, so read them after `rails runner` has booted. That is the normal case for runner code.
- Invariants: no spot privacy, feed, Skipper caps or `ensure_eula!` surface is touched. Prosopite is only read here and does not scan anything.
- I-090 lists `SOLID_QUEUE_IN_DEV` as untested. After this card merges, it has a spec.

## Log
- 2026-12-21 refiner: created from I-129 (development half; the idea names development.rb under "Risk if ignored")
- 2026-12-21 judge: approve (gate 1 round 1): 6 observable criteria, each a named example in the new spec/config/development_environment_spec.rb; no tmp/caching-dev.txt or dev-DB contact (DATABASE_URL to the test DB); no migration, flag none (test-only), hard_stop []; invariants named (none touched; prosopite only read). Judge set depends_on [S2F-120] for the shared probe helper and recorded that this card owns the SOLID_QUEUE_IN_DEV check.
- 2026-12-21 judge: cross-reference fixed (round 2 of S2F-120): Out of scope said "criterion 12 of S2F-120"; S2F-120's merge made it criterion 6 (dev login route not mounted in production). Typo-level fix, no criterion changed, approval stands. The 'same subprocess pattern' decision is satisfied by BootProbe.read(rails_env: 'development', test_database_url: true, unset: [SOLID_QUEUE_IN_DEV, CI]); the helper already unsets RAILS_ENV/RACK_ENV.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/382. Branch `card/S2F-122-development-environment-spec`, head `952cdaa7`, from origin/main `63ef4573` (S2F-120 merged). Assigned to scottmascio2115.
- Quick checks, all passed on 2026-12-21: `bin/verify --fast`, `bin/lint` (exit 0), `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/rubocop` on the new file, `bin/app-map --check` (the `spec/config/**` glob already covers the file), `bin/test-hygiene`. I did not run `yarn test` because nothing under app/javascript changed.
- CI gate on `952cdaa7`: **green**. RSpec (non-system) passed, and it includes this file. That proves a development boot runs in the CI RSpec job: its legs bundle every gem group, and only the production-boot steps set `BUNDLE_WITHOUT`. So this card is not blocked.
- Red first: this card only pins current behaviour, so all 6 examples passed the first time they ran against unchanged code. To show each one catches a change, I edited files locally, ran the spec, then reverted with `git checkout config/`. None of these edits were committed.
  - In development.rb I changed the SOLID_QUEUE_IN_DEV adapter to `:inline`, `raise_delivery_errors` to true, the mail port to 3001, the cache to `:null_store`, `eager_load` to true, the deprecation setting to `:stderr` and `Prosopite.rails_logger` to false.
  - In routes.rb I drew dev/login only `if Rails.env.production?`.
  - `bin/rspec spec/config/development_environment_spec.rb` then printed "6 examples, 6 failures", including:
    - `expected: "solid_queue" got: "inline"`
    - `-"cache_store" => "ActiveSupport::Cache::MemoryStore" +"…NullStore"`
    - `-"prosopite_rails_logger" => true +false`
    - `-"eager_load" => false … -"deprecation" => "log"`
    - `expected: {"action" => "create", "controller" => "dev_sessions"} got: {"error" => "ActionController::RoutingError"}`
    - "expected false" for raise_delivery_errors
- Leak check: running with `SOLID_QUEUE_IN_DEV=1 CI=true` set in the parent shell still gave 6 examples, 0 failures. The child unsets both, so the default boot still reports `async`.
- SPEC_CLOCK: utc-midnight, month-end, year-end and leap-day each gave 6 examples, 0 failures. The spec creates no dated records.
- Runtime: about 4 s for both boots. `tmp/caching-dev.txt` was absent before and after every run, and the spec never creates it.
- bin/e2e: not applicable. There are no e2e criteria; the card is test-only.
- Values observed: every criterion matches today's development.rb and routes.rb, so there was no discrepancy to stop on. The default boot's `preview_paths` is `["spec/mailers/previews", "test/mailers/previews"]`, and the spec checks that the first is included.
- Files: `spec/config/development_environment_spec.rb` (new). `spec/support/boot_probe.rb` is reused through `BootProbe.read(rails_env: 'development', unset: %w[SOLID_QUEUE_IN_DEV CI], test_database_url: true)` with its interface unchanged.
- For the reviewer:
  - Criterion 6 says `Prosopite.rails_logger` and `Prosopite.prosopite_logger`. The gem declares both with `attr_writer` only, so `Prosopite.rails_logger` raises NoMethodError. The probe reads `Prosopite.instance_variable_get(:@rails_logger)` and `(:@prosopite_logger)` instead. Those are exactly the values the writers store, and the public `rails_logger?` would derive a default when the value is nil. The assertion is the same: both are `true`.
  - The dev-login probe rescues `StandardError` and reports the class name, so a missing route fails with a readable diff instead of an exception.

## Review
- History: round 1 (this one).

Verdict: approve

Reviewed `git diff 63ef4573 952cdaa7` (merge-base = origin/main `63ef4573`; head `952cdaa7`): one new file, `spec/config/development_environment_spec.rb` (+101). CI gate on `952cdaa7`: success (REST check-runs; RSpec non-system, system and every other applicable workflow succeeded). Ran the spec in a detached worktree on its own test DB: 6 examples, 0 failures in about 10 s. With `SOLID_QUEUE_IN_DEV=1 CI=true` in the parent shell it still passed, so nothing leaks into the child. `tmp/caching-dev.txt` was absent before and after. I did my own mutation pass on `development.rb` (storage `:test`, `consider_all_requests_local` false, `migration_error` false, Prosopite `prosopite_logger` line removed, preview_paths line removed). It failed the storage, error/reload and Prosopite examples with named diffs. Then I reverted.

Criteria: 1-6 each map to the named example and assert today's values exactly. The design decisions hold: `BootProbe.read` from S2F-120 is reused unchanged, there are two memoized boots, `SOLID_QUEUE_IN_DEV`/`CI` are unset, `DATABASE_URL` is the test DB, no query runs, there is no `perform_caching` assertion, and there is no skip/pending/retry/sleep. Nothing outside the card is touched, and `docs/app_map.yml` `spec/config/**` already covers the file. Untrusted-input check: no new host, env read, route or surface.

Findings: none.

Optional:
- `spec/config/development_environment_spec.rb:76`: the `preview_paths` assertion does not fail when the `preview_paths <<` line is deleted from `development.rb`. rspec-rails (Gemfile:68, loaded in development) also adds `spec/mailers/previews`, and the observed list is identical either way. This still pins the outcome criterion 2 names, and the outcome only breaks if both go. It would be worth a one-line note in the spec's comment, or in I-129, saying that line in development.rb is redundant.
- `queue_adapter` reads `config.active_job.queue_adapter` (the configured value) rather than `ActiveJob::Base.queue_adapter_name`. That is fine as a config pin. The runtime reader would also catch an initializer overriding it.

Review-only principles: 1 n/a (no location data); 2 n/a (no signed-out surface); 3 ok (no disabled checks); 4 n/a (no AzureService); 5 n/a (no forms); 6 n/a (no feed code); 7 n/a (no admin queries); 8 n/a (no backfill/migration); 9 ok (each example fails on a mutation of the value it pins, as the Dev log shows and as I reproduced; no stub of the thing under test; see Optional on preview_paths); 10 n/a (no new content surface); 11 n/a (no UI); 12 ok (commit message, PR body and code comments name no person, email or account).

## QA
- History: round 1 (this one), 2026-12-21, head `952cdaa7` + QA test commit `fcc15307`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | async unless SOLID_QUEUE_IN_DEV; solid_queue with =1 | pass | "runs jobs in-process unless SOLID_QUEUE_IN_DEV is set"; QA "runs jobs on the live async adapter by default and on Solid Queue with SOLID_QUEUE_IN_DEV=1" (reads `ActiveJob::Base.queue_adapter_name`) |
| 2 | mail: no raise, localhost:3000, previews | pass | "builds mail links for localhost:3000 and swallows delivery errors"; QA "sends mail only to an SMTP server on this machine" (smtp -> localhost) |
| 3 | MemoryStore, :local storage | pass | "caches in memory and stores uploads on local disk"; QA "keeps the live Active Storage service on local disk inside the app" (`Blob.service.root` = `<root>/storage`) |
| 4 | reload/eager_load/errors/deprecation/migration_error/callback actions | pass | "reloads code, shows full errors and logs deprecations"; QA "gives every deprecator one behaviour ..." |
| 5 | POST /dev/login -> dev_sessions#create | pass | "mounts the dev login route"; QA checks `dev_login_path` helper |
| 6 | Prosopite rails_logger + prosopite_logger true | pass | "logs N+1 warnings in development"; QA checks public `Prosopite.rails_logger?` |

- Added (test-only, pushed `fcc15307`): `spec/config/development_environment_runtime_spec.rb`, 5 examples, two boots. The card's spec reads *configured* values. The QA spec reads the *live* objects and asserts that the boot never creates `tmp/caching-dev.txt`.
- Mutation evidence: I added a dev-only initializer that set `ActiveJob` to `:inline` via `on_load` and pointed SMTP at a remote host, and I moved the `storage.yml` local root. The card spec stayed **6/6 green**. The QA spec failed 3/5 with named diffs (`expected "async" got "inline"`, `smtp_host`, `storage_root`). All mutations were reverted, and only the spec file is committed.
- Unhappy paths: running with `SOLID_QUEUE_IN_DEV=1 CI=true` in the parent shell still gave 11/11. Not a card defect, but noted for I-090: `SOLID_QUEUE_IN_DEV=0` and `SOLID_QUEUE_IN_DEV=` (empty) **also** select solid_queue (`if ENV[...]`), so "0" does not mean off. Signed-out/other-user/mobile/:app/flag: n/a (no UI, flag none). iOS: n/a.
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: 11 examples, 0 failures each (no dated records).
- `tmp/caching-dev.txt` was absent before and after every run. Test DB `spot2fish_test_qa122` was truncated after `db:prepare` seeded it.
- PR checks on `952cdaa7`: `CI gate` success, `Tests accompany code` success. No `config/mutation.yml` subject was touched.
- Ran: `bin/verify --fast` (passed), `bin/spec-for` over both spec files (platform map: 2144 examples, 0 failures, 63 pending (Azurite-dependent)), `bin/rubocop` on the new file (clean), `bin/app-map --check` (OK). The full `bin/verify` was not run; `CI gate` on `fcc15307` is the full run. The orchestrator should re-score risk on the new head.

Verdict: pass

## Risk
- History: round 1 (this one), head `fcc15307`.

Verdict: auto_merge

- Tier low; 6 structural points (size only), 2 files, 161 lines, both new spec files under `spec/config/`. No app/, lib/, config/, migration, route, flag, iOS or workflow change.
- Changed-line coverage 100% (0 of 0 executable lines; tests only), tier needs 80%.
- Specs run: the two new files (`bin/rspec`, mapped, not the full suite) gave 11 examples, 0 failures. System specs were not run (not relevant, no UI). The `RSpec` and `CI gate` checks cover the full suite.
- CI gate on `fcc15307`: completed, success. Tests accompany code: success.
- Gaps: none. Hard stops: none.
- Sanity check: no raise. The new specs boot a development subprocess against the test DB and read only config; no secrets, billing or user-data surface.
- Note for I-090: `SOLID_QUEUE_IN_DEV=0` or empty also selects solid_queue (QA finding).

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 382), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
