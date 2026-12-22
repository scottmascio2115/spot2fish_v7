---
id: S2F-154
title: A heavier fish of the same length says what improved, and a length-only catch never beats a weighed-only best
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-121             # the work/ideas.md entry this came from
branch: card/S2F-154-pb-mixed-measures-and-tie-notice
depends_on: []          # S2F-150/151/152/153 are all on main
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: personal_bests    # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-155]     # shared files: e2e/journeys.spec.ts, docs/app_map.yml (judge 2026-12-22: S2F-155 is the trip forecast style card, not I-122). Hot files here: personal_bests.rb, personal_bests/change.rb, spot_patterns.rb, spots/_patterns.html.erb, e2e/journeys.spec.ts (personal bests block)
fixes_release: null     # not a rollback: the idea is a flag-rollout review hold (personal_bests admins -> pct:25), no release was rolled back
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
The anglers' reviewer at the `personal_bests` admins stage (2026-12-22) approved admins but would hold pct:25 on two wrong outcomes (idea I-121; screenshots in the project's flag-reviews/personal_bests/admins-2026-12-22/):

1. Same length, heavier fish: a 22 in / 7 lb largemouth logged after a 22 in / 6 lb one wins (the ranking breaks length ties by weight), but the notice reads "New personal best Largemouth Bass: 22 in (was 22 in, December 2026)." It hides the weight that improved and reads as a contradiction.
2. Any length outranks a weight-only catch: `ORDER_SQL` puts `length DESC NULLS LAST` first, so a 9 in smallmouth logged after a 5 lb (weight only) smallmouth takes the PB chip and the notice reads "New personal best Smallmouth Bass: 9 in (was 5 lb, December 2026)." An angler who only weighs fish sees a small fish crowned over their real best.

A personal best is only worth celebrating if it is right. Built from the code (`PersonalBests.announcement_for`, `ORDER_SQL`, `.sort_key`, `SpotPatterns#best_row`), not from the idea's wording. The idea is Source: release, so this card only makes the two reported outcomes stop.

## Acceptance criteria
Written test-first by the developer: e2e for what a person sees, a request spec for each action, a unit spec for each rule. The existing pins in spec/services/personal_bests_spec.rb ("names the old weight when the new best is the first with a length", "is no tie when only the length is equal", ".sort_key orders rows the same way the SQL ranking does") change with this card; every other S2F-150/151/152/153 example stays as it is.

1. Same length, heavier: with `personal_bests` on, logging a 22 in / 7 lb catch of a species whose best is 22 in / 6 lb (caught December 2026) shows "New personal best Largemouth Bass: 22 in, 7 lb (was 22 in, 6 lb, December 2026)." The new catch gets the PB chip and the old one loses it. Logging a catch equal on length and weight still shows "Ties your personal best <species>: <length>." and a strictly longer catch still shows only lengths ("15 in (was 12.5 in, March 2026)", unchanged).
   Verify: e2e: e2e/journeys.spec.ts "personal bests: a heavier fish of the same length names both measures" · integration: spec/requests/personal_bests_qa_spec.rb "same length and heavier: the notice names length and weight of both catches" · unit: spec/services/personal_bests_spec.rb "#announcement_for names both measures when the lengths tie and the new catch is heavier", "#announcement_for still says it ties when every measurement is equal"
2. Length-only never beats weight-only: with a 5 lb weight-only catch of a species already logged, logging a 9 in length-only catch of it shows no "personal best" text in the notice, the 9 in card gets no PB chip, and the 5 lb catch keeps (or gets, once two measured catches exist) the chip. This holds for any length, however long.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: a length-only catch never takes the chip from a weight-only best" · integration: spec/requests/personal_bests_qa_spec.rb "a length-only catch after a weight-only best: no notice line, the chip stays on the weighed catch" · unit: spec/services/personal_bests_spec.rb ".for_catches ranks weighed catches above length-only ones once the species has a weight-only catch", "#announcement_for says nothing when the previous best lacks the ranking measure"
3. The mixed-measures rule (design decision 1) holds in the ranking everywhere it is used: the logbook chip (`for_owner`), the "Your species" best on `/catches` (S2F-151), and the turbo-stream chip moves on create, update and destroy (`PersonalBests::Change`). With a 5 lb weight-only, a 20 in / 4 lb and a 25 in length-only catch of one species, the 5 lb catch is the PB and the "Your species" row shows its weight and date; deleting the 5 lb catch moves the chip to the 25 in catch (the species ranks by length again) with no notice line.
   Verify: integration: spec/requests/catches_spec.rb "GET /catches: Your species shows the weighed best when the species has a weight-only catch", "DELETE the weight-only best moves the chip back to the longest catch, no notice line" · unit: spec/services/personal_bests_spec.rb "#species_summary uses the mixed-measures rule", "#winners_for ranks by weight when the species has a weight-only catch and by length otherwise"
