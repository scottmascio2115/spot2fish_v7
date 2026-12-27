---
id: S2F-150
title: Saving your biggest fish of a species says "New personal best" and your own catch card carries a PB chip
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-028             # the work/ideas.md entry this came from
branch: card/S2F-150-personal-best-chip-and-notice
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: personal_bests    # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-151, S2F-152]   # S2F-151: catches_controller.rb#index, app/views/catches/, personal_bests.rb; S2F-152: _catch.html.erb, catches_helper.rb, catches#show; I-021 (catch_share_link, Scott-picked, no card id yet) also edits app/views/catches/_catch.html.erb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 3, refine: 1 }
risk: auto_merge/medium
pr: 386
---

## Why
The only reward for logging a size today is the Trophy Case, which goes to the single biggest public, photographed fish of a species across the whole app. Most anglers will never hold one, so adding a length or weight feels pointless, and logging tails off. Nothing tells an angler "that's the biggest crappie you've ever logged". This card adds a per-angler personal best (PB) that counts the angler's private catches too, because the record is their own. Slice 1 stays on the owner's own pages (logbook, own catch page, the save notice). Other anglers' views get the chip in S2F-152; the admin metric is S2F-153. Idea I-028 slice 1 (Source: market; evidence work/market/2026-12-16.md), picked by the judge on 2026-12-21 (work/decisions.md).

## Acceptance criteria
Written test-first by the developer: e2e for what a person sees, a request spec for each action, a unit spec for each rule.

1. Ranking rule. Among one angler's catches of one species that have a length or a weight (private, public and under-review alike), the ranking winner is the longest; ties go to the heavier (no weight ranks below any weight), then the newer `caught_at`, then the higher id. A species with no catch that has a length falls back to the heaviest (ties: newer, then higher id). Catches with neither measurement never rank, and another angler's catches never count. The winner is a PB only when the angler has at least two catches of that species with a length or weight.
   Verify: unit: spec/services/personal_bests_spec.rb "ranks by length, then weight, then newer, then id", "falls back to weight when no catch of the species has a length", "ignores catches without a length or weight", "counts the angler's private catches", "never counts another angler's catches", "no PB with only one measured catch of the species", "the winner is a PB once a second measured catch exists"
2. Logging a catch (POST /catches) that becomes the ranking winner, when a different measured catch of that species was the winner before the save, adds one line to the success notice: `New personal best <species>: <value> (was <old value>, <Month YYYY>).` The value is the length (`15 in`) when the ranking was by length, else the weight (`2.4 lb`); the old value and month are the previous winner's. When it ties the previous winner on every measurement, the line reads `Ties your personal best <species>: <value>.` instead. A smaller catch, a catch without a size, the first measured catch of a species, and any save with `personal_bests` off for the saver add no line.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: a bigger crappie says new personal best, its card gets the PB chip and the old one loses it" · integration: spec/requests/catches_spec.rb "POST /catches announces a new personal best with the old value and month", "POST /catches announces a tie", "POST /catches says nothing for a smaller catch, a catch without a size or the first measured catch of a species", "POST /catches with personal_bests off adds no personal best line" · unit: spec/services/personal_bests_spec.rb "#announcement_for"
3. Editing a catch (PATCH /catches/:id) follows the same rule: editing it up past the winner announces a new PB (or a tie); editing the PB so it is still the winner adds no line; editing the PB down below the runner-up, removing its length and weight, or changing its species makes the runner-up the PB with no line.
   Verify: integration: spec/requests/catches_spec.rb "PATCH /catches/:id announces a catch edited up to a personal best", "PATCH /catches/:id editing the PB and keeping it the winner says nothing", "PATCH /catches/:id editing the PB down moves the chip to the runner-up" · unit: spec/services/personal_bests_spec.rb "recomputes after an edit (nothing stored)"
4. On the owner's logbook (`/catches`) and on the owner's own `/catches/:id`, the PB catch's card shows a "PB" chip next to the species name, with accessible name "Personal best <species>"; no other card of that species shows it. In this card no chip renders anywhere else: not on another angler's `/catches/:id`, not in the feed or a profile timeline. With `personal_bests` off for the viewer, no chip renders on any page.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: a bigger crappie says new personal best, its card gets the PB chip and the old one loses it" (also opens the new PB's `/catches/:id`) · integration: spec/requests/catches_spec.rb "GET /catches marks only the personal best with the PB chip", "GET /catches/:id shows the PB chip on the owner's personal best", "GET /catches/:id of another angler's public PB shows no chip yet", "GET /catches with personal_bests off shows no PB chip", spec/requests/feed_spec.rb "a public personal best shows no PB chip in the feed yet"
5. After a create, update or destroy over Turbo Stream, every card on the page whose PB status changed is replaced without a reload: the new PB card gains the chip and the previous PB card (if on the page) loses it; deleting the PB catch gives the runner-up's card the chip.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: a bigger crappie says new personal best, its card gets the PB chip and the old one loses it" · integration: spec/requests/catches_spec.rb "POST /catches (turbo_stream) replaces the previous PB card", "PATCH /catches/:id (turbo_stream) replaces the runner-up card when the PB is edited down", "DELETE /catches/:id (turbo_stream) gives the chip to the runner-up"
6. The logbook works out PB status for its whole page in one query (no query per card), and rendering a catch card anywhere else (feed, profile timeline) adds no PB query at all, so prosopite stays quiet.
   Verify: integration: spec/requests/catches_spec.rb "GET /catches with 20 catches across 5 species raises no N+1" · unit: spec/services/personal_bests_spec.rb ".for_catches uses one query for a page of catches across anglers and species", spec/helpers/catches_helper_spec.rb "personal_best_chip? is false and queries nothing without @personal_bests"

