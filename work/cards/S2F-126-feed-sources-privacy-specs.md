---
id: S2F-126
title: Unit specs pin every FeedSources privacy filter (private, reported, blocked, smoke, window/anchor)
status: released
idea: I-091
branch: card/S2F-126-feed-sources-privacy-specs
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-123, S2F-127, S2F-128, S2F-132, S2F-135]   # judge 2026-12-21: docs/app_map.yml (all), spec/coverage/floor.rb (S2F-127)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, feed, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low
pr: 373
---

## Why
`app/services/feed_sources.rb` builds every candidate pool of the home feed and applies its privacy filters
(`not_under_review`, `Catch.shared_publicly`, `Trophy.visible`, `Recast.visible`, the viewer's blocks,
smoke-test accounts, `Spot.public_spots`). No spec names it (I-091); it is reached only through
`spec/requests/feed_spec.rb`. If a filter broke, a private catch, a reported post or a blocked angler's video
could reach the "All" feed and no named test would fail, unless a request spec happened to seed that exact case.
That breaks the spot-privacy invariant and the Block rule the App Store requires for UGC. This card adds tests
only: it pins how the service behaves today.

## Acceptance criteria
Every example is in one new file, `spec/services/feed_sources_spec.rb` (unit). This is a service with no UI, so no
Playwright or request level applies. The feed pages are already covered by `spec/requests/feed_spec.rb` and
`e2e/pages.spec.ts`. Unless an example says otherwise, the viewer follows angler A and has blocked angler B, and
there is also a stranger C (not followed) and a smoke-test account S (`:smoke_test` trait).

1. The video pool (`candidate_pools[:videos]` and `#videos`) holds public video posts from anyone on the platform,
   including a stranger. It leaves out a video that has a pending report, a video by an author the viewer blocked,
   and a video by a smoke-test account.
   Verify: unit: `spec/services/feed_sources_spec.rb` "videos pool includes a stranger's video and excludes reported, blocked-author and smoke-account videos"
2. The authored pool (`candidate_pools[:authored]`) holds non-video posts, public catches, trophies and recasts
   from the viewer and the anglers the viewer follows, and nothing else. It leaves out: a private catch, a
   reported post, a reported catch, a trophy on a private catch, a reported trophy, a recast of a reported post, a
   video post (videos are only in the video pool), any item by a stranger, and any item by the blocked angler B
   (B is not followed, because blocking removes the follow).
   Verify: unit: `spec/services/feed_sources_spec.rb` "authored pool keeps crew posts, public catches, visible trophies and recasts and excludes private, reported, video, stranger and blocked items"
3. The spot pool (`candidate_pools[:spots]`) holds public spots of followed anglers and spots shared directly with
   the viewer. It leaves out: a private spot of a followed angler, a public spot of a stranger, a reported spot,
   and a spot the blocked angler shared with the viewer before the block.
   Verify: unit: `spec/services/feed_sources_spec.rb` "spot pool keeps followed public and shared-with-me spots and excludes private, stranger, reported and blocked-sharer spots"
4. The filtered and personal scopes. `#posts`, `#catches`, `#trophies` and `#recasts` (the filtered `?type=` views)
   apply the same exclusions as criterion 2 for their own type, and include the viewer's own items. `#my_spots` holds
   the viewer's own spots (private ones too) and spots shared with the viewer, and leaves out a followed angler's
   public spot that is not shared, and a reported spot.
   Verify: unit: `spec/services/feed_sources_spec.rb` "filtered scopes (posts, catches, trophies, recasts) exclude private and reported items and include the viewer's own" · "my_spots holds own and shared-with-me spots only, minus reported ones"
