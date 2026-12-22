---
id: S2F-083
title: Anglers can mark a saved spot "Want to try" and filter My Spots to their scouting list
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-051
branch: card/S2F-083-want-to-try-spots
depends_on: []   # schema lane: S2F-074 cannot start before ~12-22 (waits on S2F-072 + trip_form_without_emails soak); agreed with the tech-debt thread 2026-12-19 06:32Z that 083 goes first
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
risk: auto_merge/high
pr: 352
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/352 (branch `card/S2F-083-want-to-try-spots`, head bfae6f1, based on main d5ca091)
- Quick checks (2026-12-19), all passed: `bin/verify --fast` (2463 examples, 0 failures; Vitest 55 passed), `bin/lint` (erb_lint, ESLint, tsc, migration guard: "pass (1 migration(s))"), `bin/tests-accompany-code --base origin/main` ok, `bin/changed-lines-coverage --only ruby` 17/17 lines and 8/8 arms, `bin/app-map --check` OK, `spec/agent_loop/flag_registry_spec.rb` green, `spec/migrations` + `spec/routing` + `spec/factories_spec.rb` 1061 examples, 0 failures. New specs also green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (70 examples each).
- CI gate: green on head bfae6f1 (2026-12-19). It was red on the first head 25a91e9: `spec/requests/template_digests_spec.rb` failed with "Couldn't find template for digesting: filters/filter", because the digestor read `render @filter ? ... : ...` in `spots/index` as rendering a record. Fixed in bfae6f1 with an if/else around two plain renders.
- Red first (commit 99d2a96, before any code):
  - `bin/rspec spec/services/want_to_try_spec.rb` -> `NameError: uninitialized constant WantToTry`
  - `bin/rspec spec/requests/want_to_try_spec.rb` -> 25 of 25 failed: `ActiveModel::MissingAttributeError: can't write unknown attribute 'want_to_try'` / `NoMethodError: undefined method 'want_to_try' for an instance of Spot`
  - `bin/rspec spec/migrations/add_want_to_try_to_spots_spec.rb` -> 3 of 3 failed: `db/migrate/*_add_want_to_try_to_spots.rb is missing`
  - `bin/rspec spec/upgrade_path/verify_data_spec.rb` -> 18 failed: `spots: unexpected new column(s) want_to_try; add them to NEW_COLUMNS with the value existing rows get`
  - `bin/e2e e2e/journeys.spec.ts -g "want to try"` -> both viewports failed at the "Haven't fished it yet (want to try)" checkbox click (no checkbox on the form)
- bin/e2e: `-g "want to try"` 2 passed (desktop + mobile); regression run of `-g "spots:|trips: create"` 6 passed.
- Files: `db/migrate/20261219100000_add_want_to_try_to_spots.rb`, `db/schema.rb`, `app/services/want_to_try.rb` (new), `app/controllers/spots_controller.rb`, `app/views/spots/{_form,_spot,_spots_partial,index,show,_want_to_try_empty(new)}.html.erb`, `app/views/spots/{create,update}.turbo_stream.erb`, `script/upgrade_path/verify_data.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`; specs `spec/services/want_to_try_spec.rb`, `spec/requests/want_to_try_spec.rb`, `spec/migrations/add_want_to_try_to_spots_spec.rb`, `spec/upgrade_path/verify_data_spec.rb`, `e2e/journeys.spec.ts`.
- For the reviewer:
  - `SpotsController`: the permit list moved into a `SPOT_ATTRIBUTES` constant, and index's query chain moved into `listed_spots`. Both changes were only to satisfy RuboCop Metrics. `filtered` sets `@filter` only on the Mine tab with the flag on.
  - The filter chip and the card chip both carry the text "Want to try". Specs find the card chip inside `#spot_<id> .m3-spot-card`.
  - Spot lists sort by id, not created_at, so specs rely on creation order. I fixed my first red-run assumption (created_at) and a wrong feed path in the feat commit, together with the RuboCop tidy-ups to the specs.
  - `_want_to_try_empty`'s "New Spot" link opens inside the `new_spot` frame, the same way `_empty_state`'s link does.
  - The migration was run against the shared dev database once and then rolled back (that also checks it reverses), so other worktrees' schema dumps don't pick up the column. The test DB `spot2fish_test_s2f083` has it.
  - `spec/system/spots_spec.rb` can't run in this sandbox (ChromeDriver only supports Chrome 147; the browser does not start). CI runs it.
  - Flag registry `added` is 2026-12-19 (the PR date). The card says to use the merge date, so change it if the merge falls on a later day.

