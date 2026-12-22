---
id: S2F-152
title: Your crew sees the PB chip on your public personal best in the feed, on your profile and on the catch page
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-028             # the work/ideas.md entry this came from
branch: card/S2F-152-personal-best-chip-for-crew
depends_on: [S2F-150]   # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: personal_bests    # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-150, S2F-151]   # S2F-150: catches_controller.rb#show, catches_helper.rb, _catch.html.erb; S2F-151: personal_bests.rb, spec/requests/catches_spec.rb; hot files feed_controller.rb and profiles_controller.rb (serialize with any feed/profile card in flight); I-021 (catch_share_link, no card id yet) edits _catch.html.erb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [feed, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 1, refine: 1 }
risk: auto_merge/medium # last bin/risk-score verdict/tier, set by the risk scorer
pr: 404
---

## Why
A personal best is worth more when the crew can react to it: the idea's behaviour 2 is crew comments on a PB. S2F-150 shows the PB chip only on the owner's own pages. This card shows the same chip on a public catch wherever other anglers already see that catch: the Fishing Crew feed, the angler's profile timeline and the catch's own page. It shows only that this public catch is the angler's best of its species, never anything about the catches it beat. Idea I-028, split from S2F-150 by the judge on 2026-12-21 (work/decisions.md, gate 1 round 1).

## Acceptance criteria
Written test-first by the developer: e2e for what a person sees, a request spec for each action, a unit spec for each rule.

1. When a public catch is its angler's PB (S2F-150 rule: ranking winner with at least two measured catches of the species), a viewer with `personal_bests` on sees the "PB" chip (accessible name "Personal best <species>") on its card in the Fishing Crew feed (`All` and `Catches` views), on the angler's profile timeline (`All` and `Catches`) and on its `/catches/:id` page. The owner sees the chip on their own catches on those pages too. A public catch that is not the PB shows no chip.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: crew sees the PB chip on a public catch in the feed and on the profile, without the old record" · integration: spec/requests/feed_spec.rb "shows the PB chip on a crew member's public personal best", "Catches view shows the PB chip", spec/requests/profiles_spec.rb "profile timeline shows the PB chip on the angler's public personal best", spec/requests/catches_spec.rb "GET /catches/:id of another angler's public PB shows the chip"
2. To a viewer who is not the catch's owner, the chip ranks only the owner's public, not-under-review measured catches: both the ranking winner and the "at least two measured catches" count use that set, so the chip reveals nothing beyond what the public cards already show. The owner's own view keeps the full ranking (private and under-review catches included). The chip carries nothing else: no date, value, bait or spot of any other catch, and nothing on the page names or links the catch it beat. Concretely: a public catch beaten only by a private catch shows the chip to others and nothing of the private catch; a public catch beaten by a catch under review shows the chip to others; one public measured catch plus a private one of the same species shows no chip to others; the owner sees the chip on their private PB and not on the public catch it beats; making a bigger catch private does not change what others see.
   Verify: integration: spec/requests/feed_spec.rb "the PB chip shows nothing about the beaten catch", spec/requests/catches_spec.rb "a public catch beaten only by a private catch shows the chip to others and nothing of the private catch", "a public catch beaten by a catch under review shows the chip to others", "one public measured catch plus a private one shows no chip to others", "the owner sees the chip on their private PB and not on the public catch it beats", "making a bigger catch private does not change what others see" · unit: spec/services/personal_bests_spec.rb ".for_catches with a non-owner viewer ranks only public, not-under-review catches", ".for_catches with a non-owner viewer counts only public, not-under-review catches toward the two-catch minimum", ".for_catches with the owner as viewer keeps the full ranking (S2F-150 results unchanged)", ".for_catches(catches, viewer:) answers for several anglers in one query"
3. The feed and the profile timeline work out PB status for their whole page in one query (all anglers and species on the page together), so prosopite stays quiet.
   Verify: integration: spec/requests/feed_spec.rb "feed with several anglers' public catches raises no N+1", spec/requests/profiles_spec.rb "profile timeline with many catches raises no N+1" · unit: spec/services/personal_bests_spec.rb ".for_catches answers pb? for several anglers in one query" (extends S2F-150's example with a second angler's catches)
