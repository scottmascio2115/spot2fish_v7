---
id: S2F-080
title: The app can fetch a National Weather Service forecast for a spot, sending only rounded coordinates, cached and failing quietly
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-050
branch: card/S2F-080-nws-forecast-client
depends_on: []
touches_schema: false
ios: false
flag: none              # nothing calls the client until S2F-081, which carries the trip_forecast flag
hard_stop: []           # api.weather.gov is free and keyless: no billing (no paid API, no Azure), no secret, no gate file
overlaps: []            # new files, plus one config line each in config/application.rb and config/environments/test.rb (no card in flight edits them)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, test]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 336
---

## Why
I-050 (Scott picked it, work/decisions.md 2026-12-17 22:27Z): a crew planning a trip opens a
separate weather app to see whether Saturday blows 20 mph at the lake. The trip page (S2F-081)
will show the National Weather Service forecast for each trip spot. This card is the part no
member sees: a small server-side client for the free, keyless NWS API, built so that the only
location that ever leaves our servers is a spot's position rounded to 2 decimals (the same
precision a stranger already sees, `Spot::APPROX_LOCATION_PRECISION`), answers are cached so a
busy trip page costs NWS almost nothing, and any failure becomes a plain "unavailable" answer
instead of an error page. Splitting it out keeps the trip-page card small and lets the client's
rules (rounding, caching, back-off, parsing) be proven by unit specs alone.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Given a spot position with full precision (e.g. 44.987654, -93.123456), `NwsForecast.for(lat:, long:)` asks NWS for `/points/44.99,-93.12` (2 decimals, formatted `%.2f`, never more), sends the User-Agent `Spot2Fish (support@spot2fish.com)` and `Accept: application/geo+json`, then fetches the forecast URL the points answer names (with `?units=us`), and returns status `:ok` with the 12-hour periods in order, each with: name ("Saturday", "Saturday Night"), start and end time (with the offset NWS gives), temperature in °F, wind speed text ("10 to 15 mph"), wind direction ("NW"), gust in mph or nil, chance of rain in percent or nil, and the short forecast ("Partly Sunny").
   Verify: unit: `spec/services/nws_forecast_spec.rb` "rounds the position to 2 decimals before it leaves the server", "sends the generic User-Agent and geo+json Accept header", "follows the forecast URL from the points answer" and "returns the periods with temperature, wind, gust, rain chance and short forecast"
2. The gust is read from each period's detailed forecast text: "with gusts as high as 25 mph" gives 25; a period with no such phrase gives nil. A chance of rain NWS reports as null gives nil (not 0).
   Verify: unit: `spec/services/nws_forecast_spec.rb` "reads the gust from the detailed forecast text", "leaves the gust nil when the text names none" and "keeps a null rain chance as nil"
3. A position NWS does not cover (the points request answers 404, as for anywhere outside the US) returns status `:outside_coverage` with no periods; the answer is cached for 30 days, so asking again for the same rounded position makes no request.
   Verify: unit: `spec/services/nws_forecast_spec.rb` "returns outside_coverage on a 404 from points and does not ask again for 30 days"
4. Every other failure returns status `:unavailable` with no periods and never raises: a timeout or connection error, any non-2xx status (429, 500, 503), a body that is not the expected JSON, or a forecast URL in the points answer that is not on the configured NWS host or not under `/gridpoints/`. After a failure the same position (or forecast URL) is not asked again for 5 minutes (the back-off). Each failure writes one log line naming only the step (`points` or `forecast`) and the HTTP status or exception class name: never the URL, a coordinate or a grid position.
   Verify: unit: `spec/services/nws_forecast_spec.rb` "returns unavailable on a timeout", "returns unavailable on 429, 500 and 503", "returns unavailable on malformed JSON", "refuses a forecast URL on another host or path", "backs off for 5 minutes after a failure" and "logs the step and status without coordinates"
5. Caching: the points answer for a rounded position is cached 30 days and the forecast for its URL 1 hour. A second call within the hour makes no request; a call after the hour fetches the forecast again but not the points. Two spots that round to the same position share one cache entry.
   Verify: unit: `spec/services/nws_forecast_spec.rb` "serves a repeat within the hour from cache", "re-fetches the forecast after an hour but not the points" and "two spots in the same rounded square share one request"