5. Anchor, window and tuple shape.
   - Anchor: no pool holds an item whose `created_at` is at or after `anchor_time`. An item created exactly at the
     anchor is left out, and one created one second before it is included.
   - Window: with `window: 2`, each pool returns the 2 newest candidates, ordered newest first. When two candidates
     share a `created_at`, the one with the higher id wins. The authored pool is capped at 2 across all its types
     combined, not 2 per type.
   - Pool entries are `[type, id, created_at]` tuples whose type is one of `'Post'`, `'Catch'`, `'Trophy'`,
     `'Recast'`, `'Spot'`. A recast's tuple carries the recast's own `created_at`, not the post's.
   Verify: unit: `spec/services/feed_sources_spec.rb` "pools exclude items created at or after the anchor" · "pools keep only the newest window, id breaks ties, authored is capped across types" · "pool tuples carry type, id and the row's own created_at (a recast uses its own time)"
6. `#hydrate(refs)` returns the records in the order of the refs it was given. It silently drops a ref whose item
   was reported after the pool was built, and a trophy whose catch became private after the pool was built. It
   never returns a duplicate.
   Verify: unit: `spec/services/feed_sources_spec.rb` "hydrate keeps ref order and drops items reported or made private mid-scroll"

## Design decisions
- Tests only. Do not change `app/services/feed_sources.rb` or any other app code. If an example shows the code
  doing something that looks wrong, do not write an example that asserts the wrong behaviour, and do not fix it.
  Record it under `## Dev` in this card as a finding (what you seeded, what the pool returned) so it can become
  its own idea.
- One spec file, `spec/services/feed_sources_spec.rb`, `type: :service` like the other files in `spec/services/`.
  Build the records with the existing FactoryBot factories (`:post`, `:catch` with `:public`, `:trophy`,
  `:recast`, `:spot` with `:public`/`:shared`, `:report`, `:user` with `:smoke_test`, `:follow`). Create blocks
  with `Block.create!(blocker:, blocked:)` (that is how other specs do it). Do not add factories unless one is
  missing, and then add only a trait.
- A video post is a `:post` with `link_provider` set to one of `Post::VIDEO_PROVIDERS`. Read the constant; do not
  hard-code a provider string.
- "Reported" means a `Report` with `status: :pending` on the item. Also add one example showing that a report
  marked `dismissed` (`Report` statuses: `pending`, `reviewed`, `dismissed`) no longer hides the item. That pins that
  `not_under_review` only looks at pending reports.
- Freeze time with `travel_to` against a fixed `anchor_time`, and set `created_at` explicitly relative to it. Never
  compare with `Time.current` at assertion time (feed rule: recency follows the anchor, never the wall clock).
- Assert on the ids in the pool (`pool.map { |type, id, _| [type, id] }`). Do not assert the full list order
  except in criteria 5 (window) and 6, where order is the behaviour being pinned.
- Add the new spec to the `feed` feature's `specs:` list in `docs/app_map.yml` (otherwise `bin/app-map --check`
  fails).
- Floor deliverable (moved here from the criteria by the judge; checked by the aggregate `RSpec` check's job summary,
  critical-files table, on this PR): `app/services/feed_sources.rb` is added to `CRITICAL_FILES` in
  `spec/coverage/floor.rb` (under "Spot location privacy", or "Moderation and blocking"), with the line and branch
  numbers this PR's merged CI result gives for the file, rounded down to a whole percent, and the aggregate `RSpec`
  check passes with it. Push the spec first, read the file's merged numbers in the job summary, then add the entry
  in the same PR (test skill, "The floor is raised, never lowered"). Only add this entry. Do not change any other
  number in `spec/coverage/floor.rb`, and do not touch `config/mutation.yml`.
