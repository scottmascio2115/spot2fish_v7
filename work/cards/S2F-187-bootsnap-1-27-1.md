---
id: S2F-187
title: bootsnap 1.27.1 clears the new advisory that turns every CI gate red
status: released
idea: I-151
branch: card/S2F-187-bootsnap-1-27-1
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: null
---

## Why
GHSA-g89x-j74c-fw84 (bootsnap < 1.27.1, Medium) appeared in ruby-advisory-db on 2026-12-23. `bundle-audit` in the "Brakeman + bundle-audit" check now fails on main and every PR (first seen on PR 447, job 158829942853), so the CI gate is red everywhere.

## Acceptance criteria
1. Gemfile.lock pins bootsnap 1.27.1 (only bootsnap changes); `bundle exec bundle-audit check --update` passes; the app boots and `bin/verify --fast` passes.
   Verify: CI "Brakeman + bundle-audit" green; runtime smoke green.

## Design decisions
- `bundle update bootsnap --conservative`. No other gem moves. No advisory ignore entries.

## History
- 2026-12-23 18:15Z orchestrator: created from the advisory (blocks every PR, so it is needed to get the open PRs out).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/450 (branch `card/S2F-187-bootsnap-1-27-1`, head a1f33c80, from origin/main 5ee046d2), assigned to scottmascio2115.
- Change: `bundle update bootsnap --conservative`; the only diff is Gemfile.lock `bootsnap (1.27.0)` -> `bootsnap (1.27.1)`. No advisory ignores.
- Quick checks (2026-12-23): `bin/verify --fast` passed (no mapped specs for Gemfile.lock); `bin/rails runner 'puts :ok'` printed ok; `bundle exec brakeman -q` no warnings; `bundle exec bundle-audit check --update` "No vulnerabilities found" (exit 0).
- CI gate on a1f33c80: green (including "Brakeman + bundle-audit", "Runtime smoke (production boot behind Puma)", "Production boot", RSpec, Playwright).
- Red first:
  - `bundle exec bundle-audit check --update` on main 5ee046d2: `Name: bootsnap Version: 1.27.0 GHSA: GHSA-g89x-j74c-fw84 ... Solution: update to '>= 1.27.1'` / `Vulnerabilities found!` (exit 1). After the bump: `No vulnerabilities found` (exit 0).
- bin/e2e: not applicable (no e2e specs added; dependency-only change, CI Playwright green).
- Files changed: Gemfile.lock.
- Reviewer: confirm the lockfile diff is the single bootsnap line.

## Risk
- Verdict: auto_merge
- Head a1f33c80 against origin/main 5ee046d2. Tier low, 10 structural points (+10 dependencies, Gemfile.lock); 1 file, 2 lines.
- Coverage: tier needs 80% of changed lines; not measured (no local bin/rspec, per the orchestrator's instruction). The diff has no Ruby lines, only the Gemfile.lock version bump.
- CI: `CI gate` success on a1f33c80; no failed check runs among the 38 (RSpec system and non-system, Brakeman + bundle-audit, runtime smoke, production boot all success).
- Gaps: none.
- Hard stops: none.

## Review
Verdict: approve (round 1)

Diff: `git diff $(git merge-base 5ee046d2 a1f33c80) a1f33c80` is one line in Gemfile.lock, `bootsnap (1.27.0)` -> `bootsnap (1.27.1)`; its dependency (`msgpack (~> 1.5)`) is unchanged and no other gem moves. One commit on the branch. The repo has no `.bundler-audit.yml` and the diff adds no advisory ignores.

Changelog (bootsnap 1.27.1 CHANGELOG.md): (a) cache entries not owned by the current user, root or the source file's owner are ignored. That is the GHSA fix. A rejected entry is only a cache miss and gets recompiled, so boot cannot fail because of it. Heroku build/release/web and production boot are green. (b) YAML cache is skipped on Psych < 4. We run Psych 5.2.2, so this does not apply. `config/boot.rb` only runs `require 'bootsnap/setup'` and does no custom setup, so nothing that matters for our boot changes.

Findings: none.

Optional: none.

Test-driven: this is a dependency-only change with no code. The red-first evidence is bundle-audit failing on main 5ee046d2 (recorded in `## Dev`). It needs no e2e test, request spec or route.

Review-only principles: 1 n/a, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 n/a (no new tests; audit is the check), 10 n/a, 11 n/a, 12 ok.

## QA
Verdict: pass (round 1), head a1f33c80, worktree /home/user/wt/S2F-187, 2026-12-23.
- `bundle exec bundle-audit check --update`: "No vulnerabilities found", exit 0 (advisory db commit 51da6e56).
- App boots: `bin/rails runner` printed `Bootsnap::VERSION` 1.27.1 and `Rails.application.initialized?` true.
- CI gate on a1f33c80: success. Brakeman + bundle-audit, Runtime smoke, Production boot, Heroku buildpacks build/release/web, RSpec, Playwright e2e and the rest also succeeded. The "Already passed on its pull request?" jobs were skipped, which is expected on a PR run.

## Release
- Previous release (rollback target): v288 (5ee046d222ab54d4b4fb9553cd9d817ac262dacf), read before the merge.
- Merged: 2026-12-23T18:37:48Z, PR https://github.com/scottmascio2115/spot2fish_v7/pull/450 squash-merged as 1f29414801daff4918e65105bd12b9573c4181cd (head a1f33c80). Re-checked before the merge: QA pass, Risk auto_merge at that head, hard_stops empty, CI gate success, mergeable and up to date, main = v288.
- Release slot: `bin/release-watch slot` said busy only for the daily count (7 of 6), which Scott lifted (per the orchestrator's prompt).
- Release notes: bootsnap 1.27.0 -> 1.27.1 (GHSA-g89x-j74c-fw84). Gemfile.lock only; no migrations, no flag, nothing user-visible.
- Deploy: Heroku auto-deploy once CI on main is green; release-watcher to confirm.

Release-watcher, 2026-12-23:
- **Not released. Production is unchanged on v288 (5ee046d2), and nothing was rolled back** (there was nothing to undo). `status: rolled_back` here means "release failed, fix in the loop"; this change never ran in production.
- `CI gate` on 1f294148: **failure** at 18:41:06Z (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51408877783/job/158847438553). Only red workflow: Runtime smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51408877969/job/158847551141), "only events, transactions, sessions and client reports were sent (check_in, event, transaction)". Every other check on the commit succeeded.
- Cause (inferred): the known flake I-074. The 10-minute OperationsCheck cron check-in fired at 18:40:00Z, inside the Sentry stage. Nothing points at bootsnap. Not re-run (rule: never re-run a failed test hoping for green).
- Heroku: `bin/release-watch released` returned `timeout` on every window up to 19:13:55Z, past the 35-minute release wait; live release v288. Auto-deploy waits for CI, so it held the commit back.
- Post-deploy gate: no run for 1f294148. Sentry watch: not run. No flag changed.
- New idea: I-152 (release attempt 1). Release freeze: nothing merges to `main` except its fix until that is released or Scott says otherwise.
- Status: rolled_back (never deployed).

Release-watcher, 2026-12-24:
- **Released** in v289 (c9546bda, which contains 1f294148) at 2026-12-23T23:45:24Z, with its fix S2F-188 (PR 451). Previous release: v288 (5ee046d2).
- `CI gate` on c9546bda success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51465817739/job/159042349463); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51466507319); Sentry watch healthy to 2026-12-24T00:16:10Z.
- Status: released.