6. No spec reaches the internet: in the test environment the NWS base URL is `https://nws.example.test`, which WebMock stubs in the client's specs and nothing else answers; development and production use `https://api.weather.gov`.
   Verify: unit: `spec/services/nws_forecast_spec.rb` "uses the .test base URL in the test environment" and "defaults to https://api.weather.gov" (asserts `NwsForecast::DEFAULT_BASE_URL`, the constant `config/application.rb` reads)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One plain-Ruby service, `app/services/nws_forecast.rb`, class `NwsForecast`, public entry `NwsForecast.for(lat:, long:)` returning an immutable `NwsForecast::Result` (`Data.define(:status, :periods)`, status one of `:ok`, `:outside_coverage`, `:unavailable`; periods an array of `NwsForecast::Period` `Data.define(:name, :starts_at, :ends_at, :temperature_f, :wind_speed, :wind_direction, :gust_mph, :precip_pct, :short_forecast)`). The class rounds the position itself (`lat.to_f.round(Spot::APPROX_LOCATION_PRECISION)`, formatted with `format('%.2f', ...)`), so no caller can send more precision by mistake.
- HTTP with HTTParty (already used by `TurnstileVerifier`, `ContentModerationService`): `open_timeout: 2`, `read_timeout: 4`, no redirects followed (`follow_redirects: false`), headers `User-Agent: Spot2Fish (support@spot2fish.com)` (the same generic app name and address as `config/initializers/geocoder.rb`, kept as `NwsForecast::USER_AGENT`; never a member's address) and `Accept: application/geo+json`. Rescue `HTTParty::Error`, `Net::OpenTimeout`, `Net::ReadTimeout`, `SocketError`, `SystemCallError`, `OpenSSL::SSL::SSLError` and `JSON::ParserError` (and `KeyError`/`TypeError` from missing fields) into `:unavailable`. No `Sentry.capture_*`: NWS outages are expected and the result is shown as "Forecast unavailable".
- Base URL: `Rails.configuration.x.nws_base_url`, default `'https://api.weather.gov'` set in `config/application.rb` (as a literal there, mirrored by `NwsForecast::DEFAULT_BASE_URL`, which the spec compares; the class falls back to the constant when the config is nil), overridden to `'https://nws.example.test'` in `config/environments/test.rb` (outside the E2E block; S2F-081 adds the E2E stub override inside it). No env var, no credential.
- Flow: `GET {base}/points/{lat},{lon}`; read `properties.forecast`; accept it only if its scheme+host equal the base URL's and its path starts with `/gridpoints/` (else `:unavailable`); `GET {forecast}?units=us`; read `properties.periods`. Period fields: `name`, `startTime`/`endTime` parsed with `Time.iso8601` (keep the offset), `temperature` (`temperatureUnit` must be `F`, else `:unavailable`), `windSpeed`, `windDirection`, `probabilityOfPrecipitation.value` (nil stays nil), `shortForecast`, and the gust from `detailedForecast` with `/gusts as high as (\d+) mph/i`. The detailed text itself is not kept.
- Cache (`Rails.cache`, Redis in production): key `['nws_points', '44.99,-93.12']` holding the forecast URL or `:outside_coverage` for 30 days; key `['nws_forecast', forecast_url]` holding the periods as plain hashes (rebuilt into `Period`s on read) for 1 hour. A failure writes `:unavailable` under the same key for 5 minutes (`NwsForecast::BACKOFF = 5.minutes`): that is the back-off NWS asks for (it suggests retrying after about 5 s; we wait longer and never sleep inside a web request). 404 on points is `:outside_coverage` (30 days); 404 on the forecast URL is `:unavailable` (NWS answers that way briefly when a grid is being rebuilt).
- Log line: `Rails.logger.info` with `event: 'nws_forecast'`, `step: 'points'|'forecast'`, `outcome: 'outside_coverage'|'unavailable'` and `status:` (the integer status or the exception class name), in the form the app's other structured events use (`lib/structured_log.rb`). Nothing else.
- Specs: `spec/support/nws_stub.rb` (modelled on `spec/support/content_safety_stub.rb`: enables WebMock and `disable_net_connect!` for the example, resets after) with fixture JSON for a points answer and a forecast answer under `spec/fixtures/files/nws/` (hand-written, short: 4 periods, one with a gust phrase, one with a null rain chance). Cache specs swap `Rails.cache` for an `ActiveSupport::Cache::MemoryStore` for the example and restore it (test uses `:null_store`); time with `travel_to`.
- `docs/app_map.yml`: add `app/services/nws_forecast.rb` to the `trips` feature's code and its spec to the feature's specs, with one note line: "NwsForecast: api.weather.gov client, rounded coordinates only, cached (S2F-080)."

## Out of scope
- Any page, route, view, flag or rack-attack rule (S2F-081). Nothing calls `NwsForecast` in this PR except its specs.
- Slice 2 of I-050 (pressure trend from `forecastGridData`, an hourly wind strip): DEFERRED, see S2F-081 Out of scope.
- Observations (`/stations/.../observations/latest`) for I-017's catch conditions: not carded. If I-017 is carded later it should reuse this class (and its rounding, User-Agent, cache and back-off) rather than add a second client.
- Retrying inside the request, background prefetching, or warming the cache on trip create.

## Notes for the developer
- **New outbound host: `api.weather.gov`** (National Weather Service API, US government, free, no key, no account). It is not a hard stop under docs/agent_workflow.md: `billing` covers paid APIs, Azure and dynos/add-ons, and this is none of those; there is no secret (no key, the User-Agent address is the same public support address the geocoder already sends); no gate file changes. Terms: NWS asks for an identifying User-Agent and has unpublished rate limits; the cache plus 5-minute back-off keep us well under them. It covers the US (and territories) only and forecasts about 7 days.
- Invariant, spot privacy (strategy never-list: exact coordinates of a private spot reaching anyone but its owner, in any API): only the 2-decimal position is ever sent. The forecast URL NWS returns holds a grid office and cell, not our coordinates, but treat it as location data anyway: never log it. The privacy-auditor pass should look at the outbound request and the log line.
- Files: `app/services/nws_forecast.rb`, `config/application.rb`, `config/environments/test.rb`, `spec/services/nws_forecast_spec.rb`, `spec/support/nws_stub.rb`, `spec/fixtures/files/nws/{points,forecast}.json`, `docs/app_map.yml`.
- WebMock is off by default in this suite (only the content-safety helper turns it on). The base URL in test is a `.test` host so an unstubbed call fails fast with a connection error instead of reaching NWS.
- Check `Rails.cache` serialisation: store plain hashes and strings (and the `:outside_coverage`/`:unavailable` symbols, as `LocationGeocoder` stores `:not_found`), never `Data` objects.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1)

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/336 (branch `card/S2F-080-nws-forecast-client`, head `35961c8`)
- Quick checks, 2026-12-17, all passed: `bin/verify --fast` (app map OK, rubocop clean, 112 mapped examples 0 failures), `bin/lint` (exit 0), `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby --base origin/main` (79/79 lines, 18/18 branch arms). No `app/javascript/` change, so no `yarn test`. `config/mutation.yml` untouched.
- SPEC_CLOCK: `spec/services/nws_forecast_spec.rb` 44 examples, 0 failures at `utc-midnight`, `month-end`, `year-end`, `leap-day` (every example runs under `travel_to Time.utc(2026, 6, 12, 15)`).
- CI gate: green on head `35961c8` (2026-12-17; RSpec both legs + aggregate, Playwright e2e, changed-lines and tests-accompany checks all success).
- Red first:
  - `bin/rspec spec/services/nws_forecast_spec.rb` (commit 5f9aaf4, before the service and config existed) -> `NameError: uninitialized constant NwsForecast` / `0 examples, 0 failures, 1 error occurred outside of examples`. Every example of criteria 1-6 sits under `RSpec.describe NwsForecast`, so all failed because the client was missing. (The config lines were also absent at that commit, so "uses the .test base URL in the test environment" had nothing to read either.)
  - After the first implementation run, 13 examples failed because the suite does not load WebMock's RSpec matchers (`have_been_made`); fixed in `spec/support/nws_stub.rb` by including `WebMock::Matchers` (not `webmock/rspec`, which would hook WebMock globally). That was a spec-harness bug, not a behaviour change.
