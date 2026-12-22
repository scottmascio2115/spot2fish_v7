---
id: S2F-151
title: Your logbook shows "Your species" with the best of each, for you only
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-028             # the work/ideas.md entry this came from
branch: card/S2F-151-your-species-list
depends_on: [S2F-150]   # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: personal_bests    # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-150, S2F-152]   # S2F-150: catches_controller.rb#index, app/views/catches/, personal_bests.rb; S2F-152: personal_bests.rb, spec/requests/catches_spec.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 403
---

## Why
Repeat anglers have no view of what they have caught over time: no species count and no "best of each". A species list ("12 species, the best of each") gives logging a size a lasting payoff and counts private catches, so the angler gets the reward without posting anything. Idea I-028 slice 2 (Source: market; evidence work/market/2026-12-16.md), picked by the judge on 2026-12-21 (work/decisions.md).

## Acceptance criteria
Written test-first by the developer: e2e for what a person sees, a request spec for each action, a unit spec for each rule.

1. On `/catches` (the angler's own logbook), with at least one catch, a "Your species" section appears above the catch list. Its summary line reads `Your species · <N>`, where N is the number of distinct species among all the angler's catches (private and public, every page, not just the 20 shown). With no catches the section is not rendered and the existing empty state stays as it is.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: Your species lists each species with its best catch" · integration: spec/requests/catches_spec.rb "GET /catches shows Your species with the count of distinct species across all pages", "GET /catches with no catches has no Your species section" · unit: spec/services/personal_bests_spec.rb "#species_summary counts each species once, private catches included"
2. Each row shows the species name, how many catches of it the angler logged, and its best catch's length, weight and date (`Mar 4, 2026`, as on the catch card). The best catch is the one `PersonalBests` ranks first (S2F-150 rule: length, then weight, then newer, then id), even when only one measured catch exists. A species with no catch carrying a length or weight shows `No size logged yet` instead of length, weight and date. Rows are ordered by species name.
   Verify: e2e: e2e/journeys.spec.ts "personal bests: Your species lists each species with its best catch" · integration: spec/requests/catches_spec.rb "Your species rows show count, best length/weight and date; unmeasured species say No size logged yet" · unit: spec/services/personal_bests_spec.rb "#species_summary uses the shared ranking", "#species_summary orders by species name"
3. A row with a best catch links to that catch's page (`/catches/:id`); a row without one does not link.
   Verify: integration: spec/requests/catches_spec.rb "Your species row links to the best catch"
4. The section is the owner's only: it lists only `current_user`'s catches and renders only on `/catches`. It never appears on `/catches/:id`, a profile, the feed or discover, and no other angler can reach it.
   Verify: integration: spec/requests/catches_spec.rb "Your species only lists current_user's catches", "GET /catches/:id has no Your species section", spec/requests/profiles_spec.rb "profile of another angler has no Your species section"
5. The section costs a fixed number of queries regardless of how many species or catches the angler has (one grouped query plus one for species names at most), and prosopite stays quiet.
   Verify: integration: spec/requests/catches_spec.rb "GET /catches with many species raises no N+1" · unit: spec/services/personal_bests_spec.rb "#species_summary runs at most two queries"
6. With `personal_bests` off for the angler, the logbook renders exactly as before (no section, no summary query).
   Verify: integration: spec/requests/catches_spec.rb "with personal_bests off: no Your species section"

## Design decisions
- Built on S2F-150's `PersonalBests` (`app/services/personal_bests.rb`): add `PersonalBests.new(user).species_summary`, returning rows (species name, catch count, best catch id, length, weight, caught_at). Same window-function ordering (`PersonalBests::ORDER_SQL`), no second ranking rule. Count comes from all the angler's catches of the species; the best comes from measured ones only.
- Unlike the PB chip, a species list row shows its best even with one measured catch (S2F-150's "at least two" rule applies to the chip and notice only).
- Placement: a `<details>` element (closed by default, summary `Your species · N`) between the FAB/`next_step` block and the `new_catch` frame on `app/views/catches/index.html.erb`, in a new partial `app/views/catches/_species_summary.html.erb`. It is outside the `catches` turbo frame, so paginating the list does not re-render or re-query it. Use existing Material list/meta classes (`m3-spot-card__meta`, `m3_icon`); no new SCSS unless phone layout needs it.
- Computed per request (no cache, no column, no migration). The controller sets `@species_summary` only when the flag is on for `current_user` and `@catches` is not empty, and not when the request is a frame navigation of the `catches` frame (`turbo_frame_request?`): paging the list renders the full index server-side but Turbo keeps only that frame, so the summary there would be a wasted query. A direct visit to `?page=2` (no frame header) still shows the section.
- Values print like the catch card (`15 in`, `2.4 lb`, `—` when one of the two is missing on a measured best).
- `docs/app_map.yml`: add the partial to the `catches` feature (its spec lines are already there) and update the `catches` summary with one clause on Your species.
- Judge: this card must NOT edit `docs/feature_flags.yml`. Editing an existing entry is outside the NewFlagEntries exemption and would be a gate_integrity hard stop; S2F-150's new entry lists this card's partial and `index.html.erb` up front (`app/views/catches/{index,_species_summary}.html.erb`).
- Judge: a "best" with one measured catch is fine here (the row is labelled best, not PB); the S2F-150 two-catch rule applies to the chip and notice only. Admin metric: covered by the I-028 metric card, S2F-153 (carded with S2F-150's revision).

## Out of scope
- A public or crew-visible species list (on profiles or anywhere else): would be a privacy-class change, its own idea.
- Spot names or locations in the list: never shown here, even though it is owner-only, to keep the shared ranking free of spot data.
- Filtering the logbook by species from a row.
- Any edit to `docs/feature_flags.yml` (S2F-150's entry already covers this card).
- The admin metric: S2F-153.
- Season review page (I-037): it reuses `PersonalBests` later.

## Notes for the developer
- Files: `app/services/personal_bests.rb`, `app/controllers/catches_controller.rb#index`, `app/views/catches/index.html.erb`, `app/views/catches/_species_summary.html.erb` (new), `app/assets/stylesheets/components/_species_summary.scss` (new, imported in `application.scss`; the card said no new SCSS unless needed, and it was needed to avoid the class collision above), `spec/services/personal_bests_spec.rb`, `spec/requests/catches_spec.rb`, `spec/requests/profiles_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml`.
- Spot privacy: owner-only page, and the list carries no spot fields at all.
- N+1: the summary is one grouped query (plus species names); do not loop `catches.where(fish_id:)` per species.
- `catches#index` is already scoped to `current_user`; keep the summary on `current_user.catches` and never take a user id from params.
- The e2e test is a journey in `e2e/journeys.spec.ts` (CI only): a fresh angler logs two catches of one species (one with a length) and one of another species with no size through the form, then opens the section and sees `Your species · 2`, the measured row with its best and the `No size logged yet` row. It cannot go in `e2e/pages.spec.ts`: that file also runs against production after each deploy as the smoke account, which has no catches and has `personal_bests` off. No seed change.
- Keep `CatchesController` under `Metrics/ClassLength`: one line in `index` calling a private method or the service, nothing more.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: revise (round 1): 1) 7 criteria, cap 6: fold 5 (no catches, no section) into 1. 2) Drop the `docs/feature_flags.yml` edit from Design decisions and Notes/Files (gate_integrity); S2F-150's entry lists `_species_summary.html.erb` and `index.html.erb`. 3) Replace "Admin metric: DEFERRED (see S2F-150)" in Out of scope with the metric card id once carded. Otherwise sound: owner-scoped on current_user.catches, no spot fields, fixed queries, real Verify paths, date format matches _catch.html.erb, fish_id is NOT NULL so the species count is clean.
- 2026-12-21 refiner: round 2: 6 criteria (no-catches case folded into 1); `docs/feature_flags.yml` dropped from decisions and files (S2F-150's entry lists this card's files); metric linked to S2F-153; summary skipped on catches-frame paging requests; e2e is a CI-only journey (pages.spec.ts also runs against production as the smoke account, flag off), no seed change.
- 2026-12-21 judge: approve (gate 1 round 2): round-1 fixes 1 to 3 landed (6 criteria with no-catches folded into 1; no docs/feature_flags.yml edit, S2F-150's entry lists `app/views/catches/{index,_species_summary}.html.erb`; metric is S2F-153). Owner-only on current_user.catches, no spot fields; flag class ui unaffected by the S2F-152 ruling (this list is never shown to others). hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/403 (branch `card/S2F-151-your-species-list`, head 2f39b84b)
- Quick checks (2026-12-22): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` ok, `bin/changed-lines-coverage --only ruby` 12/12 lines and 8/8 arms, `bin/app-map --check` OK. The specs I added pass at SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (35 examples each). No `app/javascript/` change, so `yarn test` was not needed (it ran inside verify --fast and passed).
- CI gate: green on 2f39b84b (2026-12-22). On 6347e8e8 it was red: in Playwright e2e, the journey "logbook: a private catch stays private ..." failed at desktop and mobile with a strict-mode violation. The section reused the catch form's `.m3-catch-details__summary` class, so `logCatchThroughForm` matched two summaries. I fixed it in 2f39b84b: the section has its own `m3-species-summary*` classes, and a request-spec assertion checks that none of the form's classes appear on the logbook. The catch-form journeys (logbook, personal bests, smart catch form, spot patterns) then passed locally on both projects.
- Red first (commits 9c3c785b specs, 01700659 e2e, before code 6347e8e8):
  - `bin/rspec spec/services/personal_bests_spec.rb -e species_summary`: all 7 `#species_summary ...` examples failed with `NoMethodError: undefined method 'species_summary' for an instance of PersonalBests`
  - `bin/rspec spec/requests/catches_spec.rb -e 'Your species'`: "GET /catches shows Your species with the count of distinct species across all pages" failed with `expected nil.present? to be truthy`; the rows/link/only-current-user/never-names-a-spot/many-species examples failed with `NoMethodError` on `section.css` (no `details#your_species`); "GET /catches?page=2 as a frame request ..." failed with `NoMethodError` on the summary (no section on the direct page-2 visit)
  - The no-catches, `/catches/:id`, feed/discover, profile and flag-off examples assert absence, so they hold without the code (I did not rerun them alone before the code). They guard criteria 1, 4 and 6 against regressions.
  - `bin/e2e e2e/journeys.spec.ts -g "Your species lists"`: both projects failed with `locator('details#your_species').locator('summary') ... element(s) not found` after the three catches were logged
- bin/e2e (after the code): "personal bests: Your species lists each species with its best catch" passed at desktop and mobile. S2F-150's "personal bests: a bigger crappie ..." journey still passes on both.
- Files: `app/services/personal_bests.rb` (new `SpeciesRow`, `.species_summary_for` and `#species_summary`, added as one block at the end of the class), `app/controllers/catches_controller.rb` (one line in `index`; `set_catch` made endless to stay at 100 lines for ClassLength), `app/views/catches/index.html.erb`, `app/views/catches/_species_summary.html.erb` (new), `app/assets/stylesheets/components/_species_summary.scss` (new, imported in `application.scss`; the card said no new SCSS unless needed, and it was needed to avoid the class collision above), `spec/services/personal_bests_spec.rb`, `spec/requests/catches_spec.rb`, `spec/requests/profiles_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml` (catches summary + notes; the partial is covered by `app/views/catches/**`)
- For the reviewer:
  - One query, not two. `#species_summary` reuses `PersonalBests.winners` over all of the owner's catches, not only measured ones. `ORDER_SQL`'s NULLS LAST puts unmeasured catches last, so the rank-1 row is the measured winner when one exists, and `measured` is then the catch count. Species names come from a join, ordered by `LOWER(fishes.name)`. `SpeciesRow` blanks best/length/weight/date when the winner is unmeasured.
  - The gate lives in `PersonalBests.species_summary_for` (flag on and `catches.load.any?`; the load is the page the view renders anyway). The controller adds `unless turbo_frame_request?`. That skips the list on any frame request, a little broader than the card's "the catches frame". The list sits outside every frame, so Turbo would throw it away on any frame request.
  - I edited S2F-150's request example "GET /catches with 20 catches across 5 species raises no N+1". It still asserts one ranking query for the chips, but now excludes the summary's query, which joins fishes. It does not weaken the check.
  - The summary has an aria-hidden `emoji_events` icon. Specs read the summary text without it.
  - Overlap with S2F-152: my `personal_bests.rb` additions are a self-contained block at the end of the class. My `catches_spec.rb` examples are a new `describe 'Your species'` just before `GET /catches/:id (visibility)`.
