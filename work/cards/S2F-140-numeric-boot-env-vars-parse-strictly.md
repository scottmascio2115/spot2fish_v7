---
id: S2F-140
title: A mistyped shutdown timeout, Sentry sample rate or job thread/process count falls back to its default with a boot warning instead of a silent wrong value
status: ready_to_release
idea: I-098
branch: card/S2F-140-numeric-boot-env-vars
depends_on: [S2F-124]   # PR 384: flips its known-gap examples in spec/config/boot_env_spec.rb and spec/initializers/sentry_spec.rb
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-124, S2F-123]   # same boot specs; docs/app_map.yml (S2F-123 adds platform notes)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 396
---

## Why
Four numeric variables read at boot accept anything (S2F-124, PR 384, pinned each as a known
gap):
- `SOLID_QUEUE_SHUTDOWN_TIMEOUT=abc` becomes 0 seconds (`.to_i`), so on SIGTERM running jobs
  get no time to finish.
- `SENTRY_TRACES_SAMPLE_RATE=abc` becomes 0.0 (no tracing); `10` is kept as 10.0, which
  sentry-ruby 7.3 treats as invalid, so tracing is silently off.
- `JOB_CONCURRENCY=abc` reaches `config/queue.yml` as the string `"abc"`.
- `JOB_THREADS=abc` reaches `config/queue.yml` as a string and counts as 0 in the
  `config/database.yml` pool (`.to_i`), so the pool and the queue disagree.
Idea I-098, part 1.

## Acceptance criteria
No page or action changes, so there is no e2e or request level.

1. Integer rule: `EnvNumber.integer(raw, name:, default:, min:)` returns `default` with no
   warning for nil, `""` and whitespace; returns the number for a whole number, surrounding
   whitespace allowed (`" 30 "` gives 30); returns `default` and writes one warning for
   `"abc"`, `"15s"`, `"1.5"`, `"0x10"`, `"1e3"` and for a number below `min`. The warning is
   one line on stderr naming the variable and the default used, and never contains the raw
   value.
   Verify: unit: `spec/lib/env_number_spec.rb` "integer: blank uses the default quietly" · "integer: accepts a whole number" · "integer: falls back to the default with a warning for anything else"
2. Float rule: `EnvNumber.float(raw, name:, default:, range:)` returns `default` quietly for
   nil/blank; returns the number for `"0.25"`, `"1"`, `"0"`; returns `default` with a warning
   for `"abc"`, `"10%"`, `"NaN"`, `"Infinity"`, and the same for a number outside `range`
   (with `default: 0.1, range: 0.0..1.0`, `"10"` and `"-1"` each give 0.1; nothing is
   clamped). Same warning rule as criterion 1.
   Verify: unit: `spec/lib/env_number_spec.rb` "float: blank uses the default quietly" · "float: accepts a number in range" · "float: falls back on a non-number or an out-of-range number, with a warning"
3. `SOLID_QUEUE_SHUTDOWN_TIMEOUT` (boot probe, `RAILS_ENV=test`): unset gives 15 seconds,
   `30` gives 30, `abc` gives 15 (was 0), for both `config.solid_queue.shutdown_timeout` and
   `SolidQueue.shutdown_timeout`.
   Verify: unit: `spec/config/boot_env_spec.rb` "SOLID_QUEUE_SHUTDOWN_TIMEOUT: defaults, honours a number, and falls back to 15 seconds on a typo" (replaces the S2F-124 known-gap example)
4. `SENTRY_TRACES_SAMPLE_RATE` (the two S2F-124 boot probes): `abc` gives
   `traces_sample_rate` 0.1 (was 0.0); `10` with a DSN set gives 0.1 and `tracing_enabled?`
   true (was 10.0 and false), with the boot warning. The existing "samples traces at 10% unless..." example is
   unchanged.
   Verify: unit: `spec/initializers/sentry_spec.rb` "SENTRY_TRACES_SAMPLE_RATE: a non-number or an out-of-range number falls back to 10%" (replaces the S2F-124 known-gap example)
