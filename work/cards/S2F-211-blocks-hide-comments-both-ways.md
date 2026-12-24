---
id: S2F-211
title: Blocks hide comments both ways, and trophy cards hide a spot under review
status: released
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
risk: auto_merge/medium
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

## Review (round 2)
History: round 1 `changes` (two findings: no Playwright coverage for criteria 1-3; `config/mutation.yml` edit was gate_integrity).

Verdict: approve

Reviewed `git diff 1f294148 392727c9` (merge-base with origin/main `1f294148`, head `392727c9`). `CI gate` on `392727c9`: completed, success. Local run of `spec/requests/block_hides_comments_and_reviewed_trophy_spots_spec.rb`, `spec/models/comment_spec.rb` and `spec/models/trophy_spec.rb`: 58 examples, 0 failures. `bin/risk-score` reports `auto_merge`, with no hard stop.

Round 1 findings:
1. Resolved. `e2e/journeys.spec.ts` has two new checks:
   - The social journey now asserts that the fan's comment shows on `/feed?type=posts` and `/posts/<id>` before the block and is gone from both after the fan blocks the author. This covers criterion 1, the blocker-to-blocked direction. The old one-way scope would fail it, because the author's `blocked_user_ids` does not hold the fan.
   - The new "trophies: a reported public spot is redacted on its trophy card" test asserts that the spot name and city are present before the report and replaced by "Private spot" after it, for a crew member and for the owner. This covers criterion 3, and it would fail without the `Trophy#public_spot?` change.
   - Criterion 2 is the existing behaviour and stays covered by the request-spec guards.
2. Resolved. `config/mutation.yml` is no longer in the diff (identical to main), and the CI mutation jobs are green.

The backdoor changes are test-only and outside gate_integrity:
- `e2e/support/backdoor.rb` aborts unless `Rails.env.test?` and `E2E_REAL_BACKENDS=1`, and listens on 127.0.0.1 only.
- No route, initializer or production config loads it.
- `e2e/support/**` matches none of the gate_integrity patterns in `script/agent_loop/risk_score.rb`. Only `e2e/tsconfig.json` and `playwright*.config.ts` are listed there, and neither is touched.
- `report` now also takes `spot_id`. `trophy_catch` builds a catch at the angler's own spot (`user.spots.find`) and uses a committed house asset with `skip_photo_moderation`.

Findings: none.

Optional:
- The e2e tests went in after the code they cover. That was unavoidable, because round 1 asked for them after the code had landed. Each one would fail on the pre-change code (reasoned above), and the unit and request specs were committed red first (a021411b, a371d01b, before aab12f55).
- `comments/_count` still counts without `visible_to`, so a comment count can include hidden comments. The card puts this out of scope; it is worth an idea.

Review-only principles: 1 ok (a spot under review now hides more, never less; the e2e asserts no name or town) · 2 ok (FeedSources and ProfileTimeline only add a preload to existing scopes that are already filtered) · 3 n/a (no disabled checks) · 4 n/a · 5 n/a · 6 ok (preload only, no change to recency or seed) · 7 n/a · 8 n/a · 9 ok (the new specs fail without the change; nothing under test is stubbed) · 10 ok (this change extends Block to both directions; Reportable now reaches trophy cards) · 11 n/a (no new UI) · 12 ok

## QA
History: 2026-12-23 QA round 1 on `392727c9`: pass.

I checked out head `392727c9` (the same as origin) in /home/user/wt/S2F-211 and left the worktree unchanged. My extra checks are in a scratch spec, /tmp/qa_s2f211/qa_s2f211_spec.rb, which I did not commit (13 examples, all green on the branch). Test DB: `spot2fish_test_s2f211_qa`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | B blocked A: B's comments hidden from A on feed card top comments and in the comments list | pass | Dev's request spec, "when the commenter has blocked the viewer": feed card, comments list and post thread. Dev's comment_spec visible_to examples. My scratch spec extends this to trophy threads, the trophy and spot comments lists, and spot/trophy feed cards on the All, spots and catches tabs. It also shows the comments again after an unblock, hides them once for a mutual block, and still shows them to a third angler. e2e "social: …block" passed in CI Playwright on desktop and mobile. |
| 2 | A blocked B: B's comments stay hidden | pass | Dev's request spec, "when the viewer has blocked the commenter" (the guard group). Existing comment_spec one-way example. |
| 3 | Trophy on a public spot under review is redacted for non-owners (no name, city/state or coordinates) | pass | Dev's trophy_spec "is false when … under review" and the request spec (trophy case, trophy page, Catches tab, profile). My scratch spec checks every trophy card on those 4 pages plus the All feed for 3 things: no spot name or town, no `href` to the spot, and no lat/long digits. It also checks that the owner and an admin see "Private spot", and that only the spot with a dismissed report is named again. e2e "trophies: a reported public spot is redacted" passed in CI on desktop and mobile. The card never printed coordinates before or after the change. `public_spot?` is the only gate and is now stricter, so nothing shows more than before. |
| 4 | Trophy on a public spot not under review renders as today | pass | Dev's "names the spot again once the reports are dismissed" and the dismissed-report unit guards. Existing trophy specs green. My scratch spec checks that a private spot with a dismissed report stays redacted. |
| 5 | No new per-comment queries; prosopite clean | pass | All the request specs above run under prosopite (raise mode) and pass. I proved prosopite enforces this: with the branch's trophy.rb but main's preloads (trophies_controller, feed_sources, profile_timeline), 10 examples raised `Prosopite::NPlusOneQueriesError` (4 dev, 6 mine). The comment_spec memo example shows the block graph is read once (2 plucks). |