4. Crew chip (S2F-152 viewer path): for a viewer who is not the owner, the ranking measure is decided from the owner's public, not-under-review measured catches only, so a private or under-review weight-only catch never changes which public catch others see chipped. Example: the owner has public 9 in and 8 in length-only catches and a private 5 lb weight-only one; others see the chip on the 9 in card; the owner's logbook chips the 5 lb catch and not the 9 in one.
   Verify: integration: spec/requests/catches_spec.rb "a private weight-only catch does not change the crew chip on a public length-only best", spec/requests/feed_spec.rb "the crew PB chip follows the public catches' ranking measure" · unit: spec/services/personal_bests_spec.rb ".for_catches with a non-owner viewer decides the ranking measure from public, not-under-review catches only"
5. One query still: `for_catches`, `winners_for` and `species_summary` each stay a single query (feed, profile timeline and logbook pages raise no N+1 under prosopite).
   Verify: unit: spec/services/personal_bests_spec.rb ".for_catches answers pb? for several anglers in one query" (existing, kept green with a mixed-measures species added), "#species_summary is one query" · integration: spec/requests/feed_spec.rb "feed with several anglers' public catches raises no N+1" (existing)
6. SQL and Ruby rank alike: for every row set in a fixed table of mixed cases (length-only, weight-only, both, ties on each measure, equal dates), `PersonalBests.best_of(rows)` (Ruby, `sort_key`) picks the same catch as `winners` (SQL, `ORDER_SQL`).
   Verify: unit: spec/services/personal_bests_spec.rb ".best_of picks the same winner as the SQL ranking for every mixed-measures case"
7. What works here (SpotPatterns, shared ranking): on an own spot page with the `spot_patterns` panel, catches of 5 lb (weight only) and 9 in (length only) at the spot show "Personal best here: 5 lb <species> (<date>)"; with only length-bearing catches it shows the longest in inches as today; with a weight-only catch present and a 20 in / 6 lb best, it shows "Personal best here: 6 lb ..." (the measure that ranked).
   Verify: integration: spec/requests/spot_patterns_spec.rb "personal best here is the weighed catch when the spot has a weight-only catch, in pounds", "personal best here reads in inches when every measured catch has a length" (existing examples at lines 56, 69, 290 stay green) · unit: spec/services/spot_patterns_spec.rb "#personal_best uses PersonalBests.best_of"
8. With `personal_bests` off for the viewer, nothing PB-related renders and no PB query runs (unchanged S2F-150/152 behaviour).
   Verify: integration: existing spec/requests/catches_spec.rb and feed_spec.rb "with personal_bests off" examples stay green

## Design decisions
1. **Mixed-measures rule (the ranking measure).** Each group ranks by one measure, decided per group: an (angler, species) for personal bests, the angler's catches at the spot for SpotPatterns. The group ranks **by weight** when it contains at least one measured catch with a weight and no length; otherwise **by length** (exactly today's rule).
   - By length: longest first; equal lengths go to the heavier (no weight ranks below any weight); then newer `caught_at`; then higher id. (Unchanged: in this mode every measured catch has a length.)
   - By weight: heaviest first; equal weights go to the longer (no length ranks below any length); then newer, then higher id. Length-only catches rank below every weighed catch, longest first among themselves.
   - So a length-only catch never ranks above, announces over, or takes the chip from a weight-only catch it cannot be compared with, and a weighed catch is never beaten by a lighter one while the angler has any weight-only catch of the species.
   - Accepted consequence (documented in the class comment): logging the first weight-only catch of a species can move the chip from the longest catch to the heaviest weighed one without a notice line; deleting or measuring the last weight-only catch moves it back the same way.
