---
id: S2F-046
title: A trophy-beaten email is not sent if the new record went under review or private before it went out
status: released               # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-015             # the work/ideas.md entry this came from
branch: card/S2F-046-trophy-mail-skips-hidden-trophy
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # existing flag; the mailer only runs under it. No new flag.
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # judge: S2F-037 merged (PR 303, 16e996c); config/mutation.yml lists the notice rule and job, not TrophyBeatenMailer
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [spot-privacy, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 311
---

## Why
`TrophyBeatenNoticeJob#perform` loads the trophy with `Trophy.visible` and then queues
`TrophyBeatenMailer.record_beaten(...).deliver_later`. The mail is rendered later, in the mail delivery job. If in
between the winning catch is reported (trophy under review) or turned private, the email still goes out and
describes a record that is hidden from everyone (species, category, measurement). Privacy auditor LOW on S2F-033;
idea I-015 item 2. Real sends were approved 2026-12-15, so it can now happen.

## Acceptance criteria

1. When the trophy is no longer in `Trophy.visible` at render time (its record is under review, or its catch is no
   longer public or is reported), `TrophyBeatenMailer.record_beaten` produces no message: nothing is delivered,
   no error is raised.
   Verify: unit: `spec/mailers/trophy_beaten_mailer_spec.rb` "sends nothing when the trophy went under review after it was queued", "sends nothing when the trophy's catch turned private after it was queued" (each fails before the fix: today a message is built)
2. When the trophy is still visible, the email is unchanged (subject, body, typed unsubscribe link and
   List-Unsubscribe headers).
   Verify: unit: existing `spec/mailers/trophy_beaten_mailer_spec.rb` examples stay green unchanged
3. End to end through the job: a notice queued while the trophy is visible, whose trophy is hidden before the
   queued mail job runs, delivers no email (`ActionMailer::Base.deliveries` stays empty after
   `perform_enqueued_jobs`), and the push and the daily cap claim behave as today.
   Verify: unit: `spec/jobs/trophy_beaten_notice_job_spec.rb` "delivers no email when the trophy is hidden before the mail job runs"

## Design decisions

- The check lives in the mailer, at the top of `record_beaten`: `return unless Trophy.visible.exists?(trophy.id)`
  before `assign_copy`, `unsubscribable` and `mail`. A mailer action that does not call `mail` yields a null
  message that Action Mailer does not deliver; that is the skip. No exception, no retry, no rescheduling.
- Skip silently in the mailer: no log line, no Sentry event (the job already logs `queued` with the trophy id;
  adding coordinates, emails or catch details to any log is forbidden).
- Do not re-check the other job conditions (block, flag, opt-outs, record still stands) in the mailer; the judge
  scoped this to `Trophy.visible`. Opt-outs are already re-honoured by the unsubscribe token flow.
- The job itself is unchanged; the push already goes out at job time with the visible trophy.
- No migration, no new email type, no new flag.
- Judge: S2F-037 is merged (PR 303). `config/mutation.yml` on main lists `app/services/trophy_beaten_notice.rb` and `app/jobs/trophy_beaten_notice_job.rb`, not the mailer, so the mailer is not a mutation subject: the mutants note in Notes does not apply, and adding the mailer to `config/mutation.yml` is out of scope (a gate-config change). The two criterion-1 examples (under review, catch private) are what pins the guard.

## Out of scope
- A trophy or catch deleted between queueing and render: GlobalID deserialization fails in the mail job and no
  email is sent. Any Sentry noise from that is a separate health idea if it shows up.
- Re-checking visibility for the push (sent synchronously at job time) or for the win-back email.
- Item 4 of I-015 (`fonts:material_symbols`).

## Notes for the developer
- Files: `app/mailers/trophy_beaten_mailer.rb` (update its header comment: it re-checks `Trophy.visible` at
  render), `spec/mailers/trophy_beaten_mailer_spec.rb`, `spec/jobs/trophy_beaten_notice_job_spec.rb`,
  `docs/app_map.yml` trophies notes (one sentence).
- Use the existing ways the specs hide a trophy (`Trophy` under review via a `Report`, or the holder catch's
  `public` set false), the same ones `TrophyBeatenNoticeJob`'s specs use; do not stub `Trophy.visible`.
- In the mailer spec, assert on `message.message` being an `ActionMailer::Base::NullMail` or on
  `deliver_now` leaving `ActionMailer::Base.deliveries` empty.
- Invariants: spot privacy (the mailer still reads no spot), the one-a-day cap (`trophy_beaten_notified_at`) is
  untouched. If S2F-037 has merged, the mailer is a mutation subject: kill the new guard's mutants
  (removing the `return`, or checking a different scope).

## Log
- 2026-12-16 refiner: created
- 2026-12-16 judge: approve (gate 1 round 1); judge set overlaps [] (S2F-037 merged in PR 303, 16e996c) and added a Judge design note. Wave 1, runs first, in parallel with S2F-045.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/311 (branch card/S2F-046-trophy-mail-skips-hidden-trophy, head c291a0e)
- Quick checks passed (2026-12-16): `bin/verify --fast` (165 examples, 0 failures; rubocop clean), `bin/lint`, `bin/tests-accompany-code --base origin/main`. Specs I added also pass with SPEC_CLOCK=utc-midnight, month-end, year-end and leap-day. Clock frozen in both files (`freeze_time`).
- CI gate: green on c291a0e (2026-12-16)
- Red first (commit c07a755 run before the code, `bin/rspec spec/mailers/trophy_beaten_mailer_spec.rb spec/jobs/trophy_beaten_notice_job_spec.rb`):
  - trophy_beaten_mailer_spec.rb:150 "sends nothing when the trophy went under review after it was queued": `expected #<Mail::Message ... To: previous.holder@ex...> to be a kind of ActionMailer::Base::NullMail`
  - trophy_beaten_mailer_spec.rb:157 "sends nothing when the trophy's catch turned private after it was queued": same failure, a Mail::Message rather than a NullMail
  - trophy_beaten_mailer_spec.rb:166 "sends nothing when the trophy's catch was reported after it was queued" (extra): same failure, a Mail::Message rather than a NullMail
  - trophy_beaten_notice_job_spec.rb:148 "delivers no email when the trophy is hidden before the mail job runs": `expected [#<Mail::Message ...>].empty? to be truthy, got false`
- e2e: none added. The change is email-only, with no page or browser flow.
- Files: app/mailers/trophy_beaten_mailer.rb (guard plus header comment), spec/mailers/trophy_beaten_mailer_spec.rb, spec/jobs/trophy_beaten_notice_job_spec.rb, docs/app_map.yml (one trophies note)
- For the reviewer:
  - "Catch turned private" uses `update_column(:public, false)`. With `update!`, the recompute hands the record back to the recipient's public catch, so the trophy would be visible again.
  - "Catch reported" first takes the previous catch out of the running, the same way as the job spec's "challenger's catch is under review but still holds the record". Otherwise the report re-awards the trophy.
  - Neither example stubs `Trophy.visible`.
  - The mailer is not in config/mutation.yml (the judge confirmed this), so the mutation check does not run on it. The two examples plus "still sends while the trophy is visible" pin both arms of the guard.

## Review
History: round 1 approve (main d265ebd, head c291a0e; later head 26e5eb0); round 2 diff identity after catch-up merge (this one).

Diff identity: same. Old range d265ebd2b61318bee975967c9f495d8ec5f56ecf..26e5eb003cc88ef62a6979dcb8c33adfe6f9060c, new range 65967552e4d6e0b5246254fb4db4f87d91618cd5..d9fcc0bba3804f70e51669ef1a8ba1095ee897c0 (merge base of the new head = new main). The diffs match apart from `index` lines. Earlier verdict stands. CI gate: success on d9fcc0b.

Round 1 review follows unchanged.


Range: main d265ebd2b61318bee975967c9f495d8ec5f56ecf (merge base = main), head c291a0ede2e3864d3bfe496ad76d409d20a3beff. CI gate: success on c291a0e.

Verdict: approve

Findings: none.

- AC1: `app/mailers/trophy_beaten_mailer.rb:21` `return unless Trophy.visible.exists?(trophy.id)` before `assign_copy`/`mail`. Pinned by `spec/mailers/trophy_beaten_mailer_spec.rb` "went under review" (Report on the trophy) and "catch turned private" (`update_column`, explained in the spec and in ## Dev), plus an extra "catch was reported" example. Each asserts NullMail, no raise, empty deliveries; without the guard a Mail::Message is built, so they fail. `Trophy.visible` is not stubbed.
- AC2: existing mailer examples unchanged; "still sends while the trophy is visible" covers the other branch of the guard.
- AC3: `spec/jobs/trophy_beaten_notice_job_spec.rb` "delivers no email when the trophy is hidden before the mail job runs" runs the real notice job, hides the trophy, runs MailDeliveryJob. It asserts no deliveries, one push and the cap still claimed, and no Sentry event.
- Scope: four files, all named in the card. Job, push, cap, flag and mutation config are unchanged. No log line, no new surface or outbound call. The idea came from the privacy auditor, not triager/feedback/release.
- app_map: trophies notes gained one true sentence. No new files.
- Test-first: 714042e (specs only) comes before c291a0e (code).

Optional:
- The `Red first:` lines in ## Dev name commit c07a755, which is the pre-amend version of 714042e. The "catch was reported" setup changed after that run. Both versions fail without the guard (a message is built), but pointing the line at 714042e would match the branch history.

Review-only principles: 1 ok (the mailer reads no spot, no coordinates); 2 n/a (an email, not a signed-out surface); 3 n/a (nothing disabled); 4 n/a (no AzureService); 5 n/a (no form); 6 n/a (no feed code); 7 n/a (no admin); 8 n/a (no backfill or migration); 9 ok (all four new examples fail without the guard; the only stub is PushNotifier, which is not under test); 10 ok (tightens a hidden-content rule, Reportable honoured; no new way to see content); 11 n/a (no UI); 12 ok (commit messages and comments carry no names or emails; the spec emails are fixture addresses that were already there).

## QA
History: round 1 (this one), 2026-12-16, on c291a0e; test-only commit pushed, new head 26e5eb0 (re-score risk on it).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Hidden trophy at render -> no message, no error | pass | `spec/mailers/trophy_beaten_mailer_spec.rb` "sends nothing when the trophy went under review after it was queued", "...catch turned private...", "...catch was reported..." (NullMail, `deliver_now` no raise, deliveries empty; `Trophy.visible` not stubbed). All three fail against main's mailer. QA added "still sends once the report on the trophy was dismissed before render" and "still sends when a different trophy (the species' weight record) went under review" (guard hides only what `Trophy.visible` hides). |
| 2 | Visible trophy -> email unchanged | pass | Existing mailer examples untouched in the diff (additions only) and green; "still sends while the trophy is visible". |
| 3 | End to end via job: hidden before mail job -> no email; push and cap as today | pass | `spec/jobs/trophy_beaten_notice_job_spec.rb` "delivers no email when the trophy is hidden before the mail job runs" (push once, cap claimed, no Sentry). QA added "delivers no email when the trophy's catch turned private before the mail job runs" and the positive control "delivers the email through the mail job when the trophy is still visible" (proves the empty deliveries come from the guard, not the harness). |

- Flag `trophy_beaten_notice`: mailer is not flag-gated; the job's flag-off examples ("sends nothing with the flag off for the previous holder", "sends no push with the flag off...", "the flag is off for the previous holder") stay green, so old behaviour with the flag off is unchanged.
- Proven to fail without the change (`git checkout origin/main -- app/mailers/trophy_beaten_mailer.rb`): 5 failures (the 3 dev mailer examples, the dev job example, QA's private-catch job example); restored after.
- Hand mutation of the guard (mailer is not in `config/mutation.yml`, so `bin/mutation-test` n/a): `Trophy.not_under_review` (2 fail), `Trophy.held_by_public_catch` (3 fail), `Trophy.exists?` (5 fail), `Trophy.visible.exists?` with no id (1 fail), `Trophy.visible.exists?(previous_catch.id)` (killed only by QA's positive job control). No survivors.
- Clock: both files green with SPEC_CLOCK=utc-midnight, month-end, year-end, leap-day (48 examples); both files freeze time.
- Unhappy paths: signed-out/other user/mobile/:app n/a (email only, no UI, so app not run); no log line or Sentry event on skip; mailer still reads no spot.
- PR checks on c291a0e: CI gate, RSpec (both legs + aggregate), Tests accompany code: success.
- Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system` over the card's files (169 examples, 0 failures), `bin/rubocop` and `bin/test-hygiene` on the spec files (clean). Full `bin/verify` not run (CI gate on 26e5eb0 is the full run).

Verdict: pass

## Risk
Verdict: auto_merge
Tier: low. Structural 11 points (+5 jobs_mail app/mailers/trophy_beaten_mailer.rb, +6 size), 4 files, 131 lines.
Changed-line coverage 100.0% (1/1); the low tier needs 80%.
Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4702 examples, 0 failures, 63 pending. System specs rely on `CI gate`.
CI gate: success on d9fcc0b (all workflows green, including RSpec (system), Playwright e2e, Brakeman). Branch is caught up with origin/main (merge commit d9fcc0b).
Gaps: none. Sanity check: the guard is a single `Trophy.visible.exists?` early return and the specs cover both the hidden and the visible case. No schema, no new coordinate or privacy surface.
Hard stops: none.
History: round 1 auto_merge/low on 26e5eb0; round 2 re-scored on d9fcc0b after catch-up, unchanged.

## Privacy
privacy-auditor, 2026-12-16, PR 311 26e5eb0 vs d265ebd: 1 finding (LOW). Closes the earlier LOW (Trophy.visible re-checked at render: under review, private catch, reported catch).
- LOW app/mailers/trophy_beaten_mailer.rb:20: previous_catch is not re-checked; its measurement goes only to its own owner, so no cross-user leak. Fragile pattern only; revisit if the copy ever names data from a catch the recipient doesn't own.

## Conflicts
History: round 1 (2026-12-16), catch-up merge of main 6596755 (S2F-043).

- Files: none conflicted. Main changed only `docs/test_reliability.md`, `e2e/journeys.spec.ts`, `e2e/support/journey.ts`. The card changed `app/mailers/trophy_beaten_mailer.rb`, `docs/app_map.yml` and two specs. The two sides share no files.
- Merge: `git merge --no-edit origin/main` (ort, no conflicts), commit "Merge origin/main into card/S2F-046-trophy-mail-skips-hidden-trophy".
- Quick checks: `bin/rspec spec/mailers/trophy_beaten_mailer_spec.rb spec/jobs/trophy_beaten_notice_job_spec.rb` (48 examples, 0 failures), `bin/verify --fast` passed. No view or JS file conflicted, so no `bin/lint`.
- Catch-up: clean. Old base d265ebd2b61318bee975967c9f495d8ec5f56ecf, old head 26e5eb003cc88ef62a6979dcb8c33adfe6f9060c, new main 65967552e4d6e0b5246254fb4db4f87d91618cd5, new head d9fcc0bba3804f70e51669ef1a8ba1095ee897c0. `git diff <old base> <old head>` and `git diff <new main> <new head>` are identical once `index` lines are removed.
- CI gate on d9fcc0b: success (2026-12-16)

Verdict: resolved

## Release
- 2026-12-16 releaser: merged PR 311 (squash) as 0dce2da1763127529b51f1beca72f999c3989c84 on head d9fcc0b. Re-checked: QA pass, Risk auto_merge, hard_stops [] from bin/risk-score on d9fcc0b, CI gate success, mergeable, up to date with main, no migration. Previous release (rollback target): Heroku v184, commit 65967552e4d6 (S2F-043), current at merge. Deploy is automatic on main; release-watcher next.

Release watch (2026-12-16, release-watcher):
- Heroku v185 (commit 0dce2da1763127529b51f1beca72f999c3989c84), released 2026-12-16T05:41:44Z, status succeeded. Previous v184 / 6596755.
- Post-deploy gate: run 49728591463, success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49728591463).
- Sentry watch: the 30-minute background `watch` was stopped by the sandbox's background time limit before it printed a verdict. A foreground `watch --since 2026-12-16T05:41:44Z` at 06:38Z (55 minutes after release, 2 checks) returned healthy; no regression reasons. Latest monitor.yml run (05:13Z) green and before release.
- Undone: nothing. Fix idea: none.
Status: released
