---
id: S2F-138
title: A catch or spot made private, or an angler blocked, while you scroll never renders on the feed page being built
status: released
idea: I-099
branch: card/S2F-138-feed-hydrate-rechecks-privacy-and-blocks
depends_on: [S2F-137]
touches_schema: false
ios: false
flag: none              # judge 2026-12-21: restores stated visibility and Block behaviour, no new surface
hard_stop: []
overlaps: [S2F-137]     # both edit app/services/feed_sources.rb and spec/services/feed_sources_spec.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [feed, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 406
---

## Why
`FeedSources#hydrate(refs)` turns the composer's `[type, id]` refs for one page into records. It is the last gate before
a card renders, and its comment promises that filters are re-applied so an item that changed mid-scroll drops (a short
page, never a duplicate). Today it re-applies only `not_under_review` (plus `Trophy.visible`). S2F-126 QA reproduced
(`work/cards/S2F-126-feed-sources-privacy-specs.md`, `## QA`, new findings 1-3):

1. A catch made private after the pool was built is still returned (`catch_includes` has no `shared_publicly`).
2. A spot made private after the pool was built is still returned (`spot_includes` checks reports only).
3. The post or video of an angler the viewer blocks after the pool was built is still returned (no block check).

Hydration must never be weaker than the pools it serves. Idea I-099 (picked, judge 2026-12-21, card (b) of two; runs
after S2F-137, which adds the hidden-author set this card reuses).

## Acceptance criteria
All examples are unit examples in `spec/services/feed_sources_spec.rb`. Each builds the pool first, then changes the
record (or creates the block), then calls `#hydrate` with the refs taken from the pool, on a fresh `FeedSources` for the
same viewer and anchor (as the next page request would). No request or Playwright level applies: `FeedController`
rebuilds the pools on every page request, so after S2F-137 the browser-visible outcome is already covered by its request
specs; `#hydrate` is the service's own last gate and is proven at the unit level.

1. A public catch in the authored pool that its angler makes private before hydration is dropped. A trophy on it is
   dropped too (existing behaviour, kept).
   Verify: unit: `spec/services/feed_sources_spec.rb` "hydrate drops a catch made private after the pool was built"
2. A followed angler's public spot in the spot pool that is made private before hydration is dropped. A spot shared with
   the viewer that its owner makes private is still returned (it is in the pool because it is shared), and so is the
   viewer's own private spot if its ref is passed.
   Verify: unit: `spec/services/feed_sources_spec.rb` "hydrate drops a spot made private after the pool was built unless the viewer owns it or it is shared with them"
3. When the viewer blocks an angler, or the angler blocks the viewer, after the pool was built, hydration drops that
   angler's text post, video post, public catch, trophy, spot, their own recast, and a crew member's recast of their post.
   Items by other anglers on the same page are still returned.
   Verify: unit: `spec/services/feed_sources_spec.rb` "hydrate drops every item of an angler blocked mid-scroll, in either direction, including a crew recast of their post"
4. Hydration still returns records in ref order, never twice for distinct refs, with one query per type on the page and
   no N+1. Every existing `#hydrate` example and the rest of the file pass unchanged, and so does
   `spec/requests/feed_spec.rb` "never duplicates or drops an item across the pages of one load".
   Verify: unit: `spec/services/feed_sources_spec.rb` "hydrate keeps ref order and drops items reported or made private mid-scroll" · "hydrate drops a catch, a trophy and a recast (via its post) reported mid-scroll" · "hydrate keys records by type and id, so a post and a catch sharing an id both come back in ref order" · integration: `spec/requests/feed_spec.rb` "never duplicates or drops an item across the pages of one load"

## Design decisions
- Put the new checks in `records_for` (the hydrate path) only. Leave `post_includes`, `catch_includes`, `spot_includes`,
  `trophy_includes` and `recast_includes` as they are, so the filtered scopes (`#posts`, `#catches`, `#my_spots`, ...)
  keep the filters S2F-137 gave them and are not changed here.
