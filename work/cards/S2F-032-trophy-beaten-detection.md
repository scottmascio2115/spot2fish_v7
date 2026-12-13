---
id: S2F-032
title: A real new trophy record queues one "your record was beaten" notice for the previous holder, at most one a day (delivers nothing yet)
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-032-trophy-beaten-detection
depends_on: [S2F-031]   # the daily cap writes users.trophy_beaten_notified_at
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # checked for the previous holder at detection and again in the job; unset/off in production queues nothing
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-033, S2F-034, S2F-036]  # 033/034 add their delivery to the job this card creates; 036 reads the cap column this job writes (no shared file)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 2 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
When another angler takes a Trophy Case record, the old holder never finds out (I-009). `TrophyAwarder` already
recomputes the holder on every catch save, but its holder changes also come from moderation (a report hides the
holder, an admin revokes it), from the holder going private, and from deletion. Only a real new record may notify.
This card decides when a change is a real new record and queues one job per beaten holder, with the per-member
daily cap. Delivery (email S2F-033, push S2F-034) plugs into the job.

The number it moves: weekly active anglers (`work/strategy.md` goal), through behaviour 2, "an angler comes back
between trips". An admin sees it on `/admin` in S2F-036's "Trophy notices" section: members notified in the last
7 days and how many of them logged a catch or saved a spot after their notice.

## Acceptance criteria

1. With `trophy_beaten_notice` on, when angler B saves a public catch with a photo whose length (or weight)
   strictly exceeds angler A's record-holding catch of that species, and the save commits, exactly one
   `TrophyBeatenNoticeJob` is enqueued with that trophy's id and A's catch id, scheduled to run 15 minutes after the
   commit (not immediately), so photo moderation of B's catch runs first; if the save's transaction rolls back,
   none is.
   Verify: `spec/services/trophy_beaten_notice_spec.rb` "queues one notice, 15 minutes out, for the previous holder when another angler's catch beats the record" and "queues nothing when the save rolls back"
2. No job is enqueued when the holder changes for any reason other than being outscored: A's catch is made private,
   reported (review starts or clears), revoked by an admin (`Trophy#revoke!`), deleted or moved to another species;
   A lowers their own catch's measurement below B's; B's catch only ties A's; B beats a record B already held; or
   `TrophyAwarder` / `rake trophies:reevaluate_private` re-runs with nothing changed.
   Verify: `spec/services/trophy_beaten_notice_spec.rb` "queues nothing when the holder changes without being outscored" (one example per case listed)
3. No job is enqueued when A has blocked B or B has blocked A, or when `trophy_beaten_notice` is off for A.
   Verify: `spec/services/trophy_beaten_notice_spec.rb` "queues nothing across a block" and "queues nothing with the flag off for the previous holder"
4. Running the job claims the cap: it sets A's `trophy_beaten_notified_at` to now and calls the delivery step once;
   a second job for A within 24 hours (any species or category) delivers nothing and leaves the timestamp alone;
   after 24 hours it delivers again. Two jobs for A running at once deliver once.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "delivers at most one notice per member per 24 hours" and "two concurrent jobs deliver once"
5. The job delivers nothing and does not claim the cap when, by the time it runs, the trophy is gone, A's catch is
   gone, the trophy is no longer held by another angler's catch that beats A's, the trophy is under review, B's
   catch got a moderation report (a pending `Report`, as `ModeratePhotoJob` files) before the job ran, or the flag
   is off for A.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "does nothing when the record no longer stands" (one example per case, including "the challenger's catch got a moderation report before the job ran")
6. The existing Trophy Case behaviour is unchanged.
   Verify: `spec/services/trophy_awarder_spec.rb`, `spec/models/trophy_spec.rb`, `spec/tasks/trophies_reevaluate_private_spec.rb`, `spec/requests/trophy_card_query_growth_spec.rb` (existing examples, unchanged, still green)

## Design decisions

