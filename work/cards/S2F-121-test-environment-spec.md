---
id: S2F-121
title: A spec pins the test-environment switches the suite and the e2e boot rely on
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-129             # the work/ideas.md entry this came from
branch: card/S2F-121-test-environment-spec
depends_on: [S2F-120]   # judge 2026-12-21: reuses spec/support/boot_probe.rb from S2F-120
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-124]     # card ids touching the same hot files (orchestrator serializes them)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check]   # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low            # last bin/risk-score verdict/tier, set by the risk scorer
pr: 383
---

## Why
`config/environments/test.rb` holds switches the whole suite depends on (I-129). Rails deprecations raise, so the next upgrade's removals fail in CI. Turnstile keys are forced blank, so specs neither call Cloudflare nor render the widget. Mail, cache and storage are test doubles. And when `E2E_REAL_BACKENDS=1` is set, a separate branch makes the Playwright journeys run on Solid Queue, Redis, SMTP and the local stub server. None of these is pinned. If an edit dropped the deprecation raise or flipped the e2e branch, CI would stay green while checking less. This card pins today's behaviour in a spec. It adds tests only.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

The levels: this card changes nothing a person sees and adds no action, so there is no e2e or request-level test. Every criterion is a unit-level example in the new file `spec/config/test_environment_spec.rb`. Criteria 1-4 read a fresh `RAILS_ENV=test` boot through `spec/support/boot_probe.rb` (S2F-120), because their inputs are environment variables. Criteria 5-6 run in-process.

1. In a test boot with `RAILS_DEPRECATIONS` unset, `config.active_support.deprecation` is `:raise`, and `Rails.application.deprecators[:rails].warn('probe')` raises `ActiveSupport::DeprecationException`. With `RAILS_DEPRECATIONS=stderr` the setting is `:stderr` and the same warn does not raise.
   Verify: unit: spec/config/test_environment_spec.rb "raises on Rails deprecations unless RAILS_DEPRECATIONS=stderr"
2. Turnstile is off in tests even if the shell sets real-looking keys. When the subprocess is started with `TURNSTILE_SITE_KEY=from-shell` and `TURNSTILE_SECRET_KEY=from-shell`, the booted app has both as `''`, `TurnstileVerifier.site_key` is blank and `TurnstileVerifier.configured?` is false.
   Verify: unit: spec/config/test_environment_spec.rb "forces Turnstile off, overriding keys from the shell"
3. A default test boot (`E2E_REAL_BACKENDS` and `CI` unset) uses the doubles. The cache store is `ActiveSupport::Cache::NullStore`. Mail `delivery_method` is `:test`, with `default_url_options` `{ host: 'example.com' }`. Active Storage uses the `:test` service. `allow_forgery_protection` is false, `consider_all_requests_local` is true and `show_exceptions` is `:rescuable`. `config.x.engagement_mail` and `config.x.public_http_caching` are false, `config.x.e2e_real_backends` is not true, `config.x.nws_base_url` is `https://nws.example.test`, `raise_on_missing_callback_actions` is true and `eager_load` is false.
   Verify: unit: spec/config/test_environment_spec.rb "uses test doubles for mail, cache, storage and outside services by default"
4. A test boot with `E2E_REAL_BACKENDS=1` switches to the real backends, on the ports given or the defaults. With `E2E_SMTP_PORT=4999`, `PORT=3999`, `E2E_STUB_PORT=4998` and `CI=1`:
   - Active Job uses `solid_queue` and the cache store is `RedisCacheStore`.
   - Caching is on (`perform_caching` true) and forgery protection is on.
   - Errors render the public pages: `consider_all_requests_local` is false and `show_exceptions` is `:all`.
   - Mail goes over `:smtp` to `127.0.0.1:4999` with `enable_starttls_auto` false and `raise_delivery_errors` true. `default_url_options` is `{ host: '127.0.0.1', port: 3999 }`.
   - `config.x.nws_base_url` is `http://127.0.0.1:4998`.
   - `config.x.engagement_mail`, `public_http_caching` and `e2e_real_backends` are true, and `log_tags` is `[:request_id]`.
   - The middleware stack includes `E2eRequestStats`.
   - The Geocoder Nominatim host is `127.0.0.1:4998` with `use_https` false.
   - `eager_load` is true (from `CI`).

   With `E2E_REAL_BACKENDS=1` and none of `E2E_SMTP_PORT`, `PORT` or `E2E_STUB_PORT` set, the defaults are SMTP port 4025, mail URL port 3000 and NWS base URL `http://127.0.0.1:4010`.
   Verify: unit: spec/config/test_environment_spec.rb "switches to Solid Queue, Redis, SMTP and the local stubs when E2E_REAL_BACKENDS=1" · "falls back to the default e2e ports"