- Judge: adding `app/services/feed_sources.rb` to CRITICAL_FILES is not a `gate_integrity` stop: it only raises the floor (the file's own rule: raised, never lowered), spec/coverage/floor.rb is not a gate path in script/agent_loop/risk_score.rb, and S2F-089/S2F-090 added entries the same way without a stop. Condition: the floor.rb diff is that one added entry, with numbers read from this PR's merged CI result rounded down. Changing, lowering or removing any existing number or entry, or OVERALL, makes it a gate_integrity stop.

## Out of scope
- Any change to `FeedSources`, `FeedComposer`, `FeedController` or the Block rules.
- Blocks in the other direction (the author has blocked the viewer). `FeedSources` uses
  `User#blocked_user_ids`, which only lists the people the viewer blocked, so that direction is not filtered today.
  Whether it should be is a product question for a separate idea. Do not write an example for it either way.
- Request, system and Playwright specs for the feed (these exist already).
- Any `spec/coverage/floor.rb` change other than the one new entry; `config/mutation.yml`, `.github/`, `bin/verify`, gate scripts, `.claude/`.

## Notes for the developer
- Code: `app/services/feed_sources.rb`. The scopes it relies on are in `app/models/concerns/reportable.rb`
  (`not_under_review`), `app/models/catch.rb` (`shared_publicly`), `app/models/trophy.rb` (`visible`,
  `held_by_public_catch`, its own `not_under_review`), `app/models/recast.rb` (`visible`), `app/models/post.rb`
  (`videos`, `non_videos`), `app/models/spot.rb` (`public_spots`) and `app/models/concerns/smoke_account.rb`
  (`User.smoke_accounts`).
- Invariants: spot privacy (a private spot of someone else never reaches a pool), feed seed/anchor determinism
  (criterion 5), Block (App Store UGC), N+1 (prosopite: service specs are not controller actions, but keep
  the file free of `allow_n_plus_one`).
- Things worth checking while writing the examples. Record each as a finding under `## Dev`; do not assert it and
  do not fix it:
  - `Recast.visible` checks only that the recast post is not under review. A followed angler who recasts a post
    written by someone the viewer blocked may put the blocked author's post into the authored pool and `#recasts`.
  - The crew pools (posts, catches, trophies, recasts) do not filter out smoke-test accounts explicitly. They rely
    on the viewer not following one.
  - `#posts`, `#catches` and `#trophies` rely on blocking removing the follow, and do not subtract
    `blocked_user_ids` themselves.
- Trophy factory: read the comment in `spec/factories/trophies.rb` about pre-created trophies before you build a
  trophy on a catch.
- QA step before handing over (moved here from the criteria by the judge): `bin/spec-for spec/services/feed_sources_spec.rb`
  passes, prosopite raises nothing without any allowlist change, and the file passes under `SPEC_CLOCK=utc-midnight`,
  `SPEC_CLOCK=year-end` and `bin/flake-detect rspec --runs 5 -- spec/services/feed_sources_spec.rb`.
- Seeding: one shared `let!` world plus a few per-example records keeps the file fast. Do not seed 300 rows to test
  the window; pass `window: 2`.

## Log
- 2026-12-21 refiner: created from I-091 (card 1 of 3)
- 2026-12-21 judge: revise (gate 1 round 1): (1) 11 criteria, cap is 6: merge 4+5 (filtered scopes and my_spots), 6+7+8 (anchor, window and tuple shape); move 10 (spec-for, SPEC_CLOCK, flake-detect runs) into Notes as a QA step, and 11 (floor entry) into Design decisions as a deliverable checked by the aggregate RSpec job; keep every example name as a Verify. Floor addition ruled acceptable under the Judge decision's conditions. Judge filled overlaps [S2F-123, S2F-127, S2F-128, S2F-132]. Otherwise sound: test-only, suspected gaps recorded not asserted, anchor-relative times, no allowlist; flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): merged 4+5 (filtered scopes and my_spots) and 6+7+8 (anchor, window, tuple shape); moved 10 (spec-for, SPEC_CLOCK, flake-detect) into Notes as a QA step and 11 (floor entry) into Design decisions; added S2F-135 to overlaps (docs/app_map.yml). Now 6 criteria, every example name kept as a Verify.
- 2026-12-21 judge: approve (gate 1 round 2): 6 observable criteria in spec/services/feed_sources_spec.rb; suspected gaps (recast of a blocked author's post, smoke accounts in crew pools) recorded under Dev, never asserted; anchor-relative times; floor deliverable is one added CRITICAL_FILES entry under the round-1 conditions (anything else in floor.rb is gate_integrity). flag none, hard_stop [].

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/373 (branch `card/S2F-126-feed-sources-privacy-specs`, assigned to scottmascio2115).
- Quick checks (2026-12-21): `bin/verify --fast` pass, `bin/lint` pass (LANG=C.UTF-8), `bin/tests-accompany-code --base origin/main` pass (no app/lib change), `bin/app-map --check` OK, rubocop clean. The spec passes with SPEC_CLOCK unset, utc-midnight, month-end, year-end and leap-day. `bin/flake-detect rspec --runs 5 -- spec/services/feed_sources_spec.rb` gave the same result on every run. Prosopite raised nothing, with no change to the allowlist and no `allow_n_plus_one`.
- CI gate: green on f749f179 (the spec commit) and green on the head 73ee8c84 (spec plus floor entry). The aggregate RSpec check passed with the new floor entry.
- Red first: this card only adds tests for code that already exists, so the examples pass on arrival. To show they would catch a real break, I broke the service by hand one change at a time (`app/services/feed_sources.rb`, restored after each and never committed) and ran `bin/rspec spec/services/feed_sources_spec.rb` each time:
  - removed `where.not(user_id: @viewer.blocked_user_ids)` from the video scope -> "videos pool includes a stranger's video ..." fails
  - removed the smoke-account filter from the video scope -> same example fails
  - removed `not_under_review` from the video scope -> same example fails
  - removed `not_under_review` from crew posts, or allowed videos in the authored pool, or removed `shared_publicly` from crew catches, or removed `not_under_review` from crew catches, or removed `.visible` from crew trophies, or replaced `Recast.visible` with a bare join, or dropped the viewer's own id -> "authored pool keeps crew posts ..." fails
  - changed `...@anchor_time` to `..@anchor_time` (anchor row let in) -> "pools exclude items created at or after the anchor" fails
  - changed the id tiebreak to `id: :asc`, or removed `.first(@window)` from authored -> "pools keep only the newest window ..." fails
  - removed `not_under_review` from the spot pool, or removed `public_spots` -> "spot pool keeps followed public ..." fails
  - removed the blocked-owner subtraction in `feed_spot_ids` -> "leaves out a spot the blocked angler shares ... outlives the block" fails
  - changed `trophy_includes` from `visible` to `not_under_review`, or removed `not_under_review` from `post_includes` -> "hydrate keeps ref order ..." and "filtered scopes ..." fail
  - replaced `refs.filter_map { index[ref] }` with `index.values` -> "hydrate keeps ref order ..." fails
  - removed `shared_publicly` from `#catches` -> "filtered scopes ..." fails
  - removed `not_under_review` from `spot_includes` -> "my_spots holds own ..." and "hydrate ..." fail
  - removed `.uniq` in `feed_spot_ids` -> no example fails. That is expected: `Spot.where(id: ...)` removes duplicates anyway, so this change cannot alter behaviour.
- bin/e2e: not applicable (unit-only card; no UI change).
- Files: `spec/services/feed_sources_spec.rb` (new, 13 examples), `docs/app_map.yml` (feed specs list), `spec/coverage/floor.rb` (one added entry under "Spot location privacy": `'app/services/feed_sources.rb' => { line: 100, branch: 83 }`).
- Floor numbers: the step summary cannot be read through the API, and downloading the `coverage-ruby` artifact is blocked by the session proxy. So I worked the numbers out instead. Line 62/62 = 100. Branch 5/6 = 83.33, rounded down to 83. The one arm never taken is the implicit `else` of `records_for`'s `case type`, which only an unknown ref type would reach, and that type would crash on `nil.each`. Nothing in the suite sends one: the only caller is FeedController with composer refs. A merged result can only be the same or higher than a single spec's, so the merged numbers are 100/83. The aggregate RSpec check on 73ee8c84 enforces the entry.
- Test-setup notes for the reviewer: the anchor is fixed at 2025-03-10 12:00 UTC, so rows seeded into the test DB (dated when the DB was prepared) stay out of every pool. The trophy that goes private mid-scroll is set up with `update_column(:public, false)`. A normal save would re-run TrophyAwarder and delete the photo-less trophy row, so the update skips callbacks to leave the row in place, the same way `Trophy`'s own comment describes, and the read-side `visible` filter is what gets tested. The blocked sharer's spot: `Block#sever_spot_shares` already deletes the share made before the block. A separate example puts back a share that outlives the block, to prove `feed_spot_ids` removes blocked owners' spots on its own.
- Findings. None of these is asserted or fixed. I checked each with a throwaway spec that was not committed.
  1. Recast of a blocked author's post: A (followed) recasts a post by B (blocked by the viewer). The recast appears in `candidate_pools[:authored]` and in `#recasts`. `Recast.visible` checks only for pending reports on the post.
  2. Smoke accounts in the crew pools: if the viewer follows a smoke-test account S, S's text post appears in `candidate_pools[:authored]` and in `#posts`. Nothing filters smoke accounts out explicitly.
  3. Crew scopes trust the block to remove the follow: with a follow to B that outlives the block (written with `save!(validate: false)`), B's post appears in `#posts` and in the authored pool. `blocked_user_ids` is not subtracted there.
  4. `#videos` (the Videos filter) has no id tiebreak (`ORDER BY created_at DESC LIMIT window`). Two videos with the same `created_at` can come back in either order, and at the window edge either one can make the cut. It also ignores `anchor_time`: a video created after the anchor is in `#videos` but not in the pool. I'm noting this only: the filtered views rank with FeedRanker, not the anchor.
  5. Authored pool tie order: two crew posts with the same `created_at` come out lower id first (per type `[8, 7]`, then `sort_by` + `reverse` gives `[7, 8]`). That is the reverse of the other pools. It also depends on `sort_by` keeping the order of equal keys, which Ruby does not promise. The window example asserts which tied posts are in the pool, not their order.
  6. `#posts` includes a crew member's video posts. Unlike the authored pool, it does not use `non_videos`. Criterion 4 does not say either way, so it is not asserted.
  7. `#hydrate` returns a record twice if the same ref is passed twice. Composer refs never repeat, so this cannot happen today.
  8. `#catches` leaves out the viewer's own private catches (`shared_publicly`). This is asserted, because criterion 4 says private items are excluded.

## Review
Verdict: approve
Diff identity: same. Old base c112038eee7e07169ea358981cc66b07f8f5ed9d, old head bab29915c1f6d77e31c240d27067148b9289506d, new main 42aab0e36ed567e442f048744cc6eac414633d42, new head d48991bcd63941df206fef125855a0740327bf61 (PR 373 head matches). `bin/catch-up-check` printed "Catch-up: clean" (exit 0). By hand: both diffs touch the same 3 files (`spec/services/feed_sources_spec.rb` +430, `docs/app_map.yml` +1 spec under `feed`, `spec/coverage/floor.rb` +1 floor line), and they match exactly, `index` lines included. 42aab0e3 is an ancestor of d48991bc. Between c112038e and 42aab0e3, main did not touch `app/services/feed_sources.rb`, `app/models/spot.rb`, `spec/coverage/floor.rb` or `docs/app_map.yml`, so the 100/83 floor still holds. `CI gate` on d48991bc: completed, success.

Findings: none.

Review-only principles: 1 ok · 2 n/a · 3 ok · 4 n/a · 5 n/a · 6 ok · 7 n/a · 8 n/a · 9 ok · 10 ok · 11 n/a · 12 ok (unchanged from round 1; the diff is identical)

History:
- Round 1 (2026-12-21): approve on 0bb0e761..73ee8c84, 0 findings (optional: PR header attribution, a `.uniq.size` assertion at feed_sources_spec.rb:400 that cannot fail). The 5062be21 QA-added examples are part of the compared range.
- Round 2 (2026-12-21): diff identity same, 0bb0e761..5062be21 vs c112038e..bab29915, approve kept.

## QA
History: 2026-12-21 QA round 1 (this section).

Worktree `/home/user/wt/qa-S2F-126`, reviewed head 73ee8c84. I pushed one commit with tests only: 5062be21, which adds 2 examples to `spec/services/feed_sources_spec.rb`, so the file now has 15. The orchestrator should re-score risk on 5062be21. Its `CI gate` was still running when I wrote this (it was green on 73ee8c84, and `Tests accompany code` is green on both heads).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Video pool and `#videos`: stranger's video in; reported, blocked-author and smoke videos out | pass | "videos pool includes a stranger's video and excludes reported, blocked-author and smoke-account videos" checks the pool and the scope. The developer's mutations (remove the blocked, smoke or `not_under_review` filter) each make it fail. |
| 2 | Authored pool: only crew items; private, reported, video, stranger and blocked items out | pass | "authored pool keeps crew posts ..." plus the dismissed/reviewed-report example. My own mutation: replacing `Recast.visible` breaks it. |
| 3 | Spot pool: followed public and shared-with-me in; private, stranger, reported and blocked-sharer out | pass | "spot pool keeps followed public ..." plus the example where a share outlives the block. My own mutation: removing the blocked-owner subtraction makes 6 examples fail. |
| 4 | Filtered scopes and `#my_spots` | pass | "filtered scopes (posts, catches, trophies, recasts) ...", "my_spots holds own and shared-with-me spots only ...". My own mutations: dropping `.visible` from `recast_includes` fails the filtered example; dropping either branch of the `my_spots` `.or` fails the my_spots example. |
| 5 | Anchor (exclusive), window with id tiebreak, authored capped across types, tuple shape | pass | "pools exclude items created at or after the anchor" · "pools keep only the newest window ..." · "pool tuples carry type, id ...". My own mutation: plucking `posts.created_at` for recasts fails the window and tuple examples. |
| 6 | `#hydrate`: keeps ref order, drops items reported or made private mid-scroll, no duplicates | pass | "hydrate keeps ref order ..." plus 2 QA examples (below). |

QA examples added (both proven against mutations of the service, reverted after each run and never committed):
- "hydrate drops a catch, a trophy and a recast (via its post) reported mid-scroll". The developer's example only reports a post and a spot mid-scroll. Removing `not_under_review` from `catch_includes`, or `visible` from `trophy_includes` or `recast_includes`, each fails it.
- "hydrate keys records by type and id, so a post and a catch sharing an id both come back in ref order". Keying `hydrate`'s index by id alone passed all 13 original examples. The original hydrate example catches it only when ids happen to collide. This example forces the collision (both rows get id 900_001).

Time: the file passes with SPEC_CLOCK unset, `utc-midnight`, `month-end`, `year-end` and `leap-day` (13/13 before my commit; 15/15 after it, run with no clock, `year-end` and `leap-day`). `bin/flake-detect rspec --runs 3` gave the same result on every run. Every row is dated relative to the fixed anchor under `travel_to`.

Invariants: no `allow_n_plus_one`, no change to the prosopite allowlist, and the diff touches no app code. `floor.rb` has the single added entry, `config/mutation.yml` is not touched, and neither is any file listed in it. There is no UI, flag or iOS work, so neither the app run nor Playwright applies.

Card wording (minor, not blocking): criterion 6 says hydrate "never returns a duplicate". That holds only when the refs have no duplicates (Dev finding 7). The line `hydrated.map { ref(it) }.uniq.size` cannot fail, as the reviewer noted.

New findings. I reproduced each with a throwaway spec that was deleted and not committed. They are outside the criteria and not asserted. Suggest adding them to I-099 or a new idea:
1. `#hydrate` returns a catch made private after the pool was built (`catch_includes` has no `shared_publicly`). Trophies on that catch are dropped, but the catch itself is still shown on the next page of the same feed load. Seeded: a public crew catch in the authored pool, then `update_column(:public, false)`. `hydrate` returned the catch.
2. `#hydrate` returns a spot made private (`private_spot`) after the pool was built (`spot_includes` checks reports only, not visibility).
3. `#hydrate` returns the post and the video of an angler the viewer blocks mid-scroll (no `blocked_user_ids` check when the page is hydrated).
4. `#my_spots` lists a spot shared by a blocked angler when the share row outlives the block. The spot pool subtracts blocked owners; `my_spots` does not.
(I also checked that a trophy on a reported catch stays out of the authored pool. It does.)

Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system spec/services/feed_sources_spec.rb app/services/feed_sources.rb` (143 examples, 0 failures). Plain `bin/spec-for` also ran the system specs in the mapping, and 106 of them failed: they could not download the Chrome driver because the session proxy blocks googlechromelabs.github.io. That is an environment problem, not the card, and CI runs those specs. I did not run the full `bin/verify` (CI gate is the full run).

Verdict: pass

## Risk
History: round 1 on 5062be21: auto_merge/low. Round 2 on bab29915 after clean catch-up. Round 3 (this one) on d48991bc after second clean catch-up (main 42aab0e3).
Verdict: auto_merge
- Tier low, 12 structural points (size only), 3 files, 432 lines (same diff as round 1: spec/services/feed_sources_spec.rb new, docs/app_map.yml +1 spec glob, spec/coverage/floor.rb add-only entry).
- Changed-line coverage 100% (0/0 app lines), tier needs 80%. `bin/risk-score` exit 0.
- Tests: mapped spec `spec/services/feed_sources_spec.rb` passes in the risk worktree (full suite was green on the pre-merge head; merge was clean, diff identity confirmed).
- CI gate on bab29915: success.
- Round 3 (d48991bc, base 42aab0e3): `bin/risk-score` exit 0, auto_merge, tier low, 12 structural points, 3 files, 432 lines, 0 app lines changed. Diff identical to round 2 (reviewer confirmed). CI gate on d48991bc: success (per orchestrator). Mapped spec passes in `/home/user/wt/risk-S2F-126-r3`. Gaps: none.
- Hard stops: none. Gaps: none.

## Conflicts
History: round 1 2026-12-21 (main c112038e, clean, head bab29915); round 2 2026-12-21 (this one).
- Merged origin/main 42aab0e3 (S2F-129: account deletion journey, #370) into the branch in detached worktree `/home/user/wt/cu2-S2F-126`. No conflicted files and no hand edits. Main changed only `e2e/journeys.spec.ts` and `spec/requests/account_deletion_spec.rb` (S2F-129 wanted an account-deletion journey and request specs). The branch changes `spec/services/feed_sources_spec.rb`, `spec/coverage/floor.rb` and `docs/app_map.yml` (S2F-126 pins the FeedSources privacy filters). The two sides touch no file in common.
- Quick check: `bin/rspec spec/services/feed_sources_spec.rb spec/requests/account_deletion_spec.rb`: 27/27 pass. The first `bin/verify --fast` passed (2274 examples, 0 failures, 63 pending because Azurite is not reachable). A second run had 3 failures, all in `spec/redis/rack_attack_spec.rb`. That spec counts in the real Redis, which parallel worktrees share. Run alone it passed 7/7 twice. The merge touches nothing that spec loads. Environment fixes, not part of the merge: started Postgres and Redis, and ran `yarn build` and `yarn build:css` in the fresh worktree.
- Commit: merge `d48991bc` ("Merge origin/main into card/S2F-126-feed-sources-privacy-specs"), pushed without force.
- Catch-up: clean (old base c112038e, old head bab29915, new main 42aab0e3, new head d48991bc). `bin/catch-up-check` exit 0.
Verdict: resolved

## Release
- 2026-12-21 releaser: merged PR 373 (squash), merge commit 9bfd492ccc24bc81bf93f33e7cf5efb3fe6a9827. Previous release v255 (42aab0e3), rollback target. Release-watcher next.
- 2026-12-21 release-watcher: Heroku v256 (9bfd492c, live 09:05:20Z), previous v255 (42aab0e3). Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50766238080 success. Sentry watch healthy 09:05 to 09:35Z (three 8-minute windows, 5 checks each). No rollback.
Status: released
