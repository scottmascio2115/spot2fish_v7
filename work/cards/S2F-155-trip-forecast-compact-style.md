---
id: S2F-155
title: The trip Forecast card is styled, short on a phone and lists spots in the same order as the trip's spot cards
status: released
status: ready_to_release
idea: I-055
branch: card/S2F-155-trip-forecast-compact-style
depends_on: []          # S2F-080/081/082 (NwsForecast, TripForecast, the card, mark_shown!) are already on main
touches_schema: false
ios: false              # web card inside the Hotwire Native shell; no ios/ change
flag: trip_forecast
hard_stop: []
overlaps: [S2F-154]     # shared files: e2e/journeys.spec.ts, docs/app_map.yml (judge 2026-12-22; S2F-154 does not touch application.scss). Hot files here: e2e/journeys.spec.ts, app/assets/stylesheets/application.scss, docs/app_map.yml, docs/feature_flags.yml
fixes_release: null     # I-055 says Source: release but it is a flag-review hold (trip_forecast held at admins, 2026-12-20), not a rolled-back release: there is no "- Fixes:" or "- Release attempt:" line
release_attempt: 0
sentry_issues: []
skills: [frontend, test, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
risk: auto_merge/low
pr: 424
---

## Why
I-055. The anglers reviewer held `trip_forecast` at the admins stage on 2026-12-20 (screenshots in
`/mnt/project-files/flag-reviews/trip_forecast/on-hold-2026-12-20/`: `trip-forecast-phone.png`,
`trip-forecast-dark-phone.png`, `trip-forecast-fullpage-phone.png`, plus desktop shots). On main the
card is unstyled: no stylesheet defines any `trip-forecast__*` class, so each spot name is a small
`<h6>`, and each NWS period is an indented browser bullet. On a 390px phone, a 2-spot, 4-day trip makes
the card about 1000px tall: it runs behind the bottom nav and pushes the trip's spot cards below the
fold. Also, the forecast lists spots by name (`TripForecast#spots`: `order(:name, :id)`), but the spot
cards below use `@trip.spots` with no order. In the shots, the forecast starts with "Qa Public Pier"
and the spot cards with "Qa Shared Creek". Anglers check the forecast the night before a trip. They
need to read it at a glance on a phone and still see their spots. This card blocks the flag's next
stage.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. The Forecast card looks like a Material 3 card in light and dark themes. Each spot name is a title row (Material title-medium: 16px, weight 500), not an `<h6>`. Each NWS period is one unbulleted row: the period name ("Sunday Night:") in label style, followed on the same line by the details in body style. Every colour comes from the `--md-sys-color-*` tokens, and axe finds no serious or critical violation in the card in either theme.
   Verify: e2e: `e2e/journeys.spec.ts` "trip forecast: a compact card with spots in trip order, readable on a phone" (computed `list-style-type: none` on the period list, spot name `font-size: 16px`/`font-weight: 500`, no `h6` in `.trip-forecast`, AxeBuilder `.include('.trip-forecast')` with no serious/critical violation in light and in dark theme set through `localStorage.theme` as `e2e/support/gates.ts#openAs` does) · integration: `spec/requests/trip_forecast_spec.rb` "renders each spot as a title row and each period as a row with its name, without h6"
2. The card stays short. In the frame, the first spot that has a forecast is open and every other spot with a forecast is a closed row (`<details>`) that opens on tap. A spot with no forecast is one line, its name followed by "Forecast unavailable", and does not open. On the phone viewport, the journey's trip (2 spots, today and tomorrow) gives a filled card no taller than 400px. Its first spot card's title is visible after scrolling the Forecast card's bottom edge into view.
   Verify: e2e: same journey (on `journeys-mobile`: `boundingBox().height <= 400` once the frame is filled; the second spot's period rows are hidden until its summary is clicked, then visible) · integration: `spec/requests/trip_forecast_spec.rb` "opens only the first spot with a forecast and closes the rest", "opens the first spot with a forecast when the first spot has none", "shows an unavailable spot as one line that does not open"
3. The forecast and the trip's spot cards list the trip's spots in the same order: by name (A to Z, ties by id), every time. The forecast still covers at most 5 spots, the first 5 by name, and "Forecast shown for the first 5 spots." still appears when a trip has more.
   Verify: e2e: `e2e/journeys.spec.ts` "trip forecast: a compact card with spots in trip order, readable on a phone" (the trip's spots are added in an order that differs from name order; the `.trip-forecast__spot-name` texts equal the spot card titles in page order, and both are in name order) · integration: `spec/requests/trip_forecast_spec.rb` "lists spots in the order of the trip's spot cards", "says the forecast covers the first 5 spots on a 6-spot trip" and `spec/requests/trips_spec.rb` "shows the trip's spot cards in name order" · unit: `spec/models/trip_spec.rb` "#ordered_spots returns the trip's spots by name, ties by id" and `spec/services/trip_forecast_spec.rb` "takes the first 5 spots by name" (kept as on main)
4. The words do not change. Each row's text still reads like "Saturday: 41°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny", without a missing gust or rain chance. "Later trip days appear as the forecast reaches them." and "Forecast shown for the first 5 spots." appear when they apply. The card still ends with "Forecast from the National Weather Service", styled as a quiet footer line (body-small, on-surface-variant).
   Verify: e2e: `e2e/journeys.spec.ts` "trip forecast: members see wind, gusts and rain for each trip spot" (still green, its row and credit assertions kept as they are) · integration: `spec/requests/trip_forecast_spec.rb` "ends with the National Weather Service credit line" · unit: `spec/services/trip_forecast_spec.rb` "splits a period into its name and details, joining back to the full line" and "formats a period line, leaving out a missing gust or rain chance" (kept)
5. Nothing else changes. With `trip_forecast` off, the trip page has no `.trip-forecast` element and no frame, as before. The frame still shows only spot names and NWS text, with no position, map or link. The `:later` sentence ("The forecast shows up here from …") is styled like the rest of the card. The frame costs the same fixed number of queries for 1 or 5 spots.
   Verify: integration: `spec/requests/trip_forecast_spec.rb` "hides the card and 404s the frame when trip_forecast is off", "shows spot names only: no coordinates, map or link", "uses the same number of queries for 1 and 5 spots" (all kept green) · `spec/requests/trips_query_growth_spec.rb` (kept green with the ordered spot cards) · e2e: `e2e/journeys.spec.ts` "trip forecast: members see wind, gusts and rain for each trip spot" (its position assertions kept)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- **Spot order.** Add `Trip#ordered_spots`, returning `spots.order(:name, :id)` (one query; the order `TripForecast#spots` already uses on main). `trips/show.html.erb` iterates `@trip.ordered_spots` for the spot cards, and `TripForecast#spots` becomes `trip.ordered_spots.limit(MAX_SPOTS).to_a`. Do not add a default scope or an order to the `has_many :spots` association, do not touch `spot_trips` or the schema, and leave the trips index (`TripsController#index`, its `includes`) alone. `more_spots?` keeps `trip.spots.count`. The TripForecast header comment and the `docs/app_map.yml` trips note say "first 5 spots by name; the trip page's spot cards use the same order".
- Judge (blocked, 2026-12-22): **order by name, not by order added.** `spot_trips` is `create_table :spot_trips, id: false` with no timestamps, so "order added" does not exist without a migration, and even with one old rows would only get heap order. The anglers reviewer's hold is that the two lists disagree; one shared name order fixes exactly that, matches what the forecast already shows, and keeps the card `touches_schema: false`. Specs written for "order added" are re-pointed to name order (build trips whose added order differs from name order, expect name order in both lists). The journey title keeps "in trip order" (it is a test name; the trip's order is now name order). Recording the order spots were added is out of scope; if anglers ask for a custom spot order it is its own idea.
- **Backdoor.** `e2e/support/backdoor/trip.rb` adds the spots in the payload's order: one `trip.spots << creator.spots.find_by!(name: name)` per name, in order. Today `where(name: [...])` adds them in id order. The existing forecast journey passes `[us, abroad]`, which stays as it is.
- **Row text.** Add `TripForecast::Line = Data.define(:name, :details)` with `to_s` returning `"#{name}: #{details}"`. `line_for(period)` keeps returning that exact String, built from a new public `details_for(period)` (everything after `"Name: "`, with the same rules as today). `Entry#lines` becomes an Array of `Line`. Specs that compare `entry.lines` to strings change to `entry.lines.map(&:to_s)`, and nothing else in them changes.
- **Frame markup** (`trips/forecast.html.erb`). Keep `turbo_frame_tag 'trip_forecast'` and the `.trip-forecast__spot` wrapper on every spot (journeys select it). For an `:ok` spot, render `<details class="trip-forecast__spot" open>` only on the first `:ok` entry, with `<summary class="trip-forecast__summary"><span class="trip-forecast__spot-name">Name</span></summary>` followed by `<ul class="trip-forecast__periods">`. Each `<li class="trip-forecast__period">` holds `<span class="trip-forecast__when">Sunday Night:</span> <span class="trip-forecast__details">68°F · …</span>`, so the `li`'s text stays exactly `line.to_s` and the existing journey assertions hold. For an unavailable spot, render `<div class="trip-forecast__spot trip-forecast__spot--unavailable">` with the name span and `<span class="trip-forecast__note">Forecast unavailable</span>` on one line, with no `<details>`. The beyond-forecast and first-5 sentences and the credit line become `<p class="trip-forecast__note">` / `<p class="trip-forecast__source">`, in that order. No `<h6>`, no `card-text` inside the frame. Spot names still go through `capitalize_name`.
- **Card shell** (`trips/_forecast_card.html.erb`). Keep `.card.mb-2.trip-forecast` and the header text "Forecast" with `m3_icon('partly_cloudy_day')` (the journey finds it by exact text). Restyle it through `.trip-forecast` rules. Do not add a new icon. If the closed-row chevron needs one, use one already in `app/assets/fonts/material-symbols-icons.txt` (`expand_more` if present), or a CSS-only marker. Never regenerate the font subset in this card.
- **Styles.** New partial `app/assets/stylesheets/components/_trip_forecast.scss`, `@use 'components/trip_forecast';` in `application.scss` next to `species_summary`. Follow `_species_summary.scss`: tokens only (`var(--md-sys-color-surface-container-low)` background, `--md-sys-color-outline-variant` dividers between spots, `--md-sys-shape-corner-medium` corners, `on-surface` for names and `on-surface-variant` for details and notes), no hex or rgb values, so dark mode comes from `tokens/_color-dark.scss` with no separate rules. Header: a flat row, title-medium, icon in `--md-sys-color-primary`, no grey Bootstrap header band. Summary: `list-style: none`, `::-webkit-details-marker { display: none; }`, a rotate-on-open chevron, padding 0.5rem 0, tap target at least 44px tall. Periods: `list-style: none; margin: 0; padding: 0;`. Each row 0.25rem apart, `overflow-wrap: anywhere`, `.trip-forecast__when` in label-large (0.875rem/500), `.trip-forecast__details` in body-medium (0.875rem/400). The source line uses body-small (0.75rem). Card body padding 0.75rem on phones, 1rem from the `md` breakpoint (`tokens/_breakpoints.scss`). Same layout on desktop, with no column grid.
- **Height budget.** The 400px limit in criterion 2 is measured in the journey on `journeys-mobile` (Pixel 7) after `turbo-frame#trip_forecast[complete]`. If it fails with the layout above, tighten padding and line-height. Do not hide periods, truncate text or add an inner scroll box.
- **New journey** "trip forecast: a compact card with spots in trip order, readable on a phone" in `e2e/journeys.spec.ts`. It reuses the existing forecast journey's setup helpers (a run-unique exact US position, the stub's south-of-equator "outside coverage" spot). It creates two US spots and one abroad spot and passes them to the `trip` backdoor in an order where name order differs ("Zander Bend …", then "Abbot Cove …", then the abroad spot), and expects both lists in name order. It checks criteria 1-3: order, one open spot, a closed second spot that opens on click, the unavailable line, computed styles, axe in both themes (`@axe-core/playwright` `AxeBuilder({ page }).include('.trip-forecast')`), and the 400px height on mobile only (`isMobile(testInfo)`). It runs on desktop and mobile. It must not loosen, retry or skip anything (docs/test_reliability.md).
- **Flag.** Keep `FeatureFlag.enabled?(:trip_forecast, current_user)` where it is. In `docs/feature_flags.yml`, add `app/assets/stylesheets/components/_trip_forecast.scss` to `trip_forecast.code` and change nothing else in the file. `docs/app_map.yml`: add the partial to the `trips` feature's `code`.

- Judge: **spot-card order outside the flag is allowed.** `@trip.spots` has no ORDER BY today, so the trip page's spot cards come in whatever order Postgres returns; `ordered_spots` (`order(:name, :id)`, one query, no schema, no new route/data/host; see the blocked ruling above) only makes that order defined. It is the minimum needed to stop the reported mismatch, and gating it per flag would leave the flag-off page undefined and add a second code path. Conditions: no change to the trips index, the trip form or the `has_many`; `trips_query_growth_spec.rb` stays green; the visual reviewer also checks `/trips/<id>` with `trip_forecast` off (spot cards only, same look). Release notes may not call it a new feature.
- Judge: criterion 2's "journey's trip (2 spots, today and tomorrow)" means the new journey's trip as set out in "New journey" (two US spots plus the abroad spot): the 400px limit applies to that 3-spot card with one spot open.
- Judge: `expand_more` is not in `app/assets/fonts/material-symbols-icons.txt` on main (95300df5), so the chevron is the CSS-only marker; never regenerate the subset here.
## Out of scope
- The break reviewer's slow-NWS note (one slow successful call near the 8 s budget can hold a request about 20 s, because the budget is checked only before each call). It needs a per-call deadline in `NwsForecast` (S2F-080's client) and real production timings. It is not trivial, so it is DEFERRED to its own health idea before `trip_forecast` goes to pct:25.
- Advancing the flag, re-running the anglers review, or replacing the hold screenshots (the `flag-rollout` skill does that after release).
- The trips index page and its spot order, the spot card partial, the fixed "Mark Spot" button overlap (S2F-112), and any new forecast data (pressure, hourly wind: I-050 slice 2).
- Any change to which periods, days or spots are fetched (apart from the order), the 8 s / 1 s budgets, the throttles or `mark_shown!`.
- Native iOS changes.