5. Inside a typed example group (`type: :job`), and inside an untyped group tagged `:active_job`, `ActiveJob::Base.queue_adapter` is an `ActiveJob::QueueAdapters::TestAdapter`. This is the `spec/support/active_job.rb` contract.
   Verify: unit: spec/config/test_environment_spec.rb "records jobs on the :test adapter in typed and :active_job-tagged specs"
6. Outside system specs, `Rails.configuration.x.onboarding_tour_enabled` is true (the `config/initializers/abraham.rb` default). Only the system-spec hook turns it off.
   Verify: unit: spec/config/test_environment_spec.rb "leaves the onboarding tour on outside system specs"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One new file, `spec/config/test_environment_spec.rb`, already under the `platform` feature's `spec/config/**` glob in `docs/app_map.yml`, so the app map needs no edit.
- Use `BootProbe.read(rails_env: 'test', script:, env:, unset:)` from `spec/support/boot_probe.rb` (S2F-120; this card depends on it). Do not copy the pattern locally, do not add another support file and do not change the helper's interface. Lambdas and objects are reduced to booleans or strings inside the probe script. Leave `test_database_url:` false, so `TEST_DATABASE_NAME` and the worktree database stay as inherited.
- Four boots, each memoized once per run:
  - `default` (criteria 1-unset, 2, 3): with `TURNSTILE_SITE_KEY=from-shell` and `TURNSTILE_SECRET_KEY=from-shell` in `env:` for criterion 2.
  - `deprecations_stderr` (criterion 1, stderr half): `RAILS_DEPRECATIONS=stderr`.
  - `e2e` (criterion 4, given ports).
  - `e2e_default_ports` (criterion 4, defaults).
  You may merge the `deprecations_stderr` variant into `e2e_default_ports` to save a boot.
- `unset:` for every boot: `RAILS_DEPRECATIONS E2E_REAL_BACKENDS E2E_SMTP_PORT E2E_STUB_PORT PORT CI TURNSTILE_SITE_KEY TURNSTILE_SECRET_KEY` (the helper already unsets `RAILS_ENV`/`RACK_ENV` and sets `RAILS_ENV=test`). The probe must not write to the database, start Puma or connect to Redis or SMTP. `RedisCacheStore` and the SMTP settings are lazy, so reading config is enough.
- Criteria 5-6 run in-process. They describe the spec harness as it is today, so they belong in the suite and not in a subprocess.
- Pin today's values exactly. If any observed value differs from a criterion, record it in the card's Dev section and stop. Do not edit `test.rb`, `spec/support/*` or initializers.
- Add no `skip`, `pending`, retry or sleep.
- Judge: use `spec/support/boot_probe.rb` from S2F-120 (this card depends on it); do not copy the pattern locally.
- S2F-124 drops its own check of the `E2E_REAL_BACKENDS` branch of `test.rb`; this card owns it (judge).

## Out of scope
- Any change to `config/environments/test.rb`, `spec/support/*`, `config/initializers/*` or `e2e/`.
- The system-spec onboarding hook itself (already exercised by `spec/system/onboarding_tour_spec.rb`).
- Production and development (S2F-120, S2F-122).
- `.github/`, `bin/verify`, gate scripts, `.claude/` and `spec/coverage/floor.rb`.

## Notes for the developer
- Files: new `spec/config/test_environment_spec.rb` (uses `spec/support/boot_probe.rb` from S2F-120). Read `config/environments/test.rb`, `app/services/turnstile_verifier.rb` (`site_key`, `secret_key`, `configured?`), `spec/support/active_job.rb`, `spec/support/onboarding_tour.rb`, `config/initializers/abraham.rb` and `e2e/support/request_stats.rb` (`E2eRequestStats`).
- `test.rb` assigns `ENV['TURNSTILE_*'] = ''` while it boots, so the parent RSpec process already has blank values. Criterion 2 is only meaningful in a subprocess started with non-blank values.
- Criterion 1 runs in a subprocess and not in-process, so a developer who runs the suite with `RAILS_DEPRECATIONS=stderr` during an upgrade still gets a green spec.
- The `e2e` boot requires `e2e/support/request_stats.rb` and patches the Geocoder Nominatim lookup in `after_initialize`, so read the Geocoder values after boot (`Geocoder.config.use_https`, `Geocoder.config.nominatim[:host]` or the equivalent the gem exposes).
- With `CI=1` the `e2e` (given ports) boot eager-loads (about 5-10 s). Keep `CI` unset in the other boots.
- Invariants: no spot privacy, feed, Skipper caps or `ensure_eula!` surface is touched. Prosopite does not apply.
- I-090 lists `RAILS_DEPRECATIONS`, `E2E_REAL_BACKENDS`, `E2E_SMTP_PORT`, `E2E_STUB_PORT`, `PORT` and the `TURNSTILE_*` keys as untested. Once this card merges, they have specs. Tell the I-090 inventory card's developer, if it is in flight.

