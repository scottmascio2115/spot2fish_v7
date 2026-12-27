---
id: S2F-124
title: Specs pin what each boot-time environment variable does when set, unset or mistyped (Sentry, queue, Puma, database name, cable)
status: released 
idea: I-090
branch: card/S2F-124-boot-env-specs
depends_on: [S2F-120]   # judge 2026-12-21: reuses spec/support/boot_probe.rb from S2F-120
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-121, S2F-122]   # judge 2026-12-21: same env vars; this card drops the boot checks they own
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low
pr: 384
---

## Why
Some variables are read only while the app or Puma boots, so no spec that runs inside the
already-booted test process can see what they do. These have no spec at all:
`SENTRY_DSN`, `SENTRY_TRACES_SAMPLE_RATE`, `SOLID_QUEUE_SHUTDOWN_TIMEOUT`,
`JOB_THREADS`, `JOB_CONCURRENCY`, `TEST_DATABASE_NAME`, `PORT` and `PIDFILE` in `config/puma.rb`,
and `E2E_REAL_BACKENDS` in `config/cable.yml`. (`SOLID_QUEUE_IN_DEV` is pinned by S2F-122 and
the `E2E_*`/`PORT` branch of `config/environments/test.rb` by S2F-121.) Bad values are coerced without a word: a typo in the shutdown timeout
gives 0 seconds, and the Sentry sample rate has no range check. Idea I-090, part 3
(boot-time half). This card pins today's behaviour and does not change it.

## Acceptance criteria
No page changes, so there is no e2e level. "Boot probe" means `BootProbe.read` from
`spec/support/boot_probe.rb` (S2F-120): a fresh `bin/rails runner` subprocess with the given
environment (see Design decisions).

1. `SOLID_QUEUE_SHUTDOWN_TIMEOUT` (boot probe, `RAILS_ENV=test`): unset gives
   `config.solid_queue.shutdown_timeout` = 15 seconds; `30` gives 30 seconds; `abc` gives 0
   seconds. The last is pinned as today's behaviour and the example's description says it is
   a known gap.
   Verify: unit: `spec/config/boot_env_spec.rb` "SOLID_QUEUE_SHUTDOWN_TIMEOUT: defaults, honours a number, and today turns a typo into 0 seconds"
2. ERB-rendered YAML (rendered in-process with ENV stubbed, then YAML-parsed; no boot):
   - `config/queue.yml`: with nothing set the worker has `threads: 3, processes: 1`; with
     `JOB_THREADS=5` and `JOB_CONCURRENCY=2` it has `5` and `2`; with `JOB_CONCURRENCY=abc`
     the rendered value is pinned as whatever YAML gives (expected: the string `"abc"`,
     known gap).
   - `config/cable.yml`: rendered with and without `E2E_REAL_BACKENDS=1`, the `test` entry
     picks the branch its ERB names (adapter and URL key as observed today).
   Verify: unit: `spec/config/boot_env_spec.rb` "queue.yml sizes the worker from JOB_THREADS and JOB_CONCURRENCY" · "cable.yml switches the test adapter on E2E_REAL_BACKENDS"
3. `TEST_DATABASE_NAME` (in-process ERB render of `config/database.yml`, the way the pool
   check in `spec/config/puma_config_spec.rb` renders it): when set, the `test` database
   is that name; when unset, it is `spot2fish_test_<sanitised folder>` if `.git` is a file
   (worktree) and `spot2fish_clone_test` otherwise.
   Verify: unit: `spec/config/boot_env_spec.rb` "TEST_DATABASE_NAME overrides the per-worktree test database name"
