---
id: S2F-032
title: A real new trophy record queues one "your record was beaten" notice for the previous holder, at most one a day (delivers nothing yet)
status: released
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
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 2 }
risk: auto_merge/medium    # last bin/risk-score verdict/tier, set by the risk scorer
pr: 274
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/274 (branch `claude/s2f-032-trophy-beaten-detection`, head 8375678). It is stacked on #270 (S2F-031) and was cut from `origin/card/S2F-031-trophy-notice-timestamp` @ 35119c4. Merge `origin/main` in after #270 merges; never rebase. No migration in this card.
- bin/verify: green by stage, 2026-12-13, run by hand in a cloud session where Chrome cannot start: `bin/app-map --check` ok; `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` 4210 examples, 0 failures, 62 pending; `bin/rubocop` 693 files, no offenses; `bin/lint` exit 0 (erb_lint, ESLint, tsc, migration guard); `bundle exec brakeman -q` 0 warnings; `yarn test` 292 passed. Also green: `bin/changed-lines-coverage --only ruby` (57/57 lines, 13/13 arms, every method called), `bin/tests-accompany-code`, `bin/test-hygiene`, `ruby script/ci/workflow_policy.rb`, and `bin/mutation-test` on `trophy_beaten_notice.rb`, `trophy_beaten_notice_job.rb`, `trophy_awarder.rb` and `catch.rb` (all 100%). System specs and Playwright are not run locally; `CI gate` proves them. The new specs plus `catch_spec` pass under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
- Files: `app/services/trophy_beaten_notice.rb` (new), `app/jobs/trophy_beaten_notice_job.rb` (new), `app/services/trophy_awarder.rb`, `app/models/catch.rb`, `spec/services/trophy_beaten_notice_spec.rb` (new), `spec/jobs/trophy_beaten_notice_job_spec.rb` (new), `spec/models/catch_spec.rb`, `spec/jobs/retry_policy_spec.rb`, `spec/queue/solid_queue_end_to_end_spec.rb`, `config/mutation.yml`, `.github/workflows/mutation.yml` (paths only), `docs/app_map.yml`.
- For the reviewer:
  1. `spec/models/catch_spec.rb` "re-evaluates only its own species..." pinned `reevaluate_for(catch.fish_id)`. The card's design changes the call to `reevaluate_for(self)`, so the example now pins `with(catch)` and also asserts the call happens exactly once. That assertion kills the remove-guard mutant on `saved_change_to_fish_id?`. `Catch#reevaluate_trophies` passes `self` on destroy as well. A destroyed catch can never be the new holder, so rule 1 cannot hold and nothing is notified.
  2. The rule compares the new holder's measurement and reads the new holder's angler from `trophy.catch`. Rule 1 (`trophy.catch_id == trigger.id`) is what blocks "A lowers their own catch". Without that check, B's 20 > A's 10 would notify, and the mutation test confirms the spec kills it.
  3. Additions beyond the card: the job also re-checks `Block.between?`, so a block filed during the 15-minute wait sends nothing. It also treats a previous catch with no measurement as "record no longer stands", which avoids a nil comparison error ending up in Sentry. Each has an example.
  4. New jobs must be listed in `retry_policy_spec` and `solid_queue_end_to_end_spec` (both fail on a new job class). This job is a delivery job: it is dropped and reported on error, never retried or recovered after process death. The Solid Queue spec also checks that the real enqueue path stores the job scheduled `DELAY` out.
  5. Test users get ids far from any catch id. The mutation runner's fresh databases made user ids equal catch ids, which let a "Catch passed where a User belongs" mutant survive by coincidence.
  6. Concurrency spec: two threads (shared test connection) are held at a `Concurrent::CyclicBarrier` inside the flag check until both have passed every check. Only the conditional UPDATE separates them. I swapped in a read-then-write claim and the spec failed (2 deliveries), so it does catch a racy claim.
  7. Privacy: job args are `(trophy_id, previous_catch_id)` only. No spot is loaded, nothing is logged, and no profile or JSON exposes the timestamp.
