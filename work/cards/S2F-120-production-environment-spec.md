---
id: S2F-120
title: A spec boots production mode and pins mail host, SMTP, logging, cache, queue, storage, SSL and host settings
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-129             # the work/ideas.md entry this came from
branch: card/S2F-120-production-environment-spec-r2
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # card ids touching the same hot files (orchestrator serializes them)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check]   # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 374
---

## Why
Nothing in the suite loads `config/environments/production.rb` and reads back what it set (I-129). The CI "Production boot" job proves the app boots in production mode, not how it is configured, and SimpleCov does not measure `config/environments/*.rb`. One careless edit (a merge, a Rails `app:update`) could send every Devise reset/confirm link to the wrong host, make mail failures silent, drop the JSON logs that `docs/operations.md` alarms read, move jobs off Solid Queue, or turn off HTTPS, and every spec would still pass. This card pins the current production values in a spec. It adds tests only and changes no app or config code.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

The levels: this card changes nothing a person sees and adds no action, so there is no e2e or request-level test. Every criterion is a unit-level example (or group of examples) in the new file `spec/config/production_environment_spec.rb`, which reads the settings from a real `RAILS_ENV=production` boot through the new shared helper `spec/support/boot_probe.rb`.

1. Mail. With no optional variables set, production mail links use the Heroku fallback host the hard-coded Heroku app host in config/environments/production.rb; with `APP_HOST=mail.example.test` they use `mail.example.test`. Production sends over SMTP: `delivery_method` is `:smtp`, `perform_deliveries` is true, `raise_delivery_errors` is true (the value that results today from line 97 overriding line 92), the default `from` is `scott@spot2fish.com`, and `smtp_settings` has address `smtp.gmail.com`, port 587, authentication `plain` and `enable_starttls_auto` true. The SMTP password is `SMTP_PASSWORD` when set, and that wins when the legacy `password` is also set; the legacy `password` is used when it is the only one set; the password is nil when neither is set.
   Verify: unit: spec/config/production_environment_spec.rb "builds mail links on APP_HOST, else the Heroku fallback host" · "delivers mail over SMTP and raises delivery errors" · "reads the SMTP password from SMTP_PASSWORD, falling back to the legacy password"
2. Logging. With `LOG_FORMAT` unset, production logs structured JSON: `config.x.structured_log` is true, the logger's formatter is a `StructuredLog::Formatter`, and the middleware stack has `StructuredLog::RequestLogger` and not `Rails::Rack::Logger`. With `LOG_FORMAT=plain`, `config.x.structured_log` is not true, `log_tags` is `[:request_id]`, and the stack has `Rails::Rack::Logger` and not `StructuredLog::RequestLogger`. The log level is `info` by default and `debug` with `RAILS_LOG_LEVEL=debug`; both `config.log_level` and `Rails.logger.level` are checked.
   Verify: unit: spec/config/production_environment_spec.rb "logs one JSON object per line unless LOG_FORMAT=plain" · "logs at RAILS_LOG_LEVEL, info by default"
