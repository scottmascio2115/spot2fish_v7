---
id: S2F-071
title: The switched-off trip-invite jobs and mailer are deleted, so nothing in the app can turn a typed address into an account
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-043
branch: card/S2F-071-delete-dead-trip-invite-code
depends_on: [S2F-070]   # must be merged before dev starts (ready_to_release on 2026-12-17): this card edits the flag-off contexts S2F-070 created in the trips specs
touches_schema: false
ios: false
flag: none              # invisible health work: nothing an angler sees or gets changes (no invite was ever sent)
hard_stop: [gate_integrity]   # approved by Scott 2026-12-17 (work/decisions.md, I-043 slice 2: "removing the dead trip-invite code", deletes spec files, edits config/mutation.yml). Also edits bin/ci-queue-in-puma (a bin/ci-* gate file) only to stop enqueueing the deleted job; see Open questions.
overlaps: [S2F-062, S2F-072]  # S2F-062: docs/app_map.yml, e2e/journeys.spec.ts; S2F-072: same trips specs, trip.rb, backdoor, journey
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
`Trip::INVITES_ENABLED = false` (`app/models/trip.rb:34`) means nothing enqueues
`TripSummaryKickoffJob`, so `AddUserToTrip` and `TripSummaryMailer` never run. They are still kept
alive and mutation-tested: `AddUserToTrip`, if ever switched on, would create an account with a
random password and `agreed_to_terms = true` for any address typed into the trip form. Keeping that
code around invites someone to flip the switch back. I-043 slice 2; Scott approved deleting it on
2026-12-17 (`work/decisions.md`). S2F-070 already removed the form field behind
`trip_form_without_emails`; this card deletes only the dead code behind the switch. It does not
touch `trip_emails` storage (S2F-072) or the table (S2F-074).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Creating a trip (with or without addresses, flag on or off) still queues no job and invites nobody: no account, membership, push or email for the addresses.
   Verify: integration: `spec/requests/trips_spec.rb` existing "invites nobody: no job, account, membership, push or email for the listed addresses" (in S2F-070's flag-off context, unchanged) and "ignores trip[emails] when trip_form_without_emails is on: ..." (unchanged) · unit: `spec/models/trip_spec.rb` new "creating a trip queues no job" (`expect { create(:trip) }.not_to have_enqueued_job`)
2. The invite switch, the jobs and the mailer no longer exist: `TripSummaryKickoffJob`, `AddUserToTrip`, `TripSummaryMailer` and `Trip::INVITES_ENABLED` are not defined, and `Trip` has no `after_create` callback.
   Verify: unit: `spec/models/trip_spec.rb` new "has no trip-invite switch, jobs or mailer" (`Object.const_defined?` false for each class name, `Trip.const_defined?(:INVITES_ENABLED, false)` false, `Trip._create_callbacks.select { |c| c.kind == :after }` empty)
3. The trips journey still proves nobody is invited, without reading the removed switch: creating a trip sends no mail to the invitee or the creator, the trip has one member, and no account exists for the invitee.
   Verify: e2e: `e2e/journeys.spec.ts` "trips: create with spots, only the creator can delete, invites send nothing" (the `trip_invites` backdoor result no longer has `invites_enabled` or `invite_jobs`; the rest of the expectation and both `mailFor` checks unchanged)
4. The job-safety guards still cover every job class in `app/jobs`, and the rule "a job's email argument never reaches Sentry" is still proven.
   Verify: unit: `spec/jobs/retry_policy_spec.rb` (the two deleted classes removed from `other_delivery_jobs`; "never leaves the email address in a job argument in the Sentry report" rewritten against a job class defined inside the spec that takes `{ user_email: }`, and it must fail if `ApplicationJob#report_dropped` puts the job's arguments in `extra`) · `spec/services/interrupted_job_recovery_spec.rb` "reports jobs that email or push to Sentry and drops them, leaving nothing failed" (two entries removed) · `spec/queue/solid_queue_end_to_end_spec.rb` "covers every job class in app/jobs" (two names removed; the two examples for the deleted classes removed)
5. The queue-in-Puma CI check still proves a separate process enqueues and the Puma supervisor runs jobs, with four jobs instead of five.
   Verify: CI: `Queue in Puma` workflow (`bin/ci-queue-in-puma`) green on the PR, with `TripSummaryKickoffJob` removed from the enqueue list, the stored count `5` -> `4` and the finished list `GeocodeSpotJob,QueueSmokeJob,UnfurlLinkJob,UserWelcomeJob`
6. Mutation testing still covers trip deletion: the `config/mutation.yml` entry keeps `#deletable_by?` as its only subject and no surviving mutant is introduced.
   Verify: CI: `Mutation testing` workflow green on the PR (or `bin/mutation-test` for the "Trip deletion" entry), with `spec/models/trip_spec.rb` and `spec/requests/trips_spec.rb` as its specs

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Delete: `app/jobs/trip_summary_kickoff_job.rb`, `app/jobs/add_user_to_trip.rb`, `app/mailers/trip_summary_mailer.rb`, `app/views/trip_summary_mailer/` (the folder), `spec/jobs/add_user_to_trip_spec.rb`, `spec/jobs/trip_summary_kickoff_job_spec.rb`, `spec/mailers/trip_summary_spec.rb`, `spec/mailers/previews/trip_summary_mailer_preview.rb`, `spec/mailers/previews/trip_summary_preview.rb` (an empty preview class).
- `app/models/trip.rb`: remove `INVITES_ENABLED` and its comment block, `after_create :trip_summary_kickoff_worker` and the private `trip_summary_kickoff_worker`. Keep `has_many :trip_emails`, `attr_accessor :emails`, `deletable_by?` and everything else exactly as is (S2F-072 owns `trip_emails`).
- `spec/models/trip_spec.rb`: delete the commented-out "callbacks" block; add the two examples of criteria 1 and 2.
- `spec/controllers/trips_controller_spec.rb`: delete the `before { allow(TripSummaryKickoffJob)... }` stub; nothing else.
- `TripsController`, the form, the empty state, the `trip_form_without_emails` flag and its `docs/feature_flags.yml` entry are not touched.
- `config/mutation.yml`: in the "Trip deletion and invites switch" entry, rename it to "Trip deletion" and keep `only: ["#deletable_by?"]`; specs unchanged. Nothing else in the file.
- `bin/ci-queue-in-puma`: remove the `TripSummaryKickoffJob.perform_later(0)` line, change the stored count to 4 and the expected finished list as in criterion 5. Do not add a replacement job.
- `spec/jobs/retry_policy_spec.rb` email rule: define the stand-in inline, e.g. `stub_const('InviteLikeJob', Class.new(ApplicationJob) { def perform(params) = raise(...) })`, and keep the example name. It replaces a deleted example's subject; it must not weaken the assertion (`extra.to_s` excludes the address).
- `e2e/support/backdoor/commands.rb#trip_invites`: remove the `invites_enabled` and `invite_jobs` keys (and the `invite_jobs` local); keep `exists`, `stored_emails`, `members`, `accounts_for_invitees`. Update the journey's type and `toMatchObject` to match. Keep the "sleep-ok" wait: it is what proves no job runs later. S2F-072 removes the command entirely.
- `docs/operations.md`: in the "ignored on purpose" table drop "`AddUserToTrip` job (duplicate)," from the row, keep the rest of the row.
- `docs/app_map.yml` (required deliverable, was criterion 8; proven by `bin/app-map --check` in `CI gate`): the app map matches the code. Remove the deleted files from `trips` `code`/`specs`; summary: "Group your spots into a trip with dates; members can view it and only the creator can delete it. The trip form's old Emails field (stored in trip_emails, never sent) is hidden and no longer stored behind flag trip_form_without_emails." Notes: "No invites and no AI: the switched-off invite jobs and trip summary email were deleted (S2F-071)." `skills: []`. In the `email_broadcasts` notes drop "TripSummaryMailer and " from the footer sentence (it then reads "IosAnnouncementMailer (several recipients / prospects) keeps the /email_enroll footer.").

- Judge: open question 1 answered: the `bin/ci-queue-in-puma` edit is covered by Scott's 2026-12-17 approval of removing the dead trip-invite code, because the script only enqueues `TripSummaryKickoffJob` as one of its sample jobs and must stop naming a deleted class; it still proves enqueue-from-another-process and run-in-Puma. Condition: the diff to that file is exactly the three changes in the bin/ci-queue-in-puma decision above (enqueue line removed, stored count 5 -> 4, finished list). Any other change to it, or to any other gate file not named in this card, is not approved and sends the card to `needs_scott`.
- Judge: the pre-merge production queue count (criterion 7) is removed: agents never run anything against production (docs/agent_workflow.md rules 5 and 6; only the release-watcher and flag-rollout touch production, and only through their scripts). A leftover queued job of a deleted class would raise in Solid Queue and show in the release-watcher's 30-minute Sentry watch, which is the rollback trigger. If Scott wants the count first, he runs it himself; it is not a merge blocker.
- Judge: `depends_on: [S2F-070]` says "merged (PR 324)", but S2F-070 is `ready_to_release` on 2026-12-17. Development starts only after S2F-070 is merged.

## Open questions
1. (Answered by the judge 2026-12-17: covered, exact three-change diff only; see Design decisions.) Scott's 2026-12-17 approval names "deletes specs, edits config/mutation.yml". This card must also edit `bin/ci-queue-in-puma` (a gate file under `bin/ci-`), only because that script enqueues the deleted job. Proposed answer: covered, since it is part of removing the same dead code and changes no check's strength (the script still proves enqueue-in-another-process and run-in-Puma). If the judge reads the approval narrowly, one line to Scott.

## Out of scope
- `trip_emails`: the model, association, controller writes, form flag-off path and the flag itself (S2F-072); the table and its rows (S2F-074).
- `e2e/support/backdoor/commands.rb#trip_member`: still used by the journey, stays.
- `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb`: builds its own scratch `trip_emails` table; unaffected.
- A real invite (I-039, its own `trip_invites` table).
- Native iOS.

## Notes for the developer
- Files: the deletions above, `app/models/trip.rb`, `spec/models/trip_spec.rb`, `spec/controllers/trips_controller_spec.rb`, `spec/jobs/retry_policy_spec.rb`, `spec/services/interrupted_job_recovery_spec.rb`, `spec/queue/solid_queue_end_to_end_spec.rb`, `config/mutation.yml`, `bin/ci-queue-in-puma`, `e2e/support/backdoor/commands.rb`, `e2e/journeys.spec.ts`, `docs/operations.md`, `docs/app_map.yml`.
- Red first: criterion 2's example fails today (constants defined, callback present); criterion 1's unit example passes today (switch off) and is a guard. The rewritten Sentry example must be shown failing with `report_dropped` temporarily adding `arguments` to `extra` (note it in `## Dev`, then revert).
- `grep -rn "TripSummary\|AddUserToTrip\|INVITES_ENABLED" app spec lib config e2e bin script docs --exclude-dir=history` must come back empty when done.
- Invariants: `ensure_eula!`/`authenticate_user!` untouched (no controller change); no AI path (the mailer never called Azure); N+1: nothing changes in a request.
- Risk score will report `gate_integrity` (deleted spec files, `config/mutation.yml`, `bin/ci-queue-in-puma`): that is the approved stop, not a reason to rework the card.

## Log
- 2026-12-17 refiner: created (I-043 slice 2, dead code; Scott approved 2026-12-17)
- 2026-12-17 judge: revise (round 1): 8 criteria, cap 6. Fixes: (1) remove criterion 7 (production queue count: agents never touch production; see Judge decision); (2) move criterion 8 (app map) to Design decisions as a required deliverable, `bin/app-map --check` already runs in CI gate; keep criteria 1-6 as they are. Open question 1 answered (covered, exact diff only). Fixed workflow name `Mutation testing`. Wait for S2F-070 to merge.
- 2026-12-17 refiner: applied judge round 1 fixes: (1) removed criterion 7 and its pre-merge queue-check design decision; (2) moved criterion 8 (app map) into the docs/app_map.yml design decision as a required deliverable; depends_on note corrected (S2F-070 not yet merged). 6 criteria.
- 2026-12-17 judge: approve (round 2): 6 criteria, both round-1 fixes applied, every Verify names a real spec or workflow; gate_integrity covered by Scott 2026-12-17, bin/ci-queue-in-puma diff limited to the three named changes. Dev starts after S2F-070 merges.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