- Review round 1, finding 1: reverted `config/mutation.yml` and `.github/workflows/mutation.yml` to their 35119c4 content (commit a56f039; split to S2F-037). `bin/risk-score --base 35119c4 --head a56f039`: auto_merge, no hard stop. Re-run 2026-12-13: `bin/rspec` non-system 4210 examples 0 failures, `bin/app-map --check` OK, `bin/lint` pass. Finding 2: `CI gate` on a56f039 pending (just pushed).
- CI on a56f039 went red: the mutation job (run 49095285701) had one survivor, `app/services/trophy_awarder.rb:86 #award: drop call: trophy.catch: drop .catch`. Reverting `config/mutation.yml` removed `trophy_beaten_notice_spec.rb` from the trophy_awarder subject, and that spec was the one that killed it. Fixed in f3eb141 without touching `config/mutation.yml` or `.github`. I added a `describe 'handing a displaced holder to TrophyBeatenNotice'` block to `spec/services/trophy_awarder_spec.rb`, which is already the subject's spec. It has two examples, both under `freeze_time`, with `TrophyBeatenNotice.consider` spied: (a) on a displacement, `consider` is called once with `previous_catch:` the old holder catch (not the trophy) and `trigger:` the new catch; (b) for a row created from nothing it is not called. Reviewer, please note criterion 6: the existing examples in `trophy_awarder_spec.rb` are untouched and only the two new examples are added. Results on 2026-12-13: `bin/mutation-test --subject app/services/trophy_awarder.rb` scored 100% (40 mutants: 36 killed, 4 listed equivalents). `bin/rspec` non-system gave 4212 examples, 0 failures, 62 pending. `bin/rubocop` found no offenses in 693 files. The new examples pass under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. `CI gate` on f3eb141 is pending (just pushed).

## Review
History: round 1 @ 8375678: changes (gate files out of scope; CI gate in progress). Round 2 (this one).

Verdict: approve
Range reviewed: `git diff 8375678 f3eb141` (a56f039 revert, f3eb141 spec additions). Head f3eb141 is the PR #274 head (REST).

Findings: none.

- Round-1 finding 1 resolved: `git diff 35119c4 f3eb141 -- config/mutation.yml .github/` is empty, and `bin/risk-score --base 35119c4 --head f3eb141` returns `auto_merge` with no hard stop (medium tier, changed-line coverage 100%). The mutation-subject and workflow `paths:` hunks wait for S2F-037, which needs Scott.
- Round-1 finding 2 resolved: `CI gate` on f3eb141 is `completed / success` (REST check-runs, 2026-12-13 10:21).
- f3eb141 is tests only: it adds 24 lines to `spec/services/trophy_awarder_spec.rb:314-336`, in a new `describe` block. No existing example is edited, deleted, skipped or loosened. Criterion 6 asks that existing Trophy Case behaviour is unchanged. New examples that pin the new hand-off do not break that, and every pre-existing example still passes unedited. Acceptable.
- Both new examples would fail without the code. The first pins `previous_catch:` to the old holder, so it kills any mutant that reads `trophy.catch` after reassignment or passes the trophy or the new catch (`app/services/trophy_awarder.rb:86-89`). The second kills removal of the `previous_catch.nil?` guard (`:95`). The stub is on the `TrophyBeatenNotice` collaborator and not on the awarder, which is the unit under test, so principle 9 holds.

Review-only principles: 1 ok; 2 n/a; 3 ok (no disables; the round-1 `equivalent` entry left with the revert); 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a; 12 ok.

<details><summary>Round 1 detail (8375678)</summary>

History: round 1 (this one).

