---
id: S2F-152
title: Your crew sees the PB chip on your public personal best in the feed, on your profile and on the catch page
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
History: round 1 (this one), first review.

Verdict: approve

Reviewed `git diff d3538ca7 9a8666b5` (merge-base with origin/main d3538ca7 = origin/main; head 9a8666b542d4f3a982beaed0bcb650a84939bebc). `CI gate` on the head sha: completed, success.

Findings: none blocking.

What was checked:
- Criteria 1 to 5 each have the named request/unit/e2e examples, and they assert on the result (chip frame ids, accessible name, ROW_NUMBER query count, absence of private values, `(was`, links to other catches). Red commit 9dd21a7c (tests only) comes before 9a8666b5 (code). The two expectation fixes in the code commit (one-query example 9 -> 11, S2F-150's "marks only the PB" example making the other angler's catches public) are corrections that keep or tighten what they check. They do not loosen anything.
- Guard edits: the two S2F-150 guards the judge named are edited in place into positive examples. The third, `spec/requests/personal_bests_qa_spec.rb` "owner's own profile timeline shows no chip and runs no ranking query", contradicts criterion 1 (the owner sees the chip on their own profile). It is rewritten to assert the chip on the PB and exactly one ranking query, so it is stricter, not looser. Accepted, and recorded in ## Dev.
- `PersonalBests.measured_for` (app/services/personal_bests.rb:63): `where(MEASURED_SQL).merge(own.or(shared_publicly.not_under_review))`. The non-owner examples (a private 20 in and a reported 25 in must not win) would fail if the OR were not grouped. The owner example checks the full ranking. Both the winner and the two-catch count use the filtered set, because the window runs over the filtered scope. Still one query; an empty page runs none.
- Feed determinism: `@personal_bests` is computed after `@items` and `@comment_preload` and only reads `@items.grep(Catch)`. `feed_seed`, `:seed`, `:at`, FeedComposer/Sources/Ranker are untouched. Criterion 5's spec compares the ids for seed 4242 and a fixed `at` with the flag on and off.
- `feed_type` -> `helper_method` (app/controllers/feed_controller.rb:70): it is the same memoized `@feed_type`, the only view readers (feed/index.html.erb) are switched over, and `WelcomeBackCard` already called it. No behaviour change. This is the smallest way to stay within the class and method length cops without disabling them. In scope as a supporting change.
- `PersonalBests.for_viewer` is the card's controller line (flag check plus `for_catches(..., viewer: current_user)`) put in one place. With the flag off it is nil, so there is no chip and no query (specs for feed, profile and catch page).
- Auth: `authenticate_user!`/`ensure_eula!` are unchanged. `catches#show` still runs `set_viewable_catch` (viewable_by?, block, under-review redirect) before the PB line. A blocked profile has no items, so no query (spec added).
- Spot privacy: no markup change. The chip shows the species and "PB" only. `display_lat/long` and the owner-only spot line are untouched. No fragment caching on the catch card, feed or profile views, so the chip cannot leak between viewers.
- `docs/app_map.yml`: the catches, feed and profiles notes are updated truthfully. No new files. `docs/feature_flags.yml` is not edited and already covers these controllers.
- Untrusted input: the idea is `Source: market`. No new host, env var, route or surface, and nothing copied from another app.

Optional:
- app/helpers/catches_helper.rb:6-8: the comment still says the card "shows no chip there" (feed, profile). That is no longer true after S2F-152. Reword it to "never looks a PB up itself, so the shared card costs no extra query in the feed or on a profile" next time the file is touched (S2F-151 may be the natural place).
- app/services/personal_bests.rb:6-7: the header's "private, public and under review alike" now holds for the owner's view only. The next paragraph qualifies it, but folding "for the owner's own view" into that sentence would read better.

Review-only principles: 1 ok (the chip carries no coordinates, distance or text from the beaten catch; specs assert it) · 2 n/a (no signed-out surface) · 3 ok (no disabled checks added) · 4 n/a · 5 n/a (no form changes) · 6 ok (PB computed after composition, recency and anchor untouched, seed/at spec) · 7 n/a · 8 n/a · 9 ok (each new example failed at 9dd21a7c or is a stated guard; no stub of PersonalBests, only FeatureFlag for flag-off) · 10 ok (non-owner ranking excludes under-review catches, blocked content is filtered before @items, blocked profile runs no query) · 11 ok (no new markup; the journey runs on desktop and mobile) · 12 ok (commit messages and comments carry no personal details)