5. Queue and pool (in-process ERB renders, ENV stubbed): `JOB_CONCURRENCY=abc` gives worker
   `processes: 1` (was `"abc"`); `JOB_THREADS=abc` gives `threads: 3`; `JOB_THREADS=0` and
   `JOB_CONCURRENCY=0` each give their default (minimum 1). With `JOB_THREADS=abc` and
   `RAILS_MAX_THREADS` unset, the `config/database.yml` production pool is 3 + 3 + 5 = 11, the
   same job-thread count the queue uses. The S2F-124 examples for valid values are unchanged.
   Verify: unit: `spec/config/boot_env_spec.rb` "queue.yml falls back to the default on a mistyped JOB_THREADS or JOB_CONCURRENCY" (replaces "queue.yml passes a mistyped JOB_CONCURRENCY through as a string (known gap...)") · "database.yml counts the same JOB_THREADS the queue uses, typo or not"

## Design decisions
- New plain-Ruby module `lib/env_number.rb` (`EnvNumber`, `module_function`, no Rails or
  ActiveSupport dependency, `# frozen_string_literal: true`), loaded with
  `require_relative '../lib/env_number'` near the top of `config/application.rb` (after
  `require_relative 'boot'`), so `config/application.rb`, the initializers and the ERB in
  `queue.yml`/`database.yml` can all call it.
- `EnvNumber` never touches `ENV`. Each call site keeps its literal read and passes the raw
  string in, e.g.
  `EnvNumber.integer(ENV.fetch('SOLID_QUEUE_SHUTDOWN_TIMEOUT', nil), name: 'SOLID_QUEUE_SHUTDOWN_TIMEOUT', default: 15, min: 0)`.
  This keeps the S2F-123 inventory (`docs/env_vars.yml`, its Ripper read guard) seeing each
  variable in the same file with no new dynamic read, and keeps the S2F-124 `stub_set` /
  `stub_unset` helpers working. No `docs/env_vars.yml` change.
- Parsing: integers with `Integer(raw.strip, 10)`, floats with `Float(raw.strip)` plus a
  `finite?` check; rescue only `ArgumentError`/`TypeError`. Blank is `raw.nil? ||
  raw.strip.empty?` (no ActiveSupport `blank?`).
