---
id: S2F-001
title: Sign-up returns about a second sooner; the house-account follows happen in a background job
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | released | blocked | needs_scott | rejected
idea: I-005             # the work/ideas.md entry this came from
branch: claude/project-thread-3a0ofq
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # card ids touching the same hot files (orchestrator serializes them)
sentry_issues: [7657357571]       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, feed, check]              # .claude/skills to load, e.g. [feed, spot-privacy, frontend, test]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 241
---

## Why
`Users::RegistrationsController#create` seeds a new angler's social graph inline: `connect_new_angler` calls
`FollowGraph#follow_official_accounts` (`app/models/concerns/follow_graph.rb:37`), which runs
`find_or_create_by` plus the `Follow` validations and both `after_create` callbacks once per official account
(about 10 queries each, ~9 accounts), then the founder follows the newcomer back. That adds roughly 1 s to
every sign-up request. Sentry's N+1 detector flags it: SPOT2FISH_INTEGRATION-10 (issue 7657357571), 18 events
since 2026-08-06 (`work/triage/2026-12-12.md`, idea I-005). Scott chose the fix on 2026-12-12: move both steps
into a background job.

## Acceptance criteria

1. Given 2 official accounts and then 6, when a visitor signs up, then the sign-up request sends the same
   number of SQL statements (or fewer) in both cases, because no follow is created during the request. This
   reproduces Sentry 7657357571: it fails on the current code, where the count grows with the number of
   official accounts, and passes after the fix.
   Verify: spec/requests/registrations_spec.rb "keeps the sign-up request flat as official accounts grow" (uses `expect_flat_query_count`)
2. When a visitor signs up successfully, then exactly one `ConnectNewAnglerJob` is enqueued with the new
   user's id, and right after the request the new user has no follows yet.
   Verify: spec/requests/registrations_spec.rb "enqueues ConnectNewAnglerJob for the new angler instead of following inline"
3. Given official accounts and a non-official account exist, when a visitor signs up and the enqueued jobs
   run, then the new angler follows exactly the official accounts.
   Verify: spec/requests/registrations_spec.rb "auto-follows the official accounts so a new angler has a populated feed" (updated to run enqueued jobs after the request)
4. Given a founder account, when a visitor signs up and the enqueued jobs run, then the founder follows the
   new angler and the new angler follows the founder.
   Verify: spec/requests/registrations_spec.rb "makes the founder the first account to follow a new angler" (updated to run enqueued jobs after the request)
5. When the Hotwire Native shell signs up (Turbo Native user agent, same Devise form and controller), then the
   same job is enqueued and, once run, gives the same follows. There is no separate API sign-up path.
   Verify: spec/requests/registrations_spec.rb "connects a new angler who signs up from the iOS app the same way"
6. When the smoke suite signs up a `smoke_test` account, then no `ConnectNewAnglerJob` is enqueued, and after
   running all enqueued jobs the account follows nobody and nobody follows it. Run directly with a smoke
   account's id, the job creates no follows.
   Verify: spec/requests/smoke_signup_spec.rb "keeps the account out of the social graph" (updated: asserts no job enqueued and runs enqueued jobs before checking); spec/jobs/connect_new_angler_job_spec.rb "leaves a smoke_test account out of the social graph"
7. When the job runs twice for the same user, then no extra `Follow` rows are created, and the founder's
   follow-back enqueues `FirstFollowerEmailJob` at most once and the "New follower" push at most once
   (callbacks fire only for follows the run actually creates).
   Verify: spec/jobs/connect_new_angler_job_spec.rb "is idempotent: a second run creates no follows and fires no callbacks"
8. When the job runs, then `Follow` validations still apply: an official account the new angler has blocked
   (or that blocked them) is not followed, the rest are, and the job finishes without error.
   Verify: spec/jobs/connect_new_angler_job_spec.rb "skips an official account blocked in either direction"
9. Given the user was deleted before the job ran, when the job runs, then it does nothing and reports nothing
   to Sentry.
   Verify: spec/jobs/connect_new_angler_job_spec.rb "does nothing when the user no longer exists"
