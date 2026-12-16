---
id: S2F-046
title: A trophy-beaten email is not sent if the new record went under review or private before it went out
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-015             # the work/ideas.md entry this came from
branch: card/S2F-046-trophy-mail-skips-hidden-trophy
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # existing flag; the mailer only runs under it. No new flag.
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-037]     # S2F-037 (in_review) sets the mutation subjects for the trophy-notice code; this card changes TrophyBeatenMailer
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [spot-privacy, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
