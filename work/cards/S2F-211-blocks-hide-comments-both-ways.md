---
id: S2F-211
title: Blocks hide comments both ways, and trophy cards hide a spot under review
status: in_review
idea: I-135
branch: card/S2F-211-blocks-hide-comments-both-ways
depends_on: []
touches_schema: false
ios: false
flag: none          # restores stated block/review behaviour (as S2F-137)
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, feed, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 449
---

## Why
(1) `Comment.visible_to` (app/models/comment.rb:19-22) hides only anglers the viewer blocked, not anglers who blocked the viewer, so their comments still render on feed cards and comment lists (CommentPreload, CommentsController). (2) `Trophy#public_spot?` (app/models/trophy.rb:93) ignores whether the spot is under review, so a reported public spot still shows its name and city/state on a trophy card. Blocks are an App Store UGC requirement. Idea I-135 (S2F-138 privacy audit), judge 4.0.

## Acceptance criteria
1. When angler B has blocked viewer A, B's comments do not show to A on a feed card (top comments) or in the comments list.
   Verify: integration: spec/requests (comments list + feed card) "hides comments from anglers who blocked me" · unit: spec/models/comment_spec.rb visible_to both directions
2. When viewer A has blocked B, B's comments stay hidden as today.
   Verify: integration: same specs, other direction
3. A trophy whose public spot is under review shows the redacted spot placeholder (no spot name, city/state or coordinates) to non-owners.
   Verify: unit: spec/models/trophy_spec.rb public_spot? false when spot under_review · integration: trophy card request spec
4. A trophy on a public spot not under review renders as today.
   Verify: unit/integration: existing trophy specs
5. No new per-comment queries (prosopite stays clean on feed and comments pages).
   Verify: integration: the request specs above under prosopite

## Design decisions
- Use the existing `blocked_either_way_ids` (app/models/concerns/blocking.rb) in Comment.visible_to; keep it memoized: one extra pluck per request at most.
- `public_spot?` = current visibility check AND not under review (Reportable). The change may only hide more, never less.
- Do not fold in I-100 (Discover one-way block); it stays its own idea.

## Out of scope
- Discover (I-100), trophy owner comment deletion (I-131).

## Notes for the developer
- Invariants: spot-privacy (public_spot? also gates name/coords), N+1 guard (prosopite), Reportable not_under_review.
- Privacy-auditor runs on the diff at gate 2.

## Log
- 2026-12-23 orchestrator: created from I-135 (judge 4.0).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/449 (branch `card/S2F-211-blocks-hide-comments-both-ways`, head `bbc15831`, assigned to scottmascio2115)
- Quick checks (2026-12-23, all passed):
  - `bin/verify --fast`
  - `bin/lint`
  - `bin/tests-accompany-code --base origin/main`
  - `bin/changed-lines-coverage --only ruby`: 7/7 lines, 8/8 branch arms
  - `bin/mutation-test --subject app/models/trophy.rb`: 100%, 27 mutants
  - `bin/mutation-test --subject app/models/comment.rb`: 100%, 8 mutants
  - related request and service specs: 263 examples, 0 failures
  - the new specs under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: green
- CI gate on `bbc15831`: green (completed, success).
- Red first (commit a021411b, before any app change; run with `bin/rspec <file>:<line>`):
  - `spec/models/comment_spec.rb` "hides comments written by anglers who blocked the viewer": `expected collection contained: [own, from_other]` but it also returned the blocker's comment
  - `spec/models/comment_spec.rb` "reads the block graph once…": `expected: 2 got: 1` (only the one-way pluck ran)
  - `spec/models/comment_spec.rb` "hides the blocker's comments from the angler they blocked" (commit a371d01b): red against the old scope (`expected collection contained` was missing the blocker's comment exclusion). It replaces an example I first wrote that pinned the old one-way rule; that example went green-then-red after the fix, so I corrected it rather than the code.
  - `spec/models/trophy_spec.rb` "is false when the winning catch sits on a public spot that is under review": `expected false got true`
  - `spec/models/trophy_spec.rb` "reads a preloaded reports list instead of querying": `expected false got true`
  - `spec/requests/block_hides_comments_and_reviewed_trophy_spots_spec.rb`, the three "when the commenter has blocked the viewer" examples (feed card, comments list, post thread): `expected ... not to include "OTHER-SIDE-COMMENT"`
  - same request spec, the four "redacts the spot on …" examples (trophy case, trophy page, feed Catches tab, profile): `expected ... not to include "Reportedcove", "Reportedbend", ...`
- e2e: none added. There is no new route or page. The behaviour needs block or report rows that the read-only pages/features suites cannot create, and the request specs cover every surface. QA may want a `journeys.spec.ts` flow (block, then see the comment gone).
- Files changed:
  - `app/models/comment.rb`
  - `app/models/trophy.rb`
  - `app/controllers/trophies_controller.rb`
  - `app/services/feed_sources.rb`
  - `app/services/profile_timeline.rb`
  - `config/mutation.yml`: `#spot_under_review?` added to the Trophy visibility subject
  - `docs/app_map.yml`: comments and trophies notes, plus the new spec
  - `spec/models/comment_spec.rb`
  - `spec/models/trophy_spec.rb`
  - `spec/requests/block_hides_comments_and_reviewed_trophy_spots_spec.rb` (new)
- For the reviewer:
  - `Trophy#public_spot?` now returns false for everyone while the spot is under review, the trophy owner included. The view has no viewer-aware branch, and the card says "may only hide more".
  - The review check reads `spot.reports` from memory when it is preloaded (any `pending?`); otherwise it falls back to `Spot#under_review?` (one query, used on single-record paths).
  - Four list paths now preload `catch: { spot: :reports }`: trophy index/show, `FeedSources`, `ProfileTimeline`. A new trophy list surface must do the same, or prosopite will raise.
  - `comments/_count` still counts with `not_under_review` only, not `visible_to`. That was already true for one-way blocks and is left alone (out of scope).