## Log
- 2026-12-21 refiner: created from I-129 (test-environment half)
- 2026-12-21 judge: revise (gate 1 round 1): (1) 7 criteria, cap is 6: merge 4+5 (E2E_REAL_BACKENDS switches to the real backends, on the given ports or the defaults), keeping both example names as Verifies. (2) Replace the 'copy the pattern locally if no helper' decision with the shared `spec/support/boot_probe.rb` from S2F-120; judge set depends_on [S2F-120]. Otherwise sound: test-only, criteria 6-7 in-process describe today's harness without editing spec/support or test.rb; flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): merged 4+5 into one criterion (E2E_REAL_BACKENDS on the given ports or the defaults), now 6 criteria with both example names kept; replaced the local-copy decision with `BootProbe.read` from S2F-120's `spec/support/boot_probe.rb`; overlaps [S2F-124] (same test.rb variables, owned here).
- 2026-12-21 judge: approve (gate 1 round 2): 6 observable criteria, BootProbe.read from S2F-120 (depends_on set), owns the E2E_REAL_BACKENDS branch of test.rb; 4 boots max (3 if merged), test_database_url false; criteria 5-6 in-process describe today's harness without editing spec/support. flag none, hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/383, branch `card/S2F-121-test-environment-spec`, head `b85e7060`, one commit off `origin/main` at `63ef4573` (S2F-120 merged). Assigned to scottmascio2115; no review requested.
- Quick checks passed (2026-12-21): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/rubocop` on the new file, `bin/test-hygiene`, `bin/app-map --check`. `yarn test` was not run (no change under `app/javascript/`). gitleaks is not installed locally. I checked the file by hand against the `.gitleaks.toml` rules: it uses only 127.0.0.1, example.com and nws.example.test.
- CI gate on head `b85e7060`: **green**. All 18 applicable checks succeeded, including RSpec non-system and system, Playwright and gitleaks.
- Red first: this card only pins current behaviour, so the examples were green the first time they ran against unchanged code. To show each one bites, I broke the code temporarily, then reverted with `git checkout` (nothing committed):
  - Changes in `config/environments/test.rb`, made in one go:
    - deprecation set to `:stderr` unconditionally
    - Turnstile `= ''` changed to `||= ''`
    - `:memory_store` instead of `:null_store`
    - default SMTP port 4026
    - e2e `show_exceptions = :rescuable`
  - Changes to the harness:
    - `spec/support/active_job.rb`: the include line removed
    - `config/initializers/abraham.rb`: the tour default set to false
  - Result: `bin/rspec spec/config/test_environment_spec.rb` printed "8 examples, 6 failures". The output included:
    - `to include {"turnstile_site_key_env" => "", ... "turnstile_configured" => false}` (got `"from-shell"`)
    - `to include {"deprecation" => "raise", "deprecation_raised" => true}`
    - `to include {"cache_store" => "ActiveSupport::Cache::NullStore"}` (got MemoryStore)
    - e2e: `-"show_exceptions" => "all" / +"show_exceptions" => "rescuable"`
    - defaults: `-"smtp_port" => 4025 / +"smtp_port" => 4026`
    - onboarding: `expected true`
    - the `:active_job` example: `expected #<...ExampleGroups::...> to be a kind of ActiveJob::TestHelper`. That last failure appeared only after I added the TestHelper assertion (see the first deviation below).
  - The typed (`type: :job`) half comes from rspec-rails itself, so I could not break it locally.
