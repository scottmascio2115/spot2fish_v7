---
id: S2F-137
title: A blocked angler's posts, recasts and spots stay out of the feed, whichever side blocked, and smoke-test accounts never reach the crew feed
status: released
idea: I-099
branch: card/S2F-137-feed-pools-exclude-blocked-and-smoke-authors
depends_on: []
touches_schema: false
ios: false
flag: none              # judge 2026-12-21: restores Block's stated behaviour, no new surface
hard_stop: []
overlaps: [S2F-138]     # both edit app/services/feed_sources.rb and spec/services/feed_sources_spec.rb; S2F-138 goes second
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [feed, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 391
---

## Why
A block must hide the pair's content from each other (App Store UGC requirement; `ApplicationController#hide_from_blocked!`:
"A block in either direction hides the pair's content from each other"). S2F-126 (PR 373) pinned `FeedSources` with unit
specs, and its developer and QA reproduced leaks in the home feed's candidate pools and filtered scopes
(`work/cards/S2F-126-feed-sources-privacy-specs.md`, Dev findings 1-3, QA finding 4):

1. A followed angler recasts a post by someone on the other side of a block with the viewer. The blocked author's post
   reaches the "All" feed's authored pool and the Posts tab (`#recasts`): `Recast.visible` only checks reports, and the
   crew scopes filter the recaster, never the post's author.
2. The crew scopes (`crew_scopes`, `#posts`, `#catches`, `#trophies`, `#recasts`) trust `Block#sever_followships` to have
   removed the follow and never subtract blocked anglers themselves. A follow that outlives a block (a follow request
   racing a block in another request, or a row written without callbacks) puts the blocked angler's content back in.
3. Smoke-test accounts are filtered only out of the video pool. If the viewer follows one, its posts reach the crew feed.
4. `#my_spots` lists a spot shared by a blocked angler when the share row outlives the block (`feed_spot_ids` already
   subtracts blocked owners for the "All" spot pool; `#my_spots` does not).

The video pool and the spot pool subtract only `blocked_user_ids` (people the viewer blocked), so an angler who blocked
the viewer still reaches the viewer's feed, and the card links to a permalink that answers "Record not found" for that
viewer. Idea I-099 (picked, judge 2026-12-21, card (a) of two).

## Acceptance criteria
Unit examples go in `spec/services/feed_sources_spec.rb` (on main since S2F-126); request examples go in
`spec/requests/feed_spec.rb` and render the real feed HTML under prosopite. "Hidden author" below means an angler on
either side of a block with the viewer (the viewer blocked them, or they blocked the viewer), or a smoke-test account
(`:smoke_test` trait) other than the viewer. A follow "that outlives a block" is written in the spec with
`Follow.new(...).save!(validate: false)` after the block exists; a share that outlives a block likewise with
`SpotShare.create!` after the block.

1. A followed angler's recast of a post whose author is hidden is left out of `candidate_pools[:authored]` and `#recasts`,
   for each case: the viewer blocked the author, the author blocked the viewer, and the author is a smoke account. A recast
   by the same followed angler of a post by a non-hidden author still appears. On the Posts tab and the "All" feed the
   hidden author's post body is not in the page.
   Verify: unit: `spec/services/feed_sources_spec.rb` "a crew recast of a post by an author on either side of a block, or by a smoke account, is left out of the authored pool and #recasts" · integration: `spec/requests/feed_spec.rb` "does not show a crew recast of a post by an angler who blocked the viewer, on the Posts tab or the All feed"
2. When a follow outlives a block, in either direction, the blocked angler's post, public catch, trophy and recast are left
   out of `candidate_pools[:authored]`, `#posts`, `#catches`, `#trophies` and `#recasts`; on the Posts tab their post
   body is not in the page.
   Verify: unit: `spec/services/feed_sources_spec.rb` "a follow that outlives a block, either direction, brings none of the blocked angler's posts, catches, trophies or recasts into the crew pools or filtered scopes" · integration: `spec/requests/feed_spec.rb` "does not show posts of an angler behind a block even if a follow row survives the block"