## Review
History: round 1 approve on bfae6f1 (0 findings). Round 2 (this one): re-review after a not-clean catch-up onto main f4af409 (S2F-092, S2F-091).

Verdict: approve

Catch-up: old `d5ca091..5307068` (round-1 head bfae6f1 plus QA's f178d9f and 5307068), new `f4af4090c762545c6b211d19b6912b2f13ceda82..96075117157c4ab3b1e385cae61abf85133ed752`. `bin/catch-up-check` says not clean for three reasons: the merge conflicted in `docs/app_map.yml`, and main also changed `app/views/spots/show.html.erb` and `e2e/journeys.spec.ts`. Because it is not clean, this is a full re-review and not an identity check.
- Per-file comparison of the card's diff before and after, with `index` and hunk-header lines ignored: every file is identical except `docs/app_map.yml`. In that file, the card's added and removed lines are identical and in the same order. Only their position changed: the want-to-try summary lines now come after the S2F-090/091 bite-report summary, and the routes line keeps main's bite-report routes and adds `/spots?filter=want_to_try`. Main's S2F-089/091 entries and the card's service, migration, specs and notes are all still there.
- `spots/show.html.erb` at 9607511 keeps both sides. The card's single change is `render 'spots/spot', spot: @spot, want_to_try_chip: true`. Main's `spot_reports/form`, `spot_reports/crew` (`SpotReport.crew_recent ... .includes(user: { avatar_attachment: :blob })`) and `spot_reports/own_list` block is still inside `FeatureFlag.enabled?(:spot_bite_reports, ...)`.
- Interaction: the chip and the crew panel are separate partials that share no state. The chip is drawn only inside the spot card, and only when `want_to_try_chip` is passed and `WantToTry.chip?` holds (flag on, `spot.want_to_try?`, `spot.owned_by?(user)`). The owner therefore sees both the chip and the crew panel. A non-owner who sees the crew panel (a follower of the reporter) still fails `owned_by?`, so the chip is never shown to them. `spot_reports/_crew` renders no spot card. No spot_reports stream re-renders `spots/_spot`. The feed and trip renders still leave out `want_to_try_chip`.
- `e2e/journeys.spec.ts` auto-merged. The card's journey hunk (want-to-try, lines ~472-537) is byte-identical to before, and main's bite-report journeys are untouched.
- QA commits f178d9f and 5307068 add tests only (`spec/requests/want_to_try_spec.rb`, `spec/requests/spots_spec.rb`), and none of them is loosened. The changed selector in the `spots_spec.rb` edit example restricts the match to `name="spot[catch_ids][]"` boxes, because the new want-to-try box also has `value="1"`. It also adds `not_to be_nil` guards, which makes the test stricter.
- `CI gate` on 96075117157c4ab3b1e385cae61abf85133ed752: completed, success (REST check-runs). Locally, on `spot2fish_test_s2f083_review` at 9607511: `spec/requests/want_to_try_spec.rb`, `spec/requests/spot_reports_crew_spec.rb` and `spec/services/want_to_try_spec.rb` ran 68 examples with 0 failures.
- Every check from round 1 (criteria, privacy, migration, flag, N+1, test-first, scope, untrusted input) is unchanged, because the card's code diff is identical. Nothing under `.github/`, `script/ci/` or `bin/ci-*` changed.

Findings: none.

Optional:
- No spec covers the owner seeing the chip and a crew bite report on the same page. The partials are independent, so this is not needed, but one request example with both flags on would protect against a future layout change.
- Round-1 nits still apply: bump `docs/feature_flags.yml` `added:` to the merge date, and prefer `feed_path(type: 'my_spots')` over the legacy `spots`.

Review-only principles: 1 ok · 2 n/a · 3 ok · 4 n/a · 5 ok · 6 n/a · 7 n/a · 8 ok · 9 ok · 10 ok (chip is owner-only display, crew panel's Block/Reportable paths untouched) · 11 ok · 12 ok

## QA
History: round 1 (this one), 2026-12-19, head bfae6f1 -> f178d9f (QA tests only).
Round 2 (risk gaps), 2026-12-19, head f178d9f -> 5307068 (tests only): closed request_spec_not_updated with 4 examples in `spec/requests/spots_spec.rb` (GET /spots ?filter=want_to_try with the flag on and off for the angler; PATCH /spots/:id want_to_try saved with it on, ignored with it off). Each one fails under a matching controller mutation, and the flag-on pair also fails on main's controller. Also fixed a latent flake this PR introduced: the existing "checks only the catches already pinned" example matched the new `spot[want_to_try]` box (value="1") whenever the pinned catch got id 1 (reproduced by resetting `catches_id_seq`). Its selector is now limited to `spot[catch_ids][]`, which only tightens it, and it still fails if the catch box is never checked. Ran: rubocop on the spec (clean), SPEC_CLOCK x4 (57/57), `bin/spec-for --no-system` (2474, 0 failures), `bin/verify --fast` (passed). `bin/risk-score`: auto_merge (tier high, 60 points, 100% changed lines).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Form checkbox marks/unmarks; chip on own card + spot page; unticked never shows it | pass | `spec/requests/want_to_try_spec.rb` "create saves want_to_try when ticked", "update clears ... (hidden 0 field)", "create without the box saves false", "the turbo-stream answers ... carry the chip"; e2e "want to try: mark a spot from home and filter my list" 2 passed (desktop + mobile, `bin/e2e`); manual on dev server :3083 at 1280 and 390 wide: tick -> streamed card chip -> show chip -> edit untick -> chip gone (`/tmp/qa083/shots/{desktop,phone}-{2-form-ticked,3-created-card,4-show,6-filtered-after-untick}.png`); QA: failed-validation create re-renders with the box still ticked |
| 2 | My Spots filter: own marked only, newest first, q/sort/pagination, All, own empty state | pass | request specs "mine filter lists only own marked spots", "mine filter keeps q and sort", "pagination keeps the filter", "mine filter with none marked shows its own empty state", "public tab ignores the filter param"; QA: "an unknown filter value gives the plain list", "co-owner's My Spots lists the shared mark under the filter", "search misses -> no first-spot empty state"; manual filter + `q` + `sort=oldest`, in-filter search (`/tmp/qa083/shots/*-5-filtered.png`) |
| 3 | Never shown to non-owners; never in feed/trip, even for the owner | pass | request specs "shared viewer sees no chip", "public spot shows no chip on the public tab, feed and trip page", "owner's card in the feed shows no chip", "public directory ... never mention"; QA: "admin viewing an angler's marked public spot sees no chip", "a stranger cannot set or clear the mark" (redirect + "Record not found", turbo 404, value unchanged), "a shared viewer cannot clear the mark"; manual as QA Friend: /spots/509 (shared), /spots/510 (public), Public tab (+filter param), /feed, /feed?type=public_spots, /trips/2, /discover all free of "want to try"; owner /feed, /feed?type=my_spots, /trips, /trips/2 chip count 0; signed out /fishing-spots + public spot page clean. No JSON/data attribute carries the column (only `PublicSpotsController` markers JSON, built field by field) |
| 4 | Flag off: no checkbox, param ignored, no chip, filter ignored; quick rename keeps mark | pass | request specs "flag off: no checkbox, param ignored on create and update", "flag off: filter param ignored", "quick rename leaves want_to_try unchanged", "a one-tap quick mark never sets it"; service "enabled? reads want_to_try_spots"; manual server with `FEATURE_WANT_TO_TRY_SPOTS=off`: /spots, /spots?filter=want_to_try (all 6 cards), /spots/510, new, edit show nothing; one-tap "Mark Spot" FAB (geolocation granted) created "Quick Spot ..." with want_to_try false, no chip |
| 5 | authenticate_user!, ensure_eula!, no N+1 | pass | "filter redirects a guest to sign in", "filter sends a user without terms to the EULA page", "mine filter with 3 marked spots passes prosopite"; manual guest /spots?filter=want_to_try -> /users/sign_in |
| 6 | Migration adds only spots.want_to_try bool default false not null; old release OK | pass | `spec/migrations/add_want_to_try_to_spots_spec.rb` (3), `spec/upgrade_path/verify_data_spec.rb`; `bin/migration-guard`: pass (1 migration); CI "Old release on the new schema" + "Deployed schema migrates to this commit" success on bfae6f1 |

Also: SPEC_CLOCK utc-midnight / month-end / year-end / leap-day, 37 examples each, 0 failures (specs freeze time at 2026-12-10). Mental mutations (flip `@tab == 'mine'`, drop `enabled?`/`owned_by?`/`want_to_try?` from `chip?`, default `want_to_try_chip` true, drop the hidden 0, drop the filter hidden field) each fail a named example. The only one that survives, `want_to_try_chip: @tab == 'mine'` -> `true`, is equivalent: the Public tab excludes own spots and `chip?` requires ownership. PR checks on bfae6f1: Tests accompany code, changed-lines coverage (RSpec), CI gate all green. No `config/mutation.yml` subject touched. Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (2470 examples, 0 failures), `bin/e2e e2e/journeys.spec.ts -g "want to try"` (2 passed). Not run here: `spec/system` (no compatible Chrome in sandbox; CI's RSpec (system) leg is green on bfae6f1). Pushed test-only commit f178d9f (7 examples in `spec/requests/want_to_try_spec.rb`); risk needs re-scoring on the new head.
Cosmetic, not a finding: the "Want to try" filter chip link text is underlined, the "All" chip is not (`/tmp/qa083/shots/phone-5-filtered.png`).

Verdict: pass

## Migrations
Verdict: pass (head f178d9f vs main d5ca091, 2026-12-19). 0 findings.
- Script: `bin/migration-guard --base d5ca091` -> "Migration guard: pass (1 migration(s))", exit 0.
- Manual read of `db/migrate/20261219100000_add_want_to_try_to_spots.rb`: additive boolean, default false, NOT NULL with a default, so code on main keeps working before and after the dyno restart and after a code rollback. Constant default is metadata-only on Postgres. Uses `disable_ddl_transaction!`, `with_lock_retries` and `if_not_exists`/`if_exists`, so it can be re-run. No backfill, no index on an existing table, no column removal.
- Round trip on scratch DB spot2fish_s2f083_migguard (dropped afterwards): schema load of main's schema ok; migrate ok; committed db/schema.rb matches migrate output; rollback STEP=1 ok; rolled-back schema identical to main's apart from the version line; re-migrate ok and schema.rb unchanged. db/schema.rb restored.

## Risk

History: round 1 on f178d9f: more_tests (1 gap, request_spec_not_updated; closed by QA at 5307068). Round 2 (this one) on 9607511.

Verdict: auto_merge
Tier: high. Structural points 60: spot_privacy +20 (spots_controller.rb, spots/_form, spots/_spot), schema +15 (migration 20261219100000, db/schema.rb), size +25 (21 files, 960 lines).
Changed-line coverage: 100.0% (17/17); the high tier needs 95%. Met.
Suite: bin/rspec with system specs excluded (cloud session, no Chrome): 5388 examples, 0 failures, 63 pending; line coverage 97.75%. bin/risk-score exit 0.
CI gate on 9607511: completed, success (system specs rely on it).
Hard stops: none. The new want_to_try_spots entry in docs/feature_flags.yml is off, class ui, inside the new-off-entry exemption.

Gaps: none. My own checks found no further gaps.

## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/352 (branch `card/S2F-083-want-to-try-spots`, head bfae6f1, based on main d5ca091)
- Quick checks (2026-12-19), all passed: `bin/verify --fast` (2463 examples, 0 failures; Vitest 55 passed), `bin/lint` (erb_lint, ESLint, tsc, migration guard: "pass (1 migration(s))"), `bin/tests-accompany-code --base origin/main` ok, `bin/changed-lines-coverage --only ruby` 17/17 lines and 8/8 arms, `bin/app-map --check` OK, `spec/agent_loop/flag_registry_spec.rb` green, `spec/migrations` + `spec/routing` + `spec/factories_spec.rb` 1061 examples, 0 failures. New specs also green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (70 examples each).
- CI gate: green on head bfae6f1 (2026-12-19). It was red on the first head 25a91e9: `spec/requests/template_digests_spec.rb` failed with "Couldn't find template for digesting: filters/filter", because the digestor read `render @filter ? ... : ...` in `spots/index` as rendering a record. Fixed in bfae6f1 with an if/else around two plain renders.
- Red first (commit 99d2a96, before any code):
  - `bin/rspec spec/services/want_to_try_spec.rb` -> `NameError: uninitialized constant WantToTry`
  - `bin/rspec spec/requests/want_to_try_spec.rb` -> 25 of 25 failed: `ActiveModel::MissingAttributeError: can't write unknown attribute 'want_to_try'` / `NoMethodError: undefined method 'want_to_try' for an instance of Spot`
  - `bin/rspec spec/migrations/add_want_to_try_to_spots_spec.rb` -> 3 of 3 failed: `db/migrate/*_add_want_to_try_to_spots.rb is missing`
  - `bin/rspec spec/upgrade_path/verify_data_spec.rb` -> 18 failed: `spots: unexpected new column(s) want_to_try; add them to NEW_COLUMNS with the value existing rows get`
  - `bin/e2e e2e/journeys.spec.ts -g "want to try"` -> both viewports failed at the "Haven't fished it yet (want to try)" checkbox click (no checkbox on the form)
- bin/e2e: `-g "want to try"` 2 passed (desktop + mobile); regression run of `-g "spots:|trips: create"` 6 passed.
- Files: `db/migrate/20261219100000_add_want_to_try_to_spots.rb`, `db/schema.rb`, `app/services/want_to_try.rb` (new), `app/controllers/spots_controller.rb`, `app/views/spots/{_form,_spot,_spots_partial,index,show,_want_to_try_empty(new)}.html.erb`, `app/views/spots/{create,update}.turbo_stream.erb`, `script/upgrade_path/verify_data.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`; specs `spec/services/want_to_try_spec.rb`, `spec/requests/want_to_try_spec.rb`, `spec/migrations/add_want_to_try_to_spots_spec.rb`, `spec/upgrade_path/verify_data_spec.rb`, `e2e/journeys.spec.ts`.
- For the reviewer:
  - `SpotsController`: the permit list moved into a `SPOT_ATTRIBUTES` constant, and index's query chain moved into `listed_spots`. Both changes were only to satisfy RuboCop Metrics. `filtered` sets `@filter` only on the Mine tab with the flag on.
  - The filter chip and the card chip both carry the text "Want to try". Specs find the card chip inside `#spot_<id> .m3-spot-card`.
  - Spot lists sort by id, not created_at, so specs rely on creation order. I fixed my first red-run assumption (created_at) and a wrong feed path in the feat commit, together with the RuboCop tidy-ups to the specs.
  - `_want_to_try_empty`'s "New Spot" link opens inside the `new_spot` frame, the same way `_empty_state`'s link does.
  - The migration was run against the shared dev database once and then rolled back (that also checks it reverses), so other worktrees' schema dumps don't pick up the column. The test DB `spot2fish_test_s2f083` has it.
  - `spec/system/spots_spec.rb` can't run in this sandbox (ChromeDriver only supports Chrome 147; the browser does not start). CI runs it.
  - Flag registry `added` is 2026-12-19 (the PR date). The card says to use the merge date, so change it if the merge falls on a later day.

## Review
History: round 1 approve on bfae6f1 (0 findings). Round 2 (this one): re-review after a not-clean catch-up onto main f4af409 (S2F-092, S2F-091).

Verdict: approve

Catch-up: old `d5ca091..5307068` (round-1 head bfae6f1 plus QA's f178d9f and 5307068), new `f4af4090c762545c6b211d19b6912b2f13ceda82..96075117157c4ab3b1e385cae61abf85133ed752`. `bin/catch-up-check` says not clean for three reasons: the merge conflicted in `docs/app_map.yml`, and main also changed `app/views/spots/show.html.erb` and `e2e/journeys.spec.ts`. Because it is not clean, this is a full re-review and not an identity check.
- Per-file comparison of the card's diff before and after, with `index` and hunk-header lines ignored: every file is identical except `docs/app_map.yml`. In that file, the card's added and removed lines are identical and in the same order. Only their position changed: the want-to-try summary lines now come after the S2F-090/091 bite-report summary, and the routes line keeps main's bite-report routes and adds `/spots?filter=want_to_try`. Main's S2F-089/091 entries and the card's service, migration, specs and notes are all still there.
- `spots/show.html.erb` at 9607511 keeps both sides. The card's single change is `render 'spots/spot', spot: @spot, want_to_try_chip: true`. Main's `spot_reports/form`, `spot_reports/crew` (`SpotReport.crew_recent ... .includes(user: { avatar_attachment: :blob })`) and `spot_reports/own_list` block is still inside `FeatureFlag.enabled?(:spot_bite_reports, ...)`.
- Interaction: the chip and the crew panel are separate partials that share no state. The chip is drawn only inside the spot card, and only when `want_to_try_chip` is passed and `WantToTry.chip?` holds (flag on, `spot.want_to_try?`, `spot.owned_by?(user)`). The owner therefore sees both the chip and the crew panel. A non-owner who sees the crew panel (a follower of the reporter) still fails `owned_by?`, so the chip is never shown to them. `spot_reports/_crew` renders no spot card. No spot_reports stream re-renders `spots/_spot`. The feed and trip renders still leave out `want_to_try_chip`.
- `e2e/journeys.spec.ts` auto-merged. The card's journey hunk (want-to-try, lines ~472-537) is byte-identical to before, and main's bite-report journeys are untouched.
- QA commits f178d9f and 5307068 add tests only (`spec/requests/want_to_try_spec.rb`, `spec/requests/spots_spec.rb`), and none of them is loosened. The changed selector in the `spots_spec.rb` edit example restricts the match to `name="spot[catch_ids][]"` boxes, because the new want-to-try box also has `value="1"`. It also adds `not_to be_nil` guards, which makes the test stricter.
- `CI gate` on 96075117157c4ab3b1e385cae61abf85133ed752: completed, success (REST check-runs). Locally, on `spot2fish_test_s2f083_review` at 9607511: `spec/requests/want_to_try_spec.rb`, `spec/requests/spot_reports_crew_spec.rb` and `spec/services/want_to_try_spec.rb` ran 68 examples with 0 failures.
- Every check from round 1 (criteria, privacy, migration, flag, N+1, test-first, scope, untrusted input) is unchanged, because the card's code diff is identical. Nothing under `.github/`, `script/ci/` or `bin/ci-*` changed.

Findings: none.

Optional:
- No spec covers the owner seeing the chip and a crew bite report on the same page. The partials are independent, so this is not needed, but one request example with both flags on would protect against a future layout change.
- Round-1 nits still apply: bump `docs/feature_flags.yml` `added:` to the merge date, and prefer `feed_path(type: 'my_spots')` over the legacy `spots`.

Review-only principles: 1 ok · 2 n/a · 3 ok · 4 n/a · 5 ok · 6 n/a · 7 n/a · 8 ok · 9 ok · 10 ok (chip is owner-only display, crew panel's Block/Reportable paths untouched) · 11 ok · 12 ok

## QA
History: round 1 (this one), 2026-12-19, head bfae6f1 -> f178d9f (QA tests only).
Round 2 (risk gaps), 2026-12-19, head f178d9f -> 5307068 (tests only): closed request_spec_not_updated with 4 examples in `spec/requests/spots_spec.rb` (GET /spots ?filter=want_to_try with the flag on and off for the angler; PATCH /spots/:id want_to_try saved with it on, ignored with it off). Each one fails under a matching controller mutation, and the flag-on pair also fails on main's controller. Also fixed a latent flake this PR introduced: the existing "checks only the catches already pinned" example matched the new `spot[want_to_try]` box (value="1") whenever the pinned catch got id 1 (reproduced by resetting `catches_id_seq`). Its selector is now limited to `spot[catch_ids][]`, which only tightens it, and it still fails if the catch box is never checked. Ran: rubocop on the spec (clean), SPEC_CLOCK x4 (57/57), `bin/spec-for --no-system` (2474, 0 failures), `bin/verify --fast` (passed). `bin/risk-score`: auto_merge (tier high, 60 points, 100% changed lines).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Form checkbox marks/unmarks; chip on own card + spot page; unticked never shows it | pass | `spec/requests/want_to_try_spec.rb` "create saves want_to_try when ticked", "update clears ... (hidden 0 field)", "create without the box saves false", "the turbo-stream answers ... carry the chip"; e2e "want to try: mark a spot from home and filter my list" 2 passed (desktop + mobile, `bin/e2e`); manual on dev server :3083 at 1280 and 390 wide: tick -> streamed card chip -> show chip -> edit untick -> chip gone (`/tmp/qa083/shots/{desktop,phone}-{2-form-ticked,3-created-card,4-show,6-filtered-after-untick}.png`); QA: failed-validation create re-renders with the box still ticked |
| 2 | My Spots filter: own marked only, newest first, q/sort/pagination, All, own empty state | pass | request specs "mine filter lists only own marked spots", "mine filter keeps q and sort", "pagination keeps the filter", "mine filter with none marked shows its own empty state", "public tab ignores the filter param"; QA: "an unknown filter value gives the plain list", "co-owner's My Spots lists the shared mark under the filter", "search misses -> no first-spot empty state"; manual filter + `q` + `sort=oldest`, in-filter search (`/tmp/qa083/shots/*-5-filtered.png`) |
| 3 | Never shown to non-owners; never in feed/trip, even for the owner | pass | request specs "shared viewer sees no chip", "public spot shows no chip on the public tab, feed and trip page", "owner's card in the feed shows no chip", "public directory ... never mention"; QA: "admin viewing an angler's marked public spot sees no chip", "a stranger cannot set or clear the mark" (redirect + "Record not found", turbo 404, value unchanged), "a shared viewer cannot clear the mark"; manual as QA Friend: /spots/509 (shared), /spots/510 (public), Public tab (+filter param), /feed, /feed?type=public_spots, /trips/2, /discover all free of "want to try"; owner /feed, /feed?type=my_spots, /trips, /trips/2 chip count 0; signed out /fishing-spots + public spot page clean. No JSON/data attribute carries the column (only `PublicSpotsController` markers JSON, built field by field) |
| 4 | Flag off: no checkbox, param ignored, no chip, filter ignored; quick rename keeps mark | pass | request specs "flag off: no checkbox, param ignored on create and update", "flag off: filter param ignored", "quick rename leaves want_to_try unchanged", "a one-tap quick mark never sets it"; service "enabled? reads want_to_try_spots"; manual server with `FEATURE_WANT_TO_TRY_SPOTS=off`: /spots, /spots?filter=want_to_try (all 6 cards), /spots/510, new, edit show nothing; one-tap "Mark Spot" FAB (geolocation granted) created "Quick Spot ..." with want_to_try false, no chip |
| 5 | authenticate_user!, ensure_eula!, no N+1 | pass | "filter redirects a guest to sign in", "filter sends a user without terms to the EULA page", "mine filter with 3 marked spots passes prosopite"; manual guest /spots?filter=want_to_try -> /users/sign_in |
| 6 | Migration adds only spots.want_to_try bool default false not null; old release OK | pass | `spec/migrations/add_want_to_try_to_spots_spec.rb` (3), `spec/upgrade_path/verify_data_spec.rb`; `bin/migration-guard`: pass (1 migration); CI "Old release on the new schema" + "Deployed schema migrates to this commit" success on bfae6f1 |

Also: SPEC_CLOCK utc-midnight / month-end / year-end / leap-day, 37 examples each, 0 failures (specs freeze time at 2026-12-10). Mental mutations (flip `@tab == 'mine'`, drop `enabled?`/`owned_by?`/`want_to_try?` from `chip?`, default `want_to_try_chip` true, drop the hidden 0, drop the filter hidden field) each fail a named example. The only one that survives, `want_to_try_chip: @tab == 'mine'` -> `true`, is equivalent: the Public tab excludes own spots and `chip?` requires ownership. PR checks on bfae6f1: Tests accompany code, changed-lines coverage (RSpec), CI gate all green. No `config/mutation.yml` subject touched. Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (2470 examples, 0 failures), `bin/e2e e2e/journeys.spec.ts -g "want to try"` (2 passed). Not run here: `spec/system` (no compatible Chrome in sandbox; CI's RSpec (system) leg is green on bfae6f1). Pushed test-only commit f178d9f (7 examples in `spec/requests/want_to_try_spec.rb`); risk needs re-scoring on the new head.
Cosmetic, not a finding: the "Want to try" filter chip link text is underlined, the "All" chip is not (`/tmp/qa083/shots/phone-5-filtered.png`).

Verdict: pass

## Migrations
Verdict: pass (head f178d9f vs main d5ca091, 2026-12-19). 0 findings.
- Script: `bin/migration-guard --base d5ca091` -> "Migration guard: pass (1 migration(s))", exit 0.
- Manual read of `db/migrate/20261219100000_add_want_to_try_to_spots.rb`: additive boolean, default false, NOT NULL with a default, so code on main keeps working before and after the dyno restart and after a code rollback. Constant default is metadata-only on Postgres. Uses `disable_ddl_transaction!`, `with_lock_retries` and `if_not_exists`/`if_exists`, so it can be re-run. No backfill, no index on an existing table, no column removal.
- Round trip on scratch DB spot2fish_s2f083_migguard (dropped afterwards): schema load of main's schema ok; migrate ok; committed db/schema.rb matches migrate output; rollback STEP=1 ok; rolled-back schema identical to main's apart from the version line; re-migrate ok and schema.rb unchanged. db/schema.rb restored.

## Risk

History: round 1 (this one).

Verdict: more_tests
Tier: high. Structural points 55: spot_privacy +20 (spots_controller.rb, spots/_form, spots/_spot), schema +15 (migration 20261219100000, db/schema.rb), size +20 (20 files, 897 lines).
Changed-line coverage: 100.0% (17/17); the high tier needs 95%. Met.
Suite: bin/rspec with system specs excluded (cloud session, no Chrome): 5325 examples, 0 failures, 63 pending; line coverage 97.74%.
CI gate on f178d9f: completed, success (all workflows green, including RSpec (system), Playwright e2e, Old release on the new schema, Deployed schema migrates to this commit).
Hard stops: none. The new want_to_try_spots entry in docs/feature_flags.yml is off, class ui, inside the new-off-entry exemption.

Gaps (for QA risk-gaps mode):
1. request_spec_not_updated: app/controllers/spots_controller.rb (SPOT_ATTRIBUTES, listed_spots, filtered, spot_params) changed, but spec/requests/spots_spec.rb is not touched in this PR. The new behaviour is covered in the new spec/requests/want_to_try_spec.rb, so this is a rule of the script, not an untested line. Close it by adding to spec/requests/spots_spec.rb a request example in 'GET /spots' (the filter param leaves the default listing unchanged with the flag off) and in 'PATCH /spots/:id' (want_to_try is ignored when the flag is off for the angler).

My own checks found no further gaps.

## Conflicts
- 2026-12-19 (orchestrator record): merged main f4af409 (S2F-092, S2F-091) -> head 9607511. Conflict only in docs/app_map.yml spots summary/routes (kept both). show.html.erb and journeys.spec.ts auto-merged (crew render + chip both kept). Card diff identical apart from index/offsets/app_map context. 322/0, verify --fast pass. Catch-up: not clean -> re-review.

## Release
2026-12-19: PR #352 squash-merged, merge commit f891d62e8987a025a05e649195e76b6cdca21df3 (pinned to head 9607511). Rollback target: Heroku v231, commit f4af4090c762545c6b211d19b6912b2f13ceda82. Migration 20261219100000 is expand-only (one additive boolean spots.want_to_try, default false, not null; old release verified on the new schema by "Old release on the new schema"). Flag want_to_try_spots is off. Releaser re-check: hard_stops empty on 9607511, CI gate success, slot free. Hand-off to release-watcher.
Status: released. Heroku v232 (Deploy f891d62e, release phase succeeded incl. migration) live 2026-12-19T09:21:13Z; previous v231 (f4af409). Gate run 50470214764 (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50470214764): success. Sentry watch 09:21:13Z to 09:52:15Z in 4 windows (8, 8, 8, 6 min): all healthy, no new issues; monitor.yml latest run predates release. No rollback; no flag change (flag stays off).