4. Sentry, two boot probes (`RAILS_ENV=test`), each reading DSN, sending and tracing values
   in one boot:
   - `SENTRY_DSN` unset gives `Sentry.configuration.dsn` nil and
     `Sentry.configuration.sending_allowed?` false, so nothing is sent. Set to a placeholder
     DSN on a reserved `.invalid` host, the DSN is parsed and sending is allowed. The probe
     sends no event.
   - `SENTRY_TRACES_SAMPLE_RATE=abc` gives `traces_sample_rate` 0.0 (no tracing).
     `SENTRY_TRACES_SAMPLE_RATE=10` is pinned at whatever the booted app reports: the
     configured value and `tracing_enabled?`. Code reading says 10.0, but sentry-ruby may
     reject or clamp it, so assert what is observed and write it in the card's Dev log. If
     the SDK raises at boot, pin that `BootProbe::Failed` is raised with that error. The
     existing 10% default example is kept unchanged.
   Verify: unit: `spec/initializers/sentry_spec.rb` "SENTRY_DSN: absent leaves Sentry unable to send; present enables it" · "SENTRY_TRACES_SAMPLE_RATE: a non-number disables tracing; an out-of-range number is passed through as observed"
5. `PORT` and `PIDFILE` in `config/puma.rb` (extend the existing Puma probe's JSON in
   `spec/config/puma_config_spec.rb` with `binds` and `pidfile`; that probe evaluates
   `config/puma.rb` with `ruby -e`, not `rails runner`, so it does not use `BootProbe`):
   unset gives bind `tcp://0.0.0.0:3000` and no pidfile; `PORT=4567` binds there;
   `PIDFILE=tmp/pids/probe.pid` sets that pidfile. The existing examples still pass
   unchanged.
   Verify: unit: `spec/config/puma_config_spec.rb` "binds to PORT (default 3000) and writes PIDFILE only when set"

## Design decisions
- Boot probe: `BootProbe.read(rails_env: 'test', script:, env:, unset:)` from
  `spec/support/boot_probe.rb` (S2F-120; this card depends on it). Do not add a second
  helper, do not parse the last stdout line yourself and do not change the helper's
  interface. `unset:` lists every variable under test (`SOLID_QUEUE_SHUTDOWN_TIMEOUT
  SENTRY_DSN SENTRY_TRACES_SAMPLE_RATE`), so the CI job's own values do not leak in. Leave
  `test_database_url:` false so a test-env boot finds its inherited database.
- Keep subprocess boots few. Each example boots once per distinct environment, and one
  boot may read several values (e.g. the Sentry DSN-set probe also reads the rate). Aim
  for 5 or fewer boots across the card (shutdown timeout x3 can share the Sentry boots:
  e.g. default, `30` + DSN set + rate `abc`, `abc` + rate `10`).
- Use in-process ERB rendering (no boot) for the YAML files (`queue.yml`, `database.yml`,
  `cable.yml`), with ENV stubbed the way `spec/helpers/heic_and_analytics_helper_spec.rb`
  does (`allow(ENV).to receive(:fetch).and_call_original` plus specific `.with`). Never
  assign `ENV[...]=` in the test process: the suite runs in random order.
- The Sentry DSN placeholder uses a reserved `.invalid` host, so nothing can resolve it.
  Webmock does not apply in a subprocess, so the probe sends no event.
- Pinned gaps (criteria 1, 2, 4) are written as positive expectations of today's result,
  with "known gap, see I-090 notes" in the example description. They are not `pending`.
- Judge: the boot probe is `spec/support/boot_probe.rb` from S2F-120 (prefix `PROBE_JSON:` parsing), not a second helper with last-line parsing; this card depends on S2F-120.
- Judge: SOLID_QUEUE_IN_DEV belongs to S2F-122 and the E2E_REAL_BACKENDS/E2E_SMTP_PORT/E2E_STUB_PORT/PORT branch of test.rb to S2F-121; this card keeps only the in-process `config/cable.yml` render for E2E_REAL_BACKENDS.

## Out of scope
- Fixing any coercion (shutdown timeout, sample rate, JOB_CONCURRENCY). Each becomes its
  own idea.
