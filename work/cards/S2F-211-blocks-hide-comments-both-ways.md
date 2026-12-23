---
id: S2F-211
title: Blocks hide comments both ways, and trophy cards hide a spot under review
status: approved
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
pr: null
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