4. With `personal_bests` off for the viewer, no chip renders on the feed, the profile timeline or another angler's catch page, and no PB query runs.
   Verify: integration: spec/requests/feed_spec.rb "with personal_bests off: no PB chip in the feed", spec/requests/profiles_spec.rb "with personal_bests off: no PB chip on the profile timeline", spec/requests/catches_spec.rb "with personal_bests off: no PB chip on another angler's catch page"
5. Feed composition is unchanged: for the same `seed` and `at`, the feed returns the same items in the same order with `personal_bests` on and off.
   Verify: integration: spec/requests/feed_spec.rb "personal_bests does not change the composed page for a seed and anchor"

## Design decisions
- Reuse S2F-150 as is: `PersonalBests.for_catches`, `CatchesHelper#personal_best_chip?` (reads `@personal_bests` only, never looks up on its own), and the chip markup in `catches/_catch.html.erb`. No new ranking, no change to the partial's markup, no new route.
- `FeedController#index` and `ProfilesController#show` set `@personal_bests = PersonalBests.for_catches(@items.grep(Catch))` on the line after `@comment_preload`, only when `FeatureFlag.enabled?(:personal_bests, current_user)` (the viewer). It is computed after composition from the items already chosen, so it can never change what the feed shows or its order. Do not touch `feed_seed`, `:seed`, `:at`, `FeedComposer`, `FeedSources` or `FeedRanker`.
- Profile of a blocked angler: header-only already (no items), so nothing to batch; use the same line (an empty list must not query).
- `CatchesController#show` drops S2F-150's owner-only condition: it sets `@personal_bests` for any viewer the catch is already viewable to (`set_viewable_catch` has run), with the flag on for the viewer.
- Discover is not touched: `DiscoverController#discover_items` renders only official posts and public spots, never a catch. Trophies render `trophies/_trophy`, not the catch card, and get no chip.
- Viewer filter (per the Judge: implementation line below): `PersonalBests.for_catches(catches, viewer:)`, still one query; for a non-owner the measured-catches set is the owner's public, not-under-review catches (`Reportable.not_under_review`), for the owner's own rows the filter is a no-op. The feed, profile and catch-page call sites pass `viewer: current_user`, and S2F-150's call sites are updated to pass it too. The unit examples for the filter are in criterion 2's Verify.
- `docs/feature_flags.yml` is NOT edited: S2F-150's new `personal_bests` entry already lists `app/controllers/{feed,profiles}_controller.rb` and `catches_controller.rb`. A later edit of an existing entry would be a gate_integrity hard stop.
- `docs/app_map.yml`: one sentence in the `feed` notes ("`@personal_bests` sits next to `@comment_preload`; computed after composition, S2F-152") and in the `catches` notes (PB chip shown to other viewers on public catches).

- Judge (gate 1, answer to the open question): class stays `ui`, and the safe design is the alternative, not the whole ranking. For a viewer who is not the catch's owner, the PB is computed only from the owner's catches that viewer could already see: public and not under review (`Reportable.not_under_review`: no pending report). Both the ranking winner and the "at least two measured catches" count use that set. Reason: ranking a public catch against private ones lets others learn that a bigger private catch exists, and a chip that disappears from a public catch tells the crew the angler just logged a bigger fish privately, roughly when. That is one member's private data shown to others, which is the registry's definition of `privacy` (Scott only). Ranked on public catches only, the chip adds nothing others cannot already work out from the public cards, which show length and weight, so `ui` is correct and S2F-150 needs no hard stop. Accepted consequence: when the owner's best is private, the crew may see a chip on the best public catch while the owner does not; the owner's own view always uses the full ranking.
- Judge (implementation): `PersonalBests.for_catches(catches, viewer:)`, still one query: add `AND (catches.user_id = :viewer_id OR (catches.public = true AND catches.id NOT IN (<pending Report ids for Catch>)))` to the measured-catches WHERE, keeping the same `PARTITION BY user_id, fish_id` window and `ORDER_SQL`. For the owner's rows the filter is a no-op, so S2F-150's results do not change; update S2F-150's call sites to pass `viewer: current_user`. No second ranking rule.
- Judge (gate 1 round 2, names): every `for_catches` call in this card means `PersonalBests.for_catches(catches, viewer:)`. Criterion 3's unit example is ".for_catches(catches, viewer:) answers pb? for several anglers in one query", and it is the same example as criterion 2's last unit name (write it once). The controller line in the second design bullet is `@personal_bests = PersonalBests.for_catches(@items.grep(Catch), viewer: current_user)`.
- Judge (gate 1 round 2, test meaning): "making a bigger catch private does not change what others see" means that logging a new, bigger catch as private, or editing an existing private catch to be bigger, leaves the chip where it was for non-owners. It does not cover unpublishing a public catch: when a public PB is made private, the chip for others moves to the next-best public catch. That is fine, because the card itself has already left the public view.
- Judge (tests): S2F-150's two "no chip yet" guards (spec/requests/catches_spec.rb "GET /catches/:id of another angler's public PB shows no chip yet", spec/requests/feed_spec.rb "a public personal best shows no PB chip in the feed yet") are edited in place into this card's positive examples, not deleted, and the edit is noted in ## Dev. That is the intended hand-off between the two cards, not a deleted test.

