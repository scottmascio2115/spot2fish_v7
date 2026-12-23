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
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/449 (branch `card/S2F-211-blocks-hide-comments-both-ways`, head `392727c9`, assigned to scottmascio2115)
- CI gate on `392727c9`: green (completed, success). Playwright e2e (journeys, E2E_JOURNEYS=1), Brakeman + bundle-audit and the 4 mutation jobs all succeeded.
  - The previous head `45787679` was red on bundle-audit only: a new bootsnap advisory, GHSA-g89x-j74c-fw84, not caused by this diff.
  - main had already fixed it (#450, bootsnap 1.27.1), so I merged origin/main into the branch (merge, no rebase).
- Quick checks (2026-12-23, all passed):
  - `bin/verify --fast`
  - `bin/lint`, including tsc and ESLint over `e2e/`
  - `bin/tests-accompany-code --base origin/main`
  - `bin/changed-lines-coverage --only ruby`: 7/7 lines, 8/8 branch arms
  - `bin/mutation-test --subject app/models/trophy.rb`: 100%, 23 mutants with `config/mutation.yml` as on main
  - `bin/mutation-test --subject app/models/comment.rb`: 100%
  - related request and service specs: 263 examples, 0 failures
  - the new specs under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: green
- Red first (commit a021411b, before any app change; run with `bin/rspec <file>:<line>`):
  - `spec/models/comment_spec.rb` "hides comments written by anglers who blocked the viewer": `expected collection contained: [own, from_other]` but it also returned the blocker's comment
  - `spec/models/comment_spec.rb` "reads the block graph once…": `expected: 2 got: 1`
  - `spec/models/comment_spec.rb` "hides the blocker's comments from the angler they blocked" (commit a371d01b): red against the old scope. It replaces an example I first wrote that pinned the old one-way rule.
  - `spec/models/trophy_spec.rb` "is false when the winning catch sits on a public spot that is under review": `expected false got true`
  - `spec/models/trophy_spec.rb` "reads a preloaded reports list instead of querying": `expected false got true`
  - `spec/requests/block_hides_comments_and_reviewed_trophy_spots_spec.rb`, the three "when the commenter has blocked the viewer" examples (feed card, comments list, post thread): `expected ... not to include "OTHER-SIDE-COMMENT"`
  - same request spec, the four "redacts the spot on …" examples (trophy case, trophy page, feed Catches tab, profile): `expected ... not to include "Reportedcove", "Reportedbend", ...`
- Guards (green before and after the change; they pin behaviour that must not regress and were never meant to go red):
  - the three "when the viewer has blocked the commenter" request examples (criterion 2, the existing one-way rule)
  - "shows every comment when there is no block"
  - "names the spot again once the reports are dismissed" (criterion 4)
  - The unit examples "is true again once the report on the public spot is dismissed" and "reads a preloaded list holding only a dismissed report…" are guards for criterion 4 as well.
- e2e (review round 1, finding 1). These were added after the code, so they have no red run. Local browsers do not work here; they ran green in CI "Playwright e2e" on `392727c9`.
  - `e2e/journeys.spec.ts` "social: link post, like, comment, follow, report, block":
    - The fan leaves a comment that stays on the author's post.
    - The author sees it on `/feed?type=posts` and `/posts/<id>`.
    - After the fan blocks the author, the comment is absent from both pages, while the post card itself is still visible on each.
  - `e2e/journeys.spec.ts` "trophies: a reported public spot is redacted on its trophy card" (new test next to the social journey):
    - Before the report, `/trophies/<id>` names the spot and its town.
    - The spot is then reported via `backdoor('report', { spot_id })`.
    - After that, the page shows "Private spot" and contains neither the spot name nor the city, for another angler and for the trophy's owner.
  - Backdoor support:
    - `report` now accepts `spot_id`.
    - New command `trophy_catch` (`e2e/support/backdoor/trophy_catch.rb`): a public catch with a photo at the angler's spot that wins its species' trophies.
    - I smoke-tested both against the test DB with `rails runner`.
- Review round 1:
  1. Playwright coverage: added as described above.
  2. config/mutation.yml: reverted to main (commit "chore(S2F-211): leave config/mutation.yml as it was on main"). The mutation job passes without it: trophy.rb has 23 mutants at 100%, and the new private `#spot_under_review?` is still killed indirectly through `#public_spot?`'s specs. CI mutation jobs are green on `392727c9`. No Scott stop needed.
- docs/app_map.yml (trophies notes) now says the trophy's own angler also sees "Private spot" while the spot is under review.
- Files changed:
  - `app/models/comment.rb`
  - `app/models/trophy.rb`
  - `app/controllers/trophies_controller.rb`
  - `app/services/feed_sources.rb`
  - `app/services/profile_timeline.rb`
  - `docs/app_map.yml`
  - `spec/models/comment_spec.rb`
  - `spec/models/trophy_spec.rb`
  - `spec/requests/block_hides_comments_and_reviewed_trophy_spots_spec.rb` (new)
  - `e2e/journeys.spec.ts`
  - `e2e/support/backdoor.rb`
  - `e2e/support/backdoor/commands.rb`
  - `e2e/support/backdoor/trophy_catch.rb` (new)
- For the reviewer:
  - `Trophy#public_spot?` is false for everyone, the owner included, while the spot is under review.
  - The four trophy list paths now preload `catch: { spot: :reports }`. A new trophy list surface must do the same, or prosopite will raise.
  - `comments/_count` still counts without `visible_to` (out of scope).