3. A followed smoke-test account's text post, public catch, trophy, recast and public spot are left out of
   `candidate_pools[:authored]`, `candidate_pools[:spots]`, `#posts`, `#catches`, `#trophies` and `#recasts`. A viewer who
   is a smoke-test account still sees their own items in those pools and scopes.
   Verify: unit: `spec/services/feed_sources_spec.rb` "a followed smoke-test account's posts, catches, trophies, recasts and spots stay out of every crew pool and scope" · "a smoke-test viewer still sees their own items"
4. An angler who blocked the viewer is treated like one the viewer blocked in the platform-wide pools: their video is left
   out of `candidate_pools[:videos]` and `#videos`, and a spot they shared with the viewer (share outliving the block) is
   left out of `candidate_pools[:spots]`. On the Videos tab their video is not in the page.
   Verify: unit: `spec/services/feed_sources_spec.rb` "videos and spot pools leave out an angler who blocked the viewer" · integration: `spec/requests/feed_spec.rb` "does not show a video by an angler who blocked the viewer on the Videos tab"
5. `#my_spots` keeps the viewer's own spots (private ones too) and spots shared with the viewer, and leaves out a shared
   spot whose owner is a hidden author (blocked either way with the share outliving the block, or a smoke account). On
   the My Spots tab that spot's name is not in the page.
   Verify: unit: `spec/services/feed_sources_spec.rb` "my_spots leaves out a spot shared by an angler on either side of a block or by a smoke account, and keeps own spots" · integration: `spec/requests/feed_spec.rb` "My Spots tab does not list a spot shared by an angler behind a block"
6. Nothing else about the feed changes: every existing example in `spec/services/feed_sources_spec.rb` (anchor, window,
   id tiebreak, tuple shape, hydrate), `spec/services/feed_composer_spec.rb` "determinism (pagination invariant)" and
   `spec/requests/feed_spec.rb` (including "never duplicates or drops an item across the pages of one load") passes
   unchanged, with no change to the prosopite allowlist and no `allow_n_plus_one`. The existing block journey stays green.
   Verify: unit: `spec/services/feed_sources_spec.rb` (whole file) · `spec/services/feed_composer_spec.rb` "determinism (pagination invariant)" · integration: `spec/requests/feed_spec.rb` (whole file) · e2e: `e2e/journeys.spec.ts` "social: link post, like, comment, follow, report, block" (unchanged, must pass)

## Design decisions
- Judge (2026-12-21, refiner's question on criterion 4): both directions in the video pool, `#videos` and the "All" spot
  pool is consistent with the existing meaning of a block, not a product change, so criterion 4 stays. Every place that
  decides whether one angler may see another's content already hides it both ways: `hide_from_blocked!` (post and spot
  permalinks answer "Record not found" across a block either way, so today a blocker's video card in the blocked angler's
  feed leads to a not-found page), `SpotsController` index, Discover's spot cards and suggestions, and the both-way
  `sever_followships`/`sever_spot_shares`. The never-list forbids weakening blocks; this strengthens one, and tells the
  blocked angler nothing the not-found permalink does not already tell them. The `Block` class comment ("from the
  blocker's surfaces") describes the older minimum, not a rule: update that comment, comment only, to say content is
  hidden both ways (`blocked_either_way_ids`); no code change in `block.rb`.
- One private set of hidden authors in `FeedSources`, used by every pool and scope this card touches: the viewer's
  `blocked_either_way_ids` (existing, memoized, in `app/models/concerns/blocking.rb`) plus smoke-test accounts as a
  subquery (`User.smoke_accounts.where.not(id: @viewer.id).select(:id)`, so the list never grows with throwaway sign-ups).
  The viewer's own id is never in the set: a smoke-test viewer keeps their own items (the post-deploy smoke run reads its
  own feed).
- Use `blocked_either_way_ids`, not `blocked_user_ids` or a new helper. Either direction is already what a block means for
  content: `hide_from_blocked!` answers "Record not found" for a permalink across a block either way, and Discover's spot
  cards and `SpotsController` filter either way so "a card must not lead to a page that answers not found". This card
  makes the feed match that; it does not change `Block`, `Blocking`, `Follow` or `SpotShare`.