- Deviations from the card's wording. No observed value differs from a criterion.
  1. Criterion 1 names `Rails.application.deprecators[:rails]`. Rails 8.1 has no `:rails` key: the lookup is nil, so the probe failed with `private method 'warn' called for nil`. The registered keys start with `:railties`, and `Rails.deprecator` is `deprecators[:railties]` (checked with `equal?`). The probe uses `Rails.deprecator.warn('probe')`. The behaviour is as specified: it raises `ActiveSupport::DeprecationException` by default and does not raise with `RAILS_DEPRECATIONS=stderr`.
  2. Criterion 5: in Rails 8.1 the test environment's default `config.active_job.queue_adapter` is already `:test`. I checked an untyped, untagged group: the adapter is `TestAdapter` and the group does not include `ActiveJob::TestHelper`. So an adapter assertion alone stays green when `spec/support/active_job.rb` is deleted. Each of the two examples therefore also asserts `expect(self).to be_a(ActiveJob::TestHelper)`, which is what the support file actually provides (`have_enqueued_job`, `perform_enqueued_jobs`). With this assertion, the tagged example fails when the support line is removed.
  3. Geocoder settings are read as `Geocoder.config[:use_https]` and `Geocoder.config[:nominatim]&.[](:host)`. The default boot has no `:nominatim` key, so the method form raised. The default-ports e2e boot also pins the Nominatim host `127.0.0.1:4010`, the same `E2E_STUB_PORT` default.
- Boots: 3 boots, each memoized (`default`, `e2e`, `e2e_default_ports`, which also carries `RAILS_DEPRECATIONS=stderr`). `test_database_url:` is left false. The file takes about 10 s locally, most of it the `CI=1` eager-load boot.
- SPEC_CLOCK: utc-midnight, month-end, year-end and leap-day each gave 8 examples, 0 failures. The spec creates no dated records.
- bin/e2e: not applicable (no e2e criteria; the card makes no change a person can see).
- Files: `spec/config/test_environment_spec.rb` (new). No app-map edit was needed.
- For the reviewer:
  - The comment in `spec/support/active_job.rb` says untagged specs "would run enqueued jobs for real on the :async adapter". That is out of date in Rails 8.1. I left it alone, because `spec/support/*` is out of scope.
  - I-090: `RAILS_DEPRECATIONS`, `E2E_REAL_BACKENDS`, `E2E_SMTP_PORT`, `E2E_STUB_PORT`, `PORT` and `TURNSTILE_*` now have specs once this merges. The I-090 inventory card's developer should be told.

## Review
- Round 1 (2026-12-21), reviewer on `origin/main` 63ef4573 .. head b85e7060 (merge-base 63ef4573; one commit, one new file `spec/config/test_environment_spec.rb`).

Verdict: approve

No blocking findings.

Checked:
- All six criteria have an example with the name the card gives. I ran it in a detached worktree: 8 examples, 0 failures. Rubocop clean, `bin/app-map --check` OK, and the file belongs to `platform` through `spec/config/**`.
- Mutation check: I set deprecation to `:stderr` unconditionally, dropped `use_https: false` from the e2e Geocoder config, removed the middleware line and removed the `:active_job` include from `spec/support/active_job.rb`. The spec went to 3 failures (deprecation, e2e and the tagged `:active_job` example). I reverted everything afterwards.
- `BootProbe.read` is used as the card says: `test_database_url:` is false, `unset:` lists all 8 names and there are 3 memoized boots (the stderr variant is merged into `e2e_default_ports`, which the card allows). There is no helper copy, no skip, pending, retry or sleep, and nothing outside the one spec file.
- Deviations: `Rails.deprecator` replaces `deprecators[:rails]`, because Rails 8.1 has no `:rails` key. The `ActiveJob::TestHelper` assertion was added because the adapter is `:test` in Rails 8.1 even without the support file, so the adapter check alone could not fail. Both are explained in `## Dev`, both make the check stronger, and neither changes a pinned value.
- CI gate on b85e7060: completed/success. The diff does not touch `.github/`, `script/ci/` or `bin/ci-*`.
- Test-driven: this card adds tests only and no code. `## Dev` records how each example was made to fail by temporarily breaking the code. The card says no e2e or request test is needed (no user-visible change, no action, no new route).
- Untrusted input: the idea source is not triager, feedback or release. There is no new host (only 127.0.0.1, example.com and nws.example.test inside the child boot), no credential read, no route and no logging.

Optional:
- The comment in `spec/support/active_job.rb` about the `:async` adapter is out of date in Rails 8.1, as `## Dev` says. It belongs on a later card, because `spec/support/*` is out of scope here.
- In the e2e example, an `include` failure hides the separate `E2eRequestStats` assertion that follows it. `aggregate_failures` would report both. This does not block.

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disabled checks) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (the examples fail against broken code, and nothing is stubbed: the real boot runs in a child process) · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1 (2026-12-21) pass, on head 8506c018 (b85e7060 + one QA test-only commit).