## Privacy

privacy-auditor, 2026-12-22, PR 404 head 9a8666b542d4f3a982beaed0bcb650a84939bebc vs merge-base d3538ca7: **No findings (0/0/0).**
- Non-owner ranking (`PersonalBests.measured_for`) limits other anglers' rows to public, not-under-review catches before ranking; winner and two-catch count both use that set, so private/reported catches don't affect the chip.
- Photo moderation files a system Report, covered by the same filter. Admins rank as non-owners.
- Blocks: catch page `hide_from_blocked!`; blocked header-only profile runs no query; blocker -> not found.
- No coordinates, spot fields, routes, JSON or param lookups; no fragment caching of catch cards.
- Not privacy: stale comment app/helpers/catches_helper.rb:6-8.

## QA
History: round 1 (2026-12-22), first QA, head 9a8666b5 -> test-only commit 875bd96a.

Worktree /home/user/wt/S2F-152, test DB spot2fish_test_s2f152_qa, private dev DB spot2fish_dev_s2f152_qa (seeded QA fixtures plus two extra Largemouth Bass catches for QA Angler: public 18 in, private 25 in with notes "QA secret lunker"), server on PORT=3112, flag `FEATURE_PERSONAL_BESTS=on` and then unset.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Chip on a public PB in feed (All, Catches), profile (All, Catches) and catch page; the owner too; no chip on a public catch that is not the PB | pass | Named specs pass in feed_spec, profiles_spec, catches_spec and personal_bests_qa_spec (owner's profile). e2e journey "crew sees the PB chip..." passes on desktop and mobile (`bin/e2e --no-build e2e/journeys.spec.ts -g "personal bests"`). Manual check as QA Friend: the chip is on catch_61 (public 21 in) in /feed, /feed?type=catches, /profiles/21 (All and Catches) and /catches/61, and not on the public 18 in card. Screenshots: /tmp/s2f152_qa/friend-feed-catches-{desktop,mobile}.png, flag-on-friend-profile-{desktop,mobile}.png, friend-catch-61-{desktop,mobile}.png. Added QA: "a stranger (no follow) sees the chip on another angler's public PB page", "the app (Turbo Native) feed shows the chip on a crew PB", "a later feed page (seed and anchor carried) marks a crew PB that sits there". |
| 2 | Non-owners rank only on public, not-under-review catches; the owner keeps the full ranking; nothing of the beaten catch shows | pass | Named unit and request specs pass. Mutants made by hand in `measured_for` (no viewer filter; public-only for everyone, owner included; public without the review filter; not-under-review without the public filter): each is killed by the developer's specs (10/9/3/9 failures). Manual check: the friend sees the chip on public 21 in, and no "QA secret lunker" text and no 25.0 in anywhere. The owner sees the chip on private catch_64 (25 in) in the logbook and on its page, and none on /catches/61. Private /catches/64 sends the friend to /spots with no chip. Added QA: "in the feed, the same public catch carries the chip for the crew but not for an owner whose private catch beats it", "a crew member's reported bigger catch is hidden from the feed and the chip sits on the next public best", "unpublishing the public PB moves the chip for others to the next public best (Judge line)", "unmeasured public catches do not count toward the two-catch minimum for others". |
| 3 | One PB query per feed or profile page (prosopite quiet) | pass | "feed with several anglers' public catches raises no N+1" and "profile timeline with many catches raises no N+1" assert exactly one ROW_NUMBER query. The unit one-query example passes, as do the empty-page example (0 queries) and the blocked profile example (no query). |
| 4 | Flag off: no chip on the feed, the profile or another angler's catch page, and no PB query | pass | The three flag-off specs pass and assert no ROW_NUMBER/NULLS LAST query. Manual check with the server restarted without the flag: no chip on any of the five pages at either viewport. Screenshots: /tmp/s2f152_qa/flag-off-friend-profile-{desktop,mobile}.png. |
| 5 | Same seed and `at` give the same items in the same order with the flag on and off | pass | "personal_bests does not change the composed page for a seed and anchor" passes. It compares the ordered id lists with `eq` and checks that catches, posts and spots are all present. The diff leaves `feed_seed`, `:seed`, `:at` and the composer, sources and ranker untouched; `@personal_bests` is computed after `@items`. |

Unhappy paths: signed out on /catches/:id of a public PB redirects to sign-in with no chip (QA spec). A viewer the owner blocked gets "Record not found" with no chip (QA spec). Another angler's private catch is not found (manual). Mobile width checked manually (390 px) and by the e2e journey. `:app` variant checked by the QA spec. `ensure_eula!` and `authenticate_user!` are unchanged.

Tests added (test-only commit 875bd96a, pushed): 9 examples in `spec/requests/personal_bests_qa_spec.rb` under "S2F-152: the chip for the crew". Proven to fail with the app files reverted to d3538ca7: 6 of 9 (stranger catch page, owner vs crew in feed, reported catch in feed, unpublish, app variant, paging). The other 3 are guards that already held before the change (signed out, blocked, unmeasured). The "no viewer filter" mutant fails 3 of them, and the "no review filter" mutant fails 1.

Time: the card's specs (255 examples) and the QA file (21 examples) pass with no clock set and with SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. Every dated record is created inside `travel_to`.

Gates: `Tests accompany code` and `CI gate` were green on 9a8666b5. `bin/changed-lines-coverage --only ruby` covers 13/13 lines and 6/6 arms. No file in `config/mutation.yml` is touched. No JS change.

Finding outside this card (not blocking): S2F-150's journey "personal bests: a bigger crappie says new personal best, its card gets the PB chip and the old one loses it" (e2e/journeys.spec.ts:1979, already on main, not changed here) is flaky on desktop. It failed 2 of 8 local runs at `await expect(card(length)).toHaveCount(1)` (line 2001, called from 2006): it expected 1 matching card and found 0. Another QA's e2e was running at the same time, so the cause may be load. Worth a `bin/flake-detect` run.

Ran: `bin/verify --fast` (passed). `bin/spec-for --no-system` (2779 examples, 0 failures, 63 pending: Azurite is not reachable here). Plain `bin/spec-for` had only browser failures (142 system examples), all from the environment: "ChromeDriver only supports Chrome version 147", and the driver download is blocked by the proxy. CI gate on the new head is the full proof.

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
History: round 1 (2026-12-22), first scoring, head 875bd96a: auto_merge/medium.

Verdict: auto_merge

- Head scored: `875bd96a86c66c508b61c6c8503161f7fb900421` (PR 404), against origin/main `e59ede23` (merge base `d3538ca7`). The verdict is for this exact head.
- Tier: medium, 30 structural points: feed +10 (`app/controllers/feed_controller.rb`, `app/views/feed/index.html.erb`), size +20 (13 files, 641 lines).
- Changed-line coverage: 100% (13/13 lines, 6/6 branch arms); medium tier needs 90%. `bin/risk-score` exit 0.
- Hard stops: none.
- Gaps: none.
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 5746 examples, 0 failures, 63 pending. System specs were not run here (cloud session, Chrome cannot start); they rely on `CI gate`.
- CI: `CI gate` completed, success on 875bd96a. No failed check (22 success, 5 skipped), including RSpec (system) and Playwright e2e.
- Sanity check of the script: no raise. Read the app diff: the new chip on other anglers' views ranks a non-owner on public, not-under-review catches only (`app/services/personal_bests.rb`, `measured_for`); no coordinates, spot fields or new routes; `@personal_bests` is computed after feed composition. Behind `personal_bests`.
- For the merge step (not a test gap): main has moved by one commit (S2F-137, #391) and `git merge-tree` reports a content conflict in `docs/app_map.yml` (`spec/requests/feed_spec.rb` auto-merges). The catch-up merge makes a new head, which needs its own `CI gate` and the catch-up check (`docs/agent_workflow.md` step 7). S2F-151 also edits `app/services/personal_bests.rb`.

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