## Out of scope
- Discover (shows no catches).
- Any notice, push or email to the crew about a PB (a new notification type with an opt-out: later idea).
- Trophy cards, the Trophy Case, `TrophyAwarder`.
- The owner-only species list (S2F-151) and the admin metric (S2F-153).
- Any change to which catches appear in the feed, their order, or the seed/anchor handling.
- iOS native code: the chip reaches the app through the existing web views.

## Notes for the developer
- Files: `app/controllers/feed_controller.rb`, `app/controllers/profiles_controller.rb`, `app/controllers/catches_controller.rb` (`show` condition only), `docs/app_map.yml`; specs `spec/requests/feed_spec.rb`, `spec/requests/profiles_spec.rb`, `spec/requests/catches_spec.rb`, `spec/services/personal_bests_spec.rb`, `e2e/journeys.spec.ts`.
- e2e: a journey in `e2e/journeys.spec.ts` (CI only), with `seedAnglers` giving a `crew` angler who follows `me`: `me` logs a 13 in and then a public 15 in crappie through the form, `crew` opens the feed's `Catches` view and `me`'s profile and sees the chip on the 15 in catch and no trace of the 13 in one. Not `e2e/pages.spec.ts`: that file also runs against production after each deploy as the smoke account, with `personal_bests` off.
- Spot privacy: the chip is the only new element on another angler's view; `display_lat/long`, the spot name rule on `_catch.html.erb` (spot shown to the owner only) and `viewable_by?` stay as they are. Run /privacy-audit on the diff.
- Feed determinism: the `@personal_bests` line goes after the items are chosen; the request spec in criterion 5 compares the item ids for one `seed`/`at` with the flag stubbed on and off.
- N+1: `@items` mixes posts, recasts, spots, catches and trophies; pass only the `Catch` items. An empty list must return without a query.
- `ensure_eula!` and `authenticate_user!` apply unchanged; blocked anglers' content is already filtered before `@items` is built.
- S2F-150's two "no chip yet" guard examples (spec/requests/catches_spec.rb "GET /catches/:id of another angler's public PB shows no chip yet", spec/requests/feed_spec.rb "a public personal best shows no PB chip in the feed yet") are edited in place into this card's positive examples (criterion 1), not deleted; record the edit in ## Dev. This is the intended hand-off between the two cards, not a deleted test.

