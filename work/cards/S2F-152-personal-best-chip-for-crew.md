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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 2, refine: 1 }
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts
History: round 1 (2026-12-22), catch-up onto 4623cd2a (S2F-137 #391, S2F-151 #403), conflicts in docs/app_map.yml + e2e/journeys.spec.ts, resolved, new head 7d54ac2c. Round 2 (2026-12-22), catch-up onto 32868fd3 (S2F-163 #397, S2F-166 #409), below.

Merge (no rebase, no force-push) in /home/user/wt/S2F-152: old base 4623cd2a, old head b02a5344, new main 32868fd3, new head 9c6bc94f (`Merge origin/main into card/S2F-152-personal-best-chip-for-crew`, pushed).

Conflicted files: none. Git auto-merged everything; no hand edits. Overlaps checked: `e2e/journeys.spec.ts` (main S2F-166 added "logbook: unticking share makes a shared catch private"; card's PB journeys unchanged), `spec/requests/catches_spec.rb` (S2F-166 share-untick examples added beside the card's PB examples, both kept), `docs/app_map.yml` (both sides' entries kept). S2F-163's migration `20261221120000_add_signup_source_to_users.rb` comes from main; the card has no migration, so `db/schema.rb` is main's unchanged.

Quick check on the merge (test DB spot2fish_test_s2f152_cu2, db:prepare ran S2F-163's migration): `bin/rspec` personal_bests, catches_helper, catches/feed/profiles/personal_bests_qa/signup_source request and add_signup_source migration specs: 335 examples, 0 failures; `bin/e2e e2e/journeys.spec.ts -g "personal bests|unticking share"`: 8 passed (S2F-150/151/152 PB journeys + S2F-166 journey, desktop and mobile); `bin/verify --fast` passed; `bin/lint` passed (migration guard: no new migrations).

Catch-up: not clean (`bin/catch-up-check --old-base 4623cd2a --old-head b02a5344 --new-main 32868fd3 --new-head 9c6bc94f`, exit 1): main changed e2e/journeys.spec.ts and spec/requests/catches_spec.rb, which the card's diff touches; the card's diff of e2e/journeys.spec.ts and spec/requests/catches_spec.rb differs after the catch-up (registry docs/app_map.yml changed on both sides: allowed).

Verdict: resolved

privacy-auditor round 2, 2026-12-22, head 7d54ac2c vs main 4623cd2a (after merging S2F-151/S2F-137): **No findings (0/0/0).** Non-owner ranking SQL checked (OR grouped correctly); species list stays owner-only (`CatchesController#index`, current_user); blocked anglers covered (PBs computed after S2F-137's filtered composition; `hide_from_blocked!` before the PB query on show); no coordinates/routes/params.

## Review
History: earlier review rounds approved the card on heads before the catch-ups (see PR 404); this round is the diff-identity check after catch-up round 2.

Diff identity: same. Old base 4623cd2a, old head b02a5344, new main 32868fd3, new head 9c6bc94f. `bin/catch-up-check` exits 1 only because main (S2F-163, S2F-166) also edited e2e/journeys.spec.ts and spec/requests/catches_spec.rb, which the card touches. A manual comparison of the card's added and removed lines in those two files across both ranges finds them identical; the only differences are hunk offsets and context. The full diffs match file for file (same 13 files, 646+/51-), ignoring `index`/`@@` lines. Both sides' tests are intact at the head: every line main added to the two files and every line the card added are present in 9c6bc94f; catches_spec.rb parses (`ruby -c`); there are no duplicate test titles or helper names in journeys.spec.ts. No hand edits went into the merge commit.

CI gate on 9c6bc94f: completed, success (RSpec, system, Playwright e2e, lint, Brakeman, gitleaks, runtime smoke all green).

Verdict: approve

Findings: none.

Review-only principles: (earlier verdict carried forward, card diff unchanged) 1 ok, 2 ok, 3 ok, 4 n/a, 5 n/a, 6 ok, 7 n/a, 8 n/a, 9 ok, 10 ok, 11 ok, 12 ok.

## Risk
Earlier rounds: previous front-matter result auto_merge/medium (no ## Risk text was left in the card to condense).

Verdict: auto_merge

- Head 9c6bc94fa9990b9ddabd08bc55d8b68b195bc87b (PR 404), base origin/main 32868fd3.
- Tier medium, 30 structural points: feed +10 (app/controllers/feed_controller.rb, app/views/feed/index.html.erb), size +20 (13 files, 697 lines). `bin/risk-score` exit 0.
- Changed-line coverage 100% (13/13); tier needs 90%.
- Gaps: none. Hard stops: none.
- CI gate on the head: success (all other checks success; "Already passed on its pull request?" skipped).
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 5841 examples, 0 failures, 63 pending (includes Azurite specs, no Azurite here). System specs were not run here (cloud session); CI's "RSpec (system)" passed. Coverage written to tmp/coverage-risk-S2F-152 in the worktree, own test DB spot2fish_test_s2f152_risk; the shared coverage/ dir was not removed.
- Sanity check: no raise. Non-owner ranking is limited to public, not-under-review catches in `PersonalBests.measured_for`; the feed computes PBs after composition from the page's Catch items only.
- Not a gap (comment only): app/helpers/catches_helper.rb:6-9 still says the card shows no chip in the feed or on profiles, which this card changes.

## QA
History: round 1 and round 2 (2026-12-22, heads 7d54ac2c / b02a5344): pass. Round 3 (2026-12-22, head 9c6bc94f, after the catch-up onto 32868fd3: S2F-163, S2F-166), below.

Worktree /home/user/wt/S2F-152 at 9c6bc94f, test DB spot2fish_test_s2f152_qa3 (db:prepare ran S2F-163's migration). The app diff is unchanged since round 2. No test commits pushed this round.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Crew, and the owner, see the PB chip in the feed (All/Catches), on the profile (All/Catches) and on /catches/:id; a public non-PB shows none | pass | feed_spec "shows the PB chip on a crew member's public personal best", "Catches view shows the PB chip"; profiles_spec "profile timeline shows the PB chip on the angler's public personal best"; catches_spec "GET /catches/:id of another angler's public PB shows the chip"; journey "personal bests: crew sees the PB chip on a public catch in the feed and on the profile, without the old record" passed on desktop and mobile |
| 2 | Non-owners get a ranking over public, not-under-review catches only; the owner gets the full ranking; nothing about the beaten catch leaks | pass | the 5 catches_spec examples and the feed_spec "the PB chip shows nothing about the beaten catch" example exist and pass; personal_bests_spec viewer-filter examples (non-owner ranking, two-catch minimum, owner full ranking) pass; personal_bests_qa_spec:252 "unpublishing the public PB moves the chip for others to the next public best" covers the end state of the S2F-166 untick path (the chip reads the stored `public`) |
| 3 | One PB query per feed or profile page, no N+1 | pass | feed_spec "feed with several anglers' public catches raises no N+1"; profiles_spec "profile timeline with many catches raises no N+1"; personal_bests_spec ".for_catches(catches, viewer:) answers pb? for several anglers in one query" |
| 4 | Flag off: no chip and no PB query | pass | the 3 "with personal_bests off: ..." examples in feed/profiles/catches specs |
| 5 | Same seed and anchor give the same composed page with the flag on and off | pass | feed_spec "personal_bests does not change the composed page for a seed and anchor"; personal_bests_qa_spec "a later feed page (seed and anchor carried) marks a crew PB that sits there" |

Runs: card specs (personal_bests, catches_helper, catches/feed/profiles/personal_bests_qa requests), 315 examples, 0 failures, with the default clock and with SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. `bin/e2e e2e/journeys.spec.ts -g "personal bests|unticking share"`: 8 passed (the 3 PB journeys plus S2F-166's "logbook: unticking share makes a shared catch private", each on desktop and mobile). `bin/verify --fast` passed. `bin/spec-for --no-system`: 2844 examples, 0 failures, 63 pending (Azurite-gated). Not run: the full `bin/verify`. CI on 9c6bc94f: `CI gate` and `Tests accompany code` are green, along with Changed JS lines, both RSpec jobs and Playwright e2e. No changed file is in config/mutation.yml, so there were no mutation subjects. Unhappy paths (signed out, blocked viewer, stranger, the Turbo Native app variant, flag at the admins stage) are covered by personal_bests_qa_spec from earlier rounds, and they pass on this head.

Verdict: pass
