---
id: S2F-123
title: Every environment variable the app reads is listed in docs/env_vars.yml, and a spec fails when the code and the list disagree
status: released 
idea: I-090
branch: card/S2F-123-env-var-list-and-inventory-spec
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-126, S2F-127, S2F-128, S2F-132, S2F-135]   # judge 2026-12-21: all edit docs/app_map.yml (different features)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, check]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/medium
pr: 379
---

## Why
There is no single list of the environment variables the app reads. A few are named in
`docs/deploy_runbook.md` and the rest only in code comments. A new or renamed variable can
ship without anyone knowing Heroku needs it, and a list someone writes by hand goes stale
with nothing to catch it. Idea I-090, part 1 and 2. This card only adds a docs file and a
spec. It does not change how the app reads any variable.

## Acceptance criteria
No page changes, so there is no e2e level. Every criterion is proved by
`spec/config/env_vars_inventory_spec.rb` (new). It is unit-level and does not boot a
subprocess.

1. `docs/env_vars.yml` exists and holds names and meanings only. It has one entry for each
   environment variable read under `app/`, `config/`, `lib/` and `Procfile`, and one entry
   for the `FEATURE_*` pattern. Each entry has exactly these keys: `name`, `read_in` (list of
   repo-relative paths), `kind` (one of `runtime`, `boot`, `platform`, `test_only`,
   `dev_only`, `task_argument`), `required_in_production` (boolean), `secret` (boolean),
   `purpose` (text) and `when_unset` (text). No entry has a `default`, `value` or `example`
   key, and no text field matches
   `/:\/\/|@|\.(com|net|app|io|invalid)\b|herokuapp|windows\.net/` (no URL, email or hostname).
   Verify: unit: `spec/config/env_vars_inventory_spec.rb` "every entry has exactly the allowed keys, a known kind and boolean required/secret flags" · "holds names and meanings only: no value, default, example, URL or hostname"
2. The list and the code agree both ways, file by file. The spec fails, naming each variable
   and the file that reads it, when the code reads a variable the list does not have; it
   fails, naming the entry, when the list has a variable nothing reads; and for each entry
   `read_in` must be exactly the set of scanned files that read that variable (a missing or
   extra path fails, naming the variable and the paths). Each direction is proved on the
   real tree (green) and on an inline fixture (the comparison returns the extra or missing
   name).
   Verify: unit: `spec/config/env_vars_inventory_spec.rb` "lists every variable the code reads" · "reports a variable read in code but missing from the list" · "has no entry for a variable nothing reads" · "reports a listed variable nothing reads" · "names exactly the files that read each variable"
3. The scanner finds every read form used in the tree today, its indirections still exist,
   and no unknown dynamic read slips past it:
   - It finds `ENV['X']`, `ENV["X"]`, `ENV.fetch('X')`, `ENV.fetch('X', d)`,
     `ENV.fetch('X') { }` and `ENV.key?('X')`; the same forms inside ERB in
     `app/views/**/*.erb` and in `config/*.yml`; names of any case and length (`CI`, the
     legacy lowercase `password`); and the indirections `AllowedHosts::ENV_KEY`,
     `RedisConfig::ENV_KEY`, `AppRevision::ENV_KEYS`,
     `PhotoModerationSweep::DAILY_LIMIT_ENV`, the `credential('APNS_…', …)` calls in
     `SendPushNotificationJob`, the `cred(:…)` calls in `AzureHealthcheck` (lowercase names)
     and the `FEATURE_` prefix in `lib/feature_flag.rb`.
   - It skips lines that are only a comment (`#` in Ruby/YAML/Procfile, `<%#` in ERB), so
     the commented-out `MY_APP_DATABASE_URL` and `SPOT2FISH_CLONE_DATABASE_PASSWORD` in
     `config/database.yml` are not counted.
   - Each indirection still exists where expected (constant defined with that name in that
     file; `credential(`/`cred(` method still present). If one is renamed, the spec fails
     with a message naming the indirection.
   - A read whose name is not a string literal (`ENV[some_var]`, `ENV.fetch(key.to_s…)`,
     `env[...]`) fails unless it is one of the known indirections. The message names the
     file and line.
   Verify: unit: `spec/config/env_vars_inventory_spec.rb` "scanner" describe block (one example per form against inline fixture strings, plus "ignores comment-only lines") · "every known indirection is still present in its file" · "has no dynamic ENV read outside the known indirections" plus a fixture example that reports one