- Catches: add `Catch.shared_publicly`, the same rule the authored pool uses (the viewer's own private catches are never
  in a pool, so they are not returned either).
- Spots: restrict to `Spot.visible_to(@viewer)` (public, owned by the viewer, or shared with the viewer) as an id
  subquery, `Spot.where(id: ids).where(id: Spot.visible_to(@viewer).select(:id))`, so its `left_joins` and `DISTINCT` do
  not mix with `spot_includes`' eager loading. This is never weaker than the spot pool (shared + followed public).
  `display_lat/long` and the cards' rendering are untouched.
- Blocks: reuse S2F-137's hidden-author set (blocked either way, smoke accounts other than the viewer) per type: posts by
  `user_id`, catches by `user_id`, trophies by their catch's `user_id`, recasts by the recaster and by the post's author,
  spots by owner (`UserSpot.spot_ids_of`). Do not add a second definition of "blocked".
- A dropped ref makes a short page; do not refill it from later refs (that would break the composer's slice contract and
  the seed/anchor determinism).
- Filters are added `WHERE` clauses on the one query per type `records_for` already runs. No per-record checks
  (`viewable_by?`, `Block.between?`) in Ruby, no prosopite allowlist entry.
- Read-side only: no row is deleted or updated.

## Out of scope
- The candidate pools and filtered scopes (S2F-137).
- `#hydrate` returning a record twice when the same ref is passed twice (S2F-126 Dev finding 7; composer refs never
  repeat).
- Soft-deleted spots, report semantics, `FeedComposer`/`FeedController` changes, refilling short pages.
- Any change to what a block or visibility means (`hard_stop: [product]`), or deleting follow/share rows
  (`hard_stop: [user_data_deletion]`).

## Notes for the developer
- Code: `app/services/feed_sources.rb` (`hydrate`, `records_for`) and `spec/services/feed_sources_spec.rb`. Start after
  S2F-137 is merged and catch up first; its helper for hidden authors is what criterion 3 uses.
- Making a catch private with a normal save re-runs `TrophyAwarder` and may delete a photo-less trophy; S2F-126's spec
  uses `update_column(:public, false)` for that reason. Make a spot private with `update_column(:visibility, ...)` or
  the model's own setter, whichever leaves the other rows as they were.