- "Real new record" (all must hold), checked per category in `TrophyAwarder#award` when a persisted trophy row's
  `catch_id` moves from catch P to catch N:
  1. the awarder run was triggered by saving N itself (see next point);
  2. P still exists and is still competing: in `Catch.can_hold_trophy`, has the category's measurement and a photo;
  3. N's measurement is strictly greater than P's (ties keep the earlier catch anyway);
  4. `N.user_id != P.user_id`;
  5. not `Block.between?(P.user, N.user)`;
  6. `FeatureFlag.enabled?(:trophy_beaten_notice, P.user)`.
  A row created from nothing (no previous holder) or destroyed never notifies; `Trophy#revoke!` destroys the row
  first, so a revocation can never notify.
- Trigger: `Catch#reevaluate_trophies` (after_save) passes the catch itself, `TrophyAwarder.reevaluate_for(self)`,
  for its current species (the previous-species branch keeps passing the id). `TrophyAwarder` remembers the trigger
  catch when given a `Catch`; called with a fish id (after_destroy, `Catch#review_changed`, `Trophy#revoke!`, the
  rake task) it never notifies. So a challenger whose record only stands once its review clears sends no notice:
  deliberate, see Out of scope.
- New class `TrophyBeatenNotice` (`app/services/trophy_beaten_notice.rb`) owns the rule (`.consider(trophy:,
  previous_catch:, trigger:)`) so `TrophyAwarder` stays about who holds what; the awarder calls it only when the
  holder actually changes, so idempotent re-runs never reach it.
- Enqueue after commit: the awarder runs inside the catch's transaction (after_save on purpose, see `catch.rb`).
  Enqueue with `ActiveRecord.after_all_transactions_commit { TrophyBeatenNoticeJob.set(wait:
  TrophyBeatenNoticeJob::DELAY).perform_later(trophy.id, previous_catch.id) }`; do not rely on
  `enqueue_after_transaction_commit` (app is on `load_defaults 8.0`).
- Delay: `TrophyBeatenNoticeJob::DELAY = 15.minutes`, applied at the enqueue (one constant, read by the spec).
  Why: `PhotoModeratable` enqueues `ModeratePhotoJob` on the same `default` queue when B's photo commits, and a
  failing photo gets a system-filed pending `Report` that hides B's catch and re-awards the trophy. Its retries
  span about 6 minutes (3s, 18s, 83s, 4 min), so 15 minutes covers a normal run and its retries. Solid Queue holds
  scheduled jobs in Postgres, so the delay survives a deploy. If moderation is disabled or fails open, the job still
  runs at 15 minutes; `PhotoModerationSweep` findings after that are out of scope.
- Job `TrophyBeatenNoticeJob` (`app/jobs/trophy_beaten_notice_job.rb`, queue `default`), args `(trophy_id,
  previous_catch_id)` only: no email, name or measurement in job args. It re-checks criterion 5's conditions
  (trophy present, `Trophy.visible` includes it, holder's catch not `under_review?`, holder's user differs from
  P's, holder's value > P's value, flag on for P's user), then claims the cap with one atomic UPDATE:
  `User.where(id:).where('trophy_beaten_notified_at IS NULL OR trophy_beaten_notified_at <= ?', 24.hours.ago)
  .update_all(trophy_beaten_notified_at: Time.current)`; 1 row means deliver, 0 means drop. A dropped notice is not
  queued for later.
- Delivery step: `#deliver(recipient, trophy, previous_catch)` is a private no-op in this card; S2F-033 and S2F-034
  fill it. Specs stub/spy on it for criterion 4.
- Opt-out is checked in S2F-033 before the claim, so a member who opted out never uses their cap; this card
  leaves room for that check before the claim.
- Flag `trophy_beaten_notice`: unset in production means off (`lib/feature_flag.rb`), so nothing is queued.
  Only Scott sets it to `admins`/`on`; agents may only set it `off`.
- App map: add the service, job and both new specs to the `trophies` feature; update its summary: "...and the
  previous holder is told when another angler beats their record (flag trophy_beaten_notice)".