10. The job's retry policy is declared: it is re-run after its worker process is killed, and a
    `ActiveRecord::RecordNotUnique` (a concurrent run created the same follow) is retried, not dropped.
    Verify: spec/jobs/retry_policy_spec.rb "ConnectNewAnglerJob is re-run after its worker process is killed" (added to `idempotent_jobs`) and "covers every job class in app/jobs"; spec/jobs/connect_new_angler_job_spec.rb "retries when a concurrent run created the same follow"
11. Given a brand-new angler who follows nobody and public video posts exist from anglers they do not follow,
    when they open the feed ("All"), then the page shows those video posts and not the empty state.
    Verify: spec/requests/feed_spec.rb "fills a brand-new angler's All feed with platform videos before they follow anyone"

## Design decisions

- New job `app/jobs/connect_new_angler_job.rb`, `class ConnectNewAnglerJob < ApplicationJob`,
  `queue_as :default`, `perform(user_id)`. Pass the id, never the record (house rule in `ApplicationJob`).
- `perform`: `user = User.find_by(id: user_id)`; return if `user.nil?` or `user.smoke_test?`; then
  `user.follow_official_accounts`; then `User.founder_account&.follow(user)`. Same order as today (newcomer
  follows the house accounts first, founder follows back second).
- Keep `Follow` validations and callbacks: the job goes through `FollowGraph#follow` (`find_or_create_by`).
  No `insert_all`/`upsert_all`, no skipping callbacks. A follow that fails validation (block in either
  direction) is skipped silently, as today.
- Idempotent by construction: `find_or_create_by` plus the unique index on `follows(follower_id, followed_id)`
  means a re-run only creates the follows still missing, so `notify_first_follower` and `push_new_follower`
  fire at most once per edge. The job only enqueues mail/push (it never sends), so
  `self.recover_after_process_death = true` and it is listed in `idempotent_jobs` in
  `spec/jobs/retry_policy_spec.rb`.
- Retry policy: `retry_transient ActiveRecord::RecordNotUnique, attempts: 3` (a concurrent run won the insert;
  the retry finds the edge and completes the remaining accounts). Everything else falls through to
  `ApplicationJob`'s report-and-drop. No other `retry_on`.
- Controller: `connect_new_angler(user)` becomes `ConnectNewAnglerJob.perform_later(user.id)`. The existing
  guard stays as is: `super { |user| ... if user.persisted? && !user.smoke_test? }`. The job also checks
  `smoke_test?` (defence in depth, e.g. a job enqueued by some future caller).
- `FollowGraph#follow_official_accounts` keeps its name, body and comment (update the comment only to say it
  runs from `ConnectNewAnglerJob` at sign-up). `spec/models/user_spec.rb` examples for it stay green unchanged.
- `spec/support/prosopite.rb`: leave the `'follow_official_accounts'` allowlist entry unchanged. The call-site
  (the method name prosopite matches on) does not move, and request specs that run the job inline inside a
  scanned action (`perform_enqueued_jobs { post ... }`) still pass through it. Prefer, in specs, `post` first
  and then `perform_enqueued_jobs` (no block) afterwards.
- iOS/API: there is no API sign-up endpoint (`app/controllers/api/v1` only has device tokens). The Hotwire
  Native shell posts the same Devise form to `Users::RegistrationsController#create`, so it gets the same
  change with no extra code. No Swift changes.
- First feed while the job is pending: no feed change. Two facts make it safe:
  1. `config.allow_unconfirmed_access_for = 0.days` (`config/initializers/devise.rb`), so a new angler cannot
     sign in, and so cannot see the feed, until they click the emailed confirmation link. Solid Queue runs
     inside Puma and picks the job up within seconds, long before that.
  2. Even with no follows, the "All" blend is not empty: `FeedSources#video_scope` is platform-wide (not
     follow-gated) and `FeedComposer` backfills a short authored/spot pool from videos, and the starter feed
     keeps persona video posts fresh (`starter_feed:refresh_video_posts`). Criterion 11 pins this.