- Apply it to: `crew_scopes` (all four entries), `#posts`, `#catches`, `#trophies`, `#recasts`, `video_scope`,
  `feed_spot_ids` (replace the `blocked_user_ids` subtraction; add smoke-owned spots) and `#my_spots` (only the
  shared-with-me branch; the viewer's own spots are always kept).
- Recasts filter both the recaster (`recasts.user_id`) and the post's author (`posts.user_id`, via the join
  `Recast.visible` already makes). Trophies filter on `catches.user_id` through the existing join. Spots filter owners
  with `UserSpot.spot_ids_of(...)` (the pattern Discover uses) and `Spot.not_smoke_owned`.
- Read-side filters only. Do not delete, update or "repair" any `Follow`, `SpotShare` or `Block` row, and add no rake
  task, migration or callback for it. Surviving rows are left alone and simply filtered.
- Keep the anchor, the window (`windowed`), the id tiebreak, the authored pool's merge and the `[type, id, created_at]`
  tuples exactly as they are. Do not touch `FeedComposer`, `FeedController` or `FeedRanker`.
- Every filter is a `WHERE ... NOT IN` on the existing queries: no per-row query, no prosopite allowlist entry.
- Flip S2F-126's recorded gaps (Dev findings 1-3, QA finding 4) into asserting examples, written red-first against
  today's `main`.
- No new Playwright test: the leaks need a third angler's recast or a follow/share row that outlives a block, which the
  browser cannot create; the request specs render the same HTML. Do not edit `e2e/journeys.spec.ts`.

## Out of scope
- `#hydrate` re-checking privacy and blocks on the page being rendered: S2F-138.
- Deleting or cleaning up follows or shares that outlived a block (would be `hard_stop: [user_data_deletion]`; back to
  the judge).
- Any change to what a block or a spot/catch visibility means, to `Block`, `Blocking`, `Follow`, `SpotShare`,
  `BlocksController` or Discover (would be `hard_stop: [product]`).
- `#videos` ignoring the anchor and lacking an id tiebreak, the authored pool's tie order, `#posts` including crew videos,
  `#hydrate` returning a repeated ref twice (S2F-126 Dev findings 4-7): not leaks, not this card.
- Schema, flags, iOS.

## Notes for the developer
- Code: `app/services/feed_sources.rb` only (plus the two spec files and the comment-only edit in `app/models/block.rb`
  above). Read `app/models/concerns/blocking.rb`,
  `app/models/block.rb`, `app/models/concerns/smoke_account.rb`, `app/models/recast.rb` (`visible`), `app/models/spot.rb`
  (`not_smoke_owned`, `public_spots`), `app/models/user_spot.rb` (`spot_ids_of`), and how Discover filters
  (`app/controllers/discover_controller.rb#without_blocked_owners`).
- `where.not(user_id: [])` is a no-op, so an empty block list costs nothing. `blocked_either_way_ids` adds one query per
  request (memoized on `current_user`).
- The shared world in the spec (viewer follows A, blocked B, stranger C, smoke S) is built with B's content before the
  block; reuse it. The trophy factory note from S2F-126 applies (`spec/factories/trophies.rb`): build trophies on
  photo-less catches with the existing `trophy_on` helper.
- Invariants: Block (App Store UGC), spot privacy (no pool ever gains a spot; `display_lat/long` untouched), feed
  seed/anchor determinism (criterion 6), N+1 (prosopite raises in request specs).
- QA step: `bin/spec-for app/services/feed_sources.rb`, and the unit file under `SPEC_CLOCK=utc-midnight` and
  `SPEC_CLOCK=year-end`. Run the privacy-auditor (`/privacy-audit`) on the diff before review (judge note).
- `docs/app_map.yml`: no new file, so no map change; update the `feed` feature's `notes` if they describe the block
  filter as one-directional.

