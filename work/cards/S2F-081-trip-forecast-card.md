---
id: S2F-081
title: Trip members see the weather forecast (temperature, wind, gusts, rain chance) for each trip spot on the trip page
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-050
branch: card/S2F-081-trip-forecast-card
depends_on: [S2F-080]   # NwsForecast and config.x.nws_base_url must be on main
touches_schema: false
ios: false
flag: trip_forecast
hard_stop: []           # one new docs/feature_flags.yml entry, off, class ui (NewFlagEntries exemption); free keyless API is not billing; no secret, no env var
overlaps: [S2F-072, S2F-071]   # S2F-072: app/controllers/trips_controller.rb, docs/feature_flags.yml, spec/requests/trips_spec.rb, e2e/journeys.spec.ts, e2e/support/backdoor/commands.rb; S2F-071: e2e/support/backdoor/commands.rb, e2e/journeys.spec.ts. Also config/routes.rb and config/initializers/rack_attack.rb (hot files: check other I-051/I-053 cards in flight)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: null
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
3. A spot that NWS doesn't cover (outside the US) or whose forecast can't be fetched shows its name with "Forecast unavailable", and the other spots still show their forecast. Fetching stops once the request has spent 8 seconds talking to NWS: every spot not yet fetched shows "Forecast unavailable" and the frame still answers 200.
   Verify: e2e: same journey (a trip spot outside the US shows "Forecast unavailable" next to a US spot with periods) · integration: `spec/requests/trip_forecast_spec.rb` "shows Forecast unavailable for an uncovered spot and the forecast for the rest", "shows Forecast unavailable when NWS errors" · unit: `spec/services/trip_forecast_spec.rb` "stops calling NWS after the 8-second budget and marks the rest unavailable"
4. When the trip starts more than 7 days from now, the card asks NWS for nothing and says "The forecast shows up here from <Mon, Dec 22>" (the day 6 days before the first trip day). A trip that has ended, or one with no spots, shows no Forecast card.
   Verify: integration: `spec/requests/trip_forecast_spec.rb` "shows when the forecast will appear for a trip more than 7 days out, without a frame", "shows no forecast card for an ended trip" and "shows no forecast card for a trip without spots" · unit: `spec/services/trip_forecast_spec.rb` "window: under way, within 7 days, later, ended"