- `flag: none`: invisible health work. The follows a user ends up with are unchanged; only their timing moves.
- App map: add `app/jobs/connect_new_angler_job.rb` to `social_graph.code` and
  `spec/jobs/connect_new_angler_job_spec.rb` to `social_graph.specs` in `docs/app_map.yml`; add one line to
  `accounts.notes` saying sign-up enqueues `ConnectNewAnglerJob` for the house-account follows.
- Sentry: the PR body carries `Sentry-Issue: 7657357571`.

## Out of scope
- Batching or preloading inside `follow_official_accounts` (e.g. one query for blocks, `insert_all`): the job
  takes it off the request path, which is the reported problem.
- Changing `FollowGraph#follow`, `Follow` validations/callbacks, or the first-follower email/push content.
- Any feed "pending connections" placeholder or fallback content: not needed (see design decisions).
- Backfilling follows for existing users who somehow lack them.
- Resolving the Sentry issue in Sentry itself: `bin/sentry-sync resolve` after release, per the loop.
- Removing the prosopite allowlist entry: a later cleanup card if the method is ever only called from jobs.

## Notes for the developer
- Files: `app/controllers/users/registrations_controller.rb` (`create`, `connect_new_angler`),
  `app/models/concerns/follow_graph.rb` (comment only), new `app/jobs/connect_new_angler_job.rb`, new
  `spec/jobs/connect_new_angler_job_spec.rb`, `spec/requests/registrations_spec.rb`,
  `spec/requests/smoke_signup_spec.rb`, `spec/requests/feed_spec.rb`, `spec/jobs/retry_policy_spec.rb`,
  `docs/app_map.yml`.
- Specs use the `:test` Active Job adapter: the existing follow examples in `registrations_spec.rb` and the
  smoke example will pass vacuously or fail until they run enqueued jobs. Update them; do not delete them.
- Criterion 1: grow official accounts with `create(:user, :official)` inside the `grow` lambda; each request
  needs a fresh email (the helper re-posts). `count_queries`/`expect_flat_query_count` live in
  `spec/support/query_counter.rb`.
- Criterion 7: the founder's follow-back is the new user's first follower, so stub
  `Follow.engagement_mail_enabled?` to true and give the new user `email_enrolled: true` and a device token
  to observe `FirstFollowerEmailJob` / `SendPushNotificationJob` being enqueued once across two runs.
- Coverage floor: `registrations_controller.rb` is held at line 100 / branch 94 and `follow.rb` at 100/100
  (`spec/coverage/floor.rb`); every new branch in the job needs an example (nil user, smoke user, normal).
- Invariants: N+1 (prosopite raises in request specs; see allowlist decision above). `ensure_eula!` and
  Devise flow unchanged. Feed seed/anchor determinism untouched (no feed code changes; criterion 11 is a spec
  only). No spot coordinates, Skipper caps or AI spend involved.
- Tests run on CI: Ruby 3.3.14 and Postgres are not available in the refiner's sandbox.

## Log
- 2026-12-12 refiner: created from I-005 (Sentry 7657357571); fix direction chosen by Scott.
- 2026-12-12 orchestrator: approved (Scott chose the fix on the decision card, standing in for gate 1)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/241
- bin/verify: not runnable in sandbox (Ruby 3.3.14/Postgres unavailable); relying on CI gate (2026-12-12). Passed locally: `ruby -c`, rubocop on the changed files, `bin/app-map --check`.
- Files: `app/jobs/connect_new_angler_job.rb` (new), `app/controllers/users/registrations_controller.rb`, `app/models/concerns/follow_graph.rb` (comment only), `spec/jobs/connect_new_angler_job_spec.rb` (new), `spec/requests/registrations_spec.rb`, `spec/requests/smoke_signup_spec.rb`, `spec/requests/feed_spec.rb`, `spec/jobs/retry_policy_spec.rb`, `spec/queue/solid_queue_end_to_end_spec.rb`, `docs/app_map.yml`.
- For the reviewer:
  - Criterion 1 grows the official accounts in batches of 2 and then 4 (2, then 6 in total), with a fresh email for each post.
  - The idempotency example (criterion 7) checks that the second run enqueues no job at all. In the first run, official accounts whose first follower is the angler also get a `FirstFollowerEmailJob`, so the example asserts the founder's follow-back email by its follow id.
  - I added one extra job example: "reports once and gives up when the conflict outlasts its retries" (3 attempts).
  - The specs have not been run locally. CI is the first real run.