Proved against main: I made a scratch `git worktree` with the 5 app files at origin/main, then removed it. 9 of my 13 examples failed there: every new-behaviour example. The 4 guards passed (unblock, mutual block, third angler, private spot).

Time: I ran the card's specs (request, comment_spec, trophy_spec; 58 examples) under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. All were green, and the new request spec freezes the clock (`travel_to`).

PR checks on `392727c9`: CI gate, Tests accompany code, RSpec (system and non-system), the 4 mutation jobs and Playwright e2e (244 passed; 1 skipped, the unrelated mobile bundle-budget gate) are all success.

Ran here: `bin/verify --fast` (passed) and `bin/spec-for --no-system` over the 13 changed files (3035 examples, 0 failures, 63 pending: Azurite storage, which needs the environment). I did not run system specs or e2e locally because of the Chrome/chromedriver mismatch; those results come from CI.

Notes, not blockers:
- `comments/_count` still counts the hidden comments, so a card can say "3 comments" and list 2. The dev flagged this and it is out of scope; worth an idea.
- An admin also sees "Private spot" on a trophy while its spot is under review. That is harmless and in line with "may only hide more".

Verdict: pass

## Risk
History: 2026-12-23 round 1 on `392727c9`: auto_merge/medium.

Verdict: auto_merge

- Head `392727c9`, base origin/main `1f294148`. `bin/risk-score` exit 0: tier medium, 22 structural points (feed +10 for `app/services/feed_sources.rb`, size +12; 13 files, 351 lines).
- Changed-line coverage: 100% (7/7); the tier needs 90%.
- Hard stops: none.
- Gaps: none.
- `CI gate` on `392727c9`: completed, success; no failed check runs (RSpec system and non-system, Playwright e2e and the 4 mutation jobs succeeded).
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 6500 examples, 0 failures, 63 pending (the tail of the log shows Azurite not reachable). System specs were not run locally (cloud session); they rely on `CI gate`.
- Sanity check of the script, no raise: the trophy card's spot name and place are behind `public_spot?` (`app/views/trophies/_trophy.html.erb:45`), the trophy-beaten mailer and job state they never read a spot, and the changed comment scope and spot check only hide more.

## Review (catch-up 8b39db92)
Verdict: approve

Diff identity: same in content (old base d770072b, old head 48abb4cb, new main 8b39db92, new head 68152323).
- Merge delta: `git diff <old head> <new head>` equals `git diff d770072b 8b39db92` (main's 21 files) once `index` lines are dropped; the only differences are hunk line offsets in docs/app_map.yml and e2e/journeys.spec.ts. The card's own changes are untouched by the merge.
- `bin/catch-up-check` reports "not clean" only because main changed e2e/journeys.spec.ts (docs/app_map.yml both sides: allowed).
- Main's journeys change (S2F-164) is 4 read-only assertion lines inside the existing admin dashboard journey (the `#catch-share-signups` panel). It adds no test, renames no helper, and deletes no catch, spot or trip, so it needs no answer to a turbo confirm when delete_confirm is on in e2e. No duplicate test names in the merged file.
- No clash with this card's block journeys: main's lines touch only the admin dashboard panel, not comments, blocks or any shared helper.
- CI: `CI gate` on 68152323 was in progress at review time; merge waits for it to finish green.
- Note: S2F-210 (PR 448) also edits e2e/journeys.spec.ts; whichever of the two merges second needs its own catch-up check.

## Review (catch-up eda10b87)
Verdict: approve

Diff identity: same in content (old base 8b39db92, old head 68152323, new main eda10b87, new head 2777203e).
- `bin/catch-up-check` reports "not clean" because main (S2F-210) changed e2e/journeys.spec.ts, and the card's diff of that file differs only in its hunk headers. For every file the card changes, `git diff 8b39db92 68152323` and `git diff eda10b87 2777203e` match line for line once `index` and `@@` lines are dropped, context lines included. The file list is the same (13 files). docs/app_map.yml changed on both sides, which is allowed.
- delete_confirm in e2e: `FeatureFlag.default_value` is 'on' in the test env and nothing in bin/e2e or the workflows sets `FEATURE_DELETE_CONFIRM`, so the dialog is up in e2e. Main's journeys that delete a spot, a trip or a catch already answer it through `answerDeleteConfirm`. This card's new journey lines (a comment submit and a follow click in the social block journey; "trophies: a reported public spot is redacted on its trophy card") click no Delete catch, spot or trip link. The backdoor additions (commands.rb, trophy_catch.rb) destroy nothing. So no confirm goes unanswered.
- Test names: no duplicates across e2e/*.spec.ts. The only repeated literal is the templated `${path} renders`. The card adds no helper that clashes with `answerDeleteConfirm`.
- CI: `CI gate` on 2777203e was in_progress at review time. Merge waits for it to finish green.

## Release
- Status: released
- Merge sha: 43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb (PR 449, merged 2026-12-24T05:54:38Z)
- Release: Heroku v295, live 2026-12-24T05:58:23Z. Previous: v294 (eda10b871b8a082a6b4cf9c063aacbe0caf4e702).
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51522357603
- Sentry watch: healthy, no reasons. Four windows of 8 minutes (5 checks each), all with `--since 2026-12-24T05:58:23Z`: healthy at 06:07:08Z, 06:15:17Z, 06:23:25Z, 06:31:33Z.
- Daily monitor: latest run (2026-12-23T18:11Z) predates the release and was green.
- Flag: none. Nothing rolled back.