## Out of scope
- The email (S2F-033), the push (S2F-034), the settings switch (S2F-035).
- Notifying when a record is taken by a catch whose review just cleared, or one that becomes eligible through an
  admin action. Only a catch save by its owner can beat a record.
- Notifying the new holder ("you set a record"): a separate idea.
- Changing tiebreak, eligibility or parking rules in `TrophyAwarder`.

## Notes for the developer
- Files: `app/services/trophy_awarder.rb`, `app/models/catch.rb`, `app/services/trophy_beaten_notice.rb` (new),
  `app/jobs/trophy_beaten_notice_job.rb` (new), `spec/services/trophy_beaten_notice_spec.rb`,
  `spec/jobs/trophy_beaten_notice_job_spec.rb`, `docs/app_map.yml`.
- Delayed enqueue in specs: freeze time (`freeze_time`) and assert
  `have_enqueued_job(TrophyBeatenNoticeJob).with(trophy.id, a_catch.id).at(15.minutes.from_now)`. For the
  moderation case, create a pending `Report` on B's catch filed by an admin user (as
  `ModeratePhotoJob#auto_report` does; `Report#user_id` is NOT NULL) between the enqueue and `perform_now`.
- Specs: catches need a photo and a length/weight and `public: true` to compete (see `spec/services/trophy_awarder_spec.rb`
  and `spec/factories/trophies.rb`). The test environment treats an unset flag as on; stub
  `FeatureFlag.enabled?` for the off case. Use `have_enqueued_job` for enqueues; for the rollback case wrap the save
  in a transaction that raises `ActiveRecord::Rollback`.
- Concurrency spec for criterion 4: two threads with separate connections, or assert the claim is a single
  conditional `update_all` whose second call returns 0.
- Invariants: N+1 (prosopite raises in test): the rule runs at most twice per save (one per category) with a few
  primary-key lookups, keep it that way and keep `trophy_card_query_growth_spec` green. Spot privacy: the job loads
  no spot and nothing about P's or N's location goes into job args, logs or Sentry. Signals carry ids only, never
  emails or measurements tied to a person.

## Log
- 2026-12-13 refiner: created
- 2026-12-13 judge: revise. Fixes:
  1. Delay the notice so photo moderation can run first. `ModeratePhotoJob` is enqueued on the same `default` queue when the challenger's photo commits, so a job running at once can tell A their record fell to a photo that moderation files a report on seconds later. That costs trust. Enqueue `TrophyBeatenNoticeJob` with a wait (15 minutes, in the job or at the enqueue), change criterion 1's wording and its spec to assert the delayed enqueue, and add a criterion 5 example: "the challenger's catch got a moderation report before the job ran" sends nothing and does not claim the cap. Keep it at 6 criteria (fold the example into criterion 5).
  2. Name the one number this idea moves in `## Why` (strategy "Measurable"): weekly active anglers, behaviour 2 ("comes back between trips"). Point at the admin metric card asked for in S2F-033 fix 1.
  Everything else stands: the "real new record" rule, the trigger-catch-only design, after-commit enqueue, the atomic one-a-day claim and ids-only job args are sound.
- 2026-12-13 refiner: revised per judge fixes 1-2. Criterion 1 now asserts a 15-minute delayed enqueue (`TrophyBeatenNoticeJob::DELAY`); criterion 5 adds the "challenger's catch got a moderation report before the job ran" example and the job re-checks `under_review?` on the holder catch (still 6 criteria). `## Why` names weekly active anglers, behaviour 2, and points at S2F-036. Overlaps add S2F-036.
- 2026-12-13 judge: approve (round 2). Both fixes done: criterion 1 asserts the 15-minute delayed enqueue (`TrophyBeatenNoticeJob::DELAY`, which outlasts `ModeratePhotoJob`'s ~6-minute retry span on origin/main), criterion 5 adds the moderation-report example without the claim, `## Why` names weekly active anglers, behaviour 2, and S2F-036. Still 6 criteria, no migration, flag unset = off in production.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