4. The scanner never opens secret-bearing files. Its file list excludes `.env*`,
   `config/credentials/**`, `config/*.key`, `*.enc` and `config/master.key`, even when
   such a file exists in the tree.
   Verify: unit: `spec/config/env_vars_inventory_spec.rb` "never scans .env files, credentials or keys" (asserts on the scanner's file list, using a tmp dir fixture containing such files)

## Design decisions
- Location: `docs/env_vars.yml` (top-level keys `variables:` and `patterns:`; `FEATURE_*`
  goes under `patterns:` with `read_in: [lib/feature_flag.rb]`, and its purpose says the
  individual names live in `docs/feature_flags.yml`). Start the file with a header
  comment: "Names and meanings only. Never put a value, default, example, hostname or
  account id here."
- `when_unset` describes behaviour in words without numbers, hosts or values, e.g. "falls
  back to the Rails credential of the same name", "tracing runs at the built-in rate",
  "the CAPTCHA is not enforced". The rule is no values, so non-secret defaults are left
  out too.
- Scope: scan `app/**/*.{rb,erb}`, `config/**/*.{rb,yml,erb}` (minus the exclusions in
  criterion 4), `lib/**/*.{rb,rake}` and `Procfile`. Leave out `bin/`, `script/`, `e2e/`,
  `spec/` and `.github/`. Those are tooling, and the idea limits the scope to app, config,
  lib and Procfile. Variables read only by the e2e harness count only where `config/`
  reads them (`E2E_*`, `PORT` in `config/environments/test.rb`, `config/cable.yml`).
- Rake task arguments read through ENV (`COUNT`, `FORCE`, `APPLY`, `SLEEP` and any others
  the scan finds in `lib/tasks`) get entries with `kind: task_argument` and
  `required_in_production: false`.
- Platform-set variables (`PORT`, `DATABASE_URL`, `REDIS_URL`, `HEROKU_*`,
  `SOURCE_VERSION`, `RAILS_ENV`, `RACK_ENV`, `WEB_CONCURRENCY` if Heroku sets it) get
  `kind: platform`.
- `ENV['X'] = …` assignments (the Turnstile blanks in `config/environments/test.rb`) count
  as reads of that name. Simpler than telling them apart, and the name is read elsewhere
  anyway.
- The scanner is a small module defined inside the spec file (e.g. `EnvVarInventory`) with
  pure methods (`files(root)`, `reads(path, source)`, `dynamic_reads(path, source)`). The
  "scanner" examples call those methods on inline strings. It is not added to `lib/`: this
  card adds no app code.
- Messages are concrete, e.g. `"FOO_BAR is read in app/x.rb but missing from docs/env_vars.yml"`.
- Deliverable checked by `bin/app-map --check` (green in `bin/verify --fast` and CI), moved here from the criteria by the judge: the `platform` feature's `notes` in `docs/app_map.yml` say that `docs/env_vars.yml` is the list of environment variables and that `spec/config/env_vars_inventory_spec.rb` keeps it in sync with the code. Change nothing else in the map.
- Use `YAML.safe_load_file` for the list. Read sources with `File.read`, no `eval`, no
  boot.
- `secret: true` for anything that grants access (DSNs, API keys, passwords, tokens,
  storage keys, APNs key, Turnstile secret). The Turnstile site key, the Google Maps key
  and GOOGLE_SITE_VERIFICATION are sent to the browser, so mark them `secret: false` and
  say in their purpose that the value is public.
- Judge: `docs/env_vars.yml` holding variable names and meanings only is not a `secrets` hard stop: it is not a secrets path in script/agent_loop/risk_score.rb (no `.env` segment), and criterion 1 forbids values, hosts and examples. Any value, default or account id in the diff makes it one.

## Out of scope
- Changing any ENV read, default or validation (see Notes for the bugs found).
- Per-variable behaviour examples (S2F-124 boot-time, S2F-125 runtime reads).
- `.env.example` or any file with values; Heroku config; `bin/`/`script/` vars.
- Touching `.github/`, `bin/verify`, gate scripts or `.claude/`. Skipping or deleting any
  existing test.

## Notes for the developer
- Start from `grep -rnE "ENV(\.fetch|\.key\?)?[\[(]" app config lib Procfile`. The idea
  counts about 67 names. Expect about that many, but the list must match what the scan
  finds.
- Ownership: `spec/config/**` already belongs to the `platform` feature in
  `docs/app_map.yml`, so the new spec needs no map entry. `docs/` is not a watched path.
  Only the platform `notes` change.
- Values to keep out of the file, even though they appear in code: the integration-host
  fallback in `config/environments/production.rb` and the mailer site fallback in
  `config/application.rb`. Describe them as "falls back to a hard-coded host".
- Bugs seen while refining. Don't fix them here. The orchestrator raises each one as its
  own idea:
  - `SOLID_QUEUE_SHUTDOWN_TIMEOUT` `.to_i` turns a typo into a 0-second shutdown
    (`config/application.rb`).
  - `SENTRY_TRACES_SAMPLE_RATE` `.to_f` has no range check.
  - A blank `TURNSTILE_SECRET_KEY` turns enforcement off even when credentials have a key,
    because `ENV.fetch(..., nil) || credentials` treats `""` as set. The same goes for
    `GOOGLE_KEY` in both application layouts.
- Invariants: none of spot privacy, feed seed/anchor, Skipper caps or N+1 is involved (no
  requests).

## Log
- 2026-12-21 refiner: created from I-090 (parts 1-2). Defaults were dropped from the
  idea's proposed fields because the list must hold names and meanings only.
- 2026-12-21 judge: revise (gate 1 round 1): (1) 10 criteria, cap is 6: merge 1+2 (entry shape and names-only rule), 3+4+5 (list and code agree both ways, read_in exact), 6+7+8 (scanner finds every read form, its indirections still exist, no unknown dynamic read); keep 9 (never opens secret-bearing files); move 10 (platform notes in docs/app_map.yml) into Design decisions as a deliverable checked by bin/app-map --check (precedent S2F-071). Keep every example name as a Verify. Judge filled overlaps [S2F-126, S2F-127, S2F-128, S2F-132] (docs/app_map.yml). Otherwise sound: scanner lives in the spec, no app code, no value in the list; flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): merged 1+2 (entry shape, names only), 3+4+5 (list and code agree both ways, read_in exact) and 6+7+8 (read forms, indirections, dynamic reads); kept 9 as criterion 4; moved the platform notes in docs/app_map.yml into Design decisions (checked by bin/app-map --check). Now 4 criteria, every example name kept as a Verify. Added S2F-135 (split from S2F-128) to overlaps.
- 2026-12-21 judge: approve (gate 1 round 2): 4 observable criteria in spec/config/env_vars_inventory_spec.rb (entry shape and names-only rule, two-way agreement with exact read_in, scanner forms/indirections/dynamic reads, never opens secret files); platform notes in docs/app_map.yml as a Design-decision deliverable; overlaps include S2F-135. Refiner-noted bugs left to the orchestrator as ideas, not fixed here. flag none, hard_stop [] (names and meanings only; any value, default or account id in the diff makes it secrets).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/379, branch `card/S2F-123-env-var-list-and-inventory-spec` (it matches the front matter; the earlier note about a mismatch was wrong).
- Round 2 (fixing Review round 1), head 8beca74b. Commits: e071d0dc `test(S2F-123): failing spec for defaults and trigger values in the list` (red), then 8beca74b `docs(S2F-123): describe env var defaults and triggers in words only` (green).
- Quick checks, 2026-12-21, all passed: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/app-map --check`, `bin/rubocop` on the spec. The spec is green (35 examples) under `SPEC_CLOCK=utc-midnight|month-end|year-end|leap-day` and under `LANG=C`. No `yarn test`, because `app/javascript/` is untouched.
- CI gate on head 8beca74b: green (success), checked 2026-12-21.
- Red first:
  - Round 1 (commit 722c6bb4): `bin/rspec spec/config/env_vars_inventory_spec.rb`: 5 failures, each `Errno::ENOENT` for the missing `docs/env_vars.yml` ("every entry has exactly the allowed keys...", "holds names and meanings only...", "lists every variable the code reads", "has no entry for a variable nothing reads", "names exactly the files that read each variable").
  - Round 2 (commit e071d0dc): `bin/rspec spec/config/env_vars_inventory_spec.rb` -> "repeats no default or trigger value the code pairs with a name, and no bare number" failed with 11 lines, e.g. `RAILS_LOG_LEVEL when_unset gives a value from the code ("info"): Production logs at the info level.`, plus the same for RACK_ENV/RAILS_ENV ("development"), SOLID_QUEUE_SUPERVISOR_MODE ("async", "fork"), LOG_FORMAT ("plain"), RAILS_DEPRECATIONS ("stderr"), WEB_CONCURRENCY ("one") and FEATURE_* ("on", "admins").
- e2e: none, because no page changes (the card says so).
- Files changed in round 2: `docs/env_vars.yml` (9 text fields reworded), `spec/config/env_vars_inventory_spec.rb` (new `EnvVarValues` module and 3 examples).
- Answers to Review round 1:
  1. Fixed. `when_unset` now says, with no value: RAILS_LOG_LEVEL "Production logs at the built-in level set in config/environments/production.rb."; SOLID_QUEUE_SUPERVISOR_MODE "The supervisor runs in its built-in mode, threads inside Puma."; RACK_ENV and RAILS_ENV "Puma's config falls back to its built-in environment ...".
  2. Fixed. The purposes no longer name a trigger token: LOG_FORMAT, RAILS_DEPRECATIONS and SOLID_QUEUE_SUPERVISOR_MODE say what the switch does and that "the accepted value is in <file>"; WEB_CONCURRENCY says "config/puma.rb decides when Puma runs in single mode"; FEATURE_* points to docs/feature_flags.yml, lib/feature_flag.rb and the flag-rollout skill for the stages and their values (and "counts as enabled" replaces "counts as on").
  - Optional (tighten the spec): done. The new example collects, for each entry, the string literals on the code lines that read its name in its `read_in` files (the default in `ENV.fetch('X', 'd')`, the value in `ENV['X'] == 'v'`, the fallback in `ENV['A'] || 'd'`). For the `FEATURE_*` pattern it collects the `%w[]` words, the `== '...'` literals and the regex prefix in lib/feature_flag.rb. It fails if any of them appears as a whole word in `purpose` or `when_unset` (a small integer also matches its word, so '1' catches "one"), or if the text has a bare number. Two fixture examples prove the collector and the report.
- For the reviewer:
  - (a) One exemption, `MEANING_WORDS = { 'SOLID_QUEUE_IN_PUMA' => %w[production] }`: that read line in config/puma.rb compares the Rails environment name, not a value of SOLID_QUEUE_IN_PUMA. Its text says "not set in production" and "runs inside Puma in production", which is meaning. Its own values ('1'/'0') are still checked.
  - (b) Limits: a default held in a constant on another line (e.g. `ENV.fetch('X', DEFAULT)`) or a `%w[]` list on a read line is not collected. The bare-number rule covers numeric defaults whatever their source.
  - (c) Round 1 notes still hold: `required_in_production: true` only for DATABASE_URL, REDIS_URL, PORT, RAILS_ENV and SENTRY_DSN; `azure_url` and `content_safety_url` are `secret: true`; the names-only regex runs over every field; a trailing `# ENV['X']` after code still counts as a read.

