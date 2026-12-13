---
id: S2F-015
title: Lapsed anglers get the win-back recap from a daily job, capped per run (sends nothing until Scott sets the flag)
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-007             # the work/ideas.md entry this came from
branch: card/S2F-015-winback-email-job
depends_on: [S2F-011, S2F-012]   # S2F-011: the settings opt-out must exist before any send; S2F-012: audience + mailer
touches_schema: false   # winback_email_sent_at comes from S2F-010
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: winback_email     # per-recipient check in the job; unset/off in production sends nothing
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-012]     # email_broadcasts app-map entry; config/recurring.yml is shared with any other recurring-task card in flight
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: red/medium          # last bin/risk-score verdict/tier, set by the risk scorer
pr: 285
---

## Why
Split from S2F-012 (judge fix 1). S2F-012 builds the win-back audience and recap email; this card sends it: a daily
recurring job, at most 50 per run, at most once per angler per 90 days, only to recipients for whom
`winback_email` is enabled. Scott's condition: the email reaches anglers only when Scott sets
`FEATURE_WINBACK_EMAIL` himself (`admins` first, then `on`); no agent sets it to anything but `off`.

## Acceptance criteria

1. `WinbackEmailJob` sends the email only to audience members for whom `FeatureFlag.enabled?(:winback_email, user)`
   is true: with `FEATURE_WINBACK_EMAIL` unset or `off` it sends nothing; with `admins` it sends only to admins in
   the audience; with `on` it sends to the whole audience.
   Verify: `spec/jobs/winback_email_job_spec.rb` "flag unset sends nothing", "flag admins sends only to admins", "flag on sends to the audience"
2. A run sends at most `WinbackEmailJob::PER_RUN_CAP` (50) emails, oldest member id first; the rest are picked up
   by later runs.
   Verify: `spec/jobs/winback_email_job_spec.rb` "stops at the per-run cap"
3. Each send sets the member's `winback_email_sent_at` before delivery (atomic claim), so a second run the same day,
   or a run re-started by `OperationsCheck`, never emails the same member twice; a delivery that raises restores
   the previous value and the run continues with the next member.
   Verify: `spec/jobs/winback_email_job_spec.rb` "running twice sends once" and "a failed delivery releases the claim and continues"
4. Each run writes one log line with event `winback_email.run` and counts only (`sent`, `failed`, `skipped_flag`),
   with no email address, name or user id; a failed delivery is not reported to Sentry with the address.
   Verify: `spec/jobs/winback_email_job_spec.rb` "logs counts only"
5. `config/recurring.yml` runs it daily in production: task `winback_email`, command `WinbackEmailJob.perform_now`,
   schedule `every day at 3:05pm` (UTC; 10:05am US Eastern).
   Verify: `spec/config/recurring_tasks_spec.rb` (the existing per-task "Solid Queue accepts the schedule and the command" example covers the new entry)
6. No checked-in file sets `FEATURE_WINBACK_EMAIL` to any value (no `app.json`, `Procfile`, config, workflow or
   script default): production stays off until Scott sets it by hand.
   Verify: `spec/config/winback_flag_default_spec.rb` "no checked-in deploy or config file sets FEATURE_WINBACK_EMAIL" (scans `app.json`, `Procfile*`, `config/**`, `bin/**`, `script/**`, `.github/workflows/**`; reads only, changes none of them)

## Design decisions

- Code: `app/jobs/winback_email_job.rb`, the `winback_email` entry in `config/recurring.yml` (production section,
  like the other daily tasks), specs above.
- The job iterates `WinbackAudience.call(now: Time.current).order(:id)` in batches.
- Flag check is per recipient inside the job loop (`FeatureFlag.enabled?(:winback_email, user)`); members skipped
  for the flag are counted in `skipped_flag`, do not count toward the cap and are not claimed.
- Delivery: `WinbackMailer.recap(user.id).deliver_now` inside the job, one member at a time, after the claim
  (`update_all` guarded by the same 90-day condition, true only for the winning claim). On `StandardError`,
  restore the previous `winback_email_sent_at` and count `failed`. Model on `FeatureAnnouncementBroadcast`.
