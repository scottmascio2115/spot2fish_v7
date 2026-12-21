---
id: S2F-152
title: Your crew sees the PB chip on your public personal best in the feed, on your profile and on the catch page
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
A personal best is worth more when the crew can react to it: the idea's behaviour 2 is crew comments on a PB. S2F-150 shows the PB chip only on the owner's own pages. This card shows the same chip on a public catch wherever other anglers already see that catch: the Fishing Crew feed, the angler's profile timeline and the catch's own page. It shows only that this public catch is the angler's best of its species, never anything about the catches it beat. Idea I-028, split from S2F-150 by the judge on 2026-12-21 (work/decisions.md, gate 1 round 1).

## Acceptance criteria
Written test-first by the developer: e2e for what a person sees, a request spec for each action, a unit spec for each rule.

1. When a public catch is its angler's PB (S2F-150 rule: ranking winner with at least two measured catches of the species), a viewer with `personal_bests` on sees the "PB" chip (accessible name "Personal best <species>") on its card in the Fishing Crew feed (`All` and `Catches` views), on the angler's profile timeline (`All` and `Catches`) and on its `/catches/:id` page. The owner sees the chip on their own catches on those pages too. A public catch that is not the PB shows no chip.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: crew sees the PB chip on a public catch in the feed and on the profile, without the old record" · integration: spec/requests/feed_spec.rb "shows the PB chip on a crew member's public personal best", "Catches view shows the PB chip", spec/requests/profiles_spec.rb "profile timeline shows the PB chip on the angler's public personal best", spec/requests/catches_spec.rb "GET /catches/:id of another angler's public PB shows the chip"
2. The chip carries nothing else: no date, value, bait or spot of any other catch, and nothing on the page names or links the catch it beat. The chip follows the owner's whole ranking: a public catch beaten by the owner's own private catch of the same species shows no chip to anyone, and the private catch itself stays invisible to others.
   Verify: integration: spec/requests/feed_spec.rb "the PB chip shows nothing about the beaten catch", spec/requests/catches_spec.rb "GET /catches/:id of a public catch beaten by a private one shows no chip and nothing of the private catch"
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
- The ranking for a public catch counts the owner's private and under-review catches too (same rule the owner sees, so the owner and the crew never disagree about which catch is the PB). See the open question.
- `docs/feature_flags.yml` is NOT edited: S2F-150's new `personal_bests` entry already lists `app/controllers/{feed,profiles}_controller.rb` and `catches_controller.rb`. A later edit of an existing entry would be a gate_integrity hard stop.
- `docs/app_map.yml`: one sentence in the `feed` notes ("`@personal_bests` sits next to `@comment_preload`; computed after composition, S2F-152") and in the `catches` notes (PB chip shown to other viewers on public catches).

- Judge (gate 1, answer to the open question): class stays `ui`, and the safe design is the alternative, not the whole ranking. For a viewer who is not the catch's owner, the PB is computed only from the owner's catches that viewer could already see: public and not under review (`Reportable.not_under_review`: no pending report). Both the ranking winner and the "at least two measured catches" count use that set. Reason: ranking a public catch against private ones lets others learn that a bigger private catch exists, and a chip that disappears from a public catch tells the crew the angler just logged a bigger fish privately, roughly when. That is one member's private data shown to others, which is the registry's definition of `privacy` (Scott only). Ranked on public catches only, the chip adds nothing others cannot already work out from the public cards, which show length and weight, so `ui` is correct and S2F-150 needs no hard stop. Accepted consequence: when the owner's best is private, the crew may see a chip on the best public catch while the owner does not; the owner's own view always uses the full ranking.
- Judge (implementation): `PersonalBests.for_catches(catches, viewer:)`, still one query: add `AND (catches.user_id = :viewer_id OR (catches.public = true AND catches.id NOT IN (<pending Report ids for Catch>)))` to the measured-catches WHERE, keeping the same `PARTITION BY user_id, fish_id` window and `ORDER_SQL`. For the owner's rows the filter is a no-op, so S2F-150's results do not change; update S2F-150's call sites to pass `viewer: current_user`. No second ranking rule.
- Judge (tests): S2F-150's two "no chip yet" guards (spec/requests/catches_spec.rb "GET /catches/:id of another angler's public PB shows no chip yet", spec/requests/feed_spec.rb "a public personal best shows no PB chip in the feed yet") are edited in place into this card's positive examples, not deleted, and the edit is noted in ## Dev. That is the intended hand-off between the two cards, not a deleted test.
## Open questions
- ANSWERED by the judge 2026-12-21 (see the Judge: lines under Design decisions): `ui`, ranking for non-owners on public, not-under-review catches only. Original question: For the judge (gate 1): the chip on a public catch, seen by others, is computed from the owner's whole ranking, private catches included. Others therefore learn one bit about private data: "this angler has no bigger catch of this species, private or public". No value, date, bait or spot of a private catch is ever shown. Is that within class `ui` (as S2F-150's registry entry says), or does it make `personal_bests` a `privacy`-class flag (Scott only)? Refiner's recommendation: `ui`, keep the whole ranking (the idea and the judge's pick note both accept "reveals only that it's the angler's best of that species"). The alternative, if the judge disagrees, is a fixed answer for this card instead of a class change: for viewers other than the owner, rank only the angler's public, not-under-review catches (the crew can then see a chip the owner does not, when the owner's best is private). If the answer is `privacy`, S2F-150's entry must be written with `class: privacy` and S2F-150 gets `hard_stop: [gate_integrity]`, because a new privacy-class entry is not exempt from the gate.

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

## Log
- 2026-12-21 refiner: created (round 2 of I-028; split from S2F-150 per judge fix 1)
- 2026-12-21 judge: revise (gate 1 round 1): flag class ruled `ui` with non-owner ranking on public, not-under-review catches only (Judge: lines under Design decisions). Fixes: 1) Rewrite criterion 2: to a viewer who is not the owner, the chip ranks only the owner's public, not-under-review measured catches (winner and two-catch count); the owner's own view keeps the full ranking. Verify needs at least: "a public catch beaten only by a private catch shows the chip to others and nothing of the private catch", "a public catch beaten by a catch under review shows the chip to others", "one public measured catch plus a private one shows no chip to others", "the owner sees the chip on their private PB and not on the public catch it beats", "making a bigger catch private does not change what others see". 2) Replace the design bullet "The ranking for a public catch counts the owner's private and under-review catches too" with the Judge: implementation line (`for_catches(catches, viewer:)`, one query), and add spec/services/personal_bests_spec.rb examples for the viewer filter. 3) Add S2F-150's two "no chip yet" guard examples to Notes as edited in place (not deleted). 4) Delete the Open questions section (answered). Everything else is approved as written: 5 criteria, real Verify paths, feed seed/anchor untouched and checked by criterion 5, one batched query, no registry edit, hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
