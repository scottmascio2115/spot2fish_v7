---
id: S2F-083
title: Anglers can mark a saved spot "Want to try" and filter My Spots to their scouting list
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-051
branch: card/S2F-083-want-to-try-spots
depends_on: [S2F-074]   # one migration in flight: S2F-074 (approved, touches_schema) goes first; start only once it is released and no other touches_schema card is past approved
touches_schema: true    # one additive column: spots.want_to_try boolean, default false, not null (no index, no backfill)
ios: false
flag: want_to_try_spots
hard_stop: []           # the one new docs/feature_flags.yml entry is off, class ui: inside the NewFlagEntries exemption
overlaps: [S2F-074, S2F-073, S2F-084, S2F-085]   # S2F-074: db/schema.rb + one-migration-in-flight; S2F-073: script/upgrade_path/verify_data.rb (NEW_COLUMNS) and its spec; S2F-084/085: same flag and app/services/want_to_try.rb. I-053's cards (reserved S2F-089..S2F-092) also add a migration and touch app/views/spots/show.html.erb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
I-051 (Scott picked it, work/decisions.md 2026-12-17 22:27Z). In winter most open-water anglers
scout new water from satellite imagery and keep a short list of places to try. In Spot2fish
every saved spot looks like a place you have fished, so anglers either don't save scouting pins
or mix them in with proven spots (which also muddies "What works here"). This card lets the
owner mark a spot "Want to try" on the spot form, shows a chip on their own spot card, and adds
a "Want to try" filter to My Spots. The mark is owner-only. Clearing it on the first catch is
S2F-084; the /admin count is S2F-085.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With `want_to_try_spots` on, an angler creating a spot on the web form ticks "Haven't fished it yet (want to try)" and saves; their new card in My Spots and the spot's own page show a "Want to try" chip. Editing the spot and unticking the box removes the chip; a spot saved without ticking it never shows the chip.
   Verify: e2e: `e2e/journeys.spec.ts` "want to try: mark a spot from home and filter my list" · integration: `spec/requests/want_to_try_spec.rb` "create saves want_to_try when ticked", "update clears want_to_try when unticked (hidden 0 field)", "create without the box saves false" · unit: `spec/services/want_to_try_spec.rb` "chip? is true only for an owner with the flag on and a marked spot"
2. On My Spots, a "Want to try" filter chip lists only the angler's own marked spots (newest first, search and sort still apply, pagination keeps the filter); tapping it again (or "All") shows every spot. With no marked spots the filtered list shows "No want-to-try spots yet" with a "New Spot" link, never the first-spot empty state.
   Verify: e2e: `e2e/journeys.spec.ts` "want to try: mark a spot from home and filter my list" · integration: `spec/requests/want_to_try_spec.rb` "mine filter lists only own marked spots", "mine filter keeps q and sort", "mine filter with none marked shows its own empty state", "public tab ignores the filter param"
3. The mark is never shown to anyone but the spot's owners: a follower viewing a shared want-to-try spot, any member viewing it public (spot page, Public Spots tab, feed, trip page), and signed-out visitors on `/fishing-spots` pages see no chip and no "want to try" text; the owner's own spot card in the feed and on a trip page shows no chip either.
   Verify: integration: `spec/requests/want_to_try_spec.rb` "shared viewer sees no chip on the spot page", "public spot shows no chip on the public tab, feed and trip page", "owner's card in the feed shows no chip", "public directory and spot page never mention want to try"
4. With the flag off for the angler: the form has no checkbox, a `spot[want_to_try]` param sent anyway is ignored on create and update (the stored value is unchanged), no chip shows, and `?filter=want_to_try` gives the plain My Spots list. The quick-rename form on the spot page (name only) never changes the mark.
   Verify: integration: `spec/requests/want_to_try_spec.rb` "flag off: no checkbox, param ignored on create and update", "flag off: filter param ignored", "quick rename leaves want_to_try unchanged" · unit: `spec/services/want_to_try_spec.rb` "enabled? reads want_to_try_spots"