- `RAILS_DEPRECATIONS`, `APP_HOST`, `SMTP_PASSWORD`, `RAILS_LOG_LEVEL`, `LOG_FORMAT`,
  `ACTIVE_JOB_QUEUE_ADAPTER`, `ALLOWED_HOSTS` wiring: I-129's cards (production/test
  environment specs).
- Runtime reads (Turnstile, Google keys, APNs, YouTube): S2F-125.
- Touching `.github/`, `bin/verify`, gate scripts, `.claude/`, `config/` or app code.
  Skipping or deleting any test.

## Notes for the developer
- Files: `config/application.rb` (shutdown timeout), `config/queue.yml`,
  `config/database.yml`, `config/cable.yml`,
  `config/initializers/sentry.rb`, `config/puma.rb`. Existing patterns:
  `spec/config/puma_config_spec.rb` (subprocess probe, database.yml pool render) and
  `spec/initializers/sentry_spec.rb`.
- `spec/config/**` and `spec/initializers/**` already belong to the `platform` feature.
  `spec/support/` is not a watched path. No `docs/app_map.yml` change.
- Only a spec under `spec/` changes, so the changed-lines coverage gate has nothing to
  measure. The Ruby coverage floor is unaffected (config files are not measured).
- Check `bin/flake-detect rspec --runs 5 -- spec/config/boot_env_spec.rb
  spec/initializers/sentry_spec.rb spec/config/puma_config_spec.rb` before handing over:
  subprocess specs must not depend on order or on the caller's env.
- Invariants: no requests, so N+1, spot privacy, feed seed/anchor and Skipper caps do not
  apply.

