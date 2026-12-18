---
id: S2F-081
title: Trip members see the weather forecast (temperature, wind, gusts, rain chance) for each trip spot on the trip page
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-050
branch: card/S2F-081-trip-forecast-card
depends_on: [S2F-080]   # NwsForecast and config.x.nws_base_url must be on main
touches_schema: false
ios: false
flag: trip_forecast
hard_stop: []           # one new docs/feature_flags.yml entry, off, class ui (NewFlagEntries exemption); free keyless API is not billing; no secret, no env var
overlaps: [S2F-072, S2F-071, S2F-080, S2F-082]   # S2F-080: config/environments/test.rb; S2F-082: app/controllers/trips_controller.rb, app/services/trip_forecast.rb, spec/services/trip_forecast_spec.rb, spec/requests/trip_forecast_spec.rb; S2F-072: app/controllers/trips_controller.rb, docs/feature_flags.yml, spec/requests/trips_spec.rb, e2e/journeys.spec.ts, e2e/support/backdoor/commands.rb; S2F-071: e2e/support/backdoor/commands.rb, e2e/journeys.spec.ts. Also config/routes.rb and config/initializers/rack_attack.rb (hot files: check other I-051/I-053 cards in flight)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 1, tests: 1, conflicts: 1, refine: 1 }
risk: auto_merge/high
pr: 339
---

## Why
I-050 (picked by Scott, work/decisions.md 2026-12-17 22:27Z). The evening before a trip, or
midweek, a member wants to know whether Saturday blows 20 mph at the lake. Today they leave
Spot2fish for a weather app, because a trip has dates, spots and members but says nothing about
the weather. Fishing apps either charge for wind and gust detail or bury it in a "bite score"
that reviewers say doesn't match the day (work/market/2026-12-17.md). This card puts the plain
National Weather Service forecast on the trip page, for members only, in the days around the
trip. It gives every member a reason to open the app between trips (strategy behaviour 2, crew
and comeback), and they're back the next day to log the catch (behaviour 1). It's plain weather
with no made-up score. The NWS client, its rounding, cache and back-off are S2F-080.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A trip member opening a trip that is under way or starts within the next 7 days (today through today + 6) sees a "Forecast" card on the trip page. For each trip spot (at most 5) it shows the spot's name and one line per NWS 12-hour period that falls on a trip day, reading like "Saturday: 41°F · NW 10 to 15 mph, gusts to 25 mph · 20% rain · Partly Sunny". A period with no gust leaves out ", gusts to …", and one with no rain chance leaves out "· …% rain". The card ends with "Forecast from the National Weather Service". The rest of the trip page renders before the forecast arrives: the card first shows "Loading forecast…" and fills in from a lazy frame.
   Verify: e2e: `e2e/journeys.spec.ts` "trip forecast: members see wind, gusts and rain for each trip spot" · integration: `spec/requests/trip_forecast_spec.rb` "renders the periods on the trip days for each spot" and "trip page renders a lazy forecast frame without calling NWS" · unit: `spec/services/trip_forecast_spec.rb` "formats a period line, leaving out a missing gust or rain chance"