- Defaults and limits, fixed: `SOLID_QUEUE_SHUTDOWN_TIMEOUT` default 15, min 0 (0 stays a
  deliberate "no grace"); `SENTRY_TRACES_SAMPLE_RATE` default 0.1, range 0.0..1.0, out of range falls back to 0.1 (no clamp; see the judge's answer below);
  `JOB_THREADS` default 3, min 1; `JOB_CONCURRENCY` default 1, min 1. `JOB_THREADS` is parsed
  the same way in `config/queue.yml` and the `config/database.yml` pool (that line keeps its
  `DB_POOL` and `RAILS_MAX_THREADS` handling as is).
- Warning: `Kernel#warn` (stderr), one line, format
  `"[boot] <NAME> is not a valid <whole number|number in 0.0..1.0>; using <default>"`.
  Never the raw value, never a log of `ENV`. No Sentry call (Sentry is not initialised when
  `application.rb` runs). Nothing printed when the variable is unset or valid.
- Unit specs assert the warning with `expect { ... }.to output(/.../).to_stderr` and
  `.not_to output.to_stderr` for the quiet cases, and assert the raw value is absent from it.
- Comments: update the comment above each call site (`application.rb`, `sentry.rb`,
  `queue.yml`, `database.yml`) to say a bad value falls back with a boot warning.
- Add `lib/env_number.rb` to the `platform` feature's `code:` and
  `spec/lib/env_number_spec.rb` to its `specs:` in `docs/app_map.yml` (checked by
  `bin/app-map --check`).
- Judge: open question answered: fall back, do not clamp. An out-of-range
  `SENTRY_TRACES_SAMPLE_RATE` (above 1.0 or below 0.0) is treated like a non-number: 0.1 with
  the same boot warning. Clamping 10 to 1.0 traces every request and raises Sentry quota use,
  which is billing/spend (a hard stop); falling back keeps today's intended 10% and needs no
  stop. An in-range value (including an explicit `1`) is still honoured as the operator's
  own choice. The refiner changes criteria 2 and 4 accordingly (judge does not rewrite
  criteria).

## Open question (gate 1)
- None. The clamp-or-fall-back question was answered by the judge at gate 1 round 1 (fall
  back to 0.1; see Design decisions); criteria 2 and 4 now say so.

## Out of scope
- `Procfile`, `app.json` (any change there makes this a `billing` hard stop).
- `config/puma.rb` (`PORT`, `RAILS_MAX_THREADS`, `WEB_CONCURRENCY`): Puma's own `Integer()`
  already refuses a non-number at boot (S2F-124 QA pinned it); `PORT=70000` is its own idea.
- `DB_POOL`, `TEST_DATABASE_NAME=""` (S2F-124 QA known gap), any non-numeric variable.
- `docs/env_vars.yml`, `.github/`, `bin/`, `.claude/`, `config/credentials*`.
- Device-token length (S2F-141). Blank credentials-backed keys (S2F-139).

## Notes for the developer
- Files: new `lib/env_number.rb`, new `spec/lib/env_number_spec.rb`, `config/application.rb`
  (shutdown timeout line), `config/initializers/sentry.rb` (rate line),
  `config/queue.yml` (threads/processes), `config/database.yml` (pool line), and the S2F-124
  specs `spec/config/boot_env_spec.rb` and `spec/initializers/sentry_spec.rb`.
- Red first: flip the S2F-124 known-gap examples and write the `EnvNumber` spec, see them
  fail on `main`, then change the code. The boot probes are `BootProbe.read` from
  `spec/support/boot_probe.rb`; keep to the 5 boots S2F-124 already makes (no new boot).
- `spec/config/puma_config_spec.rb` "matches the job thread count the queue is configured
  with" renders `queue.yml` and `database.yml` in-process; it must still pass, and with the
  module loaded by `application.rb` it will find `EnvNumber`.
- Changed-line coverage measures `lib/env_number.rb`: the unit spec must reach every branch.
  If `spec/coverage/floor.rb` needs an entry for a new `lib/` file, add it at 100.
- Rollback safety: the `Rollback safety` workflow boots the production release against this
  branch's schema; no schema change here, so nothing to watch.
- Run `bin/flake-detect rspec --runs 5 -- spec/lib/env_number_spec.rb
  spec/config/boot_env_spec.rb spec/initializers/sentry_spec.rb spec/config/puma_config_spec.rb`
  before handing over: specs must not depend on the caller's env.
- Invariants: no request, so N+1, spot privacy, feed seed/anchor and Skipper caps do not
  apply. The boot warning carries names and defaults only (operations signals rule).

## Log
- 2026-12-21 refiner: created from I-098 part 1 (picked by the orchestrator over the judge's skip; work/decisions.md 2026-12-21). JOB_THREADS added alongside JOB_CONCURRENCY because S2F-124 pins both in queue.yml and the database pool reads the same variable.

- 2026-12-21 judge: revise (gate 1 round 1): (1) criterion 2: an out-of-range float falls back to `default` with the warning instead of clamping (`"10"` and `"-1"` give 0.1 for the Sentry call site); rename the `range:` behaviour and its example title to match ("float: falls back on a non-number or an out-of-range number, with a warning"), and drop "clamped value" from the warning format; (2) criterion 4: `10` with a DSN set gives 0.1 and `tracing_enabled?` true (was 10.0 and false), example title "...a non-number or an out-of-range number falls back to 10%"; (3) the card title says "falls back to its default" already, keep it. Otherwise sound: 5 criteria, one PR, no migration, overlaps filled, EnvNumber never reads ENV (S2F-123 inventory intact), warning carries names and defaults only, Procfile/app.json out of scope (else billing); flag none, hard_stop [].

- 2026-12-21 refiner: revised per judge gate 1 round 1: criterion 2 out-of-range float now falls back to `default` with the warning (no clamp; example renamed), criterion 4 `10` gives 0.1 (example renamed), warning format drops "clamped value", design decision defaults updated, open question closed. Title unchanged. Status stays proposed.

- 2026-12-21 judge: approve (gate 1 round 2): round-1 fix applied; criteria 2 and 4 now fall back to 0.1 with the warning for out-of-range rates (no clamp, so no Sentry quota/billing exposure); 5 criteria, one PR, no migration, overlaps filled; flag none, hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/396 (base `main`). The branch `card/S2F-140-numeric-boot-env-vars` was cut from `origin/card/S2F-124-boot-env-specs` (PR 384) and has `origin/main` merged in. It is **stacked on PR 384**, so until 384 merges the diff also shows 384's commits. The S2F-140 commits are `24150286` (red) and `70fc0ba1` (green).
- Quick checks (2026-12-21, worktree `/home/user/wt/S2F-140`): `bin/verify --fast` passed (2230 examples, 0 failures, 63 pending Azurite). `bin/lint` passed. `bin/tests-accompany-code --base origin/main` ok. `bin/app-map --check` OK. `bin/changed-lines-coverage --only ruby` covers 19/19 lines and 8/8 branch arms. The five touched spec files gave 71 examples, 0 failures. The S2F-123 inventory spec, copied from its branch with `docs/env_vars.yml` and run here (then removed), gave 35 examples, 0 failures. SPEC_CLOCK utc-midnight, month-end, year-end and leap-day were each green on the in-process specs. No JS touched, so no `yarn test`.
- CI gate: **green** on head `70fc0ba1` (2026-12-21; 25 checks succeeded, 8 skipped "Already passed on its pull request?"). `bin/flake-detect rspec --runs 5` over the four card spec files gave the same result in every run (59 tests).
- Red first (commit `24150286`, before `lib/env_number.rb` existed):
  - `bin/rspec spec/lib/env_number_spec.rb` printed `NameError: uninitialized constant EnvNumber`.
  - `bin/rspec spec/config/boot_env_spec.rb:57` (shutdown timeout) printed `expected: {"config" => 15, "solid_queue" => 15} got: {"config" => 0, "solid_queue" => 0}`.
  - `bin/rspec spec/initializers/sentry_spec.rb:74` (sample rate) printed `expected {... "traces_sample_rate" => 0.0, "tracing_enabled" => false} to include {"traces_sample_rate" => 0.1}`.
  - `bin/rspec spec/config/boot_env_spec.rb:82` (queue.yml) printed `expected {... "processes" => "abc", "threads" => "abc"} to include {"threads" => 3, "processes" => 1}`.
  - `bin/rspec spec/config/boot_env_spec.rb:168` (database.yml pool) printed `expected: 11 got: 8`.
- e2e: none. No page or action changes (card: no e2e level).
- Files: new `lib/env_number.rb` and `spec/lib/env_number_spec.rb`. Changed: `config/application.rb` (require plus shutdown timeout), `config/initializers/sentry.rb`, `config/queue.yml`, `config/database.yml` (pool line only, DB_POOL/RAILS_MAX_THREADS as before), `docs/app_map.yml` (platform code/specs plus a notes sentence), `spec/config/boot_env_spec.rb`, `spec/initializers/sentry_spec.rb`, `spec/support/boot_probe.rb`, `spec/config/boot_probe_spec.rb` and `spec/config/puma_config_spec.rb`.
- For the reviewer:
  1. `BootProbe.read_with_output` returns `[result, output]`, and `read` delegates to it. With it, the Sentry example asserts the boot warning, and that the warning is the only output line naming the variable, on the existing two boots. No new boot, so it stays at 5 boot-probe boots in total. One contract example was added to `boot_probe_spec.rb`.
  2. `puma_config_spec.rb` "the database pool" renders `database.yml` in a bare `ruby -e` child, where `application.rb` never runs. The card's note assumed the module would already be loaded, but that holds only in-process. The child now does `require "./lib/env_number"` first, as the app does before Rails renders `database.yml`. Its assertions are unchanged. Nothing in `bin/`, `script/` or `.github/` renders `database.yml` or `queue.yml` outside a Rails boot.
  3. `Integer(raw, 10)` accepts `+4`, `010` (10) and `1_000` (1000). The card did not list these, so I left them as Ruby parses them. The spec pins `+4` and `010`.
  4. `Float("1e400")` is Infinity, and Ruby itself prints a "Float out of range" warning before ours. The `finite?` check sends it to the default. That example asserts our line appears, not that it is the only line.
  5. No `spec/coverage/floor.rb` entry, because `lib/env_number.rb` is not a critical file. Changed-line coverage is 100%.

## Review
History: round 1 (2026-12-21): approve, head 70fc0ba1 (range a02948c6..70fc0ba1, S2F-124 excluded), no findings.

Round 2 (2026-12-22, code-reviewer): full re-review after the catch-up merge with main 7d1dca60. The catch-up was not clean because PR 384 (S2F-124, the stack base) landed on main. Old range 30a87fc4..f3de129c, new range 7d1dca60..5cb34331. The merge base of 5cb34331 with main is 7d1dca60, and PR 396's head is 5cb34331.

The card's own change is intact. Round 1 reviewed the card-only range `a02948c6..f3de129c` (S2F-124 merged with main, then the card's commits). I compared it with `git diff 7d1dca60 5cb34331`, ignoring `index` lines. They are the same 12 files, with the same added and removed lines. The only differences are the hunk line numbers and one context line in `docs/app_map.yml`, where main's platform list now has `spec/lib/db_integrity/safe_constraints_spec.rb` next to the card's added line. None of PR 384's lines are left in the diff.

Whole diff against main, re-read in full:
- Criteria 1-5: each is implemented, with its named example in `spec/lib/env_number_spec.rb`, `spec/config/boot_env_spec.rb` and `spec/initializers/sentry_spec.rb`. The S2F-124 known-gap examples (now on main) are flipped to the new behaviour, not deleted or loosened. QA's four call-site examples are present.
- Correctness: `lib/env_number.rb` is plain Ruby and never reads ENV. Each call site keeps its literal `ENV.fetch`. `config/application.rb:4` requires it before `rails/all`. In `database.yml`, EnvNumber is only reached inside the `DB_POOL` fetch block. The warning names the variable and the default, never the value.
- Main-side interaction: S2F-123's `spec/config/env_vars_inventory_spec.rb` is now on main. I ran it together with the card's specs at 5cb34331: env_number, boot_env, sentry initializer, puma_config, boot_probe and env_vars_inventory gave 110 examples, 0 failures. No new renderer of `queue.yml`/`database.yml` outside a Rails boot arrived with main (grep of bin/, script/, .github/, lib/, spec/).
- Scope: unchanged from round 1. No Procfile, app.json, credentials, `docs/env_vars.yml`, `.github/`, `script/ci/` or `bin/ci-*` change. `docs/app_map.yml` lists `lib/env_number.rb` and its spec under `platform`, and its notes describe the behaviour truthfully.
- Gates: no coverage skip, no `config/mutation.yml` change, no disabled check.
- Test-driven: the history after the catch-up keeps `24150286` (failing specs) before `70fc0ba1` (code), then QA's `f3de129c`, then the merge `5cb34331`. `## Dev` has a `Red first:` line per test. There is no user-visible criterion (the card has no e2e level) and no new route.
- CI gate on 5cb34331: completed, success. All 33 check runs on the head were success or the "Already passed on its pull request?" skip.

Verdict: approve

Findings: none.

Optional:
- A mistyped `JOB_THREADS` still warns twice per process (database.yml and queue.yml). This is carried from round 1 and is harmless.
- Main has since moved to 5fca45fa (PR 416, blog sort, which also edits `docs/app_map.yml`). A trial merge of 5cb34331 with it is clean.

Review-only principles: 1 ok (no coordinates involved) · 2 n/a · 3 ok (none added) · 4 n/a (no AzureService) · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (red commit precedes code; ENV stubs only feed the raw input, EnvNumber itself is never stubbed) · 10 n/a · 11 n/a (no UI) · 12 ok

## QA
History: round 1 (2026-12-21) on head `70fc0ba1`. I pushed test-only commit `f3de129c`.

Worktree `/home/user/wt/S2F-140`. Proof plan written before reading the code: (1)-(2) unit spec plus plain-Ruby probes of edge inputs; (3)-(4) real `bin/rails runner` boots; (5) in-process renders, plus real production Puma boots with the solid_queue plugin.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Integer rule | pass | `spec/lib/env_number_spec.rb` (3 named examples plus 2 more) is green. A plain-Ruby probe (`ruby -Ilib -renv_number`, no Rails) shows: `"30\n"` gives 30; NBSP-padded, Arabic-Indic digit, `"3 4"` and invalid UTF-8 values give the default plus one warning; there is no raise. `1_000` and `+3` are accepted, as the dev flagged. Mental mutations `>=`->`>` and dropping `strip` are each killed by a named example. |
| 2 | Float rule | pass | Same spec; its 3 named examples are green. `10`, `-1`, `1.0001`, `NaN`, `Infinity`, `10%` and `5.` all give 0.1 with the warning. Dropping `range.cover?` is killed by `"10"`. Dropping `finite?` would survive, but it is equivalent for a finite range. |
| 3 | SOLID_QUEUE_SHUTDOWN_TIMEOUT | pass | Named boot example is green. Real runner boots (`RAILS_ENV=test bin/rails runner`) gave both config and `SolidQueue` values as: unset 15/15, blank or spaces 15/15, `30` and `" 30 "` 30/30, `0` 0/0, and `abc`/`15s`/`-1`/`0x10` 15/15 with one warning each. Real production Puma (`bundle exec puma -C config/puma.rb`, solid_queue plugin, 25s job claimed, then SIGTERM): `=4` exited after 5s, blank after 16s, `=abc` after 15s (main: 0s). |
| 4 | SENTRY_TRACES_SAMPLE_RATE | pass | Named example is green (it asserts the rate, `tracing_enabled?` and that the warning is the only line naming the variable). Runner boots: `abc` gives 0.1; `10` with a DSN gives 0.1 and tracing true, with the warning; `1` with a DSN gives 1.0 with no warning; `0.25` gives 0.25; blank gives 0.1 quietly. |
| 5 | Queue and pool | pass | Named examples are green. Runner boots: `abc`/`0`/`1.5`/`1e3` give `{threads: 3, processes: 1}` and pool 11; `5`/`2` give 5/2 and pool 13. `bin/ci-queue-in-puma` (production, Procfile release + web) PASSED end to end with `JOB_THREADS=abc JOB_CONCURRENCY=abc SENTRY_TRACES_SAMPLE_RATE=abc`. A direct Puma boot with `JOB_THREADS=abc` registered a worker with `pool_size: 3`. |

Warning never prints the value: every `[boot]` line in the runner output and the Puma logs (`/tmp/qa140/puma-*.log`) is `NAME ... ; using <default>`. A grep for the raw values (`abc`, `10`, `SECRETVALUE99`) found none.

QA tests added (`f3de129c`, `spec/config/boot_env_spec.rb`, no new boot):
- "queue.yml treats a blank JOB_THREADS or JOB_CONCURRENCY as unset, quietly, and honours a padded number": main rendered `threads: nil`. Proven red against main's `config/queue.yml`.
- "queue.yml warns with the variable names and defaults only, never the mistyped values": proven red against main.
- "database.yml counts a blank JOB_THREADS as the default, quietly, and a padded one as its number": main counted blank as 0, pool 8. Proven red against main.
- "database.yml leaves an explicit DB_POOL alone and never parses JOB_THREADS for it": a regression guard that also passes on main.

Other checks:
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: 71/71 green each (no dated records).
- `config/mutation.yml` has no subject for these files.
- On `70fc0ba1`, `CI gate`, `Tests accompany code` and `Changed JS lines are tested` were success.

Observations (not failures):
- A mistyped `JOB_THREADS` warns twice per process (database.yml and queue.yml), as the reviewer noted.
- `Float()` accepts hex floats (`0x1p-3` gives 0.125) and underflow (`1e-400` gives 0.0) quietly. Both are in range, and the card does not list them.
- There is no upper bound, so `JOB_THREADS=99999999999999999999` is accepted. That is out of scope.

CI gate: success on `f3de129c`. Ran: `bin/verify --fast` passed. `bin/spec-for` over the card's 8 files gave 2234 examples, 0 failures. `bin/rubocop` is clean on the changed spec. The full `bin/verify` was not run; CI gate covers it.

Verdict: pass

## Risk
Verdict: auto_merge
Tier: medium (27 structural points: +15 config, +12 size; 12 files, 341 lines against a02948c6). Head `f3de129c`.

- Scored against `a02948c6` (S2F-124 head merged with main): auto_merge, medium, 27 points, 341 lines, changed-line coverage 100.0% (19/19), tier needs 90%. Exit 0.
- For reference against `origin/main`: auto_merge, medium, 27 points, 543 lines (the S2F-124 diff is included), coverage 100.0% (19/19). Exit 0.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5649 examples, 0 failures, 63 pending (Azurite). System specs rely on CI gate. Overall line coverage 97.81%.
- CI gate: completed, success on `f3de129c`. No failed workflow.
- Hard stops: none. Procfile, app.json, credentials and `docs/env_vars.yml` are not touched.
- Sanity check: no raise. The warning prints names and defaults only. `lib/env_number.rb` never reads ENV. The only config files touched are the four call sites.
- Gaps: none (0).
- Caveat: the PR is stacked on PR 384 (S2F-124, not merged). It should merge only after 384, or the range will include 384's changes.
- History: first risk round.

## Conflicts

- 2026-12-22: merged origin/main (7d1dca60, includes batch PR 411) into card/S2F-140-numeric-boot-env-vars with a normal merge commit. Conflicted files: none (git merged cleanly; 0 hunks resolved by hand). Main side: PR 384 (this branch's stack base) and PR 411 merged; this side: strict numeric boot env parsing via EnvNumber. Card specs: env_number, boot_env, sentry initializer, puma_config, boot_probe specs 75 examples, 0 failures. `bin/verify --fast`: pass. Pushed.
- Catch-up: not clean (old base 30a87fc4, old head f3de129c, new main 7d1dca60, new head 5cb34331). Reasons from bin/catch-up-check: main changed spec/config/boot_env_spec.rb, spec/config/puma_config_spec.rb, spec/initializers/sentry_spec.rb, which the card's diff touches, and the card's diff of each differs after the catch-up (expected: the stacked PR 384 landed on main, so those lines left the card's diff; registry docs/app_map.yml changed on both sides: allowed).
- Verdict: resolved