- `PER_RUN_CAP = 50` is a constant (Gmail SMTP throttles around 100 logins); changing it is a later card.
- Frequency: the 90-day rule is the only cap; with one run a day it also satisfies "at most one per angler per day".
- Flag `winback_email`: unset in production means off (`lib/feature_flag.rb`). This card, and every agent after it
  (developer, releaser, orchestrator, release-watcher), never sets `FEATURE_WINBACK_EMAIL` to anything but `off`.
  The release-watcher may set it `off` as a kill switch.
- App map: add the job and specs to the `email_broadcasts` feature and update its notes: "daily win-back job,
  flag winback_email; real sends only when Scott sets the flag (admins, then on)".

## Out of scope
- Changing `PER_RUN_CAP`, sending over a single SMTP connection, or any email provider change.
- The audience, recap and email content (S2F-012); admin preview and metric (S2F-013).
- Setting `FEATURE_WINBACK_EMAIL` anywhere (Scott, DEFERRED).

## DEFERRED (needs Scott)
- Scott sets `FEATURE_WINBACK_EMAIL=admins` himself for the admins-only first runs, after reviewing an admin
  preview (S2F-013), and later sets it `on` for real sends to anglers. The loop (orchestrator, releaser,
  release-watcher) may only ever set it `off`.

## Notes for the developer
- Recurring tasks must be safe to run late (`OperationsCheck` re-runs missed ones), which the atomic claim gives you.
- In test an unset flag counts as on: the "flag unset sends nothing" example must pass an explicit env/stub
  representing production's unset value (stub `FeatureFlag.default_value` to `''`, or have the job accept an
  `env:` it passes to `FeatureFlag.enabled?` and give it `{ 'FEATURE_WINBACK_EMAIL' => '' }`).
- No emails/ids in logs or Sentry (`docs/operations.md` signal rule): log counts only, and report a failed
  delivery (if at all) with the exception class only.
- Hot/shared files: `config/recurring.yml`, `docs/app_map.yml`.