## Notes for the developer
- Files: `app/models/trip.rb`, `app/services/trip_forecast.rb`, `app/views/trips/{show,_forecast_card,forecast}.html.erb`, `app/assets/stylesheets/components/_trip_forecast.scss` (new), `app/assets/stylesheets/application.scss`, `e2e/support/backdoor/trip.rb`, `e2e/journeys.spec.ts`, `spec/models/trip_spec.rb`, `spec/services/trip_forecast_spec.rb`, `spec/requests/trip_forecast_spec.rb`, `spec/requests/trips_spec.rb`, `spec/system/trips_spec.rb` (only if its "lists its dates and spots" or lazy-frame example reads the old markup), `docs/feature_flags.yml`, `docs/app_map.yml`.
- Invariants: spot privacy (the frame renders names and NWS text only. Keep `spec/requests/trip_forecast_spec.rb` "shows spot names only…" and the journey's position checks green. Spot cards keep using `display_lat/display_long` through `spots/_spot`). N+1 (prosopite): `ordered_spots` is one query, so don't touch per-spot associations in the frame. `ensure_eula!`/`authenticate_user!` are inherited and unchanged. Turbo prefetch stays off, and the frame stays `loading: :lazy`.
- In test, an unset flag counts as on. Request specs use `:nws_stub` (`spec/support/nws_stub.rb`).
- The `:later` card (`trip-later-*.png` in the pct25-2026-12-19 review folder) only needs to pick up the shell styles. Its sentence keeps its text.
- Visual reviewer: compare `/trips/<id>` for a trip under way, on phone and desktop, light and dark (`VISUAL_PATHS`). The on-hold screenshots above are the "before".
- I-055 was written from a flag review (Source: release). This card is built from the code on main, not from the idea's wording.

## Log
- 2026-12-22 refiner: created
- 2026-12-22 judge: approve (gate 1). Spot-card order change outside the flag allowed (defines an undefined order; see Judge design decision). overlaps filled with S2F-154 (shared e2e/journeys.spec.ts, docs/app_map.yml): whichever merges second catches up.

- 2026-12-22 judge: blocked -> re-refine, option (b): criterion 3 rewritten to one shared name order (`order(:name, :id)`) for the forecast and the spot cards, no schema; Spot order design decision updated; status approved, back to the developer on card/S2F-155-trip-forecast-compact-style (56e2b66a) to re-point the 11 order specs.

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/424 (branch `card/S2F-155-trip-forecast-compact-style`, head bb37917d).
`CI gate`: **green** on bb37917d (2026-12-22). The first head (47d59f9c) went red on two things, both fixed in bb37917d: `application.css` was 0.1 kB over its bundle budget, and the mobile journey's unavailable line wrapped on CI's font.

The first attempt was blocked on "order added" (`spot_trips` has no id or timestamps). The judge chose option (b): one name order. `Trip#ordered_spots` = `spots.order(:name, :id)` feeds the trip page's spot cards and `TripForecast#spots`. `touches_schema` stays false.

Quick checks (2026-12-22): `bin/verify --fast` passed. `bin/lint` passed. `bin/tests-accompany-code --base origin/main` passed (5 behaviour files, 5 test files). `bin/app-map --check` passed. The changed specs pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (134 examples, 0 failures each). `spec/system/trips_spec.rb` does not run on this machine (local ChromeDriver 147 does not match Chrome) but is green in CI's "RSpec (system)".
`bin/e2e e2e/journeys.spec.ts -g "trip forecast"`: 4 passed (new journey and the existing forecast journey, desktop and mobile), including the 400px height on Pixel 7 and axe in light and dark.

Red first:
- 80a079dc (criteria 1, 2, 4): `bin/rspec spec/services/trip_forecast_spec.rb`:
  - "splits a period into its name and details ..." -> `NoMethodError` (`details_for`)
  - "gives each entry its periods as lines ..." -> `expected "Sunday Night: ..." to respond to :name, :details`
- 80a079dc, `bin/rspec spec/requests/trip_forecast_spec.rb`:
  - "renders each spot as a title row ..." -> `expected [h6 ...].empty? to be truthy`
  - "ends with the National Weather Service credit line" -> `got: [["card-text", ...], ["card-text trip-forecast__source", ...]]`
  - "opens only the first spot ..." -> `got: []`
  - "shows an unavailable spot as one line ..." -> `NoMethodError` (no name span)
  - "shows when the forecast will appear ..." -> `NoMethodError` (no `p.trip-forecast__note`)
- 4a135bca (criterion 3):
  - `bin/rspec spec/models/trip_spec.rb` "#ordered_spots returns the trip's spots by name, ties by id" -> `NoMethodError` (`ordered_spots`)
  - `bin/rspec spec/requests/trips_spec.rb` "shows the trip's spot cards in name order" -> `expected: ["Alpha", "Bravo", "Charlie"] got: ["Charlie", "Alpha", "Bravo"]` (the flag-off twin fails the same way)
  - `bin/rspec spec/requests/trip_forecast_spec.rb` "lists spots in the order of the trip's spot cards" -> `expected: ["Lake Harriet", "Mississippi Bend"] got: ["Mississippi Bend", "Lake Harriet"]`
  - `bin/e2e e2e/journeys.spec.ts -g "compact card"` -> both projects fail at `expect(titles).toEqual(names)` (spot cards Zander first, forecast Abbot first)

Files: `app/models/trip.rb`, `app/services/trip_forecast.rb`, `app/views/trips/{show,_forecast_card,forecast}.html.erb`, `app/assets/stylesheets/components/_trip_forecast.scss` (new), `app/assets/stylesheets/application.scss`, `script/bundle_budget.mjs`, `e2e/journeys.spec.ts` (own describe "trip forecast card layout", appended at the end of the file), `e2e/support/backdoor/trip.rb`, `spec/models/trip_spec.rb`, `spec/services/trip_forecast_spec.rb`, `spec/requests/trip_forecast_spec.rb`, `spec/requests/trips_spec.rb`, `docs/app_map.yml`.

For the reviewer:
- **Bundle budget raised.** `application.css` budget goes from 21_000 to 21_100 (script/bundle_budget.mjs, reason on the line). Main was at 20,793 B and the partial adds about 260 B gzipped after trimming from about 320 (shared title-medium rules, inline spans for the unavailable row). About 46 B of headroom is left, so the next card that adds CSS will hit it.
- **Journey spot names and positions.** The abroad spot is called "Zephyr Reef", with no run id, so its one-line check holds on any phone font. The creator is new each run and the backdoor finds spots among that creator's only. The new journey's US spots use 29/-82, not 28/-81, so they never share a cached NWS answer with the existing forecast journey, which asserts on the call. Locally, NWS answers stay cached in Redis between `bin/e2e` runs; I cleared only the `nws*` keys.
- **N+1 on the trip page.** trips#show already has an N+1 on main across its spot cards (spots/_spot). Three request specs that render a trip page with several spots carry `:allow_n_plus_one` with a comment saying why.
- The chevron is drawn in CSS (no `expand_more` in the icon subset). The `:later` and Loading sentences use `trip-forecast__note`, and the shell swaps `card-header`/`card-body` for `trip-forecast__header`/`__body`.
- **Registry line dropped (orchestrator, after review).** Adding the scss to `trip_forecast.code` in `docs/feature_flags.yml` edited an existing registry entry, which is a gate_integrity hard stop. I reverted it entirely (0e1e07d0), and the design decision that asked for it is superseded per work/decisions.md. `spec/agent_loop/flag_registry_spec.rb` is still green (7 examples, 0 failures). The comment in the backdoor now says the trip page lists spots by name. I merged origin/main (7d1dca60) as db1a324b, with no conflicts. `bin/verify --fast` passed. `bin/risk-score --base origin/main --head HEAD`: auto_merge, tier low, no hard stop, changed-line coverage 100%. `CI gate`: green on db1a324b.

## Review
History: round 1 (this one).

Verdict: approve

Reviewed `git diff 95300df5 bb37917d` (merge base with origin/main 7d1dca60; head bb37917d). `CI gate`: success on bb37917d (check-runs API). `git merge-tree` of bb37917d with origin/main 7d1dca60 is clean (main has moved on `e2e/journeys.spec.ts` and `docs/app_map.yml`, S2F-154 overlap; catch-up at merge time).

Findings: none.

- Criteria 1-5 are each implemented as the design decisions set out, and each has the named tests: the new journey (order, one open spot, the closed spot opening on click, the one-line unavailable spot, computed `list-style-type`/16px/500, no `h6`, axe serious/critical in light and dark, `<= 400px` and the first spot card in view on mobile only), the request specs (title rows, open first `:ok` spot including when the first spot is unavailable, unavailable one-liner, name order of spot cards vs frame, credit line last, the `:later` note), the model spec (`ordered_spots` by name with an id tie, one query) and the service spec (`details_for`, `Line#to_s` == `line_for`, entries carry `Line`). The main-branch spec "takes the first 5 spots by name" is unchanged. No test was deleted, skipped or loosened: the only edits to existing assertions are the card's `lines.map(&:to_s)` change and `h6` -> `.trip-forecast__spot-name` selectors.
- Test-first: 80a079dc/03af912e (failing specs and journey) before e17d385b (code); 4a135bca (order specs) before 47d59f9c (`ordered_spots`). `## Dev` has Red first lines per test.
- `:allow_n_plus_one` on three specs: the reason is true. Running "shows the trip's spot cards in name order" without the tag raises Prosopite on `Spot#owned_by?` / the owner lookup in `spots/_spot.html.erb`, which is on main already and not touched here. `ordered_spots` adds no query (`@trip.spots.each` loaded the association in one query too).
- **Bundle budget (`script/bundle_budget.mjs` 21_000 -> 21_100): not a `gate_integrity` change.** The file is not in the hard-stop list in `docs/agent_workflow.md` or in `RiskScore`'s gate_integrity paths (`.github/`, `script/ci/`, `bin/ci-*`, `script/agent_loop/`, ...), and `bin/risk-score` does not flag it. Its header lays out the procedure for raising it: find what grew, trim it, then raise the budget in the same change with the reason in the commit. bb37917d follows that procedure: the partial was trimmed from about 320 B to about 260 B gzipped, and the reason is on the line and in the commit message. The card requires a new stylesheet, so the raise is within scope even though the file is not in the card's Files list. It loosens no rule about what counts as a failure. It is a +100 B threshold for one named addition.
- For the record only (not this card's issue): about 46 B of `application.css` headroom is left. PR 415 is expected to push the stylesheet past 21.1 kB once both merge, so whichever of the two merges second will go red on the budget and needs its own trim/raise decision.

**Hard stop: `gate_integrity`.** `docs/feature_flags.yml` edits an existing entry (adds `_trip_forecast.scss` to `trip_forecast.code`). The 2026-12-14 exemption covers only new off entries, so `bin/risk-score --base 95300df5 --head bb37917d` reports `HARD STOP gate_integrity: docs/feature_flags.yml`. The card required this one-line edit and it is truthful, but the front matter says `hard_stop: []`, which is wrong. Under `docs/agent_workflow.md` this goes to Scott whatever the verdict. The budget raise is not part of this stop.

Optional:
- `e2e/support/backdoor/trip.rb:15`: the new comment says "the trip page lists spots in the order they were added". Since the judge's ruling the page lists them by name. Reword it to "keep the payload's order, so a journey can add spots out of name order".

Review-only principles: 1 ok (frame renders names and NWS text only; spot cards still go through `spots/_spot` display_lat/long) · 2 n/a · 3 ok (three `:allow_n_plus_one`, reason verified true) · 4 n/a · 5 n/a (no form) · 6 n/a · 7 n/a · 8 n/a · 9 ok (only the flag is stubbed, in the flag-off twin; nothing under test is stubbed) · 10 n/a (no new content surface; spot cards unchanged) · 11 ok (journey runs on desktop and `journeys-mobile`, 400px check on Pixel 7) · 12 ok

## QA
History: round 1 (this one), 2026-12-22, head db1a324b, worktree /home/user/wt/S2F-155.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Material 3 card, title rows, unbulleted label+body rows, tokens only, axe clean light/dark | pass | Journey "a compact card ... readable on a phone" (desktop + mobile) green; request spec "renders each spot as a title row ..." green. QA journey (below) checks in dark theme + app shell that the computed background = surface-container-low, name = on-surface, details/source = on-surface-variant, divider = outline-variant, icon = primary, when 14px/500, details 14px/400, source 12px, no bullets; proved it fails when the scss background token is changed. Screenshots `/tmp/s2f155-qa/light-journeys-{mobile,desktop}.png`, `/tmp/s2f155-qa/dark-app-journeys-{mobile,desktop}.png` |
| 2 | Short card: first `:ok` spot open, rest closed `<details>`, unavailable one line, <=400px on phone | pass | Journey (400px on journeys-mobile, closed row opens on click); request specs "opens only the first ...", "... when the first spot has none", "shows an unavailable spot as one line ..." green. QA journey: unavailable spot first among the `:ok` ones does not open on click (one `details[open]`), the summary is a >=44px tap target, a 60-char unbroken spot name wraps (no sideways scroll) at Pixel 7 width |
| 3 | Same name order in forecast and spot cards; first 5 by name; "first 5 spots" note | pass | Journey + request "lists spots in the order of the trip's spot cards", "first 5 spots on a 6-spot trip", trips_spec "spot cards in name order" (flag on and off), trip_spec "#ordered_spots ... ties by id", service "takes the first 5 spots by name" all green. QA journey: spots added [unavailable, M, B] as a non-creator member, both lists come out B, C, M |
| 4 | Words unchanged; credit line last, body-small/on-surface-variant | pass | Existing journey "members see wind, gusts and rain ..." green with its assertions unchanged; request "ends with the National Weather Service credit line"; service `details_for`/`line_for` specs green; QA journey checks source 12px and on-surface-variant |
| 5 | Flag off: no card/frame; names only; `:later` styled; fixed query count | pass | Request specs "hides the card and 404s the frame when trip_forecast is off", "shows spot names only ...", "same number of queries for 1 and 5 spots", trips_query_growth_spec green; `:later` sentence is `p.trip-forecast__note` (request spec). Member sees rounded coordinates on the spot cards (screenshot dark-app-mobile), exact on the creator's |

Unhappy paths: signed out, non-member, left member, user without EULA, flag off: covered by the existing request specs (green). App-shell (`:app`) variant and a non-creator member: QA journey. Time: card specs (134 examples) green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day. Mutation: `app/models/trip.rb` is a subject (`#deletable_by?` only); `bin/mutation-test --subject app/models/trip.rb`: 7 mutants, 7 killed, 0 survivors.

Ran: card specs x4 clocks; `bin/e2e e2e/journeys.spec.ts -g "trip forecast"` (6 passed: both existing journeys + QA journey, desktop + mobile); `bin/test-hygiene`, tsc/eslint over e2e; `bin/verify --fast` (passed); `bin/spec-for --no-system` (2640 examples, 0 failures). Not run: full `bin/verify` (CI gate covers it).

QA test added but NOT pushed: "trip forecast: a member in the app shell sees the themed card in name order" in `e2e/journeys.spec.ts` (describe "trip forecast card layout"), left uncommitted in /home/user/wt/S2F-155 because the commit/push was refused by the session's permission check. Head is still db1a324b; no re-score needed unless it is pushed.

Verdict: pass

## Visual
History: round 1 (this one), 2026-12-22, baseline origin/main 5fca45fa (it differs from the branch's main 7d1dca60 only in the blog), branch head db1a324b. Scratch dev DB `spot2fish_visual_s2f_155`, port 3155. The worktree is removed; the screenshots are kept in `/tmp/s2f155-visual/{main,branch,diff}/`.

Setup: dev cannot reach api.weather.gov (the proxy refuses it), so NWS went to the e2e stub (`e2e/support/stubs.mjs`, copied to /tmp). I used a scratch rackup that sets `config.x.nws_base_url` before boot, with no app code changed. Dev user (first non-admin) trips: "Visual Under Way Trip" (/trips/3, today to tomorrow; spots added as Zander Bend Visual, Abbot Cove Visual, Zephyr Reef (south of the equator, so unavailable)) and "Visual Later Trip" (/trips/4, 12 days out, `:later`).

Covered: the default `e2e-visual` list (/, /discover, /feed, /spots, /catches, /trophies, /trips, /profiles, /me/edit, /admin) plus /trips/3 and /trips/4 (`VISUAL_PATHS`), on desktop (Desktop Chrome) and mobile (Pixel 7), with `FEATURE_TRIP_FORECAST=on`. A scratch spec also covered /trips/3 and /trips/4 in light and dark (`localStorage.theme`) with the flag on and with the flag off (unset), on both viewports, after waiting for `turbo-frame#trip_forecast[complete]`. I ran the comparison twice; both runs gave the same results.

Differences:
- Every default page on both viewports: no diff in either run.
- /trips/3, flag on, desktop and mobile, light and dark: **intended** (criteria 1-3). On main the card had a grey Bootstrap header, `<h6>` names, bulleted periods, and about 686px of height on the phone. On the branch it is a flat M3 card: the header has a primary icon, spot names are title rows in name order (Abbot open, Zander a closed row with a chevron, then "Zephyr Reef Forecast unavailable" on one line), periods are unbulleted label-plus-body rows, and the NWS credit is a body-small footer. Card height is 386px on Pixel 7 (at most 400) and 318px on desktop. No horizontal scroll (scrollWidth minus clientWidth is 0 on mobile). In dark mode every surface, divider and text colour follows the tokens, and the text is readable. The spot cards below come in name order (Abbot, Zander, Zephyr) instead of order added. Files: `/tmp/s2f155-visual/main/*-trip_3_*_flag-on-full.png`, `/tmp/s2f155-visual/branch/*-trip_3_*_flag-on-full.png`, `/tmp/s2f155-visual/diff/trip-trip-3-*-diff.png`, `visual-angler-angler-trips-3-*-diff.png`.
- /trips/4 (`:later`), flag on: **intended** (criterion 5: "the `:later` sentence is styled like the rest of the card"). The same shell holds one note line. The card is 78px tall on mobile (117px on main), and the spot cards come in name order. Files: `.../{main,branch}/*-trip_4_*_flag-on-full.png`, `.../diff/trip-trip-4-*-diff.png`.
- /trips/3 and /trips/4, flag off, both viewports and themes: **intended** (Judge: "spot-card order outside the flag is allowed"; criterion 5). There is no `.trip-forecast` and no frame (frames=0), and the spot cards look the same as on main. The only change is the order: Zander, Abbot, Zephyr on main, Abbot, Zander, Zephyr on the branch. This stays under the 1% pixel threshold, so I checked it by eye. Files: `.../{main,branch}/*-trip_{3,4}_*_flag-off-full.png`.
- Noise: none.

Unchanged and outside this card: the fixed "Mark Spot" FAB and the bottom nav cover content in full-page captures on main and on the branch alike (S2F-112, out of scope).

Verdict: pass

## Risk
History: round 1 (this one), 2026-12-22, head db1a324b.

- Verdict: auto_merge
- Tier: low. 12 structural points, all from size (472 lines, 15 files).
- Changed-line coverage: 100% (10/10 executable lines); tier low needs 80% and a spec for every new Ruby file (no new Ruby file under app/ or lib/).
- Gaps: none.
- Hard stops: none. `docs/feature_flags.yml` is not in the diff (0e1e07d0 dropped the line), so the `gate_integrity` stop recorded in `## Review` no longer applies.
- `script/bundle_budget.mjs` (application.css 21_000 -> 21_100): checked, not raised to a stop. It is in neither the `gate_integrity` paths of `script/agent_loop/risk_score.rb` nor the list in `docs/agent_workflow.md` "Hard stops", it follows the raise procedure in the file's header (trimmed first, reason on the line), and it moves one size limit by 100 B without disabling a check.
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no system specs): 6039 examples, 0 failures, 63 pending. System specs are covered by `CI gate` ("RSpec (system)" success). A first local run was cut off by the scorer's own 590 s timeout and was discarded.
- `CI gate`: success on db1a324b.
- Main has moved to 5fca45fa (#416, adds blog styles) since the branch's last merge. A trial merge is conflict-free and `script/bundle_budget.mjs` passes on the merged tree (application.css 21.1 kB of 21.1 kB). There is almost no headroom left, so any further CSS on main before this merges can turn the budget red.

## Privacy
- 2026-12-22 privacy-auditor on db1a324b: 0 findings. Forecast frame shows spot names, NWS period text and fixed copy only; `ordered_spots` is the same trip association ordered by name; viewer scoping and `spots/_spot` (display_lat/display_long) unchanged. Verdict: clean.

## Release
- 2026-12-23: v278 (a290526f), batch PR 438, released 02:59:56Z; post-deploy gate 72/72; Sentry healthy through 03:33Z.