Worktree `/home/user/wt/qa-S2F-121` (detached on the branch), test DB `spot2fish_test_qa121`. No UI, flag, iOS or e2e surface (card: tests only), so no app run or screenshots.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Deprecations raise unless `RAILS_DEPRECATIONS=stderr` | pass | "raises on Rails deprecations unless RAILS_DEPRECATIONS=stderr"; fails when the default is forced to `:raise` and fails when it is forced to `:stderr`. `Rails.deprecator` replaces `deprecators[:rails]` (Rails 8.1 has no `:rails` key), as `## Dev` explains. |
| 2 | Turnstile forced off over shell keys | pass | "forces Turnstile off, overriding keys from the shell"; fails when either the site-key or the secret-key `= ''` is changed to `||= ''`. |
| 3 | Default boot uses the doubles | pass | "uses test doubles for mail, cache, storage and outside services by default"; each of 13 single-value faults (cache, delivery, mail host, storage, forgery, requests_local, show_exceptions, engagement_mail, public_http_caching, nws url, missing-callback, eager_load always/never) fails it. QA added "keeps the e2e-only backends, middleware and Geocoder stub out of the default boot" (see below). |
| 4 | `E2E_REAL_BACKENDS=1` real backends, given and default ports | pass | "switches to Solid Queue, Redis, SMTP and the local stubs when E2E_REAL_BACKENDS=1" and "falls back to the default e2e ports". 27 faults all fail an example: queue, cache, perform_caching, forgery, requests_local, show_exceptions, delivery, raise_delivery, smtp address, starttls, url host, log_tags, middleware, e2e flag, Geocoder https, each default port (4025, 3000, 4010 for NWS and Geocoder) and each port variable being ignored (literal instead of ENV). |
| 5 | `:test` adapter + TestHelper in typed and `:active_job` groups | pass | "records jobs on the :test adapter ..." (2 examples); the tagged example fails when the `spec/support/active_job.rb` include is removed. Breaking the typed half would need a change to rspec-rails itself, so it is not mutated here. |
| 6 | Tour on outside system specs | pass | "leaves the onboarding tour on outside system specs"; fails when the `abraham.rb` default is false. |

Other checks:
- Mutation sweep: 44 one-line faults across `config/environments/test.rb`, `spec/support/active_job.rb` and `config/initializers/abraham.rb`; every fault was caught by a named example. All files were restored, and `git status` was clean afterwards.
- Env isolation: the file stays green (8/8) when the parent shell has `CI=1 RAILS_DEPRECATIONS=stderr PORT=1234 E2E_SMTP_PORT=1 E2E_STUB_PORT=2 TURNSTILE_SITE_KEY=x TURNSTILE_SECRET_KEY=y`, so the `unset:` list really isolates the child boots.
- Gap closed (QA test, commit 8506c018, pushed): nothing checked that e2e-only pieces stay inside the `if real_backends` branch. Moving `E2eRequestStats`, `log_tags`, `perform_caching` or a Geocoder stub host out of the branch went unnoticed. The new example reuses the memoized default boot, so it adds no boot. Each of those moves, plus moving `:solid_queue` out, now fails it. Proof: I moved each line out of the branch, ran the spec and reverted, nothing committed. Observed default values: `perform_caching` is nil, not false, and `config.x.e2e_real_backends` is an empty OrderedOptions; the card's "not true" wording fits both.
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: each run gave 9 examples, 0 failures. The spec creates no dated records.
- Gates: on b85e7060, `CI gate`, `RSpec`, `Tests accompany code` and `Changed JS lines are tested` were all green. No `config/mutation.yml` subject is touched. `CI gate` on 8506c018 was still in progress when this was written. Locally: `bin/rubocop` and `bin/test-hygiene` were clean on the file, `bin/tests-accompany-code`: no behaviour change.
- Ran: `bin/verify --fast` (passed) and `bin/spec-for` (2142 examples, 0 failures, 63 pending in other spec files). Full `bin/verify` was not run; CI gate covers it.
- Test-only commit pushed (8506c018): the orchestrator should re-score risk on the new head.

Verdict: pass

## Risk
History: none earlier.

Verdict: auto_merge

- Head 8506c018, tier low, 6 structural points (size only), 1 file, 190 lines; the file is a new spec, `spec/config/test_environment_spec.rb`. No app/ or lib/ lines changed.
- Changed-line coverage 100.0% (0/0 executable lines); tier needs 80%.
- Ran `spec/config/test_environment_spec.rb` in `/home/user/wt/risk-S2F-121`: 9 examples, 0 failures. I did not run the full suite: the diff has no executable app code, and QA and CI already ran it. System specs were not run here and rely on CI gate.
- `bin/risk-score` exit 0 (auto_merge).
- CI gate on 8506c018: completed, success.
- Gaps: 0. Hard stops: none.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 383), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