- E2E: none added. Nothing in this card is visible in a browser and no route is added (S2F-081 brings the page and its e2e).
- Files: `app/services/nws_forecast.rb` (new), `config/application.rb` (`config.x.nws_base_url = 'https://api.weather.gov'`), `config/environments/test.rb` (`'https://nws.example.test'`, outside the E2E block), `spec/services/nws_forecast_spec.rb`, `spec/support/nws_stub.rb`, `spec/fixtures/files/nws/{points,forecast}.json`, `docs/app_map.yml` (trips: code, spec, note line).
- For the reviewer:
  - Rescue list is the card's plus `ArgumentError` (from `Time.iso8601` on an unreadable time) and `NwsForecast::UnexpectedAnswer` (my own: forecast URL off host/path, non-F temperature, `periods` not an array of objects). Without the `periods` shape check a `null` periods value would have raised `NoMethodError`.
  - The forecast URL is accepted only if scheme, host and port all equal the base URL's and the path starts with `/gridpoints/` (`'/gridpointsX/...'`, `http://`, another port, relative and unparseable URLs are refused; spec "refuses a forecast URL on another host or path").
  - When the forecast URL is refused, or the answer has the wrong shape, the log line's `status` is the exception class name (`NwsForecast::UnexpectedAnswer`); HTTP failures log the integer status; network and parse errors their class name (never `e.message`, which for a timeout can carry the URL).
  - The cache holds the URL string, the `:outside_coverage`/`:unavailable` symbols, and arrays of symbol-keyed hashes of strings/integers/nil (times kept as the ISO strings with their offset); `Period`s are rebuilt on read.
  - The forecast request uses HTTParty's `query: { units: 'us' }`; redirects are not followed (a 301 is `:unavailable`).
  - Local env note: the fresh worktree needed `yarn install && yarn build && yarn build:css` before the trips request specs and `bin/lint` could run (missing `node_modules`/built CSS), not a code issue.