2. Which periods and spots: a period counts when its start date, in the offset NWS gives (the spot's local time), is between the trip's first and last day. If part of the trip is beyond the forecast, the card adds "Later trip days appear as the forecast reaches them." Spots are taken in name order (then id), first 5. A trip with more says "Forecast shown for the first 5 spots."
   Verify: unit: `spec/services/trip_forecast_spec.rb` "keeps only periods starting on a trip day in the spot's local time", "notes trip days beyond the forecast", "takes the first 5 spots by name" · integration: `spec/requests/trip_forecast_spec.rb` "says the forecast covers the first 5 spots on a 6-spot trip"
3. A spot that NWS doesn't cover (outside the US) or whose forecast can't be fetched shows its name with "Forecast unavailable", and the other spots still show their forecast. Fetching stops once the request has spent 8 seconds talking to NWS, and also right after the first spot whose result is unavailable (not "outside coverage") and took more than 1 second: every spot not yet fetched shows "Forecast unavailable" without a call, and the frame still answers 200. So a frame during an NWS outage holds a Puma thread for about one slow call, not one per spot.
   Verify: e2e: same journey (a trip spot outside the US shows "Forecast unavailable" next to a US spot with periods) · integration: `spec/requests/trip_forecast_spec.rb` "shows Forecast unavailable for an uncovered spot and the forecast for the rest", "shows Forecast unavailable when NWS errors" · unit: `spec/services/trip_forecast_spec.rb` "stops calling NWS after the 8-second budget and marks the rest unavailable", "stops calling NWS after a spot is unavailable after more than 1 second and marks the rest unavailable" and "keeps fetching after a fast unavailable or an outside-coverage spot"
4. When the trip starts more than 7 days from now, the card asks NWS for nothing and says "The forecast shows up here from <Mon, Dec 22>" (the day 6 days before the first trip day). A trip that has ended, or one with no spots, shows no Forecast card.
   Verify: integration: `spec/requests/trip_forecast_spec.rb` "shows when the forecast will appear for a trip more than 7 days out, without a frame", "shows no forecast card for an ended trip" and "shows no forecast card for a trip without spots" · unit: `spec/services/trip_forecast_spec.rb` "window: under way, within 7 days, later, ended"
5. Only trip members can see a forecast. Asking for another trip's forecast returns 404, a signed-out visitor is sent to sign in, and a user who hasn't accepted the terms is sent to the terms page. The forecast shows no coordinates, no map and no link with coordinates, only spot names members already see on the page. The NWS requests carry the spot positions rounded to 2 decimals, never the exact ones. With the `trip_forecast` flag off for the viewer, the trip page is exactly as before (no card, no frame) and the forecast URL returns 404 without calling NWS.
   Verify: e2e: same journey (the stub's recorded `nws` calls hold only 2-decimal positions, and the exact spot coordinates appear nowhere in the stub calls or the page) · integration: `spec/requests/trip_forecast_spec.rb` "returns 404 for a trip the user is not a member of", "redirects a signed-out visitor to sign in", "sends a user without terms to the EULA page", "sends only rounded positions to NWS" and "hides the card and 404s the frame when trip_forecast is off" · `spec/routing/location_privacy_sweep_spec.rb` (new `trips#forecast` entry)
6. One angler can ask for at most 30 forecast frames in 10 minutes, and the whole app at most 120 a minute. After that they get a 429. The frame adds a fixed number of queries however many spots the trip has (no N+1).
   Verify: integration: `spec/requests/trip_forecast_throttle_spec.rb` "lets an angler load 30 forecasts in 10 minutes, then 429s the 31st", "two anglers on one IP each get their own 30" and "the global cap 429s the 121st in a minute" · `spec/requests/trip_forecast_spec.rb` "uses the same number of queries for 1 and 5 spots"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Route: `resources :trips, except: %i[edit update] do get :forecast, on: :member end` → `GET /trips/:id/forecast`, `trips#forecast`, `forecast_trip_path`. `TripsController`: add `:forecast` to `set_trip`'s `only:` (so `current_user.trips.find` gives the 404 for non-members). The action returns `head :not_found` unless `FeatureFlag.enabled?(:trip_forecast, current_user)`, builds `@forecast = TripForecast.new(@trip)` and renders `trips/forecast` with `layout: false`. `authenticate_user!` and `ensure_eula!` stay inherited. `show` gets no new code: the view asks `TripForecast`.
- `app/services/trip_forecast.rb`, `TripForecast.new(trip, today: Date.current, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })` (both injectable so the window and budget specs need no real waiting). It holds the rules:
  - `window`: `:ended` if `trip.end_date.to_date < today`, `:later` if `trip.start_date.to_date > today + 6`, else `:soon`. `available_from` = `trip.start_date.to_date - 6`. `days` = `[start, today].max..[end, today + 6].min`. `beyond_forecast?` = `trip.end_date.to_date > today + 6`.
  - `spots`: `trip.spots.order(:name, :id).limit(5)` (one query), `more_spots?` from one `count`.
  - `entries`: for each spot, `NwsForecast.for(lat: spot.lat, long: spot.long)` (S2F-080 rounds before sending) once the frame is rendering, keeping only periods whose `starts_at.to_date` (offset kept) is in `days`. Spots that round to the same position reuse the first result inside the request. Budget: `BUDGET_SECONDS = 8`, measured with the monotonic clock. Once it is spent, remaining spots get `:unavailable` without a call. Outage cut-off: `SLOW_FAILURE_SECONDS = 1`; time each `NwsForecast.for` call with the same clock, and when a call returns `:unavailable` after more than 1 s, every remaining spot gets `:unavailable` without a call (Puma runs 3 threads, `config/puma.rb`, so an outage must not hold one for 8 s per frame). An `:outside_coverage` result, or an `:unavailable` that came back within 1 s (a cached back-off), does not stop the loop.
  - `line_for(period)` builds the text in criterion 1 (`°F` from `temperature_f`; `"#{wind_direction} #{wind_speed}"`; `", gusts to #{gust_mph} mph"` only when present; `"#{precip_pct}% rain"` only when non-nil; `short_forecast`; parts joined with " · ").
- Trip page (`trips/show.html.erb`), inside the card body above the spots list, only when the flag is on, the trip has spots and the window is not `:ended`: partial `trips/_forecast_card.html.erb`. A `card mb-2` with header `m3_icon('partly_cloudy_day')` "Forecast". For `:later` it holds the "shows up here from" sentence (`available_from.strftime('%a, %b %-d')`) and no frame. For `:soon` it holds `turbo_frame_tag 'trip_forecast', src: forecast_trip_path(@trip), loading: :lazy` with "Loading forecast…" inside. The frame view `trips/forecast.html.erb` renders `turbo_frame_tag 'trip_forecast'` with one block per spot (spot name as a heading, a `<ul>` of period lines or "Forecast unavailable"), the beyond-forecast and first-5 sentences when they apply, and the source line. No link to weather.gov (its forecast URLs carry coordinates), no coordinates, no map, no other angler's name. If the frame request fails (429, 500), Turbo shows its default; leave it.
- Material icon: `partly_cloudy_day`, already in the subset (`app/assets/fonts/material-symbols-icons.txt`, checked by `spec/lib/material_symbols_spec.rb`). Don't add icons to the subset or change the font.
- Rack-attack (`config/initializers/rack_attack.rb`): `def self.trip_forecast_request?(req) = req.get? && route_path(req).match?(%r{\A/trips/\d+/forecast\z})`. `throttle('trip_forecast/user', limit: 30, period: 10.minutes)` keyed by the signed-in user's id read from the session (`Array(req.session['warden.user.user.key']&.first).first`, falling back to `client_ip(req)` when there is none), and `throttle('trip_forecast/global', limit: 120, period: 1.minute) { 'trip-forecast-global' if trip_forecast_request?(req) }`. Keep the shared `throttled_responder` as it is. If the session key is not readable at that point in the middleware stack, the "two anglers on one IP" example fails: stop and write it in the card's Dev section rather than switching to IP-only.
- E2E: add an NWS stand-in to `e2e/support/stubs.mjs` at the stub root (both paths are free there): `GET /points/{lat},{lon}`, recorded under a new `nws` kind in `/__calls`, returns 404 when lat < 0 (the journey's "outside the US" spot sits south of the equator), else a points answer whose `properties.forecast` is `http://127.0.0.1:<port>/gridpoints/TST/1,1/forecast`. `GET /gridpoints/TST/1,1/forecast`, also recorded as `nws`, returns 14 periods starting today in UTC, one with "with gusts as high as 25 mph" and one with a null rain chance. In `config/environments/test.rb`'s `if real_backends` block, set `config.x.nws_base_url = "http://127.0.0.1:#{ENV.fetch('E2E_STUB_PORT', 4010)}"` (no path prefix). S2F-080's checks compare scheme+host against the configured base and require the forecast path to start with `/gridpoints/`, so the stub passes there and nowhere else; a `/nws` prefix would make every forecast URL fail that path check and the journey would only see "Forecast unavailable".
- Journey: seed two anglers. Through the existing `spot` backdoor, give the creator a US spot (e.g. 28.512345, -81.412345) and a spot at -33.86, 151.21. Create a trip for today to tomorrow, through the form as the existing trips journey does or through a new `trip` backdoor command (name, creator_id, spot names, day offsets); either is fine. Add the second angler with `trip_member`. Then, as the member: the Forecast card shows the US spot's period lines (including "gusts to 25 mph") and "Forecast unavailable" for the other spot. `/__calls?kind=nws` holds `28.51,-81.41` and never `28.512345`. Run on desktop and Pixel 7. The existing trips journey (trip 7 to 9 days out) must not call NWS: assert the `nws` calls stay empty there, or leave it as is if that adds flakiness.
- Flag: `FeatureFlag.enabled?(:trip_forecast, current_user)`, read in `trips/show.html.erb` (through the partial) and `TripsController#forecast`. It starts off in production (`FEATURE_TRIP_FORECAST` set nowhere in this PR). Append a new `docs/feature_flags.yml` entry after the last flag and touch nothing else in the file:
  ```yaml
    trip_forecast:
      added: "<merge date>"
      summary: Forecast card on the trip page, NWS periods per trip spot for members, 7 days out (S2F-080, S2F-081).
      class: ui
      code:
        - app/services/trip_forecast.rb
        - app/services/nws_forecast.rb
        - app/controllers/trips_controller.rb
        - app/views/trips/_forecast_card.html.erb
        - app/views/trips/forecast.html.erb
      metric: none yet; /admin Trip forecast panel (S2F-082) is required before trip_forecast goes past admins
  ```
  Class `ui`, not `privacy`: the card shows members only spot names they already see on the same page, and shows no locations to anyone. The only location leaving the server is the 2-decimal position, sent to NWS (the precision any stranger already sees). Judge: override to `privacy` if you read the class list differently (that would make every rollout step Scott's).
- `e2e/route_coverage.yml`: `trips#forecast: { public: false, ci: [e2e/journeys.spec.ts] }`. `spec/routing/location_privacy_sweep_spec.rb`: `'trips#forecast' => -> { [forecast_trip_path(owner_trip)] }` (the sweep's viewer isn't a member, so the 404 is what's checked). `docs/app_map.yml`: route `/trips/:id/forecast`, the new service, views and specs under `trips`, `skills: [spot-privacy, frontend]`, and one summary sentence: "Members see an NWS forecast card for trips under way or starting within 7 days (flag trip_forecast)."
- Judge: flag class stays `ui`. In `docs/feature_flags.yml`, `privacy` means "shows locations or one member's data to others". This card shows members only spot names they already see on the same trip page: no coordinates, no map, no link. The one outbound location is the 2-decimal position sent to NWS, which is in I-050's proposal as Scott picked it (work/decisions.md 2026-12-17 22:27Z) and matches the precision of `Spot::APPROX_LOCATION_PRECISION`. The privacy-auditor pass on the PR is still required. If a later slice ever shows a forecast to non-members, or anything that places a spot, the class becomes `privacy`.

## Out of scope
- Slice 2 of I-050, DEFERRED (not carded): the pressure trend from NWS `forecastGridData` and an hourly wind strip for the first trip day. Card it after `trip_forecast` has had its 4-week review. It reuses `NwsForecast` and needs no new host.
- Any forecast outside the trip page (spot page, feed, Skipper prompts), any "bite score" or fishing rating, push or email alerts about weather, forecasts for non-US spots from another provider (a new host and possibly billing: its own idea).
- Any change to how trips are created, joined or deleted, to the trips index, or to spot cards.
- The admin metric (S2F-082). Native iOS work: the card renders in the Hotwire Native shell as a web card.
- Rewording the shared rack-attack 429 body ("Skipper needs a breather"), which a throttled frame would show.

## Notes for the developer
- **Outbound host: `api.weather.gov`** (added to the app by S2F-080, first called in production by this card when the flag reaches someone). It is free and keyless, so it is not a `billing` hard stop under docs/agent_workflow.md (paid APIs, Azure, dynos/add-ons). There is no secret and no env var. The cost to us is Puma time: at most 8 s per cold frame, usually zero thanks to S2F-080's cache.
- Invariants: spot privacy (2-decimal positions only, nothing rendered but names; a privacy-auditor pass on the PR). `ensure_eula!`/`authenticate_user!` inherited and specced. N+1/prosopite: spots in one ordered query; don't touch `spot.users` or other associations in the frame. Turbo prefetch stays off app-wide; the lazy frame loads only when the card scrolls into view, so it never fires from the trips index.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off case. Request specs use S2F-080's `spec/support/nws_stub.rb`. Throttle specs swap `Rack::Attack.cache.store` for a `MemoryStore` and freeze time at a window start, as `spec/requests/geocode_throttle_spec.rb` does.
- `Trip#start_date`/`end_date` are datetimes; compare `.to_date` (UTC, as the rest of the app does).
- Files: `config/routes.rb`, `config/initializers/rack_attack.rb`, `config/environments/test.rb`, `app/controllers/trips_controller.rb`, `app/services/trip_forecast.rb`, `app/views/trips/{show,_forecast_card,forecast}.html.erb`, maybe `app/assets/stylesheets/components/_trip-forecast.scss` (only if a rule is needed, imported), `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/route_coverage.yml`, `e2e/support/stubs.mjs`, `e2e/support/backdoor/commands.rb` (if you add the `trip` command), `e2e/journeys.spec.ts`, `spec/services/trip_forecast_spec.rb`, `spec/requests/trip_forecast_spec.rb`, `spec/requests/trip_forecast_throttle_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb`.
- Source is market research: nothing here copies another app's wording, names or UI. The card says "Forecast" and shows NWS's own period names and short forecasts.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: revise (gate 1 round 1): 1) 7 criteria, cap 6: fold criterion 6 (flag off) into criterion 5 (who gets a forecast), keeping its Verify names; 2) the E2E stub serves the forecast at /nws/gridpoints/..., which S2F-080's path check (must start with /gridpoints/) refuses, so the journey would only see "Forecast unavailable": set the real_backends base URL to http://127.0.0.1:<port> with no /nws prefix, and serve GET /points/{lat},{lon} and GET /gridpoints/TST/1,1/forecast at the stub root (both free in e2e/support/stubs.mjs), recorded as kind nws; 3) Puma runs 3 threads (config/puma.rb), so bound a frame during an NWS outage: fetching also stops after the first spot whose result is :unavailable after more than 1 s, and every remaining spot shows "Forecast unavailable" without a call; state it in criterion 3 with a unit spec in spec/services/trip_forecast_spec.rb; 4) add S2F-080 (config/environments/test.rb) and S2F-082 (trips_controller.rb, trip_forecast.rb, the same specs) to overlaps. Flag class answered: ui (Judge line in Design decisions).
- 2026-12-17 refiner: applied judge round 1: flag-off folded into criterion 5 (6 criteria); E2E stub served at the stub root with base URL http://127.0.0.1:<port>; 1-second slow-failure cut-off added to criterion 3 and TripForecast; S2F-080 and S2F-082 added to overlaps.
- 2026-12-17 judge: approve (gate 1 round 2): round-1 fixes 1-4 applied; dev note: e2e/support/stubs.mjs dispatches on exact `METHOD path`, so match GET /points/{lat},{lon} by prefix before the 404 fallthrough
- 2026-12-18 orchestrator: carried from S2F-080 privacy LOW + QA/review notes: skip spots with no valid position (nil/NaN), fetch only spots the viewer can already see, and show an :ok result with no periods as "Forecast unavailable".

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/339 (branch `card/S2F-081-trip-forecast-card`, from origin/main af2cd68)
- Quick checks (2026-12-18): `bin/verify --fast` green (app map OK, rubocop clean, 2235 examples 0 failures); `bin/lint` green; `bin/tests-accompany-code --base origin/main` ok; `bin/changed-lines-coverage --only ruby` 66/66 lines, 26/26 arms; new specs green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day. No `app/javascript/` change (no `yarn test` needed).
- CI gate: green on head e0c47e4 (2026-12-18, every workflow success). Earlier heads: dd54a44 red (RSpec non-system: a `:nws_stub` request spec that ran first made Rack::Attack build its counter store from the swapped MemoryStore, so later specs got 429s; fixed in 9d1b847, `spec/support/nws_stub.rb` builds `Rack::Attack.cache` before the swap; CI seed 13050 rerun locally: 4992 examples, 0 failures). 9d1b847 red (RSpec system: `spec/system/trips_spec.rb` "viewing a trip" uses the factory's random dates, so a trip under way loaded the frame and WebMock refused the NWS call; fixed in e0c47e4 by faking `NwsForecast.for` there, plus a new example that the lazy frame fills the card. The same head's Runtime smoke failed once on a Sentry `check_in` envelope sent at 00:50:00, the OperationsCheck 10-minute boundary; unrelated to this diff, passed on the next push, no health idea exists for it yet).
- Red first (commit 1e2a5f8, before any app code):
  - `bin/rspec spec/services/trip_forecast_spec.rb` -> `NameError: uninitialized constant TripForecast`
  - `bin/rspec spec/requests/trip_forecast_spec.rb` -> frame examples `NoMethodError: undefined method 'forecast_trip_path'`; "trip page renders a lazy forecast frame without calling NWS" -> `expected "<!DOCTYPE html>..." to include "Forecast" and "Loading forecast…"`; "shows when the forecast will appear ..." -> same, missing "The forecast shows up here from Tue, Jun 16"
  - `bin/rspec spec/requests/trip_forecast_throttle_spec.rb` -> `NoMethodError: undefined method 'forecast_trip_path'` (all 5)
  - `bin/rspec spec/routing/location_privacy_sweep_spec.rb` -> `expected ["trips#forecast"].empty? to be truthy` (sweep covers a route that does not exist)
  - `bin/rspec spec/routing/e2e_route_coverage_spec.rb` -> `expected ["trips#forecast"].empty? to be truthy` (manifest names an unrouted action)
  - `bin/e2e e2e/journeys.spec.ts -g "trip forecast" --project journeys-desktop` -> `expect(locator).toBeVisible() failed  Locator: locator('.trip-forecast').getByText('Forecast', { exact: true })  element(s) not found`
  - `spec/system/trips_spec.rb` "fills the Forecast card in from its lazy frame for a trip under way" was added after the code (e0c47e4), when CI showed the system spec needed NWS faked; system specs do not run locally here (chromedriver 147 vs Chrome 158), CI runs it green.
  - `spec/routing/ownership_sweep_spec.rb` "has a rule for every signed-in route that takes a record id" went red once the route existed; the `trips#forecast` rule was added in dd54a44.
- bin/e2e (local, PLAYWRIGHT_BROWSERS_PATH symlinked 1243 -> 1255): "trip forecast: members see wind, gusts and rain for each trip spot" and "trips: create with spots, only the creator can delete, invites send nothing" pass on journeys-desktop and journeys-mobile (4 passed).
- Files: `app/services/trip_forecast.rb` (new), `app/controllers/trips_controller.rb`, `app/views/trips/{_forecast_card,forecast}.html.erb` (new), `app/views/trips/show.html.erb`, `config/routes.rb`, `config/initializers/rack_attack.rb`, `config/environments/test.rb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/journeys.spec.ts`, `e2e/route_coverage.yml`, `e2e/support/stubs.mjs`, `e2e/support/journey.ts` (`stubCalls('nws')`), `e2e/support/backdoor.rb`, `e2e/support/backdoor/trip.rb` (new `trip` command; a separate file because commands.rb would pass Metrics/ModuleLength), `spec/services/trip_forecast_spec.rb`, `spec/requests/trip_forecast_spec.rb`, `spec/requests/trip_forecast_throttle_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb`, `spec/routing/ownership_sweep_spec.rb`, `spec/system/trips_spec.rb`, `spec/support/nws_stub.rb`. No SCSS partial (no rule needed).
- For the reviewer:
  1. 404 for non-members: the design said `current_user.trips.find` gives the 404, but `ApplicationController#record_not_found` redirects HTML to Spots (302). `TripsController#record_not_found` now answers `head :not_found` for the `forecast` action only and calls `super` otherwise; the trip page's redirect is unchanged and specced.
  2. Budget is the sum of the NWS call durations (monotonic clock), stopping at >= 8 s; the slow-failure cut-off is `:unavailable` with a duration > 1 s (exactly 1 s does not stop; specced).
  3. Carried S2F-080 notes: a spot without a finite numeric lat/long is never sent and shows "Forecast unavailable" (the DB columns refuse NaN/Infinity/NULL, so the unit spec builds those in memory); only trip spots, which members already see on the same page, are fetched; an `:ok` result with no periods on the trip days shows "Forecast unavailable".
  4. Rack-attack: the per-angler key is `user:<id>` from `warden.user.user.key`, else `ip:<client_ip>` (prefixed so an id never shares a counter with an address). The session is readable at that point in the stack: "two anglers on one IP each get their own 30" passes. `TripForecast` is not added to `config/mutation.yml` (membership is decided by the existing `set_trip`, not by new code); say so if the reviewer reads it differently.
  6. The gates' showcase trip (`e2e/support/backdoor/showcase.rb`, 3 to 5 days out) now shows the Forecast card and loads its frame from the NWS stand-in; Playwright e2e is green, but the visual-diff baseline for the trip page (if one exists) will change.
  5. The journey's US spot position is unique per run (digits from the run id) so a cached NWS points answer from an earlier local run cannot hide this run's call. The page-wide check is for exact coordinates only, because the spot cards already show members the rounded position; the forecast frame itself is checked for no position at all.
- QA round 1 fixes (2026-12-18, commits 486715d red, d3c4661 green):
  - Finding A (HEAD unthrottled): `Rack::Attack.trip_forecast_request?` now matches `(req.get? || req.head?)` (departs from the design's `req.get?` as QA asked). New examples in `spec/requests/trip_forecast_throttle_spec.rb`: "counts HEAD requests against the same per-angler limit" (30 HEADs 200, the 31st HEAD and a following GET 429, `NwsForecast.for` received exactly 30 times) and "counts HEAD requests against the global cap". The other GET-only throttles (`/`, `/feed`, `/up/ready`) are left alone (outside the card).
  - Note B (direct frame outside the window called NWS): `TripsController#forecast` answers `head :not_found` unless `TripForecast#window == :soon`, before any fetch. New examples in `spec/requests/trip_forecast_spec.rb`: "returns 404 without calling NWS for a trip more than 7 days out", "returns 404 without calling NWS for an ended trip", plus the boundary "still renders the frame for a trip starting 6 days from now". `docs/app_map.yml` trips notes updated.
  - Note C: not changed (non-blocking, cosmetic; the system example already holds across midnight).
  - Red first: `bin/rspec spec/requests/trip_forecast_throttle_spec.rb spec/requests/trip_forecast_spec.rb` -> HEAD examples `expected the response to have status code :too_many_requests (429) but it was :ok (200)`; window examples `expected the response to have a not_found status code (404) but it was 200` (35 examples, 4 failures).
  - Checks (2026-12-18): `bin/verify --fast` green, `bin/lint` green, `bin/tests-accompany-code --base origin/main` ok; the two request specs 35/35 under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day. No e2e change (the journey's trip is today to tomorrow, inside the window).
  - CI gate on d3c4661: green (completed / success, 2026-12-18).

## Review
History: round 1 approved e0c47e4 (24 files, no findings). Round 2 approved d3c4661 (QA fixes for HEAD throttling and the out-of-window frame, no findings). Round 3 (this one) covers the test-only commit aa24b82 from the risk round and the catch-up merge 031b012.

Verdict: approve

Diff identity: not the same (`bin/catch-up-check --old-base af2cd684ce8a0fa8c244ebc0b5195837ce2146e3 --old-head aa24b822c26cced569e8d9dede8fd75d1251e216 --new-main 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e --new-head 031b012825c7a0f32bacbe12113b7a7cb842b717` -> not clean: the merge conflicted in `docs/feature_flags.yml`, and the card's diff of that file differs after the catch-up; `docs/app_map.yml` changed on both sides, which is allowed). So I re-reviewed the full diff `git diff 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e 031b012825c7a0f32bacbe12113b7a7cb842b717` (merge-base = new main 4c8d215; 25 files, +1357/-10). CI gate on head 031b012: completed / success, and every other check on that sha succeeded or was skipped as "Already passed on its pull request?". PR 339 head = 031b012, mergeable_state clean.

Findings: none blocking.

Checked:
- Merge resolution. I compared the old card diff (af2cd68..aa24b82) with the new one (4c8d215..031b012) with `index` lines ignored. The only difference is the context of the `docs/feature_flags.yml` hunk: `trip_forecast` now follows main's `winter_species_content` instead of `trip_form_without_emails`. The branch's diff against main adds the `trip_forecast` block exactly as before (class ui, the same five code paths, the same metric line) and changes nothing in main's `winter_species_content` entry. Every other file in the card, including the card's own lines in `docs/app_map.yml`, is byte-for-byte the same as at aa24b82.
- New spec aa24b82 (`spec/requests/trips_spec.rb`, +160, test-only). It closes the risk gap `request_spec_not_updated` for `TripsController#forecast`. It covers member 200 for the creator and for a non-creator, with the full period line and the source line, no `<html` (`layout: false`) and no exact coordinates. A non-member and an unknown id each get a plain 404 with no Location, no flash and no NWS call. Flag off gives a 404 with no NWS call and the trip page as before. It tests the window at both ends (+6 and ending today render; +7 and ended give a 404 with no call) and the signed-out and EULA redirects with no call. As regressions, `show` and `destroy` still redirect a non-member to Spots with "Record not found". NWS is faked at `NwsForecast.for`, the client boundary, not in the controller under test. The Tests section records which examples fail with the controller reverted to main and which controller mutants they kill. Nothing was deleted, skipped or loosened.
- Re-checked the rest of the diff against the earlier approvals. Non-members get a 404 through `set_trip` and the forecast-only `record_not_found`. The flag check and the window check both run before any fetch. Only rounded positions reach NWS, and the frame has no coordinates, map or link. The throttles (per angler by session user id, global, GET and HEAD) are in `rack_attack.rb`. Queries stay fixed (one ordered spots query plus one count). `e2e/route_coverage.yml`, the privacy and ownership sweeps, and the app map entries are all present and still true. No new host beyond `api.weather.gov` from S2F-080, no env var, no secret.
- Test-first for this round: aa24b82 adds only specs, against code that was already approved, so there is no code that arrived before its test. Commit messages hold no names, emails or account details.

Optional:
- `docs/feature_flags.yml`: the merge dropped the blank line that separates flag entries, so `trip_forecast:` sits right under `winter_species_content`'s `metric:` line while every other entry has a blank line before it. YAML and the registry spec are fine with it; it is cosmetic.
- Earlier optional notes still stand: a trip page left open past the last day lazy-loads a 404 frame and Turbo shows "Content missing" (the card accepts this); the frame's spot-name headings are small (Visual note).

Review-only principles: 1 ok (no new output; the new spec asserts the exact coordinates stay out of the frame) · 2 n/a (no signed-out surface) · 3 ok (no disabled checks added) · 4 n/a (no AzureService) · 5 n/a (lazy GET frame, no form) · 6 n/a (no feed code) · 7 n/a (no admin aggregation) · 8 n/a (no backfill or migration) · 9 ok (the new examples fail with the controller reverted to main, or are labelled invariant guards; the stub is NwsForecast, not the controller under test) · 10 n/a (no new way to see or act on content this round) · 11 n/a (no UI change this round) · 12 ok (commit messages aa24b82 and 031b012 hold no names, emails or account details)

## QA
History: round 1 failed e0c47e4 on criterion 6 (finding A: HEAD unthrottled; note B: out-of-window frame called NWS), pushed test-only f6f60cc. Round 2 passed d3c4661 (both fixed, proven red without the fix). Round 3 (this one) tested the catch-up merge 031b012 (main 4c8d215, S2F-086); no new commits pushed.

The merge changed nothing in the card: `git diff af2cd68 aa24b82` and `git diff 4c8d215 031b012` match line for line, except for the context of the `docs/feature_flags.yml` hunk. `trip_forecast` is still appended last, after S2F-086's `winter_species_content`, and is unchanged. Main's side (`base_public_controller.rb`, fish helper/views, `WinterSpeciesNotes`, `e2e/ci_seed.rb`, `e2e/pages.spec.ts`) touches no trips, rack-attack, route or NWS code.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Forecast card, period lines, gust/rain omission, source line, lazy frame | pass | the named request/unit examples are green on 031b012; CI `Playwright e2e` success on 031b012 (journey "trip forecast: members see wind, gusts and rain for each trip spot"); round 1 screenshots `/tmp/qa-s2f081/` still apply (no view change since) |
| 2 | Periods by local start date, beyond-forecast note, first 5 by name then id | pass | the named unit/request examples and QA's round 1 boundary examples are green |
| 3 | Unavailable / outside coverage; 8 s budget; 1 s slow-failure cut-off | pass | the named unit/request examples and QA's "still makes a call when just under 8 seconds have been spent" are green; the e2e journey is green in CI |
| 4 | Later: date sentence, no NWS; ended / no spots: no card | pass | the named examples, the out-of-window 404 examples (+7, ended) and the +6 boundary are green; the risk-gap examples in `spec/requests/trips_spec.rb` (aa24b82) are green |
| 5 | Members only, 404 / sign-in / EULA, no coordinates, rounded positions, flag off | pass | the named request examples, `location_privacy_sweep_spec`, `ownership_sweep_spec` and the e2e 2-decimal `nws` assertion (CI) are green |
| 6 | 30 per angler per 10 min, 120 global per minute, 429 (GET and HEAD); no N+1 | pass | `spec/requests/trip_forecast_throttle_spec.rb` (GET + HEAD examples) and "uses the same number of queries for 1 and 5 spots" are green |

Also checked on 031b012: the service, request, throttle, trips, ownership-sweep, privacy-sweep, route-coverage and material-symbols specs gave 549/549 on the live clock and under each of SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. On 031b012, CI gate, RSpec (non-system and system), Playwright e2e, Tests accompany code and Changed JS lines are tested are all completed/success. No `config/mutation.yml` subject is touched. `ios: false`.

Ran: `bin/verify --fast` (green) and `bin/spec-for --no-system <the 25 card files>`: 2260 examples, 0 failures, 26 Vitest tests passed. Plain `bin/spec-for` with no arguments saw only 1 or 2 "changed files" in this worktree after the merge, so I passed the card's files explicitly. That looks like a quirk in how the tool picks its base, outside this card.

Remaining non-blocking (unchanged): note C (the system example runs on the live clock) and the reviewer's note about the "Content missing" frame on a stale trip page.

Verdict: pass

## Risk

Verdict: auto_merge
Tier: high (80 structural points: auth +20 rack_attack.rb, config +15 test.rb/rack_attack.rb, routes +5, raw_coordinates +15 trip_forecast.rb, size +25; 25 files, 1367 lines)
Coverage: changed-line 100.0% (67/67), tier needs 95%. Non-system `bin/rspec` green (5039 examples, 0 failures, 63 pending, all Azurite-not-reachable); system specs not run locally (cloud session, no Chrome), covered by CI.
CI gate: workflow `CI gate` completed/success on 031b012 (all 12 workflows and 30 check runs green, incl. RSpec system, Playwright, Brakeman, Rollback safety, Upgrade path). No check run literally named `CI gate` appears in the check-runs API (the workflow run does), so the verdict is read from the workflow run.
Hard stops: none.
Flag: docs/feature_flags.yml diff vs origin/main is exactly one new entry, `trip_forecast`, class ui (exempt), off by default. Confirmed.
Sanity check: coordinates sent to NWS are rounded to Spot::APPROX_LOCATION_PRECISION; forecast action is member-only, flag-gated, 404 outside the window. No raise.

Gaps: none (round 1 gap, request_spec_not_updated, closed by aa24b82).

History: round 1 more_tests/high at d3c4661 (1 gap); round 2 (this one) auto_merge/high at 031b012 after catch-up merge.

## Tests
History: round 1 (this one), risk gaps on d3c4661 -> test-only commit aa24b82.

Gaps closed: 1 of 1 (gap 1 `request_spec_not_updated`, app/controllers/trips_controller.rb). Remaining: none.

Added to `spec/requests/trips_spec.rb` (new `describe 'GET /trips/:id/forecast'`, clock frozen at 2026-06-12 15:00 UTC, `NwsForecast.for` faked with one Saturday period):
- "renders the frame to a member, without the application layout" (200, spot name + full period line + source line, no `<html`, no exact coordinates, one NWS call)
- "renders the frame to a member who did not create the trip"
- "answers a non-member with a plain 404, not the Spots redirect, and calls nobody" (no Location, empty body, no flash, no NWS call)
- "answers a trip id that does not exist with a plain 404"
- "404s without calling NWS when trip_forecast is off for the viewer"
- "keeps the trip page as before when trip_forecast is off: no card, no frame"
- window boundaries: "404s ... trip starting 7 days from now (just past the window)", "renders the frame for a trip starting 6 days from now", "404s ... trip that ended yesterday", "renders the frame for a trip that ends today"
- "redirects a signed-out visitor to sign in without calling NWS", "sends a member without terms to the EULA page without calling NWS"
- regression: "leaves show and destroy redirecting a non-member to Spots" and, under `GET /trips/:id`, "still redirects a non-member to Spots with Record not found"

Proven to fail without the change (`git checkout origin/main -- app/controllers/trips_controller.rb`): 9 of the new examples fail (member 200 x2, non-member/unknown-id 404, flag-off 404, both window 404s, both in-window 200s). Signed-out/EULA/flag-off-page/show-destroy-redirect pass on main too: they are invariant guards, as intended. Targeted mutants of the controller, each killed: drop the window check (2 fail), drop the `record_not_found` forecast override (2 fail), drop the flag check (1 fail), render with layout (1 fail), drop `forecast` from set_trip's `only:` (8 fail).

Bugs found: none.

Runs: `bin/rspec spec/requests/trips_spec.rb` 48/48 under SPEC_CLOCK unset, utc-midnight, month-end, year-end, leap-day; `bin/spec-for --no-system` 2260 examples 0 failures; `bin/verify --fast` passed; rubocop clean.
Risk: `bin/risk-score` -> `Risk: auto_merge  (tier high, 80 structural points, 25 files, 1368 lines)`, changed-line coverage 100.0% (67/67), no gaps.

CI gate on aa24b82: NOT RUN. PR 339 is `mergeable_state: dirty`: main moved to 4c8d215 (S2F-086, #338) and `docs/feature_flags.yml` conflicts (both append a flag entry), so GitHub starts no pull_request workflows for the head. Needs a catch-up merge (developer/orchestrator, `bin/catch-up-check`) before CI gate can go green; not done here (tests-only).

## Visual
History: round 1 d3c4661 vs main af2cd68: pass. Round 2 (this one), head 031b012 vs main 4c8d215 (after the test-only commit aa24b82 and the catch-up merge of S2F-086).

Setup: own worktree from origin/main, scratch dev DB `spot2fish_visual_s2f-081-r2` (seeded, then a dev-login angler's "Visual Soon Trip" (id 3) today..+1 with Tampa and Marathon FL spots and one at -33.86,151.21; "Visual Later Trip" (id 4) +10..+12; "Visual Long Trip" (id 5) +3..+9 with 7 Florida spots; spots created with city set so nothing geocoded). `FEATURE_TRIP_FORECAST=on`, NWS pointed by an untracked scratch initializer at the branch's `e2e/support/stubs.mjs` on 127.0.0.1:3182 (nothing reached api.weather.gov; the stub saw only 2-decimal positions). App on 3181. Default visual pages + `/trips/3,/trips/4,/trips/5`, projects desktop, mobile (Pixel 7), desktop-dark, mobile-dark (colorScheme dark), 52 shots per run. Baseline on main: 52 written. Comparison run twice: both runs 40 passed, the same 12 failed.

Differences:
- `/trips/3`, `/trips/4`, `/trips/5`, all 4 projects, both runs: **intended**. Same render as round 1. Criterion 1: the Forecast card shows period lines for each spot, gusts only where the forecast has them, and the source line. Criterion 3: the Sydney spot shows "Forecast unavailable" next to the US spots. Criterion 4: the trip 10 days out says "The forecast shows up here from Tue, Dec 22." with no frame. Criterion 2: the 7-spot trip shows "Later trip days appear as the forecast reaches them." and "Forecast shown for the first 5 spots.", and its periods stop at Thursday (today+6). The diff is the inserted card pushing the spot cards down; the spot cards themselves are unchanged. Mobile full-page width is 412 (the viewport width), so there is no horizontal scroll. Dark mode is readable, and the header icon renders.
- Everything else (`/`, `/discover`, feed, `/spots`, `/catches`, `/trophies`, `/trips` index, `/profiles`, `/me/edit`, `/admin`; all 4 projects): no difference in either run. The `/profiles` order-per-login noise from round 1 did not appear this time.
- In full-page shots, the "Mark Spot" FAB and the mobile bottom nav sit over forecast text. They are fixed elements drawn at the viewport position, the same as on main over spot cards, so this is not caused by this card.

Non-blocking polish, still open from round 1 (not breakage):
- Spot-name headings (`h6.trip-forecast__spot-name`) are smaller than the 16px period lines.
- The Forecast card sits flush under "End Date".
- New this round: "Forecast unavailable" runs straight into the next spot's heading with no gap (trip 3, every project).

Screenshots: /mnt/project-files/feature-loop-2026-12-18/S2F-081/visual-r2/ (branch full pages per project and trip, top and foot crops, main vs branch and diff for trip 3 desktop).

Verdict: pass

## Privacy
privacy-auditor, PR 339 at d3c4661 vs af2cd68 (2026-12-18): 2 findings (0 HIGH / 0 MEDIUM / 2 LOW). LOW app/services/trip_forecast.rb ~95: rounding lives only in NwsForecast and TripForecast#fetch passes raw spot.lat/long; suggest passing position_of(spot) so the caller doesn't depend on the callee (the "sends only rounded positions to NWS" spec guards it today); class ui agreed. LOW: no explicit spec that another member's private spot name stays out of the frame (names are ERB-escaped; coordinates covered by QA). Clean: no coordinates/map/links in card or frame, member-only 404 via set_trip, auth+EULA inherited, flag/window 404 before any NWS call, no user data, throttle keys user:<id>/ip.

## Conflicts
History: 2026-12-18 catch-up with main 4c8d215 (S2F-086 #338), resolved.
- Files: `docs/feature_flags.yml` only (`docs/app_map.yml` auto-merged).
- Branch wanted: add the `trip_forecast` flag entry at the end of `flags:`. Main (S2F-086, PR 338) wanted: add the `winter_species_content` entry at the end of `flags:`.
- Combined: kept both entries exactly as written. Main's `winter_species_content` comes first, in main's order, and `trip_forecast` follows it. The diff against main is the branch's `trip_forecast` block and nothing else.
- Merge commit 031b012 (`Merge origin/main into card/S2F-081-trip-forecast-card`), pushed.
- Quick checks: `spec/agent_loop/flag_registry_spec.rb` + the card's specs (`spec/services/trip_forecast_spec.rb`, `spec/requests/trip_forecast_spec.rb`, `spec/requests/trip_forecast_throttle_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb`, `spec/requests/trips_spec.rb`): 218 examples, 0 failures. `bin/verify --fast` passed. CI gate on 031b012: success (run 50211746489).
- Catch-up: not clean (old base af2cd684ce8a0fa8c244ebc0b5195837ce2146e3, old head aa24b822c26cced569e8d9dede8fd75d1251e216, new main 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e, new head 031b012825c7a0f32bacbe12113b7a7cb842b717). Reasons from `bin/catch-up-check`: merging the old head with the new main conflicts; main changed docs/feature_flags.yml, which the card's diff touches; the card's diff of docs/feature_flags.yml differs after the catch-up (registry docs/app_map.yml changed on both sides: allowed).
- Verdict: resolved
privacy-auditor round 2, PR 339 at 031b012 vs 4c8d215 (2026-12-18): 0 findings. Delta since round 1 is spec-only (trips_spec.rb) plus the catch-up merge; raw coordinates, public surfaces, param trust, user data and tests re-checked clean.

## Release
- 2026-12-18: merged PR 339 as c4cb0e46cdb5e3d752ffc7cfb3132e12a234b728; previous release Heroku v211 (4c8d215f). Awaiting release-watcher.
- 2026-12-18 release-watcher: Heroku v212 released c4cb0e46 at 05:23:26Z (previous v211, 4c8d215). Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50231914699 (Post-deploy gate c4cb0e46, completed success). Sentry watch: 3 foreground windows of 9 min from SINCE 05:23:26Z (last at 05:56Z, past the 30 min), each healthy (6 checks). monitor.yml latest run is 2026-12-17, before SINCE, not counted. Flag trip_forecast is off in production, nothing undone.
- Status: released
