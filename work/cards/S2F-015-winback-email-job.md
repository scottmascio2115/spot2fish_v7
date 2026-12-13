---
id: S2F-015
title: Lapsed anglers get the win-back recap from a daily job, capped per run (sends nothing until Scott sets the flag)
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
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