## Review
History: round 1 (this one).

Reviewed PR 336 at head `35961c8097cc8f7a4a9eca6aab64ff1415e3ef8b` against main `8c65c2d933c62cc71fd319786d43010369fec2d0` (merge-base the same sha). `CI gate`: completed / success on the head sha.

Verdict: changes

1. `app/services/nws_forecast.rb:115` and `:124` (`JSON.parse(response.body).fetch('properties').fetch(...)`): a 200 answer whose JSON body is valid but not an object raises `NoMethodError` out of `NwsForecast.for`. That covers a body of `null`, a number or string literal (`JSON.parse('null')` is `nil`, so `nil.fetch` is called), and `{"properties": null}` or `{"properties": "x"}` on either step. `NoMethodError` is not in `FAILURES` and is not a `TypeError` subclass. Criterion 4 says "a body that is not the expected JSON ... never raises", and S2F-081 will call this from a page, so one bad NWS answer would become a 500. The spec "returns unavailable when an expected field is missing" covers `{}` and `[]` only. Done looks like this: the parsed body and `properties` are checked to be Hashes before `fetch` (for example raise `UnexpectedAnswer` unless `is_a?(Hash)`, and do not add a blanket `NoMethodError` rescue). The spec gains cases for `null`, `{"properties": null}` on points and on the forecast step, and asserts `:unavailable` plus one log line naming the step. Commit the failing spec first, as before.

Optional:
- `FAILURES` follows the card's list, but `Net::HTTP` can also raise `EOFError` (an `IOError`, not a `SystemCallError`) and `Net::HTTPBadResponse` on a dropped or garbled connection. Both would escape the "never raises" promise in the same way. Consider adding them, each with a spec.
- An answer with `periods: []` is cached for an hour as `:ok` with no periods. That is harmless here, but S2F-081 should render it like "unavailable".
- `## Dev` has one aggregated `Red first:` line (NameError for the whole file) rather than one per test. That is acceptable here because every example was red for that reason, but the fix for finding 1 should get its own line.
- The "is immutable" example cannot fail for any `Data.define` value. It is harmless but proves nothing.

Review-only principles: 1 ok (only the 2-decimal position the card names leaves the server; the forecast URL and coordinates are never logged, and a spec asserts it); 2 n/a (no signed-out surface); 3 ok (no disabled checks); 4 n/a (no AzureService); 5 n/a (no form); 6 n/a (no feed code); 7 n/a (no admin); 8 n/a (no backfill or migration); 9 finding: the tests do fail without the change (red commit 5f9aaf4 precedes the code) and nothing under test is stubbed (only HTTP via WebMock), but the shape tests miss non-object JSON, see finding 1; 10 n/a (no new way to see or act on content); 11 n/a (no UI); 12 ok (the only address is the generic support address the card names).

Other checks: the new outbound host `api.weather.gov` is named by the card (idea I-050, `Source: market`, nothing copied from another app). There is no env var, credential, route, flag or Sentry call. The two config lines match the design. The `docs/app_map.yml` trips entry lists the code, spec and note line. There is no coverage skip and no `config/mutation.yml` change. The tests-first commit order holds. No e2e test is needed because nothing is user-visible and no route is added.