## Log
- 2026-12-21 refiner: created from I-090 (part 3, boot-time variables).
- 2026-12-21 judge: revise (gate 1 round 1): (1) 8 criteria, cap is 6, and two duplicate other cards: drop criterion 4 (SOLID_QUEUE_IN_DEV, S2F-122 criterion 1) and the boot-probe half of 5 (test.rb E2E branch, S2F-121 criteria 4-5); fold the cable.yml render into criterion 2 (ERB renders); merge 6+7 (Sentry DSN and sample rate, one boot). (2) Use S2F-120's `spec/support/boot_probe.rb` instead of a new helper that parses the last stdout line; judge set depends_on [S2F-120] and overlaps [S2F-121, S2F-122]. Otherwise sound: pinned gaps are positive expectations, ENV stubbed never assigned, .invalid DSN, no app/config edit; flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): dropped criterion 4 (SOLID_QUEUE_IN_DEV, owned by S2F-122) and the test.rb boot half of 5 (owned by S2F-121); folded the cable.yml render into the ERB criterion; merged 6+7 (Sentry DSN and sample rate); probe is now `BootProbe.read` from S2F-120's `spec/support/boot_probe.rb` (the Puma probe stays `ruby -e`). Now 5 criteria, every remaining example name kept as a Verify; one new example name for cable.yml.
- 2026-12-21 judge: approve (gate 1 round 2): 5 observable criteria, duplicates with S2F-121/S2F-122 removed, BootProbe from S2F-120 for the Rails boots (Puma probe stays ruby -e), ENV stubbed never assigned, .invalid DSN and no event sent, pinned gaps are positive expectations with 'known gap' in the description. flag none, hard_stop [].

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/384 (branch `card/S2F-124-boot-env-specs`, head 84877fd3, one commit off origin/main 63ef4573). Worktree `/home/user/wt/S2F-124`, test DB `spot2fish_test_s2f124`.
- Quick checks passed 2026-12-21: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/app-map --check`, `bin/test-hygiene`. `SPEC_CLOCK` utc-midnight/month-end/year-end/leap-day: 44 examples, 0 failures each. `bin/flake-detect rspec --runs 5 -- spec/config/boot_env_spec.rb spec/initializers/sentry_spec.rb spec/config/puma_config_spec.rb`: same result every run.
- CI gate on head 84877fd3: green (completed success, 2026-12-21).
- e2e: none (no page change; card says no e2e level).
- Red first: this card only pins existing behaviour, so there is no missing behaviour to fail on, and the specs were committed in one `test(S2F-124)` commit. Instead, each new example was shown to fail under a temporary behavioural fault in the config file it covers (faults reverted, `git checkout config`):
  - `bin/rspec spec/config/boot_env_spec.rb` with shutdown timeout `.to_i.nonzero? || 15` -> `expected: {"config" => 0, "solid_queue" => 0}` (SOLID_QUEUE_SHUTDOWN_TIMEOUT example)
  - queue.yml `JOB_THREADS` default 4 -> `expected ... "threads" => 4} to include {"threads" => 3}` (both queue.yml examples); `JOB_CONCURRENCY ... .to_i` -> `to include {"processes" => "abc"}`
  - cable.yml channel prefix changed -> `expected: {"adapter" => "redis", "channel_prefix" => "spot2fish_clone_e2e", ...}`; `== '1'` -> `.present?` -> "cable.yml takes only \"1\" as on" fails
  - database.yml without `.downcase` -> `expected: "spot2fish_test_card_42_review"`
  - sentry.rb rate `.clamp(0.0, 1.0)` -> `expected {... "traces_sample_rate" => 1.0, "tracing_enabled" => true} to include {"traces_sample_rate" => 10.0, "tracing_enabled" => false}`
  - puma.rb `port 3000` -> `to include {binds: ["tcp://0.0.0.0:4567"]}`; `pidfile ENV.fetch('PIDFILE', 'tmp/pids/server.pid')` -> `to include {pidfile: nil}`
  - Equivalent fault noted: making the initializer skip `config.dsn = ENV.fetch('SENTRY_DSN', nil)` outside production changes nothing, because sentry-ruby itself defaults `dsn` from `ENV['SENTRY_DSN']`.
- Observed for criterion 4 (sentry-ruby 7.3.0): `SENTRY_TRACES_SAMPLE_RATE=abc` -> `traces_sample_rate` 0.0. `SENTRY_TRACES_SAMPLE_RATE=10` with a DSN set -> no boot error, configured 10.0 (not clamped), `sending_allowed?` true but `tracing_enabled?` false (the SDK's `valid_sample_rate?` rejects values outside 0..1). So a rate typed as a percentage silently turns tracing off. Pinned as a known gap.
- Boots: 5 `bin/rails runner` subprocesses (3 for the shutdown timeout in boot_env_spec, 2 memoized Sentry boots shared by both Sentry examples; Sentry boots also unset SOLID_QUEUE_SHUTDOWN_TIMEOUT). The DSN boot also carries rate 10; the DSN-unset boot carries rate abc.
- Files changed: `spec/config/boot_env_spec.rb` (new), `spec/initializers/sentry_spec.rb` (new `boot-time variables` group; existing 10% example unchanged), `spec/config/puma_config_spec.rb` (probe JSON gains `binds`/`pidfile`, `PORT`/`PIDFILE` added to the cleared list, one new example). No app_map change (spec/config and spec/initializers already belong to `platform`).
- For the reviewer: (1) database.yml render stubs `Rails.root` to a non-existent `/tmp/worktrees/Card-42.Review` so the worktree name does not depend on the CI checkout folder; the source is read before the stub (`let!`). (2) Pre-existing, not changed by this card: `puma_config_spec.rb` "matches the job thread count the queue is configured with" renders queue.yml with the caller's `JOB_THREADS`, so it fails if the shell sets `JOB_THREADS` (seen when running the files with conflicting env set; all new examples were immune). Candidate for its own small idea.

## Review
History: round 1 (this one).

Verdict: approve

Reviewed `git diff 63ef4573 84877fd3` (merge-base = origin/main 63ef4573, head 84877fd3; one commit, 3 spec files, no app/config change). `CI gate` on 84877fd3: completed, success.

Findings: none.

What I checked, in a review worktree with its own test DB:
- All 5 criteria are implemented with the named example descriptions. 44 examples, 0 failures in the three files. Run again with a hostile shell (`SENTRY_DSN`, `SOLID_QUEUE_SHUTDOWN_TIMEOUT=7`, `JOB_CONCURRENCY=9`, `E2E_REAL_BACKENDS=1`, `REDIS_URL`, `PORT=9999`, `PIDFILE` all set): still green, so neither the caller's env nor CI's env leaks in.
- I ran my own fault injections, each reverted afterwards, and each was caught: sample rate `.clamp(0.0, 1.0)`; `config.dsn = nil`; shutdown timeout `.nonzero? || 15`; puma `pidfile` defaulted; `JOB_CONCURRENCY ... .to_i`; database.yml without `.downcase`; cable.yml `== '1'` changed to `.present?`. The Dev log's red-first evidence by fault injection is accurate. The card only pins existing behaviour, so a single test-only commit is right (there is no code to come before it).
- Design decisions followed. `BootProbe.read` is used unchanged, with `unset:` covering the variables under test and `test_database_url` left false. ENV is stubbed and never assigned. The DSN host is `.invalid`. 5 subprocess boots (Sentry boots memoized across both examples, which does not depend on order). The Puma probe stays `ruby -e`, gaining `PORT`/`PIDFILE` in its cleared list. The existing 10% sampling example is unchanged. Known gaps are positive expectations with "known gap, see I-090 notes" in the description.
- Scope: only `spec/` changes. Nothing under `config/`, `.github/`, `bin/` or app code. No tests skipped, deleted or loosened. rubocop clean; `bin/app-map --check` OK (spec/config and spec/initializers already belong to `platform`). Idea I-090 is `Source: maintainer`, so check 7 does not apply. No new route, host, credential read or logging.

Optional:
- The DSN-set Sentry boot starts the SDK's transport against `sentry.invalid`. No event is captured, and the host cannot resolve, so this is harmless. A comment saying so (or `config.send_client_reports` noted as irrelevant) would save the next reader from checking.
- The extra examples "gives every environment the same worker" and "takes only \"1\" as on" go beyond the criteria's wording, but they are spec-only and in the card's spirit. Fine to keep.
- The pre-existing `JOB_THREADS` leak in `puma_config_spec.rb` "matches the job thread count..." (Dev note 2) deserves its own small idea.

Review-only principles: 1 ok (no coordinates; DSN placeholder only) · 2 n/a · 3 ok (no disables added) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (each new example fails under a behavioural fault in its config file, checked by the reviewer; stubs replace ENV/Rails.root inputs, not the code under test) · 10 n/a · 11 n/a (no UI) · 12 ok

## QA
History: round 1 (this one), 2026-12-21, on 84877fd3; QA test commit 5ccb9aeb pushed (tests only, so risk is re-scored on the new head).

Worktree `/home/user/wt/qa-S2F-124` (detached), test DB `spot2fish_test_qa124`. I wrote down how to prove each criterion before reading the specs: run the named example, then break the config file in a way the dev and reviewer did not try, and expect a failure. Every fault below was reverted with `git checkout config`.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | SOLID_QUEUE_SHUTDOWN_TIMEOUT 15 / 30 / abc→0 | pass | `spec/config/boot_env_spec.rb` "SOLID_QUEUE_SHUTDOWN_TIMEOUT: defaults, honours a number, and today turns a typo into 0 seconds (known gap...)" passes. Fault: default 15→14 in application.rb gives 1 failure. Passes with `SOLID_QUEUE_SHUTDOWN_TIMEOUT=7` in the shell. |
| 2 | queue.yml threads/processes, JOB_CONCURRENCY=abc; cable.yml E2E_REAL_BACKENDS | pass | "queue.yml sizes the worker..." and "cable.yml switches the test adapter on E2E_REAL_BACKENDS" pass. Faults: `JOB_CONCURRENCY` default 1→2 fails the sizing example; cable `if`→`unless` fails both cable examples. Passes with `JOB_CONCURRENCY=9 E2E_REAL_BACKENDS=1 REDIS_URL=...` in the shell. |
| 3 | TEST_DATABASE_NAME override; worktree vs main-checkout name | pass | "TEST_DATABASE_NAME overrides the per-worktree test database name" passes. Fault: `File.file?`→`File.exist?` fails it. QA added: real-disk examples "names a linked worktree (.git is a file) after its folder" / "keeps the shared name in the main checkout (.git is a directory)" (no `File.file?` stub; the second fails under the `File.exist?` fault). Also added "an empty TEST_DATABASE_NAME still counts as set and leaves the test database unnamed (known gap...)": fails under a `.presence` fix. |
| 4 | SENTRY_DSN unset/set; SENTRY_TRACES_SAMPLE_RATE abc / 10 | pass | Both examples in `spec/initializers/sentry_spec.rb` "boot-time variables" pass, and the existing 10% example is unchanged. Faults: rate `.to_f.nonzero? \|\| 0.1` fails the rate example; `enabled_environments = %w[production]` fails both. Passes with `SENTRY_DSN`/`SENTRY_TRACES_SAMPLE_RATE=0.7` in the shell. Observed (sentry-ruby 7.3.0): rate 10 is kept as 10.0, but `tracing_enabled?` is false. |
| 5 | Puma PORT / PIDFILE | pass | `spec/config/puma_config_spec.rb` "binds to PORT (default 3000) and writes PIDFILE only when set" passes, and the existing examples pass. Faults: bind host 0.0.0.0→127.0.0.1 and a constant pidfile each fail it. QA added: "refuses to load with a PORT that is not a number, rather than binding somewhere else" (Puma's `Integer()` raises); it fails under a fallback-to-3000 fault. Passes with `PORT=9999 PIDFILE=/tmp/x.pid WEB_CONCURRENCY=4` in the shell. |

Other checks:
- `SPEC_CLOCK` set to utc-midnight, month-end, year-end and leap-day: 44/44 each (no dated records). New QA examples: 20/20 under leap-day. `bin/flake-detect rspec --runs 3` over the three files: same result every run.
- Flag: none. iOS: false. There is no UI, so no app run or screenshots.
- `bin/tests-accompany-code` reports no app/lib change (spec-only). Changed-lines coverage has nothing to measure. No `config/mutation.yml` subject is touched. `bin/test-hygiene` clean, rubocop clean on the changed specs.
- Unhappy-path observations (no criterion covers them; suggested as follow-up ideas, not failures): `TEST_DATABASE_NAME=""` renders `database: nil`, so the test env silently falls back to the Postgres default database for the user (now pinned as a known gap). `PORT=70000` loads without complaint and fails only at bind.
- Ran: `bin/verify --fast` (passed); `bin/spec-for` (it maps the card's config files as global changes and points to the full run, which `CI gate` on 5ccb9aeb provides; it maps no specs to the spec-only diff, so the three spec files were run directly). The full `bin/verify` was not run, per the loop rule.

Verdict: pass

## Risk
History: round 1 (this one), head 5ccb9aeb.

Verdict: auto_merge

- Tier: low. Structural points: 6 (size, 3 files, 248 lines, all under `spec/`). No hard stops. Exit code 0.
- Changed-line coverage: 100% (0/0 measurable lines; spec-only diff), tier needs 80%.
- Specs: ran the three mapped files (`spec/config/boot_env_spec.rb`, `spec/initializers/sentry_spec.rb`, `spec/config/puma_config_spec.rb`) in the risk worktree, green. Full `bin/rspec` not run: the diff touches no app, config or lib file, so mapped specs are the whole exposure; `CI gate` covers the full suite.
- CI: `CI gate` on 5ccb9aeb completed, success.
- Sanity check: no new route, public page, coordinates, credentials or logging; DSN is a `.invalid` placeholder; ENV is stubbed, never assigned. No raise.
- Gaps: 0.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 384), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