## Log
- 2026-12-21 refiner: created from I-099 (card (a) of 2, per judge notes 2026-12-21)
- 2026-12-21 judge: approve; criterion 4 (both directions in videos and spot pools) kept, consistent with hide_from_blocked!, not a product change; Block class comment to be corrected (comment only)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/391 (branch `card/S2F-137-feed-pools-exclude-blocked-and-smoke-authors`, from origin/main 88bf2926; head 0f940f41)
- Quick checks (2026-12-21): `bin/verify --fast` pass · `bin/lint` pass · `bin/tests-accompany-code --base origin/main` pass · `bin/changed-lines-coverage --only ruby`: 24/24 lines and 2/2 branch arms · `bin/spec-for --no-system` on the changed files: 295 examples, 0 failures · new and changed spec files under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day: 77 examples, 0 failures each. `yarn test` was not needed because nothing in app/javascript changed. No file touched is in config/mutation.yml.
- Local system specs did not run: Chrome cannot start in this sandbox (ChromeDriver only supports Chrome 147, and the driver download host is blocked). CI runs them.
- CI gate on head 0f940f41: green (completed success, 2026-12-21).
- Red first (commit 91b9a6eb, specs only, against main's code; 72 examples, 9 failures):
  - `bin/rspec spec/services/feed_sources_spec.rb:295` (crew recast of a hidden author's post): `expected [["Recast", 20], ["Recast", 21], ["Recast", 22], ["Recast", 23]] not to include ["Recast", 20], ["Recast", 21], and ["Recast", 22]`
  - `bin/rspec spec/services/feed_sources_spec.rb:317` (follow outlives a block): `expected [["Recast", 24], ["Recast", 25], ["Trophy", 22], ["Trophy", 23], ["Catch", 46], ... ["Post", 66]] not to include ["Post", 61], ["Catch", 46], ["Trophy", 22], ["Recast", 24], ["Post", 64], ...`
  - `bin/rspec spec/services/feed_sources_spec.rb:337` (followed smoke account): `expected [["Recast", 18], ["Trophy", 20], ["Catch", 42], ["Catch", 43], ["Post", 51], ["Post", 53]] not to include ["Post", 51], ["Catch", 42], ["Trophy", 20], and ["Recast", 18]`
  - `bin/rspec spec/services/feed_sources_spec.rb:380` (videos and spot pools, viewer was blocked): `expected [["Post", 47], ["Post", 46]] not to include ["Post", 46]`
  - `bin/rspec spec/services/feed_sources_spec.rb:402` (my_spots): `expected #<ActiveRecord::Relation [...]> not to include #<Spot id: 60 ...>, #<Spot id: 61 ...>, and #<Spot id: 62 ...>`
  - `bin/rspec spec/requests/feed_spec.rb:221` (recast, Posts tab and All feed): `expected "<!DOCTYPE html>..." not to include "BLOCKER-RECAST-BODY"`
  - `bin/rspec spec/requests/feed_spec.rb:236` (surviving follow, Posts tab): `expected "<!DOCTYPE html>..." not to include "BLOCKED-BY-VIEWER-POST"`
  - `bin/rspec spec/requests/feed_spec.rb:254` (Videos tab): `expected "<!DOCTYPE html>..." not to include "BLOCKER-VIDEO"`
  - `bin/rspec spec/requests/feed_spec.rb:266` (My Spots tab): `expected "<!DOCTYPE html>..." not to include "Blockercove Ledge"`
  - "a smoke-test viewer still sees their own items" passed on main, as expected: it guards behaviour that must not regress, and is not a leak.
- e2e (`bin/e2e --no-build`, local copy): `e2e/journeys.spec.ts -g "social: link post, like, comment, follow, report, block"` 2 passed (desktop and mobile), unedited. `e2e/pages.spec.ts` and `e2e/features.spec.ts`: 43 passed, so the smoke account still reads its own feed. No new Playwright test, per the card.
- Files: `app/services/feed_sources.rb`, `app/services/hidden_authors.rb` (new), `app/models/block.rb` (comment only), `docs/app_map.yml` (feed code, specs and notes), `spec/services/feed_sources_spec.rb`, `spec/services/hidden_authors_spec.rb` (new), `spec/requests/feed_spec.rb`.
- For the reviewer:
  1. The card says to change `feed_sources.rb` only, but with the filters inline `FeedSources` reached 118 lines against the `Metrics/ClassLength` limit of 100 (main is at 99). I moved the hidden-author set into `HiddenAuthors` (`#exclude(scope, table = nil)`, `#exclude_owners(scope)`) instead of adding a disable, and gave it its own unit spec and app-map entry. It is the one private set the design decision asks for, now in its own file.
  2. Spots filter owners with `UserSpot.spot_ids_of(smoke_account_ids)`, which leaves out the viewer, not `Spot.not_smoke_owned`. That keeps the card's rule that the viewer's own id is never in the set. In the pools it only matters for a spot the viewer co-owns with a smoke account.
  3. `feed_spot_ids` no longer subtracts blocked owners with an extra `.ids` query. The hidden-owner filter now runs in SQL in `candidate_pools`, so there is one query fewer per load.
  4. `#recasts` and `#trophies` now carry a `where.not` on the joined `posts`/`catches` table together with their `includes`. Rails then eager-loads those associations through the join, which `#trophies` already did before this change. The prosopite-guarded request specs pass.
  5. No Follow, SpotShare or Block row is written or deleted anywhere, and `Block`, `Blocking`, `Follow`, `SpotShare` and Discover keep their behaviour (block.rb changed in a comment only).

## Review
- History: round 1 (2026-12-21, base 88bf2926, head 0f940f41): approve. Round 2 (2026-12-22, catch-up re-review, main d3538ca7, head 99a56fc6): approve.

Verdict: approve

Catch-up re-review. Old range: base 88bf2926, head 4c772d8b. New range: main d3538ca7, head 99a56fc6 (merge-base = d3538ca7).
`bin/catch-up-check` says the catch-up is not clean only because main (S2F-150, #386) also edited `spec/requests/feed_spec.rb`.
Diff identity: the card's added and removed lines are the same in all 7 files (block.rb, feed_sources.rb, hidden_authors.rb,
docs/app_map.yml, feed_spec.rb, feed_sources_spec.rb, hidden_authors_spec.rb). Only the hunk positions in feed_spec.rb moved,
because main added a `TimeHelpers` include and the "a public personal best shows no PB chip in the feed yet" example above
the card's block. Both sides only add lines, and the card's examples do not use `travel_to` or the new example's fixtures.
CI gate on 99a56fc6: completed / success.

Interaction with main's personal-best work (S2F-150..153, 88bf2926..d3538ca7):
- Main changes no feed pool or scope: `feed_sources.rb`, `feed_controller.rb`, `feed_composer.rb` and `app/views/feed` are
  unchanged in that range. Its app changes are `CatchesController` (index, show and the save streams), `CatchesHelper`,
  `PersonalBests` and `PersonalBests::Change`, `SpotPatterns`, `AdminMetrics` and the admin dashboard partial.
- The PB chip on the shared `catches/_catch` card reads only `@personal_bests`. Only `CatchesController` sets it, through
  `PersonalBests.for_owner`, which keeps the viewer's own catches only. The feed never sets it, so it shows no chip and runs
  no PB query (main's example asserts this). Nothing new lists another angler's catches around the card's HiddenAuthors
  filters.
- Main's PB example and the card's examples pass together.

Ran in my own worktree at 99a56fc6: feed_spec, feed_sources_spec, hidden_authors_spec, feed_composer_spec, block_spec,
catches_spec and personal_bests_qa_spec: 236 examples, 0 failures. With d3538ca7's `feed_sources.rb` restored and
`hidden_authors.rb` removed, feed_spec + feed_sources_spec give 79 examples, 13 failures: the 9 red-first examples plus the 4
QA examples that fail on main. The merged spec still tests the card's change.

Findings: none.

Optional (carried from round 1, still open): the `#videos` comment at `app/services/feed_sources.rb:41` and the
`eager_load` switch of `crew_recasts`.

Review-only principles: 1 ok · 2 n/a (signed-in feed only) · 3 ok (no disabled checks added) · 4 n/a · 5 n/a · 6 ok (anchor untouched; main adds no feed code) · 7 n/a (main's PB aggregation is in AdminMetrics, not this card) · 8 n/a · 9 ok (13 examples fail without the change on the merged base) · 10 ok (Block both ways; the PB chip is owner-only, so there is no new surface onto others' catches) · 11 n/a (no UI) · 12 ok

## QA
- History: round 1 (2026-12-21, head 0f940f41 -> 4c772d8b, QA test-only commit): pass.

Tested at 4c772d8b in /home/user/wt/S2F-137 (own test DB; private dev DB `spot2fish_qa137_development`, server on port 3037).
QA pushed one test-only commit, 4c772d8b: six request examples in `spec/requests/feed_spec.rb`
("anglers behind a block > QA: every rendered surface"). The orchestrator should re-score risk on that head.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Crew recast of a hidden author's post left out | pass | Unit "a crew recast of a post by an author on either side of a block..." and request "does not show a crew recast of a post by an angler who blocked the viewer..." pass. QA added "keeps a recast of a post by an angler the viewer blocked, or by a smoke account, off both surfaces" (Posts tab + All feed); it fails on main and passes on head. Dev app: QA Friend recast posts by a blocker, a blocked angler and a smoke account, plus a stranger's post. As QA Angler, the Posts tab and every All-feed page show only the stranger's recast. |
| 2 | Follow outliving a block, both directions | pass | Unit "a follow that outlives a block..." covers posts, catches, trophies and recasts in both directions; request "does not show posts of an angler behind a block even if a follow row survives the block" passes. QA added "keeps the catch and trophy of an angler behind a surviving follow off the Catches tab and the All feed" (both directions; the example asserts the trophies exist); it fails on main and passes on head. Dev app: surviving `Follow` rows to the blocker and the blocked angler; none of their posts render on Posts, All or Videos. |
| 3 | Followed smoke account left out; smoke viewer keeps own items | pass | Unit examples "a followed smoke-test account's..." and "a smoke-test viewer still sees their own items" pass. QA added a request example for a followed smoke account's post and public spot on the Posts tab and All feed (fails on main), and one for a smoke viewer's own post and private spot (a guard, passes on both). e2e `pages.spec.ts` + `features.spec.ts` (smoke account reads its own feed): 43 passed. |
| 4 | Blocker's video and spots left out of the platform-wide pools | pass | Unit "videos and spot pools leave out an angler who blocked the viewer" and request "does not show a video by an angler who blocked the viewer on the Videos tab" pass. QA added "keeps a blocker's video, shared spot and still-followed public spot off the All feed" (fails on main). Dev app: the Videos tab lists the stranger's video only (`/tmp/qa137/shots/{desktop,mobile}-videos.png`). Ten more blocker videos never appeared on any All-feed page. |
| 5 | My Spots | pass | Unit "my_spots leaves out a spot shared by..." and request "My Spots tab does not list a spot shared by an angler behind a block" pass. QA added "keeps a spot the viewer co-owns with an angler they blocked on the My Spots tab" as a guard for the own-spots-always-kept branch. Dev app: shares written after the blocks; My Spots shows only QA Private Honey Hole, QA Public Pier and QA Shared Creek (`/tmp/qa137/shots/desktop-my_spots.png`, `mobile-my_spots.png`). |
| 6 | Nothing else changes | pass | `feed_sources_spec`, `hidden_authors_spec`, `requests/feed_spec`, `feed_composer_spec`: 86 examples, 0 failures, and also 0 failures under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. The diff has no prosopite allowlist change and no `allow_n_plus_one`. e2e `journeys.spec.ts` "social: link post, like, comment, follow, report, block": 2 passed (desktop + mobile). Manual paging of the All feed with seed=4242 and seed=777 at a fixed `at`: 4 pages each, 63 distinct items, no item id on two pages, all 60 control markers present once, the same set for both seeds, page 1 different between seeds, and an identical re-run for the same seed. |

Unhappy paths: signed out redirects to sign-in (existing request spec). Mobile width (390 px): Posts, Videos and My Spots show no hidden-author text. Another user's record and the `:app` variant do not apply (read-only feed; no view changed). No flag, no iOS.
Test quality: Tests accompany code, changed JS lines and mutation shards are green on 4c772d8b. If you flip `exclude_owners` to cover all of `my_spots`, the co-owned example fails. If you drop the `:posts` exclusion in `crew_recasts`, the recast examples fail. If you use `blocked_user_ids` instead of either-way, the blocker video, spot and recast examples fail.
Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system app/services/feed_sources.rb app/services/hidden_authors.rb app/models/block.rb` (301 examples, 0 failures). Full `bin/verify` not run (CI gate).
Notes: the provided `/tmp/s2f137-tools/e2e` pins the Azure stub URL to port 4430 while `E2E_STUB_PORT` was 4830. The journeys run make no AI call, so the results stand. The reviewer's optional note (the Posts tab's recasts switch to an `eager_load` JOIN) still applies; it is not a QA failure.

Verdict: pass

## Risk
Verdict: auto_merge
- Tier medium; 32 structural points (feed +10 feed_sources.rb, moderation_blocks +10 block.rb, size +12; 7 files, 503 lines). Hard stops: none.
- Changed-line coverage 100.0% (24/24), tier needs 90%. Head 99a56fc6 on main d3538ca7. Suite: 5738 examples, 0 failures (system specs excluded: no Chrome in this session; 63 pending are Azurite-only; I-120 did not show). CI gate: success on 99a56fc6, RSpec (system) included.
- Gaps: none. No coordinate or public-page change; the change only narrows what the feed pools return.
- History: round 1 (2026-12-21, head 4c772d8b): auto_merge/medium, 5640 examples, 0 failures. Round 2 (2026-12-22, catch-up, head 99a56fc6): auto_merge/medium, unchanged points and coverage, 0 gaps.

## Privacy audit
- 2026-12-21, privacy-auditor on 88bf2926..4c772d8b: no findings (0/0/0). The change only narrows the feed pools; no coordinates, params or payloads touched. Note: #hydrate does not re-apply HiddenAuthors (covered by S2F-138).

## Conflicts
History: 2026-12-22 catch-up 1 (main d3538ca7), no textual conflicts.

- Merged origin/main (d3538ca7) into the branch as a plain merge commit; no conflicted files, no hand edits.
- Files both sides changed (auto-merged): `spec/requests/feed_spec.rb` (main, S2F-150 #386: `TimeHelpers` include + "a public personal best shows no PB chip in the feed yet"; card: block/smoke-account examples; both kept, additive), `docs/app_map.yml` (shared registry).
- Quick check: card specs (`spec/requests/feed_spec.rb`, `spec/services/feed_sources_spec.rb`, `spec/services/hidden_authors_spec.rb`, `spec/models/block_spec.rb`) 97 examples, 0 failures; `spec/services/feed_composer_spec.rb` 9/0; `bin/verify --fast` passed.
- Catch-up: not clean (old base 88bf2926, old head 4c772d8b, new main d3538ca7, new head 99a56fc6). Reasons from `bin/catch-up-check`: main changed spec/requests/feed_spec.rb, which the card's diff touches; the card's diff of spec/requests/feed_spec.rb differs after the catch-up (registry docs/app_map.yml changed on both sides: allowed).
- Verdict: resolved

## Release
- 2026-12-22: merged PR 391 as e59ede238f6a59613e74a6f288757f516c62436a (squash, pinned to head 99a56fc6) at 07:41:27Z; previous release Heroku v264 (d3538ca7); awaiting release-watcher.
- 2026-12-22 release-watcher: merge sha e59ede238f6a59613e74a6f288757f516c62436a. Heroku released it as v265 at 07:45:06Z; previous v264 (d3538ca7).
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51003355749 (started by the deployment status; finished 07:47:43Z).
- Sentry watch since 07:45:06Z: four 8-minute windows, each healthy with 5 checks, ending 07:53:54Z, 08:02:02Z, 08:10:11Z, 08:18:19Z; no reasons. A read-only query at the end found 0 issues seen since the release (so no downtime issue). The latest monitor.yml run predates the release.
- Undone: nothing. No fix idea.
- Status: released