## Log
- 2026-12-12 refiner: created (split from S2F-012, judge fixes 1-3: old criteria 5-10; depends on S2F-011 and S2F-012; DEFERRED rewritten so only Scott sets admins/on and agents only off)
- 2026-12-12 judge: approve (round 2, new card from the S2F-012 split). Meets Scott's I-007 condition: unset/off sends nothing, admins-only first, only Scott sets admins/on (DEFERRED), agents only off; depends on S2F-011 opt-out; 90-day rule + daily run satisfies one send per angler per day.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/285 (branch `claude/s2f-015-winback-email-job`, head `e732623`; stacked on #277 / S2F-012, built from `origin/claude/s2f-012-winback-email` merged with `origin/main`; catch it up by merging main after #277 lands). The card's front-matter `branch:` says `card/S2F-015-winback-email-job`, but the orchestrator named the branch `claude/s2f-015-winback-email-job`.
- bin/verify: not run as one command (cloud session, no Chrome). Stages I ran by hand on 2026-12-13, all green: `bin/app-map --check`; `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4347 examples, 0 failures, 63 pending); `bin/rubocop`; `bin/lint`; `bundle exec brakeman`; `yarn test`; `bin/changed-lines-coverage --only ruby` (76/76 lines, 26/26 branch arms); `bin/tests-accompany-code`. No JS changes. System specs and Playwright were not run here: `CI gate` is the proof for them. The new specs passed with SPEC_CLOCK set to utc-midnight, month-end, year-end and leap-day.
- Files: `app/jobs/winback_email_job.rb` (new), `config/recurring.yml` (task `winback_email`), `spec/jobs/winback_email_job_spec.rb` (new), `spec/config/winback_flag_default_spec.rb` (new), `spec/jobs/retry_policy_spec.rb` (added to other_delivery_jobs: dropped and reported, never retried, not recovered after process death), `spec/queue/solid_queue_end_to_end_spec.rb` (runs it twice through real Solid Queue and checks that only one email goes out), `docs/app_map.yml` (email_broadcasts code/specs/summary/notes; the merge conflict with main is resolved by keeping both sides).
- For the reviewer:
  - `config/recurring.yml` is changed. With the flag unset or off, a run does one flag check (`FeatureFlag.enabled?(:winback_email, ANY_ADMIN)`, a stand-in admin: the flag is off for everyone exactly when it is off for an admin) and runs no query. It logs `sent: 0, failed: 0, skipped_flag: 0`. A spec checks that no SQL runs.
  - The claim is `WinbackAudience.call(now:).where(id:).update_all(winback_email_sent_at: now)`. One UPDATE re-checks the opt-out, the confirmed address and the 90-day rule, so a member who opts out mid-run, or one claimed by another run, is not emailed. Specs cover both cases. A failed delivery restores the previous value only where the column still holds this run's claim.
  - The per-recipient flag check still happens inside the loop (criterion 1). Under `admins`, non-admins are counted in skipped_flag and are not claimed.
  - No agent sets FEATURE_WINBACK_EMAIL anywhere. `spec/config/winback_flag_default_spec.rb` scans app.json, Procfile*, config/**, bin/**, script/** and .github/workflows/**. I left `config/mutation.yml` and `.github` untouched.

## Review
History: round 1 (this one).

Range reviewed: `git diff 050dcf6 e732623` (card commits only, on top of S2F-012's branch merged with main). CI gate on e732623eac96701364dee3a8a02aec89ff85320a: `success` (REST check-runs). The new and touched specs pass locally (winback_email_job, winback_flag_default, recurring_tasks, retry_policy: 93 examples, 0 failures).

Verdict: approve

Findings: none blocking.

What I checked against Scott's condition and the card:
- Flag: one off-for-everyone check `FeatureFlag.enabled?(:winback_email, ANY_ADMIN)` before any query, then a per-member check in the loop (AC1). Under `admins` non-admins are counted in `skipped_flag`, are not claimed and do not count toward the cap. The "flag off ... runs no query" spec subscribes to `sql.active_record` and would fail if the gate were dropped. The "flag unset" spec stubs `default_value` to production's `''`.
- ANY_ADMIN stand-in is sound against `lib/feature_flag.rb` as it is now: `enabled?` is true for an ON value whatever the user is, true for `admins` only when `admin? == true`, and false for anything else. So it is false for ANY_ADMIN exactly when it is false for every user. If FeatureFlag later gains a mode that enables non-admins only (per-id lists and the like), the stand-in fails closed and sends nothing. It never fails open.
- Claim (AC3): `WinbackAudience.call(now:).where(id:).update_all(...)` is one UPDATE whose WHERE re-checks marketing_recipients, confirmed, the `winback` opt-out, lapsed activity and the 90-day rule. The specs cover an opt-out and a competing claim landing between load and claim, and both would fail with a bare `User.where(id:)` claim. The release only restores rows still holding this run's `@now`, so it cannot undo another run's claim. Quoting of `@now` is the same in the write and the compare (timestamp(6)).
- Failure: `rescue StandardError` around `deliver_now` restores the claim, counts `failed` and continues. Nothing goes to Sentry (spec asserts `capture_exception` is not called, using an exception whose message is the address). Errors outside delivery (for example the DB) fall through to ApplicationJob's `discard_on`/`report_dropped`, which reports the class and message only. No PII there.
- Cap (AC2): `PER_RUN_CAP = 50`, `find_each(order: :asc)` by id, break on `sent >= cap`. Spec with the cap stubbed to 2 shows the remainder going out on the next run, and a constant spec pins 50.
- Logging (AC4): one `Rails.logger.info({ event: 'winback_email.run', sent:, failed:, skipped_flag: })`. StructuredLog merges Hash messages as JSON keys. The spec asserts the exact hash and that no address or name appears in any info line.
- recurring.yml (AC5): production section, `WinbackEmailJob.perform_now`, `every day at 3:05pm`. The generic recurring_tasks_spec example covers it, and `bin/ci-queue-in-puma` counts tasks from the file, so it adjusts by itself.
- AC6: winback_flag_default_spec only reads app.json, Procfile*, config/**, bin/**, script/** and .github/workflows/**, and it also checks that the glob really reached Procfile, recurring.yml and bin/verify. No file in the diff sets FEATURE_WINBACK_EMAIL.
- retry_policy_spec and solid_queue_end_to_end_spec only add: one hash entry, a TimeHelpers include, one example, and the class name in the coverage list. Nothing was loosened or removed. `recover_after_process_death` stays false.
- Gate and hard-stop status of `config/recurring.yml`: it is not a hard stop. It matches none of the `HARD_STOPS` paths in `script/agent_loop/risk_score.rb` or the categories in `docs/agent_workflow.md`. It does score in the `config` area (15 points), and `app/jobs/` adds `jobs_mail` (5). Expect a medium tier from `bin/risk-score` (90% changed-line coverage; dev reports 76/76 lines). The card's `hard_stop: []` is correct for the diff. Sending to members stays gated by Scott's DEFERRED flag setting, not by a hard stop.
- app_map: job and both specs are listed under email_broadcasts, and the summary and notes describe the behaviour truthfully.
- Scope: the 7 files match the card's Design decisions. There is no `.github/`, `script/ci/` or `bin/ci-*` change.

Optional:
- `app/jobs/winback_email_job.rb` `send_to_audience`: the cap counts only `sent`, so if SMTP is down with the flag on, one run walks the whole audience, waiting out a timeout for each member (claim, fail, release). This is what the card asks for ("continues with the next member"). A later card could stop after a few consecutive failures to keep the run short.
- `spec/config/winback_flag_default_spec.rb` "leaves the job sending nothing in production while the variable is unset" exercises `FeatureFlag` with `env: {}`, not the job. The job-level proof is the "flag unset sends nothing" example in winback_email_job_spec. Harmless, but it duplicates that example.

Review-only principles: 1 ok (no coordinates; the job passes only user ids); 2 n/a (no spot data and no signed-out surface); 3 n/a (no disables added); 4 n/a (no AzureService); 5 n/a (no forms); 6 n/a (no feed code); 7 n/a (no admin aggregation); 8 ok (not a backfill; the job is idempotent through the claim, uses find_each, and its outbound mail is capped at 50 a run); 9 ok (every new example fails without its line of the change; stubs are only on Mailer, Sentry, ENV and default_value, never on WinbackEmailJob); 10 n/a (a member's own recap, no new content interaction); 11 n/a (no UI); 12 ok (commit message, comments and log carry no names or emails; the spec's display name is a fixture).

## QA
History: round 1 (this one), 2026-12-13, qa agent.

Tested on `claude/s2f-015-winback-email-job` in `/home/user/wt/S2F-015`, from e732623. I pushed one test-only commit, so the head is now **b1fe5c9**: new examples in `spec/jobs/winback_email_job_spec.rb` and `spec/config/recurring_tasks_spec.rb`, no app code changed. Re-score risk on the new head.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Flag unset/off sends nothing; admins only to admins; on to the audience | pass | "flag unset sends nothing", "flag off sends nothing and runs no query", "flag admins sends only to admins", "flag on sends to the audience". Each mutant fails at least one named example: global gate removed, per-member check removed, per-member check using ANY_ADMIN. Dev DB run (delivery `:test`, flag set in my process only, all inside a rolled-back transaction, QA Angler made lapsed): off gave 0 sent; admins gave 0 sent, skipped_flag 1; on gave 1 sent (QA Angler). |
| 2 | At most PER_RUN_CAP (50) a run, oldest id first, the rest on later runs | pass | "stops at the per-run cap" fails for `>` instead of `>=` and for `order: :desc`. "caps real sends at 50 a run" pins 50. "does not count members skipped for the flag toward the cap" fails if every count goes toward the cap. |
| 3 | Atomic claim before delivery; twice the same day sends once; a failed delivery restores the value and continues | pass | "running twice sends once"; "a failed delivery releases the claim and continues". These fail for: claim removed, claim after delivery, bare `User.where` claim, release removed, release to nil, re-raise, stop on first failure. Dev DB: a second run with the flag on sent 0. QA added "a failed delivery does not undo a value written by someone else meanwhile", which kills the surviving unconditional-release mutant. |
| 4 | One `winback_email.run` line with counts only; no address, name or id; no Sentry with the address | pass, with a gap found and closed | "logs counts only" watches only `Rails.logger.info` and `Sentry.capture_exception`, and does not look for user ids. These mutants survived it: a user id in an info line, the address in a warn line, the exception message (the address) at error level, the address in `Sentry.capture_message`. QA added "writes no address, name or user id at any log level and reports nothing to Sentry", which captures every level and every Sentry entry point and kills all four. The job itself was clean. |
| 5 | `config/recurring.yml` task `winback_email`, `WinbackEmailJob.perform_now`, `every day at 3:05pm` | pass, with a gap found and closed | The generic "Solid Queue accepts the schedule and the command" example still passed with the time changed to 3:50pm. QA added "sends the win-back recap every day at 3:05pm, and nothing while the flag is unset", which pins the command and schedule and evaluates the command with production's unset flag. It fails for 3:50pm and for `perform_later`. Checked: QueueHealth does not count a newly added task as missed, so the first deploy does not fire it early. |
| 6 | No checked-in file sets FEATURE_WINBACK_EMAIL | pass | "no checked-in deploy or config file sets FEATURE_WINBACK_EMAIL" is green. Auto mode blocked planting the variable in `.github`/`bin` (off-limits anyway), so I ran the spec's exact glob and regex over a scratch tree in /tmp instead. It flagged app.json, Procfile.dev, bin/verify, a config initializer, a dotfile under config/ and a workflow (including a lowercase spelling). In the repo the variable appears only in specs, the job and docs. |

Time: the card specs plus the new examples pass with SPEC_CLOCK utc-midnight, month-end, year-end, leap-day and 2027-03-31T23:59:59Z. `bin/flake-detect --runs 3` gave the same result every run.
Gates: `bin/verify` ran in full locally and exited 1. All 285 failures are system specs: the local chromedriver (147) does not match Chrome (158), and the proxy blocks the driver download. Non-system rspec had 0 failures. I then ran `bin/app-map --check`, `bin/rubocop`, `bin/lint`, `bundle exec brakeman`, `yarn test` and `bin/tests-accompany-code` by hand: all green. On b1fe5c9 CI is green for RSpec (aggregate with changed-lines coverage), RSpec (system), Playwright, the 4 mutation shards and Tests accompany code. The diff touches no `config/mutation.yml` subject.
CI gate on b1fe5c9 is **red**, only because of "Heroku buildpacks build, release and web": `script/runtime_smoke/heroku_image_stage.rb:342` "before the request no job has ever been stored" ran at 19:00:01 UTC, just after the `*/10` `operations_check` recurring task stored its job at 19:00:00. This is a time-of-day race in the smoke harness, not caused by this card (same check passed on e732623). Re-run that job. A harness fix (exclude recurring jobs from that count) is a health idea.
Unhappy paths: opt-out and unconfirmed members are skipped; an opt-out or a competing claim landing mid-run is not sent (existing examples). Signed-out, other-user, UI and mobile checks do not apply (no UI). Dev data is unchanged: every write was rolled back (sent_at rows 0 before and after, users 23 before and after).

Verdict: pass

## Risk
Verdict: red (script says auto_merge; `CI gate` failed on b1fe5c9)
- Scored against base 050dcf6 (own changes only: 8 files, 444 lines). Tier medium, 32 structural points (+15 config/recurring.yml, +5 jobs_mail app/jobs/winback_email_job.rb, +12 size). Changed-line coverage 100.0% (27/27), tier needs 90%. Script exit 0 (auto_merge). Hard stops: none.
- Local: `bin/rspec --exclude-pattern 'spec/system/**/*_spec.rb'`: 4350 examples, 0 failures, 63 pending (Azurite not reachable here). System specs not run locally (ChromeDriver); CI `RSpec (system)` passed.
- CI on b1fe5c9: `CI gate` = failure; the one failed workflow is `Heroku buildpacks build, release and web` (run 49150099304, step "Release, then web, checked over HTTP"). Failing check: "before the request no job has ever been stored" (`script/runtime_smoke/heroku_image_stage.rb:342`, asserts `select count(*) from solid_queue_jobs` is 0). All other checks passed, including RSpec, system specs, mutants 1-4/4, runtime smoke. On parent df21f96 the same workflow and gate were green.
Gaps:
1. `script/runtime_smoke/heroku_image_stage.rb:342` fails with this card's head: the new `winback_email` entry in `config/recurring.yml:43-49` (or its job wrapper) may store a `solid_queue_jobs` row before the first request in the Heroku image smoke. Developer: reproduce, then fix the cause (job/recurring entry or the smoke's premise, not by deleting the check), or re-run the workflow and re-run `CI gate` if it was a timing flake (the run was at about 19:00 UTC; the schedule is 3:05pm).
Round history: round 1 (b1fe5c9): red.

## Privacy
- 2026-12-13 privacy-auditor at b1fe5c9 (diff 050dcf6..b1fe5c9): clean, 0 findings. Audience excludes unenrolled/opted-out/smoke/house accounts; admins-only gate checked twice; log line carries counts only; atomic claim = once per 90 days; signed unsubscribe.

## Conflicts

- 2026-12-13 release batch C catch-up: merged the new S2F-013 head (ee8a6da, contains new S2F-012 head and origin/main 7814042) into claude/s2f-015-winback-email-job.
  - `spec/jobs/retry_policy_spec.rb`: this side's `WinbackEmailJob => []` and main's `TrophyBeatenNoticeJob => [1, 1]` in other_delivery_jobs; kept both.
  - `spec/queue/solid_queue_end_to_end_spec.rb`: kept both examples (WinbackEmailJob sends once; TrophyBeatenNoticeJob claims the holder's cap) and both class names in the "covers every job class" list.
  - `docs/app_map.yml` (email feature): this side's summary ("sent by a daily capped job"), its two spec globs and the daily-job paragraph; S2F-013/main's Types paragraph and the corrected sentence "the sender (S2F-015) does both; the admin preview (S2F-013) checks the flag and never sets it".
  - `config/recurring.yml` auto-merged: all of main's entries plus `winback_email`. TYPES = winback, trophy_beaten. No gate files differ from main.
  - Local: bin/app-map --check OK; rubocop on 18 changed Ruby files clean; bin/spec-for --no-system over the whole chain's diff vs origin/main (23 files, 116 spec files) 2214 examples, 0 failures, 63 pending. CI gate on e940ebd: success.
  - Verdict: resolved
  - Catch-up: not clean (three conflicted files). Old base 05de6ea, old head b1fe5c9, new main 7814042, new head e940ebd.

## Release

2026-12-13: batch C, PR 285 merged (merge commit) as 3d58a0829033f735a00f02e0baec7dbc6dc4310a; rollback target Heroku v149 (7814042). Win-back email stays off: no FEATURE_WINBACK_EMAIL set.

Release verified (release-watcher, batch C: S2F-012, 013, 015): Heroku v150 (3d58a08) released 2026-12-13T23:03:57Z, previous v149 (7814042); gate run 49176388122 (Post-deploy gate 3d58a08) success; Sentry watch healthy (three 10-minute chunks ending 23:14:43Z, 23:35:41Z, 23:46:56Z; the chunk started at 23:15 hit my own 590s shell timeout and was re-run); monitor.yml no red run after release. FEATURE_WINBACK_EMAIL unset, no flag changes. Status: released.