- Review round 1:
  1. Added "ConnectNewAnglerJob makes the new angler follow the house accounts and the founder follow back" to the `each job class is stored, claimed and executed` group in `spec/queue/solid_queue_end_to_end_spec.rb`. With a founder and an official guide present, it runs `expect_stored_then_run(ConnectNewAnglerJob, angler.id)`, then asserts that the angler follows exactly the founder and the guide and that the founder is the angler's only follower. I also added `ConnectNewAnglerJob` to the covered list. Whether `CI gate` and the changed-lines coverage step pass will only be known from the CI run on the new head.

## Review
History: round 1 (this one).

Verdict: changes

1. `spec/queue/solid_queue_end_to_end_spec.rb:192-200` (not in the diff): `CI gate` on head 8faa642 is red. `RSpec (non-system)` fails with 3615 examples, 1 failure: "Jobs through Solid Queue each job class is stored, claimed and executed covers every job class in app/jobs" ("new job: run it through Solid Queue in this spec"). Every job class in `app/jobs` must also go through the real Solid Queue path, and `ConnectNewAnglerJob` does not. Because the legs failed, the aggregate `RSpec` check never reached the changed-lines coverage step, so that gate has not been shown to pass yet. Done looks like this: add an example to the `each job class is stored, claimed and executed` group that runs `expect_stored_then_run(ConnectNewAnglerJob, angler.id)` with a founder and an official account present, and asserts the follows that result (the angler follows both, the founder follows back), not only that the job finished. Add `ConnectNewAnglerJob` to the covered list on line 195-196. Then `CI gate` is green on the new head sha, with the changed-lines coverage step having run and passed.

Everything else checks out on reading. Each of the 11 criteria has the named spec, and the specs for criteria 1-10 would fail on main: criterion 1's flat-count spec grows with the inline follows, and it also asserts that all 3 sign-ups succeeded. Criterion 11 is a pin of current behaviour and passes on main, as the card designs it. Nothing was deleted, skipped or loosened: the two existing follow examples and the smoke example now run `perform_enqueued_jobs` after the request, and the smoke example gained assertions. The job follows the card's design: `find_by`, nil/smoke guard, `follow_official_accounts`, then `founder_account&.follow`, `retry_transient RecordNotUnique, attempts: 3`, `recover_after_process_death`. Both arms of `&.` are covered, because the request specs run the job without a founder. The controller guard and `ensure_eula!`/Devise flow are unchanged, the prosopite allowlist is untouched, and `docs/app_map.yml` lists the new job and spec and updates `accounts.notes`. RuboCop is clean on all 8 changed Ruby files.

Optional:
- `spec/requests/feed_spec.rb:327` almost duplicates the existing "includes video posts from anglers you do not follow" example just above it. It is fine as the pin criterion 11 asks for.
- The PR body's platform attribution header carries the owner's first name ("Requested by ..."). The text is generated by the platform, not written by the developer. Strip it if principle 12 is meant to cover it.
- The `work/triage`, `work/ideas.md` and `work/decisions.md` changes are loop artifacts for this card (triage, pick, gate 1), not out-of-scope code.

Review-only principles: 1 ok (no coordinates touched) · 2 n/a (no signed-out surface) · 3 ok (no disabled checks added; the prosopite allowlist entry is unchanged, and its reason still holds because the call-site is still `follow_official_accounts`) · 4 n/a · 5 n/a (Devise form flow unchanged, no turbo-frame) · 6 ok (no feed code changed; criterion 11 is spec-only) · 7 n/a · 8 ok (the job is idempotent via `find_or_create_by` plus the unique index; no migration or backfill) · 9 ok (the new specs fail without the change; the retry examples stub `follow_official_accounts` to raise, but the thing under test there is the retry policy, not the follows) · 10 ok (`Follow#not_blocked` still applies; the block in either direction is pinned by the job spec) · 11 n/a (no UI) · 12 ok (commits and code comments clean; see the optional note on the PR attribution header)