## Review
History: round 1 (main 0bb0e761 .. 819b3276): changes, 2 findings (defaults in `when_unset`; trigger values in `purpose`). Round 2 (this one).

Reviewed range: main 0bb0e761 .. head 8beca74b (merge-base 0bb0e761). Round-2 commits: e071d0dc (spec only), then 8beca74b (docs only). CI gate on 8beca74b: completed, success. Spec run locally in a detached worktree: 35 examples, 0 failures. Red check: with e071d0dc's spec against 819b3276's list, "repeats no default or trigger value the code pairs with a name, and no bare number" fails and nothing else does. `bin/app-map --check`: OK.

Verdict: approve

Round-1 findings:
1. Resolved. `docs/env_vars.yml:308, 324, 332, 444`: RACK_ENV, RAILS_ENV, RAILS_LOG_LEVEL and SOLID_QUEUE_SUPERVISOR_MODE now describe the fallback as "built-in" and give no value. No default remains in the diff, so the judge's `secrets` hard-stop condition is not met.
2. Resolved. `docs/env_vars.yml:267, 315, 443, 483, 548`: LOG_FORMAT, RAILS_DEPRECATIONS, SOLID_QUEUE_SUPERVISOR_MODE, WEB_CONCURRENCY and FEATURE_* say what the switch does and point to the file that holds the accepted value, without naming the token.