2. **One rule, two forms kept in step.** `ORDER_SQL` stays the single SQL ordering and becomes `CASE WHEN by_weight THEN catches.weight END DESC NULLS LAST, catches.length DESC NULLS LAST, catches.weight DESC NULLS LAST, catches.caught_at DESC, catches.id DESC`, where `by_weight` is a per-group boolean computed in `winners` with `BOOL_OR(catches.length IS NULL AND catches.weight IS NOT NULL) OVER (PARTITION BY catches.user_id, catches.fish_id)` in an inner subquery aliased `catches`, so `ORDER_SQL` and `MEASURED_SQL` keep reading `catches.*`. Still one query. `sort_key(row, by_weight:)` is its Ruby twin, and a new `PersonalBests.best_of(rows)` (decides `by_weight` from `rows`, then `max_by` over the measured rows) is the only Ruby entry point; `SpotPatterns#best_row` calls `best_of` and nothing calls `sort_key` from outside the class.
3. **Viewer scope decides the measure too.** `by_weight` is computed over the same scope the winner is ranked in (`measured_for(viewer)`): the owner's full set for the owner, public not-under-review catches for anyone else (S2F-152 privacy rule: the chip reveals nothing beyond the public cards).
4. **Notice line** (`announcement_for(record, previous_best:)`, the ranking measure M is the record's group measure, passed in by `Change` from the after-ranking, the other measure O):
   - previous best has no M -> nil (no "personal best" text; covers 9 in after a 5 lb-only best and a measure switch);
   - record.M > previous.M -> "New personal best <Species>: <record M> (was <previous M>, <Month YYYY>)." (only M, as today);
   - record.M == previous.M, both have O and record.O > previous.O -> "New personal best <Species>: <record M>, <record O> (was <previous M>, <previous O>, <Month YYYY>)." M is named first, so by length: "22 in, 7 lb (was 22 in, 6 lb, December 2026)"; by weight: "5 lb, 20 in (was 5 lb, 18 in, ...)";
   - record.M == previous.M otherwise (O equal, or either lacks O) -> "Ties your personal best <Species>: <record M>.";
   - record.M < previous.M (cannot happen when the record is the after-winner; defensive) -> nil.
   Number formatting and units stay as `measurement` does now. Never a spot, bait or anything but species, values and the old record's month.
5. **SpotPatterns panel names the ranking measure.** "Personal best here" shows the weight when the spot's group ranks by weight, otherwise the length when the best has one, else the weight (today's line otherwise unchanged). Expose the measure from `SpotPatterns` (for example `#personal_best_measure`) so the view does not re-derive the rule.
6. No schema change, no new route, no new flag: the change ships under `personal_bests` (and the shared panel behind `spot_patterns`, which already ranks with this rule). Comments in `personal_bests.rb`, `spot_patterns.rb` and the `personal_bests` summary/notes in `docs/app_map.yml` are updated to state the mixed-measures rule.

## Out of scope
- Changing the primary measure for species where every catch has a length (length stays first there).
- Per-species unit preferences, metric units, or letting the angler choose a measure.
- Any change to the PB chip markup, the "Your species" layout, the two-catch minimum (`MIN_MEASURED`), or the admin metric (S2F-153).
- Advancing the `personal_bests` flag to pct:25: that is the flag-rollout skill's next step after this card is released.

## Notes for the developer
- Files: `app/services/personal_bests.rb` (`ORDER_SQL`, `winners`, `sort_key`, new `best_of`, `announcement_for`), `app/services/personal_bests/change.rb` (pass the after-group's ranking measure to `announcement_for`; `winners_for` should expose `by_weight` on the winner row), `app/services/spot_patterns.rb` (`best_row` -> `PersonalBests.best_of`), `app/views/spots/_patterns.html.erb` (measure shown), specs: `spec/services/personal_bests_spec.rb`, `spec/services/personal_bests/change_spec.rb`, `spec/services/spot_patterns_spec.rb`, `spec/requests/personal_bests_qa_spec.rb`, `spec/requests/catches_spec.rb`, `spec/requests/feed_spec.rb`, `spec/requests/spot_patterns_spec.rb`, `e2e/journeys.spec.ts` (personal bests block near the S2F-150 journey; the existing "15 in (was 12 in ...)" assertion stays valid).
- `species_summary` ranks over all catches (unmeasured included): unmeasured rows contribute false to `BOOL_OR` and still sort last in both modes, so a species with no size keeps "No size logged yet".
- Invariants: spot privacy (the notice and the chip never name a spot; the non-owner scope rule of S2F-152 must decide `by_weight` too, criterion 4); N+1 (prosopite: stay at one query per call, criterion 5); `ensure_eula!` untouched (no controller change expected). Feed seed/anchor determinism: the PB lookup runs after composition and must not change the page (S2F-152 example stays green).
- Stored weights are always > 0, so `weight || 0` in `sort_key` still matches `NULLS LAST`.

## Log
- 2026-12-22 refiner: created from I-121 (flag-rollout review hold at personal_bests admins -> pct:25). Mixed-measures rule decided here (design decision 1); no open questions.
- 2026-12-22 judge: revise (gate 1, round 1). Mixed-measures rule accepted as the product call; overlaps filled with S2F-155 by the judge. Fixes: (1) 8 criteria > 6: fold criterion 8 (flag off, existing specs stay green) into Notes and merge 5 and 6 (one query each; SQL and Ruby pick the same winner) so the card has at most 6, every Verify kept; (2) add to design decision 1's accepted consequences, the class comment and a unit example under criterion 3: with a 2 lb weight-only, a 20 in / 4 lb and a 25 in length-only catch, the chip goes to the 20 in / 4 lb catch (weight mode puts length-only catches last), so the pct:25 anglers reviewer sees it named; (3) design decision 6: `spot_patterns` does not "already rank with this rule", it shares the ranking and changes with it (flag at admins); say so; (4) depends on idea I-121, which is only on PR 405's branch: the developer starts from main but the PR must not merge before PR 405 or must say I-121 lives there.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