## Design decisions
- One shared query object, `app/services/personal_bests.rb` (`PersonalBests`), owns the ranking rule (length, then weight, then newer, then id). It is computed at render time and never stored: no migration, no column, no cache. S2F-151, S2F-152 and later I-037 (season review) reuse it; do not write a second ranking anywhere.
- SQL shape: one query using `ROW_NUMBER() OVER (PARTITION BY user_id, fish_id ORDER BY length DESC NULLS LAST, weight DESC NULLS LAST, caught_at DESC, id DESC)` and `COUNT(*) OVER (PARTITION BY user_id, fish_id)` over catches `WHERE length IS NOT NULL OR weight IS NOT NULL`, restricted to the (user_id, fish_id) pairs on the page. This ORDER BY is exactly rule 1, including the weight fallback (no length sorts last). Do not add `not_under_review`, `visible_to` or `shared_publicly` to it: the owner's private and under-review catches all rank.
- Shared rule with "What works here": expose the ordering once as `PersonalBests::ORDER_SQL` and a Ruby key `PersonalBests.sort_key(row)` = `[row.length ? 1 : 0, row.length || 0, row.weight || 0, row.caught_at, row.id]` (used with `max_by` over measured rows). `SpotPatterns#best_row` switches to `rows.select { |r| r.length || r.weight }.max_by { |r| PersonalBests.sort_key(r) }`. Why the existing `spec/services/spot_patterns_spec.rb` examples stay green unchanged: (a) a missing weight counted as 0 and NULLS LAST give the same order because `Catch` validates `weight > 0`, so a stored weight always beats a missing one in both; (b) the old "length rows first, else weight rows" two-step is the leading `length ? 1 : 0` term; (c) the id tiebreak only decides catches with equal length, weight and `caught_at`, which `max_by` over an unordered pluck left undefined before, and no existing example has such a tie. The one behaviour change: a legacy row with a stored weight of exactly 0 (no DB check constraint) now beats a missing weight in a length tie instead of being decided by date; accepted, as the validation has never allowed such a row to be saved through the app.
- Interface (names fixed so S2F-151 and S2F-152 build on it): `PersonalBests.for_catches(catches)` returns an object answering `pb?(catch)` for a page of catches from any number of anglers; `PersonalBests.new(user).best_for(fish_id)` returns the ranking winner (or nil) and `#pb_for(fish_id)` the PB (winner with at least two measured catches, or nil); `PersonalBests.announcement_for(catch, previous_best:)` returns the notice line or nil.
- Before/after for the notice: before the save, read the winner for the species the catch will have after the save (`best_for`), and on update also for the species it had before. After the save, read both again. Line rule: the saved catch is the winner after the save, the winner before was a different catch (so another measured catch exists), and `personal_bests` is on for the saver. Tie: equal length and equal weight (both nil counts as equal) to the previous winner. Cards to replace in the stream: every catch whose `pb?` differs between before and after (at most two per species touched).
- Keep `CatchesController` under `Metrics/ClassLength` (S2F-101 hit 101/100): the before/after bookkeeping lives in a small PORO `PersonalBests::Change` (`app/services/personal_bests/change.rb`, built with the user and the species ids, `#capture_before`, `#capture_after`, `#announcement`, `#changed_catches`); the controller calls it in `create`, `update` and `destroy` and nowhere else.
- The notice line is appended to the existing success notice string (as `WantToTry` does in `create`), so the web turbo-stream flash and the app's redirect flash both carry it. Month format `%B %Y` (e.g. "March 2026"). Values print without a trailing `.0` (15.0 prints "15 in", 2.4 prints "2.4 lb"), with units from `Catch::LENGTH_UNIT`/`WEIGHT_UNIT`. It is only ever shown to the saver; it may name the old record's value and month (the owner's own data) and never its spot.
- Helper: `CatchesHelper#personal_best_chip?(catch)` (new `app/helpers/catches_helper.rb`) returns `@personal_bests&.pb?(catch) || false`. It never falls back to a lookup of its own, so the shared `catches/_catch` partial renders no chip and costs no query wherever `@personal_bests` is not set (feed, discover, profiles, someone else's catch page).
- Who sets `@personal_bests`, only when `FeatureFlag.enabled?(:personal_bests, current_user)`: `catches#index` (`PersonalBests.for_catches(@catches)`, after pagination), `catches#show` when `@catch.user_id == current_user.id`, and `create`/`update`/`destroy` for the stream (the saved catch plus `changed_catches`). Nothing else in this card.
- Chip markup: `<span class="m3-chip m3-chip--primary" aria-label="Personal best <species>"><%= m3_icon('emoji_events') %> PB</span>` inside the title `h5` of `catches/_catch.html.erb`, after the species link. No new SCSS unless the chip wraps badly on phones.
- Streams: `create`/`update`/`destroy.turbo_stream.erb` add `turbo_stream.replace` for each catch in `changed_catches` (other than the one already prepended/replaced/removed). A replace whose target is not on the page is a no-op. Redirect (app) responses need nothing extra: the next page load renders the chips.
- Add `personal_bests` to `docs/feature_flags.yml` as a new entry (the only time this file is edited for I-028: a later edit of an existing entry is outside the NewFlagEntries exemption and would be gate_integrity). It must already list every file the flag will guard in S2F-150, S2F-151 and S2F-152; `Dir.glob` brace groups keep the S2F-151 partial listed before it exists (each line must match a file at merge, `spec/agent_loop/flag_registry_spec.rb`). Exact entry (no `stage:` or `killed:` line; starts off):
  ```yaml
  personal_bests:
    added: "<merge date>"
    summary: PB chip on an angler's best measured catch of each species and a New personal best line on save (S2F-150), the owner-only Your species list on the logbook (S2F-151), and the chip on public catches other anglers see in the feed, on profiles and on the catch's page (S2F-152).
    class: ui
    code:
      - "app/services/personal_bests{.rb,/*.rb}"
      - app/helpers/catches_helper.rb
      - app/controllers/catches_controller.rb
      - app/views/catches/_catch.html.erb
      - "app/views/catches/{create,update,destroy}.turbo_stream.erb"
      - "app/views/catches/{index,_species_summary}.html.erb"
      - "app/controllers/{feed,profiles}_controller.rb"
    metric: /admin Personal bests panel (share of new catches saved with a length or weight, week by week before and after the flag, next to catches per angler who logged), S2F-153; required before personal_bests goes past admins
  ```
  `discover_controller.rb` is deliberately not listed, although judge fix 4 named it: Discover renders only official posts and public spots (`DiscoverController#discover_items`), never a catch, so the flag guards nothing there and S2F-152 does not touch it.
  If the judge answers S2F-152's open question with class `privacy`, this entry changes to `class: privacy` and this card gets `hard_stop: [gate_integrity]` (a new privacy-class entry is not exempt).
- `docs/app_map.yml`: add `app/services/personal_bests.rb`, `app/services/personal_bests/*.rb`, `app/helpers/catches_helper.rb` and their specs to the `catches` feature, and one sentence to its `notes`: "Personal bests (S2F-150): PersonalBests ranks an angler's measured catches of a species (length, weight, newer, id), computed at render time, never stored; SpotPatterns uses the same sort key."
- Judge: the "two measured catches" rule for the chip and the notice stands. A PB with nothing to beat is noise: every first measured catch of a species would get a chip, a new angler's logbook would be full of them, and the chip would stop meaning anything in the crew's eyes. The species list (S2F-151) may still show a "best" of one, because it is labelled best, not PB.
- Judge: the admin metric may not be left for "a later card". As with S2F-060/I-018 and bite_mode/S2F-040, `personal_bests` may ship with metric "none yet" only if the I-028 admin metric card (share of new catches saved with a length or weight, before/after the flag, next to catches per active angler per week; counts only) is carded in this same refine round, and the flag stays at admins until that card is released. The registry entry's `metric:` line must already name that metric, because a later edit to an existing entry is outside the NewFlagEntries exemption (gate_integrity). (Refiner, round 2: carded as S2F-153; the entry above names it.)
- Judge: first slice stays on the owner's own pages. The chip on other anglers' views (feed, discover, profile timeline, someone else's `/catches/:id`) moves to its own card, so this PR touches neither the three hot controllers nor any surface another angler sees. In this card the helper never queries per card: it reads `@personal_bests`, which `catches#index`, `#show` (owner only) and the create/update/destroy streams set, and returns false when it is absent (so the shared `catches/_catch` partial renders no chip in the feed and no query there). (Refiner, round 2: split out as S2F-152.)
- Judge (gate 1 round 2, S2F-152's open question): `personal_bests` stays `class: ui`; the entry above is final as written and this card keeps `hard_stop: []`. The full ranking (private and under-review catches included) is used only on pages where the viewer is the owner. For anyone else, S2F-152 ranks only the owner's public, not-under-review catches, so the chip tells others nothing they cannot already read off the public catch cards (which show length and weight). The "If the judge answers ... privacy" branch above does not apply.

## Out of scope
- The chip on other anglers' views (feed, profile timeline, another angler's `/catches/:id`): S2F-152. Discover shows no catches, so it needs no chip.
- The "Your species" list on the logbook: S2F-151.
- The admin metric (share of new catches with a size, catches per angler per week): S2F-153. `personal_bests` stays at admins until S2F-153 is released.
- Any email, push or in-app notice to the crew about a PB (a new notification type with an opt-out: later idea).
- Storing PBs, a migration, or caching.
- Bite mode: its catches have no size, so they never rank; no PB line on bite-mode taps (`BiteModeController` untouched).
- Changes to trophies or `TrophyAwarder`.
- iOS native code: the chip and notice reach the app through the existing web views.

## Notes for the developer
- Files: `app/services/personal_bests.rb` (new), `app/services/personal_bests/change.rb` (new), `app/services/spot_patterns.rb` (shared sort key), `app/controllers/catches_controller.rb`, `app/helpers/catches_helper.rb` (new), `app/views/catches/_catch.html.erb`, `app/views/catches/{create,update,destroy}.turbo_stream.erb`, `docs/feature_flags.yml` (new entry only), `docs/app_map.yml`; specs `spec/services/personal_bests_spec.rb`, `spec/services/personal_bests/change_spec.rb`, `spec/helpers/catches_helper_spec.rb`, `spec/requests/catches_spec.rb`, `spec/requests/feed_spec.rb` (one guard example), `e2e/journeys.spec.ts`.
- Not touched: `feed_controller.rb`, `profiles_controller.rb` (S2F-152), `discover_controller.rb` (shows no catches).
- `SpotPatterns`: the existing personal-best examples in `spec/services/spot_patterns_spec.rb` (lines ~118-162 and the 2-query example) must stay green unchanged; if one has to change, stop and say why in ## Dev (it would mean the shared rule differs).
- e2e: everything goes in one journey in `e2e/journeys.spec.ts` (CI only; it logs its own catches through the form, as the spot patterns journey does). Not `e2e/pages.spec.ts`: that file also runs against production after each deploy as the smoke account, which has no catches and has `personal_bests` off, so a chip test there would fail the post-deploy gate.
- Spot privacy: the notice names only species, value and month; never a spot. No new surface other anglers see in this card. Run /privacy-audit on the diff.
- N+1: `catches/_catch` also renders in the feed and profile timelines (via `feed/_item`); the helper's no-fallback rule is what keeps those pages at zero extra queries.
- `ensure_eula!` and `authenticate_user!` apply unchanged; no new routes.
- Overlap: I-021 (catch share link, Scott-picked) also edits the catch card's title/actions area; whichever lands second rebases. S2F-151 and S2F-152 depend on this card.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: revise (round 1): 1) 10 criteria, cap 6: split the chip on other anglers' views (criterion 7 and the feed/discover/profile half of 8) into its own card, and fold 2 into 1, 4 into 3, 9 into the remaining request specs; move 10 to Notes (existing spot_patterns specs stay green). 2) Slice 1 is owner-only: no change to feed/discover/profiles controllers; helper never falls back to a per-card lookup (see Judge: notes). 3) Card the admin metric now (new card this round) and write its metric into the registry entry; flag held at admins until it ships. 4) The `personal_bests` registry entry added here must already list every file the flag will guard in S2F-151 and the split chip card (`app/views/catches/_species_summary.html.erb`, `app/views/catches/index.html.erb`, `app/controllers/{feed,discover,profiles}_controller.rb`), since editing it later is gate_integrity. 5) Note that `SpotPatterns#best_row` treats a missing weight as 0 and has no id tiebreak; the shared rule (NULLS LAST, then id) must keep the existing spot_patterns examples green or say why a result changes.
- 2026-12-21 refiner: round 2: 6 criteria (ranking + two-catch rule; create notice incl. flag off; edit rules; owner-only chip incl. flag off and "no chip elsewhere yet"; stream replacements; one query + zero-query helper); e2e moved to one CI-only journey (pages.spec.ts also runs against production as the smoke account, flag off). Chip on other views split to S2F-152; admin metric carded as S2F-153 and named in the registry entry; entry pre-lists all S2F-150/151/152 files via brace globs that match at merge (discover_controller.rb left out: Discover renders no catches); shared sort key with the reasons the spot_patterns examples stay green; before/after bookkeeping in `PersonalBests::Change` to keep the controller under ClassLength.
- 2026-12-21 judge: approve (gate 1 round 2): round-1 fixes 1 to 5 landed (6 criteria; owner-only slice; S2F-153 carded and named in the entry's metric line; entry pre-lists S2F-151/152 files with brace globs that match at merge, checked with Dir.glob; shared sort key reproduces best_row exactly because weight > 0 and caught_at NOT NULL). Flag class ruled `ui` (Judge: line added); hard_stop [] holds; personal_bests stays at admins until S2F-153 is released.
- 2026-12-21 merge-resolver: caught up with main 42aab0e3, new head b197b3ab, no conflicts (e2e/journeys.spec.ts auto-merged); Catch-up: not clean; Verdict: resolved
- 2026-12-22 judge: blocked -> back through review, QA and risk on head 64aae395520041dc03c139e93eff9453dddc1eb8 (not re-refine/split/drop/needs-scott): the card is right; all 3 counted catch-ups were not clean only because main auto-merged into e2e/journeys.spec.ts (plus catches_spec.rb once) with no conflicts and no hand edits, and the app diff (all files but e2e/ and docs/app_map.yml) is identical between 5382eb65..b009fd6a and fd4f6f30..64aae395 (judge re-checked, index lines aside). Conditions: CI gate green on 64aae395; reviewer, QA and risk-scorer each re-run on that head; Visual and Privacy carry over (no app file changed); merge only once S2F-153's release watch is over and bin/release-watch slot allows; this card is next to release so no other card catches up first. One-time ruling, the cap is not changed: if any further catch-up is not clean for an app file, or the app diff differs, the card goes to needs_scott.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/386 (branch `card/S2F-150-personal-best-chip-and-notice`, head ce8941a7)
- Quick checks (2026-12-21), all passed: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check`, `bin/rubocop` on the changed files, `bin/changed-lines-coverage --only ruby` (86/86 lines, 45/45 arms), `spec/agent_loop/flag_registry_spec.rb` + `spec/routing`. The new and touched specs (228 examples) are green under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. No `config/mutation.yml` subject is touched. No JS changed.
- CI gate: green on head ce8941a7 (2026-12-21): RSpec (both legs and the aggregate), Playwright e2e, Tests accompany code, RuboCop and all the rest passed.
- e2e: `bin/e2e --no-build e2e/journeys.spec.ts -g "personal bests"`: 2 passed (desktop + mobile). Local only: the proxy blocks Playwright's browser download, so it ran with `PLAYWRIGHT_BROWSERS_PATH` pointing the expected headless-shell revision (1255) at the installed one (1243). CI uses its own browsers.
- Red first (commit caab2809, before any app code):
  - `bin/rspec spec/services/personal_bests_spec.rb spec/services/personal_bests/change_spec.rb spec/helpers/catches_helper_spec.rb` -> `NameError: uninitialized constant PersonalBests` / `uninitialized constant CatchesHelper`
  - `bin/rspec spec/requests/catches_spec.rb -e 'personal bests'` -> 14 failures, all from the missing behaviour, e.g. `expected: "Catch was successfully logged. New personal best Black Crappie: 15 in (was 12 in, March 2026)." got: "Catch was successfully logged."`, `PATCH ... got: "Catch was successfully updated."`, `GET /catches marks only the personal best ... expected: ["catch_18"] got: []`, `POST (turbo_stream) ... expected ... to include "New personal best Black Crappie: 15 in"`, `GET /catches with 20 catches ... expected: 5 got: 0`
  - Guard examples (flag off, smaller catch, another angler's catches, another angler's catch page, failed save, and `feed_spec.rb` "a public personal best shows no PB chip in the feed yet") passed before the code too. They pin today's behaviour, so there was nothing for them to fail on.
  - `bin/e2e e2e/journeys.spec.ts -g "personal bests"` -> `expect(locator).toBeVisible() failed ... getByLabel('Personal best Runfish ...') element(s) not found` (after commit 0b7e37ad fixed my card selector: the card prints `12.0 in`)
- Spec corrections made while going green (commit ad8a0ec9). They are mistakes in my own new tests, not weakened checks:
  - `for_catches` "finds the PB even when it is not among the given catches" asserted false for the PB; it now asserts true.
  - Two examples expected a catch that was never a PB (it was the only measured one) to "lose" the chip; each now has a second measured catch first.
  - One example called `update!` on a stale in-memory record; it now calls `reload` first.
  - A search-and-replace briefly changed `response.parsed_body` to `page` in existing examples below the new block; reverted. The diff against main removes no existing spec line.
- Files: `app/services/personal_bests.rb` (new), `app/services/personal_bests/change.rb` (new), `app/helpers/catches_helper.rb` (new), `app/controllers/catches_controller.rb`, `app/services/spot_patterns.rb`, `app/views/catches/_catch.html.erb`, `app/views/catches/{create,update,destroy}.turbo_stream.erb`, `docs/feature_flags.yml` (new entry exactly as the card gives it, `added: "2026-12-21"`), `docs/app_map.yml`. Specs: `spec/services/personal_bests_spec.rb`, `spec/services/personal_bests/change_spec.rb`, `spec/helpers/catches_helper_spec.rb`, `spec/requests/catches_spec.rb`, `spec/requests/feed_spec.rb`, `e2e/journeys.spec.ts`.
- For the reviewer:
  1. `CatchesController` was at exactly 100/100 (`Metrics/ClassLength`) on main. To keep it there:
     - the flag check lives in `PersonalBests.for_owner` / `PersonalBests::Change.start` (both inside the registry's `personal_bests{.rb,/*.rb}` glob), so the controller never reads the flag itself;
     - the before-capture is a `before_action :track_personal_bests` on create/update/destroy;
     - `from_spot_patterns?`, `smart_catch_form?` and `smart_defaults` became endless defs (same behaviour).
  2. Added to the card's interface: `PersonalBests.for_owner(viewer, catches)` (nil with the flag off; only the viewer's own catches), `PersonalBests.enabled?`, `PersonalBests.winners(scope)`, `#winners_for(fish_ids)`, `Change.start(user, *fish_ids)` and `Change#notice(text, record)`. The interface the card names (`for_catches`/`pb?`, `best_for`, `pb_for`, `announcement_for`, `ORDER_SQL`, `sort_key`, `Change#capture_before/capture_after/announcement/changed_catches`) is unchanged.
  3. On update, the new species id comes from `params[:catch].try(:dig, :fish_id)` in the before_action; `Change` keeps only plain-digit ids, so junk params are ignored.
  4. `spec/services/spot_patterns_spec.rb` passes unchanged.
  5. Privacy: a self-check of the diff, not a `/privacy-audit` run (a subagent can't start it). The notice names only the species, the values and the old record's month, never a spot. The chip appears only on the owner's own logbook and catch page. The helper never looks a PB up, which the feed and other-angler request examples check by asserting no `ROW_NUMBER` query runs. Run `/privacy-audit` at review.
  6. No new SCSS: the chip uses the existing `m3-chip m3-chip--primary` and the `emoji_events` icon, already in the font subset. I did not take a phone screenshot; the mobile journey passes.

## Review
History: round 1 (ce8941a7): approve, no findings. Round 2 (c2307611): approve after QA's test-only commit and two catch-up merges. Round 3 (eea104ad, catch-up of main 88bf2926): diff identity same, approve, CI gate success. Round 4 (b009fd6a, catch-up of main 5382eb65): diff identity same, approve. Round 5 (this one): catch-up 4 onto main fd4f6f30 (S2F-153 merge), re-review under the judge's 2026-12-22 blocked-mode ruling.

Head 64aae395520041dc03c139e93eff9453dddc1eb8 (merge of b009fd6a213cf4fa7dc11ec073ab455312a64fa2 and main fd4f6f30bd27f6d807e0cf321f1bf970d6fb0b8b). Old range 5382eb65c4084ba13ff225f4c5814f427b39576b..b009fd6a; new range fd4f6f30..64aae395 (fd4f6f30 is the merge-base).

- `bin/catch-up-check` exits 1 ("Catch-up: not clean") for one reason only: main changed `e2e/journeys.spec.ts` and the card's diff of it moved. `docs/app_map.yml` changed on both sides, which the check allows. This is the case the judge's ruling covers.
- App diff: `git diff 5382eb65 b009fd6a` and `git diff fd4f6f30 64aae395` for every path except `e2e/` and `docs/app_map.yml` are byte-identical once `index` lines are dropped. Both are 18 files, +1281/-19.
- Whole diff: the only difference is one hunk header in `e2e/journeys.spec.ts` (`@@ -1938` becomes `@@ -1974`). The card's added and removed lines are identical in `e2e/journeys.spec.ts` and in `docs/app_map.yml`.
- Both sides' journeys are intact:
  - The merge commit adds exactly main's S2F-153 changes on top of b009fd6a and nothing else. `git diff 5382eb65 fd4f6f30` and `git diff b009fd6a 64aae395` have identical +/- lines.
  - In journeys, main's +36 lines are the admin-dashboard personal bests panel, at line 1350 of the head. The card's +55 lines are the "personal bests" journey, at line 1979. Neither side lost a line, and there are no hand edits.
- No app file changed relative to the approved diff, so Visual and Privacy carry over, as the ruling says.
- CI gate on 64aae395520041dc03c139e93eff9453dddc1eb8: completed, success (2026-12-22T05:52:16Z, REST check-runs).

Verdict: approve

Findings: none blocking.

Optional: unchanged from round 2.

Review-only principles: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 ok · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 ok · 11 ok · 12 ok (unchanged from round 2; the card's app diff is identical)

<details><summary>Round 2 review (c2307611)</summary>

Diff identity: same (plus QA's spec). Old range c112038eee7e07169ea358981cc66b07f8f5ed9d..ce8941a783d8c4e17b9fe18516db17a472bf9905; new range 3cf160cba13aae8fc0e4b2a8e35f85b76b95cd03 (merge-base with origin/main) ..c2307611c92cbf593f9028596e92a44725c54524. Comparing the two diffs with `index` lines ignored, the only differences are hunk line offsets in `docs/app_map.yml` and `e2e/journeys.spec.ts`, plus QA's c5edfa05: the new `spec/requests/personal_bests_qa_spec.rb` (178 lines) and its one line in `docs/app_map.yml`. Every app file, view, registry entry and developer spec is byte-identical to what round 1 approved.

- `e2e/journeys.spec.ts` (auto-merged in b197b3ab): `git diff 3cf160cb c2307611` on this file removes 0 lines, and its added lines match round 1's personal-best journey exactly. Main's S2F-129 account deletion journey (line 1177) and all other main journeys are intact.
- c2307611 merges only main's S2F-126 and S2F-132 test-only commits. None of the card's files changed.
- QA spec: test-only. Every example asserts on results (flash text, Turbo Native notice param, stream targets, chip frame ids, record unchanged, no `ROW_NUMBER` query). There is no stub of the code under test, it freezes the clock, and it has `frozen_string_literal`. No `config/mutation.yml`, coverage-skip or lint-disable changes.
- CI gate on c2307611c92cbf593f9028596e92a44725c54524: completed, success (REST check-runs).

Verdict: approve

Findings: none blocking.

Optional: same as round 1 (the "(was 2 lb)" wording, titleize vs capitalize_name). New: the QA example "PATCH with a junk species id" asserts `status < 500` and length unchanged. Asserting the exact response (re-rendered edit with 422) would make it stricter.

Review-only principles: 1 ok · 2 n/a · 3 n/a · 4 n/a · 5 ok · 6 n/a · 7 n/a · 8 n/a · 9 ok (QA examples assert outcomes; only the flag is stubbed) · 10 ok · 11 ok (journey runs desktop + mobile) · 12 ok

</details>

<details><summary>Round 1 review (ce8941a7)</summary>

History: round 1 (this one).

Reviewed `git diff c112038e ce8941a7` (merge-base with origin/main 42aab0e3 is c112038e; head ce8941a783d8c4e17b9fe18516db17a472bf9905). CI gate: success on ce8941a7 (REST check-runs; RSpec both legs, Playwright e2e, Tests accompany code, RuboCop, Brakeman all success).

Verdict: approve

Findings: none blocking.

Notes from the check:
- Criteria 1-6: every named spec exists and asserts the behaviour (ranking order incl. id tiebreak and weight fallback, two-catch rule, notice/tie text with old value and `%B %Y` month, flag off on create/update/destroy/index/show, owner-only chip incl. another angler's `/catches/:id` and the feed with a `ROW_NUMBER` query-absence check, stream replace targets on create/update/destroy, one windowed query per logbook page). The e2e journey covers create notice, chip moving in place, reload and the PB's own page, on desktop and mobile.
- Correctness: `track_personal_bests` runs after `set_catch`, so update/destroy capture the old species and the form's new one; `Change` keeps only digit ids and every query is scoped to `current_user`. `for_owner` filters to the viewer's own catches, so `show` of someone else's catch renders no chip and runs no ranking query. Destroy never announces (`@after` cannot name a destroyed id). Failed saves render `:new`/`:edit` with no line. `SpotPatterns::Row` already carries `id`, so `sort_key` works there and `spot_patterns_spec.rb` is unchanged.
- Invariants: no raw coordinates; notice names species, values, month only; feed/discover/profiles controllers untouched; `changed_catches` preloads `fish, spot, user, likes, photo`; no Skipper/feed-seed code touched.
- Registry entry matches the card verbatim (`added: "2026-12-21"`); `docs/app_map.yml` lists the new files/specs and the notes sentence.
- Scope: the three endless-def rewrites in `CatchesController` are behaviour-identical and are what the card's ClassLength note asks for.
- TDD: caab2809 (all specs + journey) precedes ad8a0ec9 (code); the spec edits in ad8a0ec9 fix the developer's own new examples (no pre-existing spec line removed; checked); ce8941a7 only adds one assertion. `## Dev` has the Red first lines.

Optional:
- `PersonalBests.announcement_for` prints `(was 2 lb, ...)` after a length value when the first catch with a length beats weight-only records; the card allows it and a spec pins it, but "15 in (was 2 lb)" reads oddly. A later card could word that case differently.
- Notice uses `titleize`, the chip `capitalize_name`; same for current species names, but one helper for both would avoid drift.
- No phone screenshot of the chip in the title row; the mobile Playwright leg passes, which is enough for this card.

Review-only principles: 1 ok · 2 n/a (no signed-out surface) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 ok (no new failure path; existing render :new/:edit unchanged) · 6 n/a (no feed code) · 7 n/a · 8 n/a (no backfill/migration) · 9 ok (behaviour examples failed red first; the flag-off and "no chip in feed/other angler" examples are guards the card's criteria name, and the only stub is the flag, not the code under test) · 10 ok (no new surface for other anglers; chip only on the owner's own content) · 11 ok (chip in the existing card title; journey runs on the mobile project; no new system spec) · 12 ok (commit messages and code comments carry no personal details; the PR body's "Requested by" line is the platform's attribution header)

</details>

## QA
History: round 1 (2026-12-21, c5edfa05): pass. Round 2 (2026-12-21, c2307611): pass after two catch-up merges. Round 3 (2026-12-21, eea104ad): pass after catch-up with main's S2F-130 (265 card examples green under 4 clocks, 10 journeys together). Round 4 (2026-12-22, 64aae395, this one): pass after catch-up with main's S2F-153.

Head tested: 64aae395520041dc03c139e93eff9453dddc1eb8 (no QA commits this round, nothing pushed). Merge-base with origin/main is fd4f6f30. `git diff 5382eb65 b009fd6a` and `git diff fd4f6f30 64aae395` are identical apart from `index` lines and one hunk offset in `e2e/journeys.spec.ts` (@@ -1938 -> -1974, from S2F-153's admin journey lines above it). `git diff b009fd6a 64aae395` touches only S2F-153's files (admin metrics, admin dashboard partial, admin SCSS, app_map, admin journey, admin specs). CI gate on 64aae395: completed, success (RSpec both legs, Playwright e2e, Tests accompany code also success).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Ranking rule + two-catch rule | pass | `spec/services/personal_bests_spec.rb` named examples + `spec/requests/personal_bests_qa_spec.rb`, green |
| 2 | Notice on POST | pass | `spec/requests/catches_spec.rb` POST examples; journey "personal bests: ..." passed desktop + mobile |
| 3 | Notice on PATCH | pass | Named PATCH examples + QA species-move/other-angler/junk-id examples, green |
| 4 | Chip owner-only, flag off none | pass | Named GET examples, feed guard, QA profile-timeline check, green; journey opens the PB's `/catches/:id` on both viewports |
| 5 | Turbo Stream replacements | pass | Named create/update/destroy stream examples green; journey sees the chip move without reload (desktop + mobile) |
| 6 | One query / zero-query helper | pass | N+1 example, `.for_catches` one-query example, helper zero-query example, green |

- Specs: card + QA + `spot_patterns_spec.rb` + `spec/models/catch_spec.rb` + S2F-153's `spec/requests/admin_spec.rb` and `spec/services/admin_metrics_spec.rb` (435 examples, 0 failures) under the default clock and SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- e2e (`PORT=3061`, `REDIS_URL` db 5, `PLAYWRIGHT_BROWSERS_PATH=/tmp/pw150`, test DB `spot2fish_test_s2f150_qa4`): `bin/e2e e2e/journeys.spec.ts -g "personal bests|admin: dashboard"` 4 passed (personal bests + admin with S2F-153's Personal bests panel; desktop + mobile, run together).
- Flag: on/off covered by the developer's flag-off examples (unchanged, green).
- Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (3135 examples, 0 failures, 63 pending). System specs not run locally (no chromedriver); CI's RSpec (system) leg green on 64aae395.
- No new test gaps from the merge; nothing pushed.

Verdict: pass

<details><summary>Round 1 QA (c5edfa05)</summary>


Branch head after QA: c5edfa05 (test-only commit on top of ce8941a7: `spec/requests/personal_bests_qa_spec.rb` + one spec line in `docs/app_map.yml`). Re-score risk on the new head. CI gate was green on ce8941a7 (CI gate, RSpec both legs, Playwright e2e, Tests accompany code: success via REST check-runs); no `config/mutation.yml` subject is touched.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Ranking rule + two-catch rule | pass | `spec/services/personal_bests_spec.rb`: all 7 named examples exist and pass (plus missing-weight-below-weight, length-above-heavier, under review, per-species, sort_key parity). QA: "a private, under-review previous best still counts for the notice"; "PATCH changing species leaves a lone remaining measured catch without a chip (two-catch rule)". |
| 2 | Notice on POST (new/tie/none/flag off) | pass | `spec/requests/catches_spec.rb` POST examples named in Verify, `#announcement_for`; e2e journey green desktop + mobile (`bin/e2e e2e/journeys.spec.ts -g "personal bests"`, 2 passed). QA: Turbo Native redirect carries the line in the `notice` param ("15.5 in (was 12 in, February 2026)"); backdated record still announces. |
| 3 | Notice on PATCH | pass | Named PATCH examples pass. QA: species change announces in the new species and replaces old PB, old-species runner-up and new-species previous PB; another angler's catch is refused (HTML redirect "Record not found", turbo 404) with no line; junk `fish_id` never 500s. |
| 4 | Chip owner-only, flag off none | pass | Named GET examples + feed guard pass. QA: own profile timeline shows no chip and runs no `ROW_NUMBER` query; PB on logbook page 2 is marked there and nothing on page 1; catch page has one chip named "Personal best Black Crappie". Manual (PORT=3061, `FEATURE_PERSONAL_BESTS=on`, qa-angler, temp 18 in bass added then deleted): chip on the 21 in bass only, `/catches/61` chip, `/catches/63` none. Screenshots `/tmp/qa150/desktop-logbook.png`, `/tmp/qa150/mobile-logbook.png`, `/tmp/qa150/mobile-show-pb.png` (chip fits the title row at 390px). |
| 5 | Turbo Stream replacements | pass | Named create/update/destroy stream examples pass. QA: deleting the PB when one measured catch remains replaces nothing (survivor was never a PB); species move replaces exactly the three changed cards. |
| 6 | One query / zero-query helper | pass | "GET /catches with 20 catches across 5 species raises no N+1", ".for_catches uses one query...", helper zero-query example pass; QA profile-timeline query check. |

- Flag: on is the test default; off checked by the developer's flag-off examples on POST/PATCH/DELETE/index/show (all pass).
- Time: card specs + QA spec (240 examples) green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day; every dated spec freezes the clock.
- Proven red without the change (app files reverted to origin/main): 7 of 12 QA examples fail; the other 5 are guards (signed out, other angler's catch, junk id, delete-leaves-one, profile timeline).
- Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (3045 examples, 0 failures), e2e journey (2 passed). `spec/system/catches_spec.rb` could not run locally (chromedriver download blocked by the proxy); CI's RSpec (system) leg is green on ce8941a7.
- Observation (not a failure, per criterion 2's "becomes the ranking winner"): a catch that ties the PB on every measurement but is dated earlier is not the winner, so it gets no "Ties your personal best" line. Judge may want to word this explicitly in a later card.

Verdict: pass

</details>

## Visual
History: round 1 (2026-12-21, this one): pass.

Baseline origin/main 42aab0e3 (port 3071), branch c5edfa05 (port 3072), one scratch DB `spot2fish_visual_s2f_150` (seeded), both servers with `FEATURE_PERSONAL_BESTS=on`. The dev-login user (Ruby, user 1) had three catches of three different species, so no chip would ever render. Before the baseline I added one smaller private Flounder (catch 63: 14.0 in, 1.2 lb, Oct 17) so the 17.0 in Flounder (catch 1) becomes a PB. Both runs used the same data.
- Pages, desktop (Desktop Chrome) and mobile (Pixel 7): `/`, `/discover`, `/feed?seed=1&at=…`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, and extra pages `/catches/1` (own PB), `/catches/63` (own non-PB), `/catches/61` (another angler's public catch), `/spots/6` (What works here, which uses the shared `SpotPatterns` sort key). 28 captures per run.
- Comparison ran twice and gave the same result both times: 26 passed, 2 differed (`/catches` desktop and mobile). No flaky diffs.

Differences:
- `/catches`, desktop and mobile. **Intended** (criterion 4: "the PB catch's card shows a "PB" chip next to the species name ... no other card of that species shows it"). The tonal `m3-chip--primary` "emoji_events PB" chip sits on the Flounder 17.0 in card's title row. The title row grows by about 7px, which moves every card below it down. That shift is the whole diff. The older 14.0 in Flounder has no chip. The accessible name is "Personal best Flounder". No horizontal overflow at 412px. Screenshots: `/mnt/project-files/feature-loop-2026-12-21/S2F-150/visual-catches-{desktop,mobile}-{expected,actual,diff}.png`.
- `/catches/1` showed the chip on both viewports but stayed under the 1% threshold. I checked it by direct capture: one chip, fits the title row at phone width, no overflow (`visual-catches-1-{desktop,mobile}.png`). `/catches/63`, `/catches/61` and `/spots/6` show no chip (`visual-catches-63-*.png`). The feed, profiles and spot pages are unchanged against main.
- Seen on both main and the branch (not from this card): in full-page mobile/desktop captures, the fixed "Mark Spot"/"Log a Catch" FABs and the mobile bottom nav cover part of a mid-page card. This is just how fixed elements land in a full-page screenshot.

Material 3: the chip reuses the existing `m3-chip m3-chip--primary` + icon pattern (as the experience-level chip in `profiles/_angler`). It is baseline-aligned with the h5 title and keeps the brand blue tonal colours with readable contrast. The longest seeded species name ("Yellowtail Snapper") plus the chip fits the mobile title row.

Verdict: pass

## Risk
History: round 1 auto_merge/medium at c5edfa05; round 2 auto_merge/medium at eea104ad; round 3 auto_merge/medium at b009fd6a; round 4 (this one) auto_merge/medium at 64aae395 (after catch-up 5).

Scored head 64aae395520041dc03c139e93eff9453dddc1eb8 (PR 386, after merging main fd4f6f30).

Verdict: auto_merge
- Tier medium, 20 structural points (size: 18 files, 1300 lines), no other factors, no hard stops.
- Changed-line coverage 100.0% (86/86) vs 90% needed.
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5717 examples, 0 failures, 63 pending. System specs rely on CI gate. Scored from the own resultset entry of this run only (`--coverage tmp/resultset-risk-S2F-150.json`), so a concurrent run in the worktree cannot add to the figure.
- CI gate: completed, success on 64aae395; no failed check (RSpec system and non-system, Playwright e2e, Tests accompany code, RuboCop, Brakeman, gitleaks, Vitest all success).
- Catch-up 5: `bin/catch-up-check` still says not clean (e2e/journeys.spec.ts only). The diff outside e2e/ and docs/app_map.yml is identical to the one on b009fd6a apart from index lines, so the app-diff condition of the judge (## Log, 2026-12-22) holds.
- Sanity check: no raise. Gaps: none.

## Privacy

privacy-auditor, 2026-12-21, PR 386 head c5edfa05e3065505caa35e01539d329fa5a7b67d vs merge-base c112038e: **No findings (0 high / 0 medium / 0 low).**
- Chip and notice reveal only the owner's own data to the owner (`PersonalBests.for_owner` keeps `record.user_id == viewer.id`; show on another angler's catch gets no chip; feed/profiles never set `@personal_bests`).
- Species id from params: digits-only, used only in a bound query scoped to `current_user`; `set_catch` still `current_user.catches.find`.
- No spot fields in notice or chip (species, sizes, units, month/year only).
- Forward note: S2F-152 relaxes `for_owner`; it needs its own audit and must rank only public, not-under-review catches for non-owners.

## Conflicts
- History: 2026-12-21 catch-up 1 (main 42aab0e3, merge b197b3ab: journeys auto-merged; not clean). 2026-12-21 catch-up 2 (main 3cf160cb, merge c2307611: registry only; clean). 2026-12-21 catch-up 3 (main 88bf2926, merge eea104ad: journeys + catches_spec auto-merged; not clean). 2026-12-22 catch-up 4 (main 5382eb65, merge b009fd6a: no shared files; clean). 2026-12-22 catch-up 5 (this entry).
- Merge of origin/main fd4f6f30 (S2F-153: admin dashboard personal-bests panel, AdminMetrics, admin specs, docs/app_map.yml, e2e/journeys.spec.ts admin journey) into card/S2F-150-personal-best-chip-and-notice: no conflicts, git auto-merged docs/app_map.yml and e2e/journeys.spec.ts; no hand edits (only the merge commit message was reworded before push).
- Main wanted: an admin personal-bests panel and its steps in the admin journey. This branch wanted: the PB chip/notice and its own personal-bests journey. Both kept as git merged them.
- Quick check: `npx tsc -p e2e --noEmit` passed; personal_bests, personal_bests/change, catches_helper, catches_spec, feed_spec, spot_patterns_spec, admin_spec, admin_metrics_spec: 401 examples, 0 failures. `bin/e2e e2e/journeys.spec.ts -g "personal bests|admin: dashboard"`: 4 passed (desktop + mobile). `bin/verify --fast` passed. No view/JS file conflicted, so no `bin/lint`.
- Merge commit 64aae395 ("Merge origin/main into card/S2F-150-personal-best-chip-and-notice"). Pushed, no force.
- Catch-up: not clean (old base 5382eb65, old head b009fd6a, new main fd4f6f30, new head 64aae395). bin/catch-up-check exit 1: "main changed e2e/journeys.spec.ts, which the card's diff touches"; "the card's diff of e2e/journeys.spec.ts differs after the catch-up" (registry docs/app_map.yml changed on both sides: allowed).
- Verdict: resolved


## Release
- 2026-12-22 releaser: before merge, live is Heroku v262, commit fd4f6f30bd27f6d807e0cf321f1bf970d6fb0b8b (rollback target). Re-checked on head 64aae395: QA pass, risk auto_merge, hard_stops [], Visual pass (carried), Privacy no findings (carried), CI gate success, app diff identical per the judge ruling, slot free, PR mergeable and up to date. No migration.
- 2026-12-22 releaser: merged PR 386 (squash, head 64aae395) as d3538ca7677d6da275c182aa143786fc2b5f39a0 at 2026-12-22T06:30:35Z. Deploy follows CI on main; handed to release-watcher.
- 2026-12-22 release-watcher: merge d3538ca7677d6da275c182aa143786fc2b5f39a0 released as Heroku v263 (live 2026-12-22T06:34:53Z; previous v262, fd4f6f30). Gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50991691715: success. Sentry watch, four foreground windows with --since 06:34:53Z: healthy (6 checks, ended 06:46:14Z), healthy (5 checks, ended 06:54:26Z), healthy (5 checks, ended 07:02:34Z), healthy (3 checks, ended 07:06:39Z); no reasons. Latest monitor.yml run (2026-12-21T20:26Z, before the release) green. Nothing undone; no fix idea. Seen after the watch: v264 (07:06:23Z, "Set FEATURE_PERSONAL_BESTS config vars", same commit) is a config change the watcher did not make and did not watch.
- Status: released