- `blocked_either_way_ids` is memoized on the viewer instance: build the block, then build a fresh `FeedSources` with
  `viewer.reload` (the spec's `sources` helper already reloads) before hydrating.
- Invariants: spot privacy (a private spot of someone else never renders), Block (App Store UGC), feed seed/anchor
  determinism (no refill, ref order kept), N+1 (prosopite).
- QA step: `bin/spec-for app/services/feed_sources.rb`, the unit file under `SPEC_CLOCK=utc-midnight` and
  `SPEC_CLOCK=year-end`. Run the privacy-auditor (`/privacy-audit`) on the diff before review (judge note).
- Update the comment above `#hydrate` to say what it re-applies.

## Log
- 2026-12-21 refiner: created from I-099 (card (b) of 2, per judge notes 2026-12-21; depends on S2F-137)
- 2026-12-21 judge: approve

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/406 (branch `card/S2F-138-feed-hydrate-rechecks-privacy-and-blocks`, cut from origin/main e59ede23)
- Quick checks passed 2026-12-22: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check`, `bin/rubocop` on the changed files. `bin/spec-for app/services/feed_sources.rb app/services/hidden_authors.rb --no-system` (172 examples, 0 failures). `feed_sources_spec` + `hidden_authors_spec` + `spec/requests/feed_spec.rb` green under `SPEC_CLOCK=utc-midnight|month-end|year-end|leap-day` (91 examples each). `yarn test` not needed (no JS touched).
- CI gate: green on head 8536804c (2026-12-22); every workflow passed, including RSpec (system), Playwright e2e and changed-lines coverage
- Red first:
  - `bin/rspec spec/services/feed_sources_spec.rb -e "hydrate drops a catch made private after the pool was built"` failed with `expected [#<Catch id: 84 ...>] not to include #<Catch ...>` (the private catch was returned; its trophy was already dropped by `Trophy.visible`)
  - `bin/rspec spec/services/feed_sources_spec.rb -e "unless the viewer owns it"` failed with `expected [... #<Spot ... visibility: "private_spot" ...>] not to include` the spot made private
  - `bin/rspec spec/services/feed_sources_spec.rb -e "in either direction, including a crew recast"` failed with `expected: [] got: [#<Post ...>, ...]` (the blocked anglers' items were returned)
  - `bin/rspec spec/services/hidden_authors_spec.rb` (4 new `#exclude_from` examples) failed with `undefined method 'exclude_from' for an instance of HiddenAuthors`
  - Commits: 9b9f3f45 (feed_sources red), the following commit (hidden_authors red), then the fix and the app map.
- bin/e2e: not applicable. The card says unit level only. No route or view changed.
- Files changed: `app/services/feed_sources.rb`, `app/services/hidden_authors.rb`, `spec/services/feed_sources_spec.rb`, `spec/services/hidden_authors_spec.rb`, `docs/app_map.yml` (feed notes).
- For the reviewer:
  - **Reuse, not a copy.** The per-type hidden-author rule moved into `HiddenAuthors#exclude_from(scope)`: trophies by the catch's angler, recasts by the recaster and by the post's author, spots via `exclude_owners`, and everything else by `user_id`. Before this, `crew_trophies`/`crew_recasts` built that rule inline. Now they and `records_for` all call `exclude_from`, so it is defined in one place. The pools' SQL is the same as before.
  - **`records_for`.** It looks up the model in `HYDRATED` (a fixed name-to-class map) instead of naming each class, then applies `exclude_from`. Catches also get `.shared_publicly`. Spots also get `where(id: Spot.visible_to(@viewer).select(:id))` (an id subquery, as the card asks). The includes helpers and the filtered scopes are unchanged.
  - **Behaviour change.** An unknown ref type now raises `KeyError`. Before, it raised `NoMethodError` on nil. The composer never sends one.
  - **Unrelated one-line change.** `video_scope` became an endless def so the class stays under `Metrics/ClassLength`. The query is the same.
  - **Spec detail.** The new hydrate examples build a fresh `User.find(viewer.id)` for the "next page" FeedSources. The card's note is not quite right: `Blocking#blocked_either_way_ids` is memoized on the instance and survives `#reload`.
  - **Clock.** The new `hidden_authors_spec` examples create rows without freezing the clock, like the rest of that file. Nothing in them depends on dates.
  - **Browser specs not run here.** The feed system specs could not run locally because the proxy blocks the chromedriver download. CI runs them.
  - **Still to do.** Run the privacy-auditor (`/privacy-audit`) on the diff before review, as the judge noted.

## Review
- Diff identity: same. Old e59ede23..4c0ea4bd, new 32868fd3..76e161a7 (after catch-up merges ad267865 and 76e161a7; merge-base(32868fd3, 76e161a7) = 32868fd3; origin branch head = 76e161a7). `bin/catch-up-check` exit 0 ("Catch-up: clean", app_map changed on both sides: allowed). Manual diff ignoring `index` lines: same 5 files, 252+/15-; the only difference is the `docs/app_map.yml` hunk header (@@ -443 -> @@ -464), which is where the line falls in the file, with the same content. Round 1 approve stands.
- History: round 1 (this one).
- Verdict: approve
- Reviewed `git diff e59ede23 8536804c` (merge-base = base e59ede23, head 8536804c). `CI gate` on 8536804c: success (REST check-runs).
- Findings: none blocking.
- Checked:
  - Criteria 1-3: one new example each in `spec/services/feed_sources_spec.rb:592/611/630`, plus 4 `#exclude_from` examples in `spec/services/hidden_authors_spec.rb`. With `app/services` put back to 780bff8f, all 7 fail. At head the three files (`feed_sources_spec`, `hidden_authors_spec`, `spec/requests/feed_spec.rb`) pass, 91 examples, and `feed_sources_spec` passes under `SPEC_CLOCK=year-end`. Criterion 4: the existing hydrate examples and "never duplicates or drops an item across the pages of one load" have not been changed and still pass. Criterion 3's example also asserts that ref order is kept.
  - Privacy audit (read-side only): hydration only adds WHERE clauses that narrow what it returns. `Spot.visible_to(@viewer)` goes in as an `IN (SELECT DISTINCT spots.id ...)` subquery, so `spot_includes` stays a plain preload. No coordinates, URLs, distances or rendering changed. `display_lat/long` is untouched. No new surface. Hydration is now at least as strict as each pool: catches use `shared_publicly`, spots are public, owned or shared, and the hidden-author rule matches the pools'.
  - Seed/anchor determinism: `hydrate` still maps back in `refs` order with `filter_map`. Dropped refs leave a short page and nothing is refilled. No wall-clock time is read, and the composer and controller are unchanged.
  - N+1: still one query per type. The added filters are subqueries, plus `blocked_either_way_ids`, which is memoized per viewer. I ran `to_sql`: `records_for` for Trophy and Recast stays preload, with no eager_load switch. No prosopite allowlist entry, no Ruby per-record checks.
  - No writes: no update, delete or callback anywhere in the path. The specs assert that the trophy and the SpotShare still exist.
  - Refactor `crew_trophies`/`crew_recasts` -> `HiddenAuthors#exclude_from`: `to_sql` (with `.visible`) is byte-identical to main for both, so the pools did not change. This gives one definition of "hidden author" per type, as the card's design asks.
  - `HYDRATED` map: it fails loudly on an unknown type, with `KeyError` (before, it was `NoMethodError` on nil). Composer refs only ever carry these five types, so behaviour does not change. The constant holds model classes inside a reloadable class, and both reload together, so no stale classes. Acceptable.
  - One-line `video_scope`: the query is identical. It is a mechanical change so the file stays under `Metrics/ClassLength`. Acceptable.
  - Scope: only `feed_sources.rb`, `hidden_authors.rb`, the two specs and the `docs/app_map.yml` feed notes changed. The app map notes are accurate and no files were added.
  - Test-first: 9b9f3f45 and 780bff8f (red) come before 310e1355 (fix). `## Dev` has a `Red first:` line for each test. e2e: n/a as the card argues (a mid-scroll race at the service's last gate, no route or view change, the request spec covers the page flow).
  - Diff gates: no coverage skips, no `config/mutation.yml` change. Every new spec asserts on what hydrate returns.
- Optional:
  - `records_for`'s `case` now has no reachable `else` (an unknown type raises at `HYDRATED.fetch` first). If you want this tidier, a type -> includes-lambda map next to `HYDRATED` would keep the type list in one place.
  - The card's note on `viewer.reload` is wrong (the memo survives `#reload`). The developer flagged this and the spec works around it with `User.find`. The refiner may want to fix the hint for future cards.
- Review-only principles: 1 ok (narrowing only, no new location data) · 2 n/a (signed-in feed) · 3 n/a (no disables) · 4 n/a · 5 n/a · 6 ok (no wall clock, no refill, seed/at untouched) · 7 n/a · 8 n/a · 9 ok (all 7 new examples fail without the fix, no stubs) · 10 ok (Block now re-applied in hydrate, Reportable kept via not_under_review/visible) · 11 n/a (no UI) · 12 ok

## Privacy audit
- 2026-12-22 privacy-auditor on e59ede23..8536804c: no findings. Pre-existing items filed as I-135.

## QA
- History: 2026-12-22 QA round 1 (this one) on 8536804c; pushed test-only 4c0ea4bd (CI gate green on 4c0ea4bd).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Catch made private mid-scroll dropped, with its trophy | pass | `feed_sources_spec` "hydrate drops a catch made private after the pool was built"; QA added "hydrate drops the viewer's own catch (and its trophy) made private mid-scroll". Live: QA Angler PATCH /catches/65 public=0 between page 1 and page 2 (seed 4242, same at): catch_65 never rendered |
| 2 | Followed angler's spot made private dropped; shared and own spot kept | pass | "...unless the viewer owns it or it is shared with them"; QA added "hydrate drops a spot moved to 'shared' or whose share is revoked mid-scroll, keeping one made public". Live: PATCH /spots/514 visibility=private_spot: spot_514 gone from pages 2-3 |
| 3 | Blocked either way: every item type and crew recasts dropped, others kept | pass | "...in either direction, including a crew recast of their post"; QA added "hydrate drops a spot shared with the viewer once its owner and the viewer are blocked, either way" and "...flagged as a smoke-test account mid-scroll". Live: QA Third (followed by QA Friend) POST /profiles/22/block mid-load (seed 777): none of Third's 25 items on pages 2-3 |
| 4 | Ref order, no repeats, one query per type, existing examples pass | pass | Existing hydrate examples unchanged and green; QA added "hydrate runs a fixed number of queries per type, whatever the page size" (37 queries for 5 or 20 refs; an injected per-record `Block.between?` makes it 40, so the example fails). "never duplicates or drops an item across the pages of one load" passed 11 times in a row; `bin/flake-detect rspec --runs 5` on the unit file found no change in result |

- Proven to fail without the change (app/services reverted to origin/main): 4 of the 5 QA examples, plus the 3 developer examples. The query-count example is a regression guard and passes on main by design.
- Clock: feed_sources_spec + hidden_authors_spec + requests/feed_spec green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (91 examples each before QA additions; the unit file, 29 examples, re-run green under year-end and leap-day after).
- Gates run: `bin/verify --fast` (pass), `bin/spec-for --no-system app/services/feed_sources.rb app/services/hidden_authors.rb` (177 examples, 0 failures). System specs left to CI (chromedriver download blocked locally). No `config/mutation.yml` subject touched.
- Live run: scratch dev DB (seeded, plus 25 items by a followed "QA Third" and 24 more by QA Angler), Puma on :3138, QA Friend as viewer, mutations over HTTP from the other angler's session; server stopped and scratch DB dropped.
- Finding (outside this card's scope, for a new idea; not a failure here): at request level the page after a mid-scroll change is neither "short" nor stable, because `FeedController` rebuilds the pools on every page and re-slices the composed sequence, so hydrate never sees the stale refs. (a) Items made private on page 2: page 2 is refilled from page 3 (post_17, spot_519 moved up), no drops. (b) Block that removed 25 items, many already served on page 1: page 2 had 6 items, page 3 none, and 14 unrelated QA Angler items due on pages 2-3 were never shown in that load (silent drop). (c) Composer simulation over 200 seeds: an item that appears mid-scroll (catch made public, report dismissed) duplicates a page-1 item in 63/200; removing an item already served on page 1 drops another item in 200/200. The card's line "the browser-visible outcome is already covered by [S2F-137's] request specs" holds only for the removed item itself; "never duplicates or drops" across pages is only true when pool membership does not change mid-load.

Verdict: pass

## Risk
- History: round 1 on 4c0ea4bd: auto_merge/medium, 16 points, coverage 16/16, no gaps. Round 2 (this one) on 76e161a7, main 32868fd3.
- Verdict: auto_merge
- Tier: medium, 16 structural points (+10 feed: `app/services/feed_sources.rb`; +6 size: 267 lines, 5 files)
- Changed-line coverage: 100% (16/16); the tier needs 90%
- Gaps: none
- Hard stops: none
- `bin/risk-score --base origin/main --head HEAD`: exit 0
- Specs for coverage: the card specs only (`feed_sources_spec`, `hidden_authors_spec`, `requests/feed_spec`, `models/block_spec`, `feed_composer_spec`): 118 examples, 0 failures (seed 15946). The full suite was not run locally this round; it rests on `CI gate`.
- CI: `CI gate` success on 76e161a7, with RSpec (non-system and system) and Playwright e2e green; no failed check run (only the "Already passed on its pull request?" jobs are skipped)
- Catch-ups since round 1: ad267865 and 76e161a7 each have the same tree as an automatic `git merge-tree` of their parents (no hand edits). The diff of the card's code and specs against main is the same as at 4c0ea4bd against its merge-base.
- Script sanity check: no raise. The diff only narrows what `#hydrate` returns, adds no route, view or surface, and writes no data. Main's changes since round 1 do not touch `Catch`, `Spot`, `Block`, their concerns, `FeedSources` or `HiddenAuthors`.

## Conflicts
History: 2026-12-22 catch-up 1 (main f5ff5f3b), no textual conflicts.
History: 2026-12-22 catch-up 2 (main 32868fd3, S2F-166 PR 409), no textual conflicts: plain merge 76e161a7; card specs 118 examples, 0 failures; Catch-up: clean (old base f5ff5f3b, old head ad267865, new main 32868fd3, new head 76e161a7; registry docs/app_map.yml changed on both sides: allowed); CI gate success; Verdict: resolved.

- Merged origin/main (f5ff5f3b) into the branch as a plain merge commit (ad267865); no conflicted files, no hand edits. Main brought signup-source tracking (migration `20261221120000_add_signup_source_to_users`, `SignupRef` concern) and the catches species summary; none of it touches the card's files.
- Quick check: card specs (`spec/services/feed_sources_spec.rb`, `spec/services/hidden_authors_spec.rb`, `spec/requests/feed_spec.rb`, `spec/models/block_spec.rb`, `spec/services/feed_composer_spec.rb`) 118 examples, 0 failures; `bin/verify --fast` passed.
- Catch-up: clean (old base e59ede23, old head 4c0ea4bd, new main f5ff5f3b, new head ad267865). From `bin/catch-up-check`: registry docs/app_map.yml changed on both sides: allowed.
- Verdict: resolved

## Release
- 2026-12-22 releaser: PR 406 squash-merged at 13:36:00Z, merge sha 00b9ad95219c23833a623e2d3d5c42fe65c328d7 (head 76e161a7d40af1c83680a96583867faf903d6ea2).
- Previous release (rollback target): Heroku v268, commit 32868fd34af35c3f2d7f2049b9a4a2ede212a5ab.
- Checked before merge: QA pass; Risk auto_merge/medium on 76e161a7, re-run by releaser (16/16 changed lines, hard_stops []); privacy audit no findings; CI gate success; mergeable/clean and up to date with main.
- Daily cap: `bin/release-watch slot` said busy only for 6 of 6 code releases; Scott lifted the cap (2026-12-22T12:47:53Z: "Id like to bypass all release quotas etc.."). This is release 7 of the US Eastern day.
- Next: release-watcher.
- 2026-12-22 release-watcher: merge sha 00b9ad95219c23833a623e2d3d5c42fe65c328d7. Heroku released it as v269 at 13:39:41Z; previous v268 (32868fd3).
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51071984637 (started by the deployment status; finished 13:42:33Z; bin/post-deploy-check and the Playwright smoke both passed).
- Sentry watch since 13:39:41Z: four windows (8, 8, 8, 6 minutes), each healthy (5, 5, 5, 4 checks), ending 13:48:59Z, 13:57:08Z, 14:05:14Z, 14:11:20Z; no reasons. The latest monitor.yml run predates the release.
- Undone: nothing. No fix idea.
- Status: released