## Log
- 2026-12-21 refiner: created (round 2 of I-028; split from S2F-150 per judge fix 1)
- 2026-12-21 judge: revise (gate 1 round 1): flag class ruled `ui` with non-owner ranking on public, not-under-review catches only (Judge: lines under Design decisions). Fixes: 1) Rewrite criterion 2: to a viewer who is not the owner, the chip ranks only the owner's public, not-under-review measured catches (winner and two-catch count); the owner's own view keeps the full ranking. Verify needs at least: "a public catch beaten only by a private catch shows the chip to others and nothing of the private catch", "a public catch beaten by a catch under review shows the chip to others", "one public measured catch plus a private one shows no chip to others", "the owner sees the chip on their private PB and not on the public catch it beats", "making a bigger catch private does not change what others see". 2) Replace the design bullet "The ranking for a public catch counts the owner's private and under-review catches too" with the Judge: implementation line (`for_catches(catches, viewer:)`, one query), and add spec/services/personal_bests_spec.rb examples for the viewer filter. 3) Add S2F-150's two "no chip yet" guard examples to Notes as edited in place (not deleted). 4) Delete the Open questions section (answered). Everything else is approved as written: 5 criteria, real Verify paths, feed seed/anchor untouched and checked by criterion 5, one batched query, no registry edit, hard_stop [].
- 2026-12-21 judge: approve (gate 1 round 2): round-1 fixes 1 to 4 landed (criterion 2 rewritten with all five required examples; viewer-filter design line and personal_bests_spec unit examples; S2F-150's guard examples edited in place, per Notes; Open questions removed). The one remaining gap, `.for_catches` named without `viewer:` in criterion 3 and in the controller design line, is fixed by a Judge: line instead of a third round. A second Judge: line pins down the "making a bigger catch private" example. 5 criteria, flag personal_bests (ui), hard_stop []. Invariants are in Notes (spot privacy, feed seed/anchor, N+1, ensure_eula!). Starts only after S2F-150 merges, because that card creates app/services/personal_bests.rb.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/404 (branch `card/S2F-152-personal-best-chip-for-crew`, head 9a8666b5; red commit 9dd21a7c, code 9a8666b5)
- Quick checks passed 2026-12-22: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check`, `bin/changed-lines-coverage --only ruby` (13/13 lines, 6/6 arms). No `app/javascript/` change, no mutation subject touched. Touched specs pass with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day (278 examples each).
- CI gate on head 9a8666b5: green (2026-12-22; every check succeeded or was skipped as not applicable).
- Red first (before any app code, at 9dd21a7c):
  - `bin/rspec spec/services/personal_bests_spec.rb spec/helpers/catches_helper_spec.rb` -> 11 failures, each `ArgumentError: wrong number of arguments (given 2, expected 1)` (no `viewer:` on `for_catches`): the 5 new viewer-filter examples, the one-query example, and the S2F-150 calls given `viewer:`.
  - `bin/rspec spec/requests/feed_spec.rb -e 'personal bests'` -> 5 of 6 failed, e.g. "shows the PB chip on a crew member's public personal best": `expected collection contained: ["catch_13", "catch_15"]` got `[]`; "Catches view shows the PB chip": expected `["catch_10"]` got `[]`; "the PB chip shows nothing about the beaten catch": expected `["catch_4"]` got `[]`; N+1 example: expected 9 got 0; seed/anchor example: `expected [].present? to be truthy`. (Flag-off example passed: it guards the old behaviour.)
  - `bin/rspec spec/requests/catches_spec.rb spec/requests/profiles_spec.rb spec/requests/personal_bests_qa_spec.rb` -> 7 failures: profile "shows the PB chip" expected `["catch_36"]` got `[]`; profile N+1 expected 5 got 0; QA owner profile expected `["catch_30"]` got `[]`; catch page "another angler's public PB shows the chip" expected `["catch_122"]` got `[]`; "beaten only by a private catch", "beaten by a catch under review", "making a bigger catch private" each expected the shown catch's frame, got `[]`. ("one public measured catch plus a private one shows no chip to others" and "the owner sees the chip on their private PB..." passed before the code: both are guards that turn red if the viewer filter is dropped or applied to the owner.)
  - `bin/e2e e2e/journeys.spec.ts -g "crew sees the PB chip"` -> both viewports: `expect(locator).toBeVisible() failed ... element(s) not found` at `chip(card(crew, '15'))` (the 15.0 in card was on the page, without the chip).
- bin/e2e: `bin/e2e --no-build e2e/journeys.spec.ts -g "personal bests"` -> 4 passed (the new journey and S2F-150's, desktop and mobile).
- Spec fixes after the red commit (mine, in 9a8666b5): the one-query example now expects 11 PBs (the viewer's own crappie PB is their private 30 in, the other anglers' their public 12 in; I had miscounted 9); "queries nothing for an empty page" binds the lazy `user` outside the query counter; S2F-150's "marks only the PB of each angler and species" makes the other angler's two catches public so it still checks the same thing with `viewer: user`.
- Edited in place, not deleted (per the Judge: tests line): `spec/requests/catches_spec.rb` "GET /catches/:id of another angler's public PB shows no chip yet" -> "... shows the chip"; `spec/requests/feed_spec.rb` "a public personal best shows no PB chip in the feed yet" -> "shows the PB chip on a crew member's public personal best". Also a third S2F-150 guard not named in the card, which contradicts criterion 1 (the owner sees the chip on their own profile): `spec/requests/personal_bests_qa_spec.rb` "the owner's own profile timeline shows no chip and runs no ranking query" -> "the owner's own profile timeline shows the chip on their public PB in one ranking query".
- Files: `app/services/personal_bests.rb` (`for_catches(catches, viewer:)`, private `measured_for(viewer)`, new `for_viewer(viewer, catches)` = flag check + for_catches; `for_owner` passes `viewer:`), `app/controllers/feed_controller.rb`, `app/controllers/profiles_controller.rb`, `app/controllers/catches_controller.rb` (show only), `app/views/feed/index.html.erb` (`@feed_type` -> `feed_type`), `docs/app_map.yml` (feed, catches, profiles notes); specs `spec/services/personal_bests_spec.rb`, `spec/helpers/catches_helper_spec.rb`, `spec/requests/{feed,profiles,catches,personal_bests_qa}_spec.rb`, `e2e/journeys.spec.ts`. `docs/feature_flags.yml` not edited.
- For the reviewer:
  - `feed_type` is now a `helper_method` and the view reads it instead of `@feed_type`; the explicit `@feed_type = feed_type` line in `index` is gone (the method already memoized `@feed_type`). Reason: `FeedController` was at 99/100 class lines and `index` at 10/10, and adding the `@personal_bests` line had to fit without disabling a cop. `WelcomeBackCard` already called `feed_type`. No change to `feed_seed`, `:seed`, `:at` or any composer/source/ranker.
  - `for_viewer` is a small addition beyond the card's literal controller line (`PersonalBests.for_catches(@items.grep(Catch), viewer: current_user)` guarded by the flag): the same thing in one call, so each call site stays one line under 120 columns. S2F-151 also edits `personal_bests.rb`; my change there is the `for_catches` signature, `measured_for`, `for_viewer` and comments.
  - `viewer:` is a required keyword, so any new caller (e.g. S2F-151) must state who is looking; a nil viewer ranks like a non-owner.
  - Admin viewing another angler's under-review catch page: it is a non-owner view, so that catch is ranked out and shows no chip there. Acceptable (admin moderation view), noted only.
  - Privacy: I could not run the `/privacy-audit` agent from this session; manual read of the diff: the chip is the only new element, its markup is unchanged (species name + "PB"), `display_lat/long`, the owner-only spot line in `_catch.html.erb` and `viewable_by?` are untouched, and request specs assert no private notes, weight, length or "(was" text reaches another viewer.

## Review
History: round 1 (head 9a8666b5, diff d3538ca7..9a8666b5): approve, 0 findings, 2 optional. Round 2 (this one): re-review after the not-clean catch-up merge 7d54ac2c onto main 4623cd2a.

Verdict: approve

Shas: old base d3538ca7, old head 875bd96a, new main 4623cd2a (= merge-base of the new head with origin/main), new head 7d54ac2c2633664a582edc46fdcc5ee0ab3bfa44. `bin/catch-up-check` exits 1 (conflicts, and context moved in catches_controller.rb, journeys.spec.ts, catches_spec.rb, personal_bests_qa_spec.rb), so this was a full re-read rather than a `Diff identity: same`.

Findings: none blocking.

What was checked:
- The card's change is unchanged in content. `git diff 4623cd2a 7d54ac2c` and `git diff d3538ca7 875bd96a` touch the same 13 files with the same stat (590+/51-). Their added and removed lines match file by file, including the four files the check flagged and docs/app_map.yml. The one exception is spec/requests/profiles_spec.rb, where a blank line moved (same content). The differences the check reported are context only: main's lines around the card's lines.
- Both sides' intent is kept after the merge:
  - app/services/personal_bests.rb: S2F-151's `species_summary_for` and `species_summary` call `winners` on the owner's own scope. They do not go through `for_catches`, so the required `viewer:` keyword does not affect them and the owner-only list ranks all their catches. Nothing in app/lib/spec calls `for_catches` without `viewer:`. `for_owner` still passes `viewer:`.
  - app/controllers/catches_controller.rb: index keeps S2F-151's `@species_summary` (skipped on frame requests) next to `for_owner`. show is this card's `for_viewer` after `set_viewable_catch`.
  - app/controllers/feed_controller.rb: S2F-137's HiddenAuthors filtering is in FeedSources, before `@items`. `@personal_bests` reads only `@items.grep(Catch)`, so blocked and smoke-test authors never reach the ranking input, and seed/anchor stay untouched. No `@feed_type` reader is left in app views. WelcomeBackCard's spec sets `@feed_type = feed_type` itself.
  - docs/app_map.yml: the feed notes keep main's HiddenAuthors sentence, followed by this card's `@personal_bests` sentence. The catches and profiles notes are the same as in round 1 and still accurate.
  - e2e/journeys.spec.ts: the S2F-151 journey ("Your species lists each species...") closes properly before the S2F-152 journey. Both are present.
- CI gate on 7d54ac2c: completed, success (22 check runs succeeded, 1 skipped as not applicable).
- Test order is unchanged: red 9dd21a7c, then code 9a8666b5, then QA 875bd96a, then the merge.

Optional (carried from round 1, still open): app/helpers/catches_helper.rb:6-8 comment ("shows no chip there") is stale; app/services/personal_bests.rb:6-7 "private, public and under review alike" holds only for the owner's view.

Review-only principles: 1 ok · 2 n/a · 3 ok · 4 n/a · 5 n/a · 6 ok (PB after composition; S2F-137 filtering upstream of @items) · 7 n/a · 8 n/a · 9 ok · 10 ok (HiddenAuthors and blocks filter before ranking input; non-owner ranking excludes under-review) · 11 ok · 12 ok (merge commit message carries no personal details)

## Privacy

privacy-auditor, 2026-12-22, PR 404 head 9a8666b542d4f3a982beaed0bcb650a84939bebc vs merge-base d3538ca7: **No findings (0/0/0).**
- Non-owner ranking (`PersonalBests.measured_for`) limits other anglers' rows to public, not-under-review catches before ranking; winner and two-catch count both use that set, so private/reported catches don't affect the chip.
- Photo moderation files a system Report, covered by the same filter. Admins rank as non-owners.
- Blocks: catch page `hide_from_blocked!`; blocked header-only profile runs no query; blocker -> not found.
- No coordinates, spot fields, routes, JSON or param lookups; no fragment caching of catch cards.
- Not privacy: stale comment app/helpers/catches_helper.rb:6-8.

## QA
History: round 1 (2026-12-22) head 9a8666b5 -> test-only 875bd96a, pass; round 2 (2026-12-22, this one) after the catch-up merge with S2F-151 + S2F-137, head 7d54ac2c -> test-only b02a5344.

Worktree /home/user/wt/S2F-152, test DB spot2fish_test_s2f152_qa2, e2e on PORT=3112 (Puma in test, real browser, desktop + mobile).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Chip on a public PB in feed (All, Catches), profile (All, Catches), catch page; owner too; none on a non-PB public catch | pass | Named specs in feed_spec, profiles_spec, catches_spec pass. `bin/e2e e2e/journeys.spec.ts -g "personal bests\|..."`: "crew sees the PB chip on a public catch in the feed and on the profile, without the old record" passes desktop + mobile, beside S2F-150's and S2F-151's journeys (all 6 green). Round 1 manual/screenshots still stand (app code unchanged by the merge apart from S2F-151's lines). |
| 2 | Non-owners rank on public, not-under-review catches only; owner keeps full ranking; nothing of the beaten catch | pass | Named unit/request specs pass (two Verify names are split string literals: catches_spec.rb:1205, personal_bests_spec.rb:218). Round-1 QA examples still pass. |
| 3 | One PB query per feed/profile page | pass | "feed with several anglers' public catches raises no N+1", "profile timeline with many catches raises no N+1", unit one-query example pass (prosopite quiet; S2F-137's FeedSources/HiddenAuthors specs green in spec-for). |
| 4 | Flag off: no chip, no PB query | pass | Three flag-off specs pass. |
| 5 | Same seed/`at` -> same items, flag on/off | pass | "personal_bests does not change the composed page for a seed and anchor" passes on the merged FeedSources pools; diff still leaves seed/anchor/composer untouched. |

S2F-151 coexistence (new, test-only commit b02a5344, `spec/requests/personal_bests_qa_spec.rb` "with the owner's Your species list (S2F-151)", 4 examples): owner with public 10 in, public 15 in, private 22 in crappie: the owner's "Your species" best link and logbook chip both point at the private 22 in; the crew sees the chip on the public 15 in on /feed, /feed?type=catches, /profiles/:id (All, Catches) and /catches/:id, never a species list, the private catch id, its length or notes; the crew's own logbook lists only their own species; the crew opening the owner's species link to the private best is redirected with no chip. Proven against origin/main app files: the crew example fails (no chip); the other 3 are guards that held before. `species_summary` calls `winners` directly and stays owner-only (rendered only in catches/index for current_user).

Feed journeys also green desktop + mobile: logbook private/public reaches feed, logbook delete leaves crew feed, social (follow/report/block), recast (16 passed).

Time: card specs (307 examples) pass with SPEC_CLOCK utc-midnight, month-end, year-end, leap-day; the new examples run inside the file's `travel_to`.

Gates: no `config/mutation.yml` subject, no JS change. Ran `bin/verify --fast` (passed) and `bin/spec-for --no-system` (2837 examples, 0 failures, 63 pending: Azurite). System specs not run here (Chrome mismatch, see round 1); `CI gate` on b02a5344 is the full proof. Test-only commit pushed: re-score risk on the new head.

Verdict: pass

## Visual
History: round 1 (2026-12-22), first visual review, branch head 875bd96a vs origin/main e59ede23.

Setup: own worktree /home/user/wt/S2F-152-visual (removed), scratch DB spot2fish_visual_s2f-152 (dropped), port 3131 for both runs, `FEATURE_PERSONAL_BESTS=on` on both sides, dev login = Ruby (user 1, follows Captain Joe, user 12). Seeded data plus three Black Crappie catches for Captain Joe dated before the fixed feed anchor: public 13.0 in (catch 63), public 15.0 in (catch 64), private 17.0 in (catch 65). Baseline captured on main with `--update-snapshots`, then the branch compared twice with identical results.

Pages (desktop Chrome + Pixel 7): default list (/, /discover, /feed?seed=1&at=..., /spots, /catches, /trophies, /trips, /profiles, /me/edit, /admin) plus /feed?type=catches&seed=1&at=1767225600, /profiles/12, /profiles/12?type=catches, /catches/64, /catches/63. 30 shots per run: 22 equal, 8 differ (the same 8 in both runs).

Differences:
- intended (criterion 1, "sees the PB chip ... in the Fishing Crew feed (All and Catches views), on the angler's profile timeline (All and Catches) and on its /catches/:id page"): the "PB" chip (trophy icon, tonal outline, accessible name "Personal best Black Crappie") appears next to the title of Captain Joe's public 15.0 in crappie on /feed (All), /feed?type=catches, /profiles/12 and /profiles/12?type=catches, desktop and mobile. The card gets about 6 px taller and the cards below move down by that much, which is the rest of the diff. /catches/64 shows the chip as well (the change is under the 1% threshold, so the comparison passed; checked in separate shots). No chip on the 13.0 in card or on /catches/63. Nothing from the private 17.0 in catch appears on any page. Chip markup and styling are the same as S2F-150's owner view. No overlap, clipping or horizontal scroll at 412 px (scrollWidth checked on every card page).
- noise: /profiles/12 desktop y 713-724 and mobile y 1007-1012, the relative time on Captain Joe's post ("1 minute ago" vs "4 minutes ago"). It is rendered outside a `<time>` element, so the visual mask does not cover it. The value depends on when the shot is taken, and the diff is unrelated to this card.
- pre-existing, not this card (same on main): the onboarding "Welcome aboard!" tour overlay greys the first viewport of /feed for the dev-login user, and its dialog is masked. On mobile /feed (All) the mask covers the top of the 15.0 in card, so the chip there is confirmed by its accessible name and not by the image. The "Mark Spot" FAB is fixed, so in full-page shots it sits over cards.

Shots: /mnt/project-files/feature-loop-2026-12-21/S2F-152/ (feed-type-catches-seed-1-at-1767225600-{expected,actual,diff}-desktop.png, profiles-12-diff-desktop.png, profiles-12-type-catches-actual-mobile.png, catch-64-pb-{desktop,mobile}.png, catch-63-not-pb-{desktop,mobile}.png, feed-{all,catches}-{desktop,mobile}[-viewport].png, profile-catches-{desktop,mobile}[-viewport].png, noise-profile-relative-time-expected-desktop.png).

Verdict: pass

## Risk
History: round 1 (2026-12-22) head 875bd96a: auto_merge/medium; round 2 (2026-12-22, this one, after the catch-up merge + QA test-only commit) head b02a5344: auto_merge/medium.

Verdict: auto_merge

- Head scored: `b02a53445241062919520667087084796095c3e8` (PR 404), against origin/main `f5ff5f3b` (merge base `4623cd2a`). The verdict is for this exact head.
- Tier: medium, 30 structural points: feed +10 (`app/controllers/feed_controller.rb`, `app/views/feed/index.html.erb`), size +20 (13 files, 697 lines).
- Changed-line coverage: 100% (13/13 lines); medium tier needs 90%. `bin/risk-score` exit 0.
- Hard stops: none.
- Gaps: none.
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 5804 examples, 0 failures, 63 pending. System specs were not run here (cloud session, Chrome cannot start); they rely on `CI gate`. (A first attempt was cut off by the scorer's own 590 s timeout; the figures are from the complete re-run.)
- CI: `CI gate` completed, success on b02a5344. No failed check (21 success, 5 skipped), including RSpec (system) and Playwright e2e.
- Sanity check of the script: no raise. Read the app diff against the merge base: non-owners rank on public, not-under-review catches only (`app/services/personal_bests.rb`, `measured_for`); no coordinates, spot fields or new routes; `@personal_bests` is computed after feed composition. Behind `personal_bests`.
- For the merge step (not a test gap): main has moved by one commit (S2F-163, #397, which adds a migration). `git merge-tree` of this head with it is clean. A further catch-up makes a new head, which needs its own `CI gate` and the catch-up check (`docs/agent_workflow.md` step 7).

## Conflicts
History: round 1 (2026-12-22), catch-up onto origin/main 4623cd2a (S2F-137 #391, S2F-151 #403).

Merge (no rebase, no force-push) in /home/user/wt/S2F-152: old base d3538ca7, old head 875bd96a, new main 4623cd2a, new head 7d54ac2c (`Merge origin/main into card/S2F-152-personal-best-chip-for-crew`, pushed).

Conflicted files (both were append-at-the-same-spot; kept both, main's entry first):
- `docs/app_map.yml` (feed `notes`): main (S2F-137) added the HiddenAuthors/FeedSources sentence; this card added the `@personal_bests` sentence. Both kept, main's first.
- `e2e/journeys.spec.ts`: main (S2F-151) added the journey "personal bests: Your species lists each species with its best catch"; this card added "personal bests: crew sees the PB chip on a public catch...". Both journeys kept, main's first; the only hand edit is the closing `});` between them.

Auto-merged, checked by hand: `app/services/personal_bests.rb` (S2F-151's `species_summary_for`/`species_summary` call `winners` directly, not `for_catches`, so the required `viewer:` keyword breaks nothing; no `for_catches` call without `viewer:` anywhere in app or spec), `app/controllers/catches_controller.rb` (S2F-151's `@species_summary` line in `index` beside this card's `show` change), and the catches, feed, profiles, personal_bests_qa and personal_bests specs (both sides' examples present).

Quick check on the merge: `bin/app-map --check` ok; `bin/rspec` personal_bests, catches_helper, catches/profiles/feed/personal_bests_qa request, feed_sources and hidden_authors specs: 333 examples, 0 failures; `bin/e2e e2e/journeys.spec.ts -g "personal bests"`: 6 passed (S2F-150, S2F-151 and S2F-152 journeys, desktop and mobile); `bin/verify --fast` passed; `bin/lint` passed.

Catch-up: not clean (`bin/catch-up-check --old-base d3538ca7 --old-head 875bd96a --new-main 4623cd2a --new-head 7d54ac2c`, exit 1): merging the old head with the new main conflicts; main changed app/controllers/catches_controller.rb, app/services/personal_bests.rb, e2e/journeys.spec.ts, spec/requests/{catches,feed,personal_bests_qa,profiles}_spec.rb and spec/services/personal_bests_spec.rb, which the card's diff touches; the card's diff of app/controllers/catches_controller.rb, e2e/journeys.spec.ts, spec/requests/catches_spec.rb and spec/requests/personal_bests_qa_spec.rb differs after the catch-up (registry docs/app_map.yml changed on both sides: allowed).

Verdict: resolved

privacy-auditor round 2, 2026-12-22, head 7d54ac2c vs main 4623cd2a (after merging S2F-151/S2F-137): **No findings (0/0/0).** Non-owner ranking SQL checked (OR grouped correctly); species list stays owner-only (`CatchesController#index`, current_user); blocked anglers covered (PBs computed after S2F-137's filtered composition; `hide_from_blocked!` before the PB query on show); no coordinates/routes/params.