The new example (spec:282) collects the literals on each read line plus the FEATURE_ word lists and fails on any of them or on a bare number in the text. Its collector and its report are each proved on fixtures (spec:299, spec:313). I also read every `purpose`/`when_unset` by hand: no quoted value, boolean, number or host is left. `PhotoModerationSweep::DEFAULT_DAILY_LIMIT` and `ContentModerationService::DEFAULT_THRESHOLD` are named by constant, not by value, which is fine.

No findings.

Optional:
- `MEANING_WORDS` (spec:171) is a single, justified exemption: the `production` literal on that config/puma.rb line compares the Rails environment. Keep it at one entry. If it grows, a per-line exemption would be clearer.
- Limit (b) in Dev (a default held in a constant on another line is not collected) is acceptable. The bare-number rule covers numeric defaults, and criterion 1 asks only for the regex.

Review-only principles: 1 ok (no coordinates or location text) · 2 n/a (no signed-out surface) · 3 ok (no disabled checks) · 4 n/a (no AzureService path) · 5 n/a · 6 n/a · 7 n/a · 8 n/a (no backfill or migration) · 9 ok (red commits 722c6bb4 and e071d0dc each fail without their docs change; the scanner and value-collector examples test the spec's own helpers, as designed; no stub of the code under test) · 10 n/a · 11 n/a (no UI) · 12 ok (no names or emails in commits, spec comments or the list)

Other checks: TDD order ok in both rounds, and `## Dev` has Red first lines for each. Scope ok: still 3 files, and round 2 touched only `docs/env_vars.yml` text and the spec. No `.github/`, `script/ci/` or `bin/ci-*` change. No coverage skip and no `config/mutation.yml` change. e2e n/a (no page changes). Untrusted input n/a (no new host, route, credential read, eval or boot).

## QA
History: round 1 (this one), head 8beca74b, QA commit 9087848d.

Worktree `/home/user/wt/qa-S2F-123` (detached at 8beca74b), test DB `spot2fish_test_qa123`. Card spec: 35 examples green; CI gate on 8beca74b green (every check success). No UI, no flag, `ios: false`.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Entry shape, names and meanings only | pass | "every entry has exactly the allowed keys..." and "holds names and meanings only..." green. My own pass over all 66 entries: exact key set, known kinds, booleans, no digit, quote, URL, host, `true/false/nil` in `purpose`/`when_unset`; header comment present. Mutation: a `default:` key added to one entry fails both examples, naming the entry. |
| 2 | List and code agree both ways, `read_in` exact | pass | A separate grep finds 59 literal names: equal to the list minus 8 indirection-only names, plus the 2 commented-out database.yml names (correctly excluded). Mutations on the real tree: new `ENV['QA_NEW_VAR']` in app/models/user.rb fails "lists every variable..." naming the var and file; an extra `SENTRY_DSN` reader fails "names exactly the files..." with missing/extra paths; deleting the YOUTUBE_API_KEY entry fails naming lib/starter_feed/youtube_fetcher.rb. |
| 3 | Scanner forms, indirections, dynamic reads | pass (with gap closed by QA test) | Scanner fixtures cover every listed form. Renaming `AllowedHosts::ENV_KEY` fails "every known indirection is still present" naming it; `ENV[qa_name]` in app/models/spot.rb fails naming `app/models/spot.rb:170`. Gap: the regex scanner missed reads not in the listed forms: `ENV.values_at(...)`, `ENV.select {...}`, `ENV.fetch 'X'` with no parentheses, `ENV .fetch('X')`, and a new `def x(env = ENV) = env['X']` injection (the house pattern in 4 lib files). Each one left all 35 examples green. Closed by QA spec `spec/config/env_vars_reads_guard_spec.rb`, which lexes the files with Ripper: each of those 5 probes now fails, naming file:line or the missing var. |
| 4 | Never opens secret-bearing files | pass | "never scans .env files, credentials or keys" asserts on both the file list and the `File.read` calls. Real tree: with `.env.qa`, `config/credentials/qa.yml` and `config/qa.key` (each holding an ENV read) present, the spec stays green: none of them was opened. |

QA tests added (commit 9087848d, tests only, pushed): `spec/config/env_vars_reads_guard_spec.rb`, 9 examples: lexer fixtures (literal forms with any spacing, other ENV uses reported, ENV in comments/strings ignored, ERB/YAML comments skipped, indirection allowlist) plus real-tree checks ("uses ENV other than as a literal read only in the known indirection files", "has an entry, with that file in read_in, for every literal read the lexer finds", "explains every entry the lexer cannot see literally...", "marks every name that looks like a credential as secret"). Proven red without the change: with docs/env_vars.yml removed, 3 fail. Flipping APNS_P8_KEY to `secret: false` fails the secret check.

Time/locale: card spec plus QA spec green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (44 examples each) and under LANG=C. Nothing is dated.
Worth the tick: each criterion was broken on the real tree (above) and a named example failed. No mutation.yml subject is touched and there is no app code, so changed-lines coverage does not apply; `bin/tests-accompany-code`: "No behaviour change in app/ or lib/".
Observation (not a failure, the card's rule): `config/database.yml` YAML comment lines still run their ERB, so the commented-out `MY_APP_DATABASE_URL` is in fact read at load time (into a comment). Harmless; the card chose to skip it.
Ran: `bin/verify --fast` (passed), `bin/spec-for` (2153 examples, 0 failures, 63 pending: Azurite), `bin/app-map --check` (OK), `bin/rubocop` on the new spec (clean). Not run: full `bin/verify` (CI gate covers it).
Pushed a test-only commit (9087848d): the orchestrator should re-score risk on the new head and wait for CI gate on it.

Verdict: pass

## Risk
History: round 1 (this one), head 9087848d.

Verdict: auto_merge
Tier: medium; 20 structural points (size: 4 files, 1284 lines). Changed-line coverage 100.0% (0/0 executable lines: the diff is a docs list, an app_map note and two specs, no app or lib code); tier needs 90%.
Script exit 0 (auto_merge). Report: tmp/risk-S2F-123.json in /home/user/wt/risk-S2F-123.
Specs: spec/config and spec/agent_loop were run first, then the two card specs: 44 examples, 0 failures. System specs not run locally (mapped specs only); CI gate covers the full run.
CI gate on 9087848d: completed, success (RSpec, RSpec (system), Playwright, runtime smoke, brakeman, gitleaks, rubocop all success).
Hard stops: none. docs/env_vars.yml is names and meanings only; a scan of the diff for URL, email, host and key patterns found nothing.
Gaps: none. Sanity check found nothing to raise (no behaviour change, no public page, no coordinates, no schema).

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 379), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