3. Backends. The cache store is `ActiveSupport::Cache::RedisCacheStore` (Rack::Attack's global AI throttle relies on it being shared across dynos). Active Job uses `solid_queue` by default and `async` with `ACTIVE_JOB_QUEUE_ADAPTER=async` (the documented rollback lever). Active Storage uses the `:microsoft` service with the `:mini_magick` variant processor.
   Verify: unit: spec/config/production_environment_spec.rb "caches in Redis" · "queues jobs on Solid Queue unless ACTIVE_JOB_QUEUE_ADAPTER says otherwise" · "stores uploads on Azure and processes variants with mini_magick"
4. HTTPS and hosts, both exempting `/up`. `force_ssl` is true and `assume_ssl` is not true, and the `ssl_options` redirect `exclude` lambda returns true for `/up` and false for `/up/ready` and `/feed`. With `ALLOWED_HOSTS` unset, `config.hosts` is empty (any host is answered). With `ALLOWED_HOSTS="www.example.test, .example.test"`, `config.hosts` includes `www.example.test` and `.example.test`, and the `host_authorization` `exclude` lambda returns true for `/up` and false for `/feed`.
   Verify: unit: spec/config/production_environment_spec.rb "forces HTTPS except for the /up health check" · "authorizes hosts only once ALLOWED_HOSTS is set, exempting /up"
5. Boot flags. `eager_load` is true, `enable_reloading` is false, `consider_all_requests_local` is false, `active_support.report_deprecations` is false, `ActiveRecord::Base.attributes_for_inspect` is `[:id]`, and `silence_healthcheck_path` is `/up`.
   Verify: unit: spec/config/production_environment_spec.rb "loads eagerly, hides error details and inspects records by id only"
6. The passwordless dev login route is not mounted in production: `Rails.application.routes.recognize_path('/dev/login', method: :post)` raises `ActionController::RoutingError` in the production boot.
   Verify: unit: spec/config/production_environment_spec.rb "does not mount the dev login route"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Two new files: `spec/support/boot_probe.rb` (the shared helper, below) and `spec/config/production_environment_spec.rb`. The spec is covered by the `spec/config/**` glob of the `platform` feature in `docs/app_map.yml`; `spec/support/` is not a watched app-map path and not a gate path in `script/agent_loop/risk_score.rb` (only `spec/support/prosopite.rb` is), so the app map needs no edit. `spec/rails_helper.rb` already requires every file under `spec/support/**`.
- Shared helper (judge decision; S2F-121, S2F-122 and S2F-124 depend on this card and must use it unchanged, so its interface is fixed here):
  - `BootProbe.read(rails_env:, script:, env: {}, unset: [], test_database_url: false)` returns a Hash with string keys.
  - Child environment: inherit the parent's (PATH, Bundler and gem paths), then set `nil` (unset) for `RAILS_ENV`, `RACK_ENV` and every name in `unset:`, then set `RAILS_ENV=<rails_env>`, then merge `env:` (which wins). Callers list in `unset:` every variable they assert on, so a developer's shell or the CI job cannot leak in.
  - `test_database_url: true` sets `DATABASE_URL` to the current test database, built from `ActiveRecord::Base.connection_db_config.configuration_hash` the way `spec/migrations/rollback_roundtrip_spec.rb` builds its URL (production and development boots need it; S2F-120 and S2F-122 pass true). With false, `DATABASE_URL` and `TEST_DATABASE_NAME` stay as inherited (test-env boots: S2F-121, S2F-124).
  - `script:` is Ruby source whose last expression is a Hash of JSON-safe values (strings, numbers, booleans, nil, arrays). The helper wraps it so the child prints exactly one line `PROBE_JSON:<JSON>` to STDOUT and flushes, and runs `Open3.capture2e(child_env, RbConfig.ruby, 'bin/rails', 'runner', <wrapped>, chdir: Rails.root.to_s)` (argument array, no shell).
  - On a non-zero exit it raises `BootProbe::Failed` with the exit status and the full output. If the exit is zero but no line has the prefix, it raises `BootProbe::Failed` with the output too.
  - It parses the last line that starts with `PROBE_JSON:` (production logs JSON to STDOUT, so other lines can come before and after it). Never parse the last line blindly.
  - No memoization inside the helper; each spec memoizes its own variants. The helper never prints or logs the environment it passes.
- Lambdas and objects are reduced to booleans or strings inside the probe script (build requests with `ActionDispatch::Request.new(Rack::MockRequest.env_for(path))`); class names are compared as exact strings.
- Three boots per run, never one per example. Memoize each one at class level (e.g. a `define_method` that caches into a Hash keyed by variant, or `before(:context)`). All use `rails_env: 'production'` and `test_database_url: true`:
  - `default`: none of the optional variables below set.
  - `overrides`: `APP_HOST=mail.example.test`, `SMTP_PASSWORD=probe-smtp-password`, `password=probe-legacy-password`, `LOG_FORMAT=plain`, `RAILS_LOG_LEVEL=debug`, `ACTIVE_JOB_QUEUE_ADAPTER=async`, `ALLOWED_HOSTS="www.example.test, .example.test"`.
  - `legacy_password`: only `password=probe-legacy-password` set.
- `unset:` for all three: `APP_HOST SMTP_PASSWORD password LOG_FORMAT RAILS_LOG_LEVEL ACTIVE_JOB_QUEUE_ADAPTER ALLOWED_HOSTS SENTRY_DSN TURNSTILE_SITE_KEY TURNSTILE_SECRET_KEY E2E_REAL_BACKENDS CI`. `env:` always includes the placeholders the CI "Production boot" job uses: `SECRET_KEY_BASE_DUMMY=1`, `AZURE_STORAGE_ACCOUNT_NAME=placeholder`, `AZURE_STORAGE_ACCESS_KEY=cGxhY2Vob2xkZXI=`. The probe must not write to the database.
- Use only dummy values. Never read `.env` files, credentials or the real environment's secrets, and never print anything but the probe's own dummy values. The SMTP password check compares against the dummy strings above.
- Pin today's values exactly as written in the criteria, including `raise_delivery_errors == true` and the hard-coded fallback host. If a value observed during development differs from a criterion, stop and record it in the card's Dev section. Do not change `production.rb` and do not loosen the assertion.
- Do not set `BUNDLE_WITHOUT` in the subprocess. The spec runs with the bundle the suite already has, and `Bundler.require(*Rails.groups)` loads only the default and production groups anyway.
- Add no `skip`, `pending`, retry or sleep (`bin/test-hygiene`).
- Judge: the two deferred questions (raise_delivery_errors line 92 vs 97, the hard-coded fallback host) stay out of this card, as written. They are mail-behaviour changes for Scott, not something this test card decides; pinning today's values is correct.

## Out of scope
- Any change to `config/environments/production.rb` or any other app or config file. The two oddities below become a decision for Scott, not a fix in this card.
- `config/environments/test.rb` and `development.rb` (S2F-121 and S2F-122).
- Puma, `config/queue.yml` and `config/database.yml` ERB (already in `spec/config/puma_config_spec.rb`; I-090's cards add JOB_CONCURRENCY and SOLID_QUEUE_SHUTDOWN_TIMEOUT there).
- Any change to `.github/`, `bin/verify`, gate scripts, `.claude/` or `spec/coverage/floor.rb`. `config/environments` is not measured by SimpleCov, so the floor does not move.
- The env-var inventory and docs list (I-090).

## Notes for the developer
- Files: new `spec/support/boot_probe.rb` and `spec/config/production_environment_spec.rb`. Read `config/environments/production.rb`, `lib/allowed_hosts.rb`, `lib/redis_config.rb`, `lib/structured_log.rb` (`StructuredLog.logger`, `Formatter`, `RequestLogger`), `spec/config/puma_config_spec.rb`, `spec/migrations/rollback_roundtrip_spec.rb` (DATABASE_URL from the test config) and the "Production boot" job in `.github/workflows/ci.yml` (read only).
- Cost: each production boot eager-loads the app, about 5-10 s, so the three boots take roughly 30 s in the non-system leg. Do not add a fourth.
- Compare middleware by exact class name (`Rails.application.middleware.map(&:name)`). `StructuredLog::RequestLogger` subclasses `Rails::Rack::Logger`, so an `is_a?`/`<=` check would make both branches look the same.
- On Rails 8.1, `Rails.logger` is an `ActiveSupport::BroadcastLogger`. Read the formatter from the logger it broadcasts to (`Rails.logger.broadcasts.first.formatter`).
- `password` is a real, lower-case environment variable name (the legacy SMTP one). Unset it in the subprocess environment so a developer's shell cannot leak into the result.
- The test process sets `TURNSTILE_*` to `''` (test.rb line 15). Child processes inherit that, which is why the decisions list them for unsetting.
- `RedisCacheStore` does not connect at boot, and Solid Queue does not start under `rails runner` (the supervisor starts only inside Puma), so the probe needs no Redis and runs no jobs.
- Invariants: spot privacy, feed seed/anchor, Skipper prompt caps and `ensure_eula!` are not touched. Prosopite only scans controller actions, so it does not apply.
- Overlap: S2F-124 edits `spec/config/puma_config_spec.rb` and S2F-123 adds the env-var inventory spec. This card adds no `ENV` read to `app/`, `config/` or `lib/`, so that inventory needs nothing from it.

### Decision for Scott (DEFERRED, does not block this card)
Two values this card pins look unintended. Scott decides at gate 1 or later. Any change is its own card (`hard_stop: [product]`, since it changes mail behaviour):
1. `config.action_mailer.raise_delivery_errors` is assigned `false` (line 92, commented "Don't care if the mailer can't send") and then `true` (line 97). Only `true` takes effect. Should the `false` line and its comment go, or was `false` intended?
2. Without `APP_HOST`, mail links fall back to the hard-coded the hard-coded Heroku app host in config/environments/production.rb. Should production fail at boot when `APP_HOST` is unset, or keep the fallback?

## Log
- 2026-12-21 refiner: created from I-129 (production half)
- 2026-12-21 judge: revise (gate 1 round 1): (1) 12 criteria, cap is 6 (precedent S2F-039/S2F-043): merge 1+2+3 (mail host, SMTP delivery, password lookup), 4+5 (logging format and level), 6+7+8 (cache, queue, storage backends), 9+11 (HTTPS and host authorization, both exempting /up); keep 10 (boot flags) and 12 (no dev login), keeping every example name as a Verify. (2) Add `spec/support/boot_probe.rb` as the shared probe helper (see Judge decision) so S2F-121/122/124 do not grow three copies with different parsing rules; update Files and Design decisions to say two files. Otherwise sound: test-only, dummy values only, no write to the DB, no config edit; flag none, hard_stop [] (no gate path, no secret: placeholders only, no .env or credentials read).
- 2026-12-21 refiner: applied judge fixes (round 1): merged to 6 criteria (mail 1+2+3, logging 4+5, backends 6+7+8, HTTPS and hosts 9+11, boot flags, no dev login), every example name kept as a Verify; added `spec/support/boot_probe.rb` with a fixed interface (`BootProbe.read(rails_env:, script:, env:, unset:, test_database_url:)`) that S2F-121/122/124 reuse; Files now two.
- 2026-12-21 judge: approve (gate 1 round 2): 6 observable criteria, each with named examples in spec/config/production_environment_spec.rb; shared spec/support/boot_probe.rb has a fixed interface (PROBE_JSON prefix, last matching line, raises with output, no memoization, never prints env); three memoized boots, dummy values only, no DB write, no config edit; mail oddities stay deferred to Scott. Cross-ref: S2F-122's Out of scope now says criterion 6 (was 12), fixed by the judge. flag none, hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/372 (branch `card/S2F-120-production-environment-spec`, head `3ff160bb`)
- Quick checks passed (2026-12-21): `bin/verify --fast`, `bin/lint` (LANG=C.UTF-8), `bin/tests-accompany-code --base origin/main` (no behaviour change in app/lib), `bin/rubocop` on both files, `bin/test-hygiene`, `bin/app-map --check`. `yarn test` not run (no app/javascript change).
- CI gate on head `3ff160bb`: **red**. The only failing workflow is `gitleaks`. Every other check is green: RSpec (non-system and system), Production boot, Playwright, RuboCop, lint, Brakeman, Tests accompany code and the rest.
- **Blocker (gitleaks, needs a decision from the orchestrator or Scott):**
  - What happened: the first commit `cc77ceea` asserted the mail fallback host as a string literal. The house gitleaks rule `deployed-hostname` (`.gitleaks.toml`, principle "No hostname of a deployed app is committed") allows that hostname only in `config/environments/production.rb`.
  - What I changed: commit `3ff160bb` pins the fallback by its Heroku generated-hostname shape plus its SHA-256 instead. It still fails on any one-character change; I checked by changing one hex digit of the fallback, and the example failed. No literal remains in the tree.
  - Why it is still red: the pull_request scan covers `base..head`, so it still finds the literal in `cc77ceea`.
  - Ways to clear it, none taken by me:
    - (a) Squash the branch to one commit and force-push. That rewrites a pushed branch, which my rules forbid without approval.
    - (b) Add the fingerprint to `.gitleaksignore`. That is a gate-config edit (gate_integrity), and the file says entries are for rotated or fake secrets only.
    - (c) Close #372 and open a fresh branch and PR with only the final tree, as one commit.
  - The hostname is already public in production.rb, so no new exposure. But the old commit stays reachable on GitHub by its sha whichever route is taken.
- Deviation from the card's literal wording: criterion 1's fallback host is pinned by digest, not by string equality, for the reason above. The assertion is just as strict.
- Red first: this card only pins current behaviour, so the new examples were green the first time they ran against unchanged code. To show each one bites, I made temporary local changes and reverted them (git checkout). None were committed:
  - `config/environments/production.rb` changed in one go (fallback host, `raise_delivery_errors = false`, legacy password before SMTP_PASSWORD, LOG_FORMAT branch never taken, log level `'warn'`, `:memory_store`, `:async`, `:vips`, ssl exclude `start_with?('/up')`, ALLOWED_HOSTS branch off, `eager_load = false`). Then `bin/rspec spec/config/production_environment_spec.rb` printed "12 examples, 11 failures", for example the fallback-host example (then a literal compare, now a digest compare), `expected: "ActiveSupport::Cache::RedisCacheStore" got: "ActiveSupport::Cache::MemoryStore"`, `got: {"/feed" => false, "/up" => true, "/up/ready" => true}`, `expected [] to include "www.example.test" and ".example.test"`.
  - `config/routes.rb` mounting dev login in production as well: "does not mount the dev login route" printed `expected: "ActionController::RoutingError" got: "recognized"`.
  - I checked BootProbe's failure paths with a throwaway spec that was not committed: a script that raises gives `BootProbe::Failed` with the output; `exit!(0)` without the line gives `Failed` ("no PROBE_JSON line"); an earlier fake `PROBE_JSON:` line followed by later output still parses the last prefixed line.
- Values observed: every criterion matched production.rb as it is today. There were no discrepancies to stop on.
- SPEC_CLOCK: utc-midnight, month-end, year-end, leap-day all give 12 examples, 0 failures. The spec creates no dated records.
- Runtime: about 7 s for all 3 boots, run locally.
- bin/e2e: not applicable (no e2e criteria, test-only card).
- Files: `spec/support/boot_probe.rb` (new), `spec/config/production_environment_spec.rb` (new). No app-map edit needed: the `spec/config/**` glob covers it, and the check passed.
- For the reviewer:
  - `assume_ssl` is checked with `not_to be(true)`, as the card says; it reads `false` today.
  - In the plain-log boot, `structured_log` comes back nil.
  - `smtp_password` is printed only in probe output and only holds the `probe-*` dummy strings or nil. No real environment value is read, because all optional variables are unset in the child.
- 2026-12-21 orchestrator: PR 372 failed gitleaks (literal host in first commit); same tree re-pushed as one commit on card/S2F-120-production-environment-spec-r2, PR 374; 372 closed.

## Review
Reviewer, 2026-12-21, round 1 (PR 374, which replaces 372). Diff `0bb0e761..75cb5ee4` (merge-base = `origin/main` `0bb0e761`), 2 new files, no app or config change.

Verdict: approve

Findings: none blocking.

Checked:
- Criteria 1-6: every example the card names exists with that title and asserts the stated values. I ran the spec in my own worktree (`spot2fish_test_rev120`): 12 examples, 0 failures, about 13 s. Mutation check on `config/environments/production.rb` (line 97 `raise_delivery_errors` false, password precedence swapped, fallback host's TLD changed, ssl exclude `start_with?('/up')`, `attributes_for_inspect` widened, `host_authorization` line commented out): 6 of 12 failed, the 6 expected ones. Reverted.
- Fallback host (criterion 1) is pinned by Heroku hostname shape plus SHA-256, not by a literal. That is a deviation from the card's wording, recorded in `## Dev`. I accept it: the `deployed-hostname` gitleaks rule forbids the literal outside production.rb. The digest matches the value in production.rb today (`2623b669…6772`, recomputed), and any one-character change fails the example, so the pin is just as strict.
- `spec/support/boot_probe.rb` matches the fixed interface: signature and defaults; child env order (unset RAILS_ENV/RACK_ENV/`unset:`, then RAILS_ENV, then DATABASE_URL only when `test_database_url: true`, then `env:` wins); argument-array `Open3.capture2e` with `RbConfig.ruby` and `chdir: Rails.root`; `Failed` with status and output on non-zero exit and on a missing prefix; parses the last `PROBE_JSON:` line; no memoization; never prints the env. Its URL builder mirrors `spec/migrations/rollback_roundtrip_spec.rb`.
- Three class-level memoized boots, the unset list and the placeholders are exactly as the card specifies, and only dummy values are passed. No `skip`/`pending`/sleep/retry (`bin/test-hygiene` clean). RuboCop clean, `bin/app-map --check` OK (`spec/config/**` belongs to `platform`).
- Scope: test-only, nothing outside the card. No `.github/`, `script/ci/` or `bin/ci-*` change. Source is not triager/feedback/release; no new host, env read, route or surface.
- Test-driven: this card pins existing behaviour, so the tests could not be red before the code. `## Dev` records red-by-mutation for every example, and I reproduced it. Single squashed commit, no code to order against. No e2e or request test applies (nothing visible, no action).
- CI: `CI gate` on head `75cb5ee4` completed **success** (gitleaks green on this branch).

Optional:
- The PR body carries the platform's attribution block (requester's first name and GitHub login). It was not written by the developer and is outside this diff. Mentioned only against principle 12.

Review-only principles: 1 ok (no coordinates; only example.test hosts and a digest of an already-committed host) · 2 n/a · 3 n/a (no disabled checks) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a (the probe writes nothing) · 9 ok (mutation-verified, no stub of the thing under test; real production boot) · 10 n/a · 11 n/a · 12 ok (the asserted `from` address is the existing production value required by criterion 1; commit message and code comments name no one)

## QA
QA, 2026-12-21, round 1 (PR 374). Worktree `/home/user/wt/qa-S2F-120`, DB `spot2fish_test_qa120`. Tested head `75cb5ee4`; pushed one test-only commit `40bc0269` (orchestrator: re-score risk on the new head).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Mail: host, SMTP, password lookup | pass | "builds mail links on APP_HOST, else the Heroku fallback host" · "delivers mail over SMTP and raises delivery errors" · "reads the SMTP password from SMTP_PASSWORD, falling back to the legacy password". Mutants killed: perform_deliveries false, port 588, starttls false, from changed, auth `login`, delivery `:test`, address changed, APP_HOST ignored, legacy-only, SMTP_PASSWORD-only. Fallback pinned by shape + SHA-256 (accepted deviation, see Review). |
| 2 | Logging: JSON vs plain, level | pass | "logs one JSON object per line unless LOG_FORMAT=plain" · "logs at RAILS_LOG_LEVEL, info by default". Killed: level fixed, default `debug`, plain log_tags `[]`, middleware swap removed, structured flag false. **Survivor found**: plain branch using `StructuredLog.logger` passed all 12 examples. QA added "drops the JSON formatter when LOG_FORMAT=plain" (reuses existing boots), which kills it. |
| 3 | Backends | pass | "caches in Redis" · "queues jobs on Solid Queue unless ACTIVE_JOB_QUEUE_ADAPTER says otherwise" · "stores uploads on Azure and processes variants with mini_magick". Killed: `:null_store`, queue ignores env, `:local` storage. |
| 4 | HTTPS and hosts, /up exempt | pass | "forces HTTPS except for the /up health check" · "authorizes hosts only once ALLOWED_HOSTS is set, exempting /up". Killed: assume_ssl on, force_ssl off, ssl exclude never, hosts drop first, hosts cleared, host exclude always true. `if allowed_hosts.any?` -> `if true` survives, but it is equivalent: empty `config.hosts` answers any host. |
| 5 | Boot flags | pass | "loads eagerly, hides error details and inspects records by id only". Killed: consider_all_requests_local true, reloading on, report_deprecations `:log`, silence path `/up/ready`. |
| 6 | No dev login in production | pass | "does not mount the dev login route" (developer and reviewer proved red by mounting it in production). |

Independent checks:
- Env leak: ran the spec with APP_HOST, LOG_FORMAT, RAILS_LOG_LEVEL, ACTIVE_JOB_QUEUE_ADAPTER, ALLOWED_HOSTS, SMTP_PASSWORD, password, CI, RAILS_ENV=test and RACK_ENV=test exported in the parent shell. Result: 12/12 green, so `unset:` works.
- BootProbe contract: QA added `spec/config/boot_probe_spec.rb` (11 examples, no app boot; Open3 is stubbed, except `wrap`, which runs in plain Ruby). It kills 9/9 helper mutants: last-line-blind parse, first prefixed line, `include?` instead of `start_with?`, `unset:` ignored, `env:` losing, DATABASE_URL always set, exit status ignored, env echoed in the Failed message, `print` instead of `puts`. All were applied temporarily and reverted.
- Probe writes nothing to the DB. That comes from reading the script (reads only).
- SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: 24 examples, 0 failures each. No dated records.
- No flag, no UI, not iOS, no `config/mutation.yml` subject touched; nothing to run in the app or e2e.
- Gates run: `bin/verify --fast` passed; `bin/spec-for --no-system` over the card's files: 2133 examples, 0 failures; rubocop, `bin/test-hygiene`, `bin/app-map --check` clean. CI gate on `75cb5ee4`: success (Tests accompany code success). CI on `40bc0269` pending at hand-off. Full `bin/verify` not run (CI gate covers it).

Verdict: pass

## Risk
Verdict: auto_merge
- Scorer, 2026-12-21, round 1, head `40bc0269` (PR 374). History: none earlier.
- Tier low; 12 structural points (size only: 3 files, 409 lines, all under `spec/`); no hard stops, no gate paths, no migration, no flag, not iOS.
- Changed-line coverage: 100.0% (0/0 measurable lines; the diff has no `app/`, `lib/` or `config/` line), tier needs 80%.
- Tests: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session: system specs not run here, `CI gate` covers them): 5519 examples, 0 failures, 63 pending (pre-existing: Azurite not reachable). Suite line coverage 97.81%. Note: first run showed 7 failures from missing built assets (`sassc` LoadError) in the fresh worktree; I copied the gitignored `app/assets/builds` from the main checkout and the rerun was green. Environmental, not the branch.
- CI: `CI gate` on `40bc0269` completed success.
- Sanity check: test-only diff, no new public page, no coordinates, nothing to raise.
- Gaps: none.

## Release
- 2026-12-21 releaser: squash-merged PR 374 at head `40bc0269`; merge commit `63ef4573094efa338f4d69743007b32fb3e747bd`. Previous release: v251, commit `0bb0e761f40ad08a23b73c66d54782f52110e5e8` (rollback target). Test-only change, no migration, no flag. Release-watcher next.
- 2026-12-21 release-watcher: Heroku v252 released the merge (created 05:07:20Z; previous v251 / 0bb0e761). Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50732853677 (Post-deploy gate 63ef4573, success). Sentry watch since 05:07:20Z: window 1 (9 min) healthy, 6 checks; later windows were cut short by the sandbox timeout; final window 05:41Z healthy (2 checks), 34 minutes past SINCE covered. monitor.yml latest run 2026-12-20, green. Nothing undone. Status: released