Verdict: changes
Range reviewed: `git diff 35119c4 8375678` (stacked on #270 / S2F-031 @ 35119c4; merge-base 35119c4).

1. `.github/workflows/mutation.yml:43-44,53` and `config/mutation.yml:86,217,228-241` are outside the card and are gate changes. The card has `hard_stop: []`, and its file list in "Notes for the developer" names neither file. `docs/agent_workflow.md:100` lists `.github/` under `gate_integrity`. `bin/risk-score --base 35119c4 --head 8375678` returns `hard_stop` with two `gate_integrity` hits: `.github/workflows/mutation.yml` and `config/mutation.yml` (`script/agent_loop/risk_score.rb:60` lists `config/mutation.yml` explicitly). So moving only the workflow edit out is not enough. The card would still stop on the `config/mutation.yml` hunk. The two hunks also belong together: a subject in `config/mutation.yml` whose path is missing from the workflow's `paths:` only runs nightly. The `test` skill (section 3, "Adding to it") does tell a developer to add new critical code to both files in the same PR. That rule conflicts with the hard-stop table, and only the orchestrator or Scott can settle it, not this card. Done looks like this: revert both files on this branch to their 35119c4 content, and `bin/risk-score --base 35119c4 --head <new head>` reports no hard stop. The orchestrator opens a separate card with `hard_stop: [gate_integrity]` that adds the `Trophy beaten notice rule` and `Trophy beaten notice job` subjects, adds `spec/services/trophy_beaten_notice_spec.rb` to the `catch.rb` and `trophy_awarder.rb` subjects, and adds the three workflow `paths:` entries. Without these hunks, the mutation workflow still runs on this PR because of `app/models/catch.rb`, `app/services/trophy_awarder.rb` and `spec/services/**`, and it tests those two existing subjects with their current specs.
2. `CI gate` on 8375678 is `in_progress`, not green (REST check-runs, 2026-12-13; RSpec, system, Playwright, mutation, upgrade-path and rollback-safety are still running). Done looks like a green `CI gate` on the head sha that follows the fix for finding 1.

Checked and fine (no action):
- Criteria 1-5 each have the named example, and every one of them would fail without the change. The rollback example uses a real savepoint (the test transaction is non-joinable) and checks that the row rolled back. The concurrency example holds both threads past every check, and a read-then-write claim makes it fail. The claim is a single conditional `update_all` (`app/jobs/trophy_beaten_notice_job.rb:50-53`). Criterion 6: `trophy_awarder_spec`, `trophy_spec`, `trophies_reevaluate_private_spec` and `trophy_card_query_growth_spec` are unedited.
- The `spec/models/catch_spec.rb:135-145` edit is justified. The card's "Trigger" design decision tells `Catch#reevaluate_trophies` to call `TrophyAwarder.reevaluate_for(self)`, so the old pin on `with(catch.fish_id)` had to change. The new pin is no looser than `.once.with(fish_id)`: `.once` overall plus `.with(catch)`. It is not deleted, skipped or weakened.
- The `retry_policy_spec` and `solid_queue_end_to_end_spec` additions are required, because both specs fail on any new job class. They only add examples.
- The flag is checked for the previous holder at detection (`trophy_beaten_notice.rb:68`) and again in the job (`trophy_beaten_notice_job.rb:31`). An example pins that it is the holder's flag and not the challenger's.
- Blocks are checked in both directions, at detection and again in the job. Reportable: the job reads `Trophy.visible`, so a report on the trophy or a pending report on the holder catch drops the notice.
- Privacy: job args are `(trophy_id, previous_catch_id)` only. No spot is loaded and nothing is logged. `trophy_beaten_notified_at` is read nowhere in `app/`, `lib/` or `config/` outside the job, so no view, JSON or profile exposes it.
- `docs/app_map.yml` lists the new service, job and both specs, and its summary and notes are updated.

Optional:
- `TrophyAwarder#award` now loads `trophy.catch` on every holder change, even when `@trigger` is nil. Reading it only when there is a trigger would save one primary-key lookup on moderation and deletion paths. This is not blocking.

Review-only principles: 1 ok; 2 n/a; 3 ok (no disables; the one new `equivalent` entry, `.to_sym` used as a `where.not` key, really is equivalent, but it leaves with finding 1); 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a; 12 ok.

</details>

## QA
History: round 1 @ f3eb141 → pushed test-only 0358f03 (this one).

Range: PR #274, worktree `/home/user/wt/S2F-032`, tested at f3eb141, then QA pushed **0358f03** (tests only: 3 examples in `spec/requests/trophies_spec.rb` "beating a record by logging a catch (S2F-032)"). The orchestrator should re-score risk on 0358f03; its `CI gate` was in progress when this was written (f3eb141's was green, including mutation 1-4/4 and Tests accompany code). No UI in this card. Flag on is the test default; the flag-off path was checked by stubbing `FeatureFlag.enabled?(:trophy_beaten_notice, A)`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | One job, (trophy.id, A's catch id), 15 min after commit; none on rollback | pass | `trophy_beaten_notice_spec` "queues one notice, 15 minutes out..." and "queues nothing when the save rolls back" (real savepoint). New QA request spec: POST `/catches` with an uploaded photo enqueues `.at(15.minutes.from_now).once`. Broken by hand, each caught: dropping `after_all_transactions_commit` fails the rollback example; dropping `.set(wait:)` fails :38 and the request example; passing `fish_id` in `Catch#reevaluate_trophies` fails 4 examples and the request example. |
| 2 | No job for any non-outscore holder change | pass | One example per listed case (private, reported, review cleared, revoke!, destroy, species move, own lowering, tie, beat own record, idempotent re-run, rake task) plus "previous holder no longer competing" and "photo removed". Caught when broken: `>` to `>=` (tie), drop trigger check (own lowering), drop same-user (own record), drop `still_competing?` (2), drop photo join (1), awarder notifying on fish-id runs (review cleared). |
| 3 | No job across a block (both ways) or with the flag off for A | pass | "queues nothing across a block, in either direction": a one-way `Block.exists?` fails in each direction. "flag off for the previous holder", plus "checks the flag for the previous holder, not the challenger": checking the challenger's flag fails 2. The QA request example covers A blocking B through the controller. |
| 4 | Atomic 24h cap; concurrent jobs deliver once | pass | `trophy_beaten_notice_job_spec` "delivers at most one notice per member per 24 hours" checks 24h-1s gives 0 and 24h gives 1, on another species. `<=` to `<`, CAP 23h and CAP 25h each fail it. "two concurrent jobs deliver once": a read-then-write claim fails it; removing the claim fails 4. |
| 5 | Job does nothing and claims no cap when the record no longer stands | pass | "does nothing when the record no longer stands" has one example per case: trophy gone, A's catch gone, record retaken, held by A's other catch, held by a non-beating catch, A's catch without the measurement, trophy under review, "the challenger's catch got a moderation report before the job ran", challenger under review but still holding, block since, flag off. Each asserts 0 deliveries, a nil timestamp and no Sentry call. Caught when broken: job flag check, block check, value check, `Trophy.visible`, same-user check. |
| 6 | Existing Trophy Case behaviour unchanged | pass | `git diff 35119c4 HEAD`: `trophy_spec`, `trophies_reevaluate_private_spec` and `trophy_card_query_growth_spec` untouched. `trophy_awarder_spec` only gains a new `describe` with 2 examples. All green. |

Time: the card's specs (notice, job, awarder, catch, trophy, and QA's trophies request spec) pass under `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day and 2027-03-14T01:59:59-08:00 (DST eve). All the new specs freeze time.
Mutation: `bin/mutation-test --subject app/services/trophy_awarder.rb` scored 100% (36 killed, 4 listed equivalents, 0 survivors). `--subject app/models/catch.rb` scored 100% (10/10). The new service and job are not subjects in `config/mutation.yml` (S2F-037). The hand mutations above stand in for them, and every one was caught.
Gate (cloud session, by hand on 0358f03; system specs and Playwright not run locally, `CI gate` proves them): `bin/app-map --check` OK; `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` 4215 examples, 0 failures, 62 pending; `bin/rubocop` 693 files, no offenses; `bin/lint` exit 0; `bundle exec brakeman -q` 0 warnings; `yarn test` 292 passed; `bin/tests-accompany-code` ok; `bin/test-hygiene` clean.
Notes (not blocking): the job's extra block re-check (beyond the card) is only pinned in one direction (challenger blocks holder), so a one-way `Block.exists?` in the job would survive. The detection-time check is pinned both ways.

Verdict: pass

## Risk

Verdict: auto_merge
Head: 0358f03 (QA test-only commit). Scored stacked on PR 270 (S2F-031, head 35119c4): `bin/risk-score --base 35119c4 --head HEAD`, so S2F-031's lines are not counted here. Merge only after PR 270.
Tier: medium, 25 structural points (+5 jobs_mail `app/jobs/trophy_beaten_notice_job.rb`, +20 size), 12 files, 706 lines. Exit code 0.
Changed-line coverage: 100.0% (57/57), tier needs 90%. Vitest coverage 100% lines (no JS changed).
Specs: `bin/rspec` excluding system specs (cloud session, no Chrome): 4215 examples, 0 failures, 62 pending (Azurite not reachable locally; the CI "Storage specs (Azurite)" job passed). System specs rely on CI: "RSpec (system)" success.
CI: `CI gate` on 0358f03 completed success; every other check run success.
Hard stops: none. Gaps: 0.
History: round 1, auto_merge/medium.

## Privacy
- 2026-12-13 privacy-auditor at 0358f03 (diff 35119c4..0358f03): no leaks; all three S2F-031 asks pass (no spot loaded, ids-only job args, column not exposed). 1 LOW carried to S2F-033/S2F-034: `deliver` receives full records; those cards need specs that the email body / push payload hold no coordinates or spot name, name the new holder only by public display name (or not at all), and that trophy_beaten_notified_at never appears in profile/JSON output.

## Conflicts
History: round 1 (2026-12-13, release batch B).

- Batch B chain (2026-12-13): 270 <- origin/main 15f0144; 274 <- new 270; 275 <- new 274; 280 <- new 275; 281 <- new 280. Merge commits only, no rebase, no force-push. No head changes config/mutation.yml or .github/ relative to main.
- Merge: `git merge` new S2F-031 head ac0f769 (origin/main 15f0144 + S2F-031) into claude/s2f-032-trophy-beaten-detection. No conflicted files (this branch already carried S2F-031's commits; main's docs/app_map.yml hunks auto-merged).
- Local checks: bin/app-map --check OK; bin/rubocop (changed Ruby files) 0 offenses. The chain's mapped specs ran on the 281 head (2324 examples, 0 failures). No bin/verify run (cloud session).
- Catch-up: not clean. Old base b0ac961a82e67dca62ff109b8fc9ac65ea667738, old head 0358f03, new main 15f014443593c20a35c70fd41a43b2640842e1d0, new head 4a83b9cff48a83d5fa7681c931469534106ca507. No conflicts and the card's diff is identical (minus index lines), but main changed docs/app_map.yml, which is in the card's diff.

Verdict: resolved
- CI gate on 4a83b9c: success.

## Release

2026-12-13: batch B (trophy "record beaten" chain), merged with merge commits; merge sha 723ca63; final main 78140427714df646fe4181d55cf434307ed8a8f4. Rollback target Heroku v148 (15f014443593c20a35c70fd41a43b2640842e1d0). Status: deploying.

Release verified (release-watcher): Heroku v149 (7814042) released 2026-12-13T22:11:07Z, previous v148 (15f0144); gate run 49170806122 (Post-deploy gate 7814042) success; Sentry watch healthy (ended 2026-12-13T22:43:56Z); monitor.yml no red run after release. Covers batch B. Status: released.