5. Spots pages keep `authenticate_user!` and `ensure_eula!`; My Spots with the filter runs no N+1.
   Verify: integration: `spec/requests/want_to_try_spec.rb` "filter redirects a guest to sign in", "filter sends a user without terms to the EULA page", "mine filter with 3 marked spots passes prosopite"
6. The migration only adds `spots.want_to_try` (boolean, default false, not null); existing spots read false, and the release production runs (`db/rollback_safety.yml`) works against the migrated schema.
   Verify: `bin/migration-guard` and the `Rollback safety` workflow · unit: `spec/migrations/add_want_to_try_to_spots_spec.rb` "adds want_to_try false not null and existing rows read false" · `spec/upgrade_path/verify_data_spec.rb` (the migrated spots table gains `want_to_try` = false)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Migration `db/migrate/<ts>_add_want_to_try_to_spots.rb`: copy the shape of `20261213100000_add_welcome_back_seen_at_to_users.rb` (`DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`, `with_lock_retries { add_column :spots, :want_to_try, :boolean, default: false, null: false, if_not_exists: true }`, `down` removes it with `if_exists: true`). A constant default is metadata-only on Postgres. No index (the filter is on one angler's own spots; the admin count in S2F-085 scans a table of ~10k rows), no backfill. Commit `db/schema.rb`.
- Upgrade path: add `'spots' => { 'want_to_try' => false }` to `NEW_COLUMNS` in `script/upgrade_path/verify_data.rb` and the matching `add_column(migrated, 'spots', 'want_to_try', false)` in `spec/upgrade_path/verify_data_spec.rb` (the S2F-062 precedent; no other change to those files).
- All flag reads and the owner rule live in one new module, `app/services/want_to_try.rb` (`WantToTry`): `enabled?(user)` = `FeatureFlag.enabled?(:want_to_try_spots, user)`; `chip?(user, spot)` = `enabled?(user) && spot.want_to_try? && spot.owned_by?(user)`; `filter(scope, param)` returns `scope.where(want_to_try: true)` when `param == 'want_to_try'`, else `scope`. No other file calls `FeatureFlag.enabled?(:want_to_try_spots, ...)` (S2F-084 and S2F-085 reuse this module, so the registry entry never needs editing).
- Owners = `spot.owned_by?` (co-owners via `user_spots` included). The mark lives on the spot row, so co-owners share it.
- `SpotsController#spot_params`: permit `:want_to_try` only when `WantToTry.enabled?(current_user)`; otherwise `except(:want_to_try)`. A form that does not send the key (quick rename) leaves the value alone. `quick` (GPS one-tap) never sets it.
- Form: inside `spots/_form.html.erb`, only when `WantToTry.enabled?(current_user)`, render `hidden_field_tag 'spot[want_to_try]', '0', id: nil` immediately followed by `f.md_checkbox :want_to_try, "Haven't fished it yet (want to try)"`, placed after the visibility block and before "Pin catches". The hidden `0` is required: `md-checkbox` sends nothing when unticked, so without it an edit could never clear the mark. Use `md_checkbox` (no new switch component).
- Chip: in `spots/_spot.html.erb`, next to the visibility badge line, render `<span class="m3-chip m3-chip--primary">` with `m3_icon('explore')` (already in the Material Symbols subset; `flag` is avoided because the report button reads as a flag) and text "Want to try", only when `local_assigns.fetch(:want_to_try_chip, false) && WantToTry.chip?(current_user, spot)`. Callers that pass `want_to_try_chip: true`: `spots/_spots_partial.html.erb` (only when `@tab == 'mine'`), `spots/show.html.erb`, `spots/create.turbo_stream.erb`, `spots/update.turbo_stream.erb`. `feed/_item.html.erb`, `trips/show.html.erb` and `trips/_trip.html.erb` are not edited, so the default `false` keeps the chip off the feed and trips (idea: "never ... in the feed").
- Filter: `index` applies `WantToTry.filter(scope, params[:filter])` only when `@tab == 'mine'` and `WantToTry.enabled?(current_user)`; set `@filter = 'want_to_try'` in that case. The chips are two links under the search row, Mine tab and flag on only: "All" (`spots_path`) and "Want to try" (`spots_path(filter: 'want_to_try')`), styled `m3-chip`, the active one `m3-chip--primary` with `aria-current="true"`. The search form adds `hidden_field_tag :filter, @filter` when `@filter` is set. Pagination keeps it (Kaminari carries query params).
- Empty state: when `@filter` is set and the list is empty with no `q`, render a new `spots/_want_to_try_empty.html.erb` ("No want-to-try spots yet. Mark a spot you haven't fished from the spot form." plus a `m3-btn m3-btn--tonal` "New Spot" link to `new_spot_path`) instead of `spots/empty_state`.
- Flag registry: append one entry after `trip_form_without_emails` in `docs/feature_flags.yml`, nothing else in the file touched: `want_to_try_spots`, `added` = the merge date, summary "Want to try mark on own spots: form checkbox, owner-only chip, My Spots filter; cleared on the first catch (S2F-083, S2F-084).", `class: ui`, code: `app/services/want_to_try.rb`, `app/controllers/spots_controller.rb`, `app/views/spots/_form.html.erb`, `app/views/spots/_spot.html.erb`, `app/views/spots/index.html.erb`, `app/controllers/catches_controller.rb`, `app/controllers/bite_mode_controller.rb`; metric: "/admin Want to try panel (S2F-085), required before want_to_try_spots goes past admins". Never set `FEATURE_WANT_TO_TRY_SPOTS` outside tests in this PR.
- `docs/app_map.yml` `spots`: add `app/services/want_to_try.rb`, the migration, the new partial (already under `app/views/spots/**`), `spec/services/want_to_try_spec.rb`, `spec/requests/want_to_try_spec.rb`, `spec/migrations/add_want_to_try_to_spots_spec.rb`; one sentence in the summary and a notes line ("want_to_try: owner-only mark, all flag reads in WantToTry; chip only where callers pass want_to_try_chip: true").

## Out of scope
- Clearing the mark on a catch and the "First catch at a spot from your list" message (S2F-084).
- The /admin count (S2F-085).
- DEFERRED (I-051 Slice 2, not carded): "Plan a trip from your list" (pick want-to-try spots, land on a new trip with them pre-selected). Card it after S2F-084 ships.
- Ranking or naming the list (onX-style "5 to 8 ranked spots"), a separate list model, or any change to "What works here".
- The iOS MapKit picker and any Swift change (the checkbox is plain HTML in the shell's web form).
- Changing `Spot.publicly_listed`, the public directory, the sitemap or the feed composition.

## Notes for the developer
- Files: `db/migrate/<ts>_add_want_to_try_to_spots.rb`, `db/schema.rb`, `app/services/want_to_try.rb` (new), `app/controllers/spots_controller.rb`, `app/views/spots/{_form,_spot,_spots_partial,index,show,create.turbo_stream,update.turbo_stream,_want_to_try_empty}.html.erb`, maybe `app/assets/stylesheets/components/_chip.scss` (reuse existing classes first), `docs/feature_flags.yml`, `docs/app_map.yml`, `script/upgrade_path/verify_data.rb`, `spec/upgrade_path/verify_data_spec.rb`, specs above, `e2e/journeys.spec.ts`.
- Invariants: spot privacy (the mark is owner data: never in a view a non-owner gets, never on `publicly_listed` surfaces, never in data attributes or JSON; coordinates untouched, keep `display_lat/long`); `ensure_eula!` and `authenticate_user!` unchanged; N+1: `chip?` calls `owned_by?`, which reads the preloaded `users` on the index (`includes(... users: ...)`), so no new query per card; prosopite must stay quiet on the filtered list. Feed seed/anchor determinism and Skipper caps are not touched.
- One migration in flight: before starting, check no other card with `touches_schema: true` is past `approved` (S2F-074 and I-053's spot_reports card are the likely ones).
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` (or set `FEATURE_WANT_TO_TRY_SPOTS`) for the off cases.
- The journey: sign in, New Spot, name it, tick the box, save, see the chip on the card, open the "Want to try" chip filter and see only that spot, edit and untick, see it leave the filtered list.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
