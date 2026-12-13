---
id: S2F-032
title: A real new trophy record queues one "your record was beaten" notice for the previous holder, at most one a day (delivers nothing yet)
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-032-trophy-beaten-detection
depends_on: [S2F-031]   # the daily cap writes users.trophy_beaten_notified_at
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # checked for the previous holder at detection and again in the job; unset/off in production queues nothing
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-033, S2F-034]  # both add their delivery to the job this card creates
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
When another angler takes a Trophy Case record, the old holder never finds out (I-009). `TrophyAwarder` already
recomputes the holder on every catch save, but its holder changes also come from moderation (a report hides the
holder, an admin revokes it), from the holder going private, and from deletion. Only a real new record may notify.
This card decides when a change is a real new record and queues one job per beaten holder, with the per-member
daily cap. Delivery (email S2F-033, push S2F-034) plugs into the job.

## Acceptance criteria

1. With `trophy_beaten_notice` on, when angler B saves a public catch with a photo whose length (or weight)
   strictly exceeds angler A's record-holding catch of that species, and the save commits, exactly one
   `TrophyBeatenNoticeJob` is enqueued with that trophy's id and A's catch id; if the save's transaction rolls back,
   none is.
   Verify: `spec/services/trophy_beaten_notice_spec.rb` "queues one notice for the previous holder when another angler's catch beats the record" and "queues nothing when the save rolls back"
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
   gone, the trophy is no longer held by another angler's catch that beats A's, the trophy is under review, or the
   flag is off for A.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "does nothing when the record no longer stands"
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
  Enqueue with `ActiveRecord.after_all_transactions_commit { TrophyBeatenNoticeJob.perform_later(trophy.id,
  previous_catch.id) }`; do not rely on `enqueue_after_transaction_commit` (app is on `load_defaults 8.0`).
- Job `TrophyBeatenNoticeJob` (`app/jobs/trophy_beaten_notice_job.rb`, queue `default`), args `(trophy_id,
  previous_catch_id)` only: no email, name or measurement in job args. It re-checks criterion 5's conditions
  (trophy present, `Trophy.visible` includes it, holder's user differs from P's, holder's value > P's value, flag
  on for P's user), then claims the cap with one atomic UPDATE:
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