5. Only trip members can see a forecast. Asking for another trip's forecast returns 404, a signed-out visitor is sent to sign in, and a user who hasn't accepted the terms is sent to the terms page. The forecast shows no coordinates, no map and no link with coordinates, only spot names members already see on the page. The NWS requests carry the spot positions rounded to 2 decimals, never the exact ones.
   Verify: e2e: same journey (the stub's recorded `nws` calls hold only 2-decimal positions, and the exact spot coordinates appear nowhere in the stub calls or the page) · integration: `spec/requests/trip_forecast_spec.rb` "returns 404 for a trip the user is not a member of", "redirects a signed-out visitor to sign in", "sends a user without terms to the EULA page" and "sends only rounded positions to NWS" · `spec/routing/location_privacy_sweep_spec.rb` (new `trips#forecast` entry)
6. With the `trip_forecast` flag off for the viewer, the trip page is exactly as before (no card, no frame) and the forecast URL returns 404 without calling NWS.
   Verify: integration: `spec/requests/trip_forecast_spec.rb` "hides the card and 404s the frame when trip_forecast is off"
7. One angler can ask for at most 30 forecast frames in 10 minutes, and the whole app at most 120 a minute. After that they get a 429. The frame adds a fixed number of queries however many spots the trip has (no N+1).
   Verify: integration: `spec/requests/trip_forecast_throttle_spec.rb` "lets an angler load 30 forecasts in 10 minutes, then 429s the 31st", "two anglers on one IP each get their own 30" and "the global cap 429s the 121st in a minute" · `spec/requests/trip_forecast_spec.rb` "uses the same number of queries for 1 and 5 spots"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Route: `resources :trips, except: %i[edit update] do get :forecast, on: :member end` → `GET /trips/:id/forecast`, `trips#forecast`, `forecast_trip_path`. `TripsController`: add `:forecast` to `set_trip`'s `only:` (so `current_user.trips.find` gives the 404 for non-members). The action returns `head :not_found` unless `FeatureFlag.enabled?(:trip_forecast, current_user)`, builds `@forecast = TripForecast.new(@trip)` and renders `trips/forecast` with `layout: false`. `authenticate_user!` and `ensure_eula!` stay inherited. `show` gets no new code: the view asks `TripForecast`.
- `app/services/trip_forecast.rb`, `TripForecast.new(trip, today: Date.current, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })` (both injectable so the window and budget specs need no real waiting). It holds the rules:
  - `window`: `:ended` if `trip.end_date.to_date < today`, `:later` if `trip.start_date.to_date > today + 6`, else `:soon`. `available_from` = `trip.start_date.to_date - 6`. `days` = `[start, today].max..[end, today + 6].min`. `beyond_forecast?` = `trip.end_date.to_date > today + 6`.
  - `spots`: `trip.spots.order(:name, :id).limit(5)` (one query), `more_spots?` from one `count`.
  - `entries`: for each spot, `NwsForecast.for(lat: spot.lat, long: spot.long)` (S2F-080 rounds before sending) once the frame is rendering, keeping only periods whose `starts_at.to_date` (offset kept) is in `days`. Spots that round to the same position reuse the first result inside the request. Budget: `BUDGET_SECONDS = 8`, measured with the monotonic clock. Once it is spent, remaining spots get `:unavailable` without a call.
  - `line_for(period)` builds the text in criterion 1 (`°F` from `temperature_f`; `"#{wind_direction} #{wind_speed}"`; `", gusts to #{gust_mph} mph"` only when present; `"#{precip_pct}% rain"` only when non-nil; `short_forecast`; parts joined with " · ").
- Trip page (`trips/show.html.erb`), inside the card body above the spots list, only when the flag is on, the trip has spots and the window is not `:ended`: partial `trips/_forecast_card.html.erb`. A `card mb-2` with header `m3_icon('partly_cloudy_day')` "Forecast". For `:later` it holds the "shows up here from" sentence (`available_from.strftime('%a, %b %-d')`) and no frame. For `:soon` it holds `turbo_frame_tag 'trip_forecast', src: forecast_trip_path(@trip), loading: :lazy` with "Loading forecast…" inside. The frame view `trips/forecast.html.erb` renders `turbo_frame_tag 'trip_forecast'` with one block per spot (spot name as a heading, a `<ul>` of period lines or "Forecast unavailable"), the beyond-forecast and first-5 sentences when they apply, and the source line. No link to weather.gov (its forecast URLs carry coordinates), no coordinates, no map, no other angler's name. If the frame request fails (429, 500), Turbo shows its default; leave it.
- Material icon: `partly_cloudy_day`, already in the subset (`app/assets/fonts/material-symbols-icons.txt`, checked by `spec/lib/material_symbols_spec.rb`). Don't add icons to the subset or change the font.
- Rack-attack (`config/initializers/rack_attack.rb`): `def self.trip_forecast_request?(req) = req.get? && route_path(req).match?(%r{\A/trips/\d+/forecast\z})`. `throttle('trip_forecast/user', limit: 30, period: 10.minutes)` keyed by the signed-in user's id read from the session (`Array(req.session['warden.user.user.key']&.first).first`, falling back to `client_ip(req)` when there is none), and `throttle('trip_forecast/global', limit: 120, period: 1.minute) { 'trip-forecast-global' if trip_forecast_request?(req) }`. Keep the shared `throttled_responder` as it is. If the session key is not readable at that point in the middleware stack, the "two anglers on one IP" example fails: stop and write it in the card's Dev section rather than switching to IP-only.
- E2E: add an NWS stand-in to `e2e/support/stubs.mjs`: `GET /nws/points/{lat},{lon}`, recorded under a new `nws` kind in `/__calls`, returns 404 when lat < 0 (the journey's "outside the US" spot sits south of the equator), else a points answer whose `properties.forecast` is `http://127.0.0.1:<port>/nws/gridpoints/TST/1,1/forecast`. `GET /nws/gridpoints/TST/1,1/forecast` returns 14 periods starting today in UTC, one with "with gusts as high as 25 mph" and one with a null rain chance. In `config/environments/test.rb`'s `if real_backends` block, set `config.x.nws_base_url = "http://127.0.0.1:#{ENV.fetch('E2E_STUB_PORT', 4010)}/nws"`. S2F-080's host check compares against the configured base, so the stub host passes there and nowhere else.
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
