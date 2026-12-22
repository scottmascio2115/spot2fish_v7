---
id: S2F-080
title: The app can fetch a National Weather Service forecast for a spot, sending only rounded coordinates, cached and failing quietly
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/high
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
- 2026-12-18 releaser: merged as af2cd684ce8a0fa8c244ebc0b5195837ce2146e3

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/336 (branch `card/S2F-080-nws-forecast-client`, head `44c35d8`; review round 1 fixes in `4ca68f1` (red) and `44c35d8` (fix)). `origin/main` is still `8c65c2d`, so no merge was needed.
- Quick checks, 2026-12-17, all passed on `44c35d8`: `bin/verify --fast` (exit 0), `bin/lint` (exit 0), `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby --base origin/main` (79/79 lines, 22/22 branch arms). No `app/javascript/` change. `config/mutation.yml` untouched.
- SPEC_CLOCK: `spec/services/nws_forecast_spec.rb` 58 examples, 0 failures at `utc-midnight`, `month-end`, `year-end`, `leap-day`.
- CI gate: completed / success on head `44c35d8` (2026-12-17).
- Red first:
  - Round 0: `bin/rspec spec/services/nws_forecast_spec.rb` (commit 5f9aaf4, before the service and config existed) -> `NameError: uninitialized constant NwsForecast`. Every example of criteria 1-6 failed for that reason.
  - Review finding 1, `bin/rspec spec/services/nws_forecast_spec.rb` at commit 4ca68f1 -> `58 examples, 14 failures`:
    - "a body that is valid JSON but not an object returns unavailable for {null, a number, a string, null properties, string properties, number properties} from points and logs the points step once" (6) and the same six "... from the forecast URL and logs the forecast step once" -> `expected no Exception, got #<NoMethodError: undefined method 'fetch' for nil>` (`for an instance of Integer` / `String` for the other bodies).
    - "returns unavailable on EOFError (a dropped or garbled connection) and logs its class" -> `Failure/Error: EOFError`.
    - "returns unavailable on Net::HTTPBadResponse (a dropped or garbled connection) and logs its class" -> `Failure/Error: Net::HTTPBadResponse`.
- E2E: none added. Nothing in this card is visible in a browser and no route is added (S2F-081 brings the page and its e2e).
- Files: `app/services/nws_forecast.rb`, `config/application.rb`, `config/environments/test.rb`, `spec/services/nws_forecast_spec.rb`, `spec/support/nws_stub.rb`, `spec/fixtures/files/nws/{points,forecast}.json`, `docs/app_map.yml`. Round 1 changed only the service and its spec.
- Review round 1:
  1. Fixed. A new private `properties(response)` is the single reader of both answers: it raises `Outcome(:unavailable, BACKOFF, status)` on a non-2xx (this replaces `check!`), parses the body, and raises `UnexpectedAnswer` unless the body is a Hash and its `properties` is a Hash. No `NoMethodError` rescue was added. The spec has a new group "a body that is valid JSON but not an object" covering `null`, `42`, `"x"`, `{"properties": null}`, `{"properties": "x"}` and `{"properties": 7}` on the points step and on the forecast step. Each asserts that it does not raise, returns `:unavailable` with no periods, and writes one log line `{event: 'nws_forecast', step: 'points'|'forecast', outcome: 'unavailable', status: 'NwsForecast::UnexpectedAnswer'}`. The points cases also assert that no forecast request was made. Side effect: a missing `properties` key now logs `NwsForecast::UnexpectedAnswer` instead of `KeyError`. Both are `:unavailable`, and no spec or caller depends on the class name.
  - Optional, EOFError / Net::HTTPBadResponse: done. Both are added to `FAILURES`, each with a spec asserting `:unavailable` and a log line naming the class.
  - Optional, `periods: []` cached as `:ok`: left as is, per the reviewer. S2F-081 should render an empty `:ok` like "unavailable".
  - Optional, the one aggregated Red first line: this round has one line per test (above).
  - Optional, the "is immutable" example: kept. Removing a test is outside what I may do, and it is harmless.
- For the reviewer: to stay under `Metrics/ClassLength` (100) without a disable, the status check moved into `properties` and `nws_forecast_url?` parses both URLs with one `map`. Behaviour is otherwise unchanged, and all 44 earlier examples still pass.

## Review
History: round 1 (head 35961c8): changes, 1 finding (non-object JSON raised NoMethodError). Round 2 (this one).

Reviewed PR 336 at head `44c35d8a0c321324c853c7857b96cb1813771ba7` against main `8c65c2d933c62cc71fd319786d43010369fec2d0` (merge-base the same sha, no catch-up merge). Full diff re-read; round 2 changed only `app/services/nws_forecast.rb` and `spec/services/nws_forecast_spec.rb`. `CI gate`: completed / success on the head sha.

Verdict: approve

Round 1 finding 1 is fixed. `properties(response)` (`app/services/nws_forecast.rb:137-143`) is now the single reader of both answers: it raises `Outcome` on a non-2xx, then raises `UnexpectedAnswer` unless the parsed body is a Hash and its `properties` is a Hash. No blanket `NoMethodError` rescue was added. A non-string `forecast` falls to `nws_forecast_url?` (`url.to_s`), which returns false, and a non-Hash `probabilityOfPrecipitation` raises `TypeError` from `dig`, which is in `FAILURES`. The new spec group (`spec/services/nws_forecast_spec.rb:237-268`) covers `null`, `42`, `"x"` and `properties` set to null, a string or a number on both steps. Each case asserts no raise, `:unavailable` with no periods, and exactly one log line naming the step. The points cases also assert that no forecast request was made. The red commit `4ca68f1` (spec only) comes before the fix `44c35d8` (service only), and `## Dev` has a `Red first:` line for each test. The optional `EOFError` / `Net::HTTPBadResponse` item was also done, with a spec for each.

No findings.

Optional:
- Still carried to S2F-081: render an `:ok` result with `periods: []` like "unavailable".
- The "is immutable" example still cannot fail. It is harmless.

Review-only principles: 1 ok (only the 2-decimal position leaves the server; the forecast URL and coordinates are never logged, and a spec asserts it); 2 n/a (no signed-out surface); 3 ok (no disabled checks; ClassLength was met by restructuring, not a disable); 4 n/a (no AzureService); 5 n/a (no form); 6 n/a (no feed code); 7 n/a (no admin); 8 n/a (no backfill or migration); 9 ok (red commits 5f9aaf4 and 4ca68f1 come before the code; only HTTP is stubbed, via WebMock); 10 n/a (no new way to see or act on content); 11 n/a (no UI); 12 ok (only the generic support address the card names; commit messages carry no personal details).

Other checks (unchanged from round 1): the outbound host `api.weather.gov` is named by the card (I-050, `Source: market`, nothing copied). There is no env var, credential, route, flag or Sentry call. The config lines match the design. The `docs/app_map.yml` trips entry is truthful. There is no coverage skip and no `config/mutation.yml` change. No gate files are touched. No e2e test is needed because nothing is user-visible and no route is added.

## QA
History: round 1 (head 44c35d8 -> 2b85e09, test-only commit): pass. `CI gate` completed / success on 2b85e09.

Head tested: `44c35d8` (developer) plus QA test-only commit `2b85e09` (`spec/services/nws_forecast_spec.rb`, new group "QA: edges the examples above do not reach", 13 examples). Test DB `spot2fish_test_s2f080_qa`. No UI, route, flag or iOS in this card, so no app run or Playwright. Every spec stubs HTTP with WebMock (`disable_net_connect!`) against `https://nws.example.test`.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Rounded `/points/44.99,-93.12`, UA + Accept headers, forecast URL with `?units=us`, periods with all fields | pass | Named examples exist and pass. QA added: "rounds across a whole degree and keeps two decimals (44.996,-93.1251 -> 45.00,-93.13)", "asks with the 2 s connect and 4 s read timeouts and never follows a redirect" |
| 2 | Gust from detailed text, nil without; null rain chance nil | pass | Named examples pass. QA added: "reads the gust whatever its case, and leaves it nil when the detailed text is missing or phrased otherwise" (`With Gusts As High As 40 MPH` -> 40; missing/null text and "gusts up to" -> nil) |
| 3 | 404 on points -> `:outside_coverage`, cached 30 days | pass | "returns outside_coverage on a 404 from points and does not ask again for 30 days" (30d-1min no request, 30d+1min re-asks) |
| 4 | Every other failure `:unavailable`, never raises, 5-min back-off, one log line with step + status only | pass | Named examples pass. QA added: look-alike hosts (`https://nws.example.test@evil...`, `nws.example.test.evil.example`, protocol-relative) refused with no request; periods that are null/number/string, a number or string rain chance, a null or number start time all give `:unavailable` without raising and one `forecast` log line; a points `SocketError` whose message carries the URL and coordinates logs only `status: 'SocketError'`, once, and the back-off repeat does not log again |
| 5 | Points 30 d, forecast 1 h; repeat in the hour served from cache; after the hour forecast only; same square shares | pass | Named examples pass (59/61 min boundaries). QA added: "keeps neighbouring rounded squares apart: their own request, cache entry and forecast" (44.98 vs 44.99 get separate points requests and different forecasts) |
| 6 | `.test` base URL in test, `api.weather.gov` default | pass | "uses the .test base URL in the test environment", "defaults to https://api.weather.gov" (also checks the literal in `config/application.rb`) |

Do the tests bite: these temporary mutants of `app/services/nws_forecast.rb` (reverted, never committed) each failed at least one example. Dropping `periods.all?(Hash)`: 3 failures. Setting `read_timeout` to 40: 1 failure. Replacing the scheme/host/port check with a string-prefix check: 2 failures. A case-sensitive gust regex: 1 failure. A forecast cache key without the URL: 2 failures. Before QA, the first and third mutants survived the developer's 58 examples. Thinking through the named criteria: a flipped TTL or a changed back-off boundary, rounding to 3 decimals, `precip.to_i`, or dropping the host/path check would each fail a named example.

Time: `spec/services/nws_forecast_spec.rb` 71 examples, 0 failures under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`. Every example runs under `travel_to`.

Gates: `bin/tests-accompany-code --base origin/main` ok. `config/mutation.yml` is not touched, so no mutation run is needed. Changed-lines coverage was 79/79 lines and 22/22 arms per `## Dev`; QA changed no app lines.

Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` (139 examples, 0 failures), `bin/rubocop` on the spec (clean).

Optional, not blocking (for S2F-081 or later):
- A `NaN` or infinite coordinate does not raise. It is sent as `/points/NaN,...` or `Inf` and comes back as a non-2xx, so the result is `:unavailable`. Spot columns should never hold these values, but S2F-081 could skip a spot that has no valid position.
- `nil` lat/long becomes `0.00,0.00` and is sent to NWS (answer: outside coverage). S2F-081 should only call it for spots that have a position.
- Still carried from review: an `:ok` result with `periods: []` should render as "unavailable".

Verdict: pass

## Risk
Verdict: auto_merge
- Tier high, 50 structural points (+15 config, +15 raw_coordinates app/services/nws_forecast.rb, +20 size), 8 files, 945 lines.
- Changed-line coverage 100.0% (79/79); tier needs 95%.
- Specs: `bin/rspec` without system specs (cloud session, no Chrome): 4933 examples, 0 failures. System specs relied on `CI gate` for head 2b85e09: completed / success (RSpec system, Playwright, Brakeman, runtime smoke all success).
- Gaps: none. Raw-coordinates flag reviewed: the client rounds to 2 decimals itself, logs only step and status, and nothing calls it yet.
- Hard stops: none.
- History: round 1 (this one).

## Privacy
privacy-auditor, PR 336 at 2b85e09 vs 8c65c2d (2026-12-17): 1 finding (0 HIGH / 0 MEDIUM / 1 LOW). LOW app/services/nws_forecast.rb:60-62: nil/NaN/Infinity positions become 0.00,0.00/NaN/Inf and are sent; no leak, but the caller (S2F-081) must skip spots without a valid position and fetch only spots the viewer can already see. Info: a private spot's position rounded to 0.01 deg goes to api.weather.gov (same precision display_lat shows strangers; accepted by the card). Clean: rounding in one place, logs carry no URL/position/message, cache keys coarse, generic User-Agent, forecast URL pinned (scheme/host/port + /gridpoints/), no routes/params/Sentry/AI.

## Release
- 2026-12-18 releaser: merged PR 336 (squash) as af2cd684ce8a0fa8c244ebc0b5195837ce2146e3; previous release v207 (8c65c2d9). Awaiting release-watcher.

## Release
- Merge: af2cd684ce8a0fa8c244ebc0b5195837ce2146e3 (not records-only)
- Heroku: v208 released 2026-12-18T00:07:26Z (previous v207, 8c65c2d); release phase succeeded
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50189486577 (Post-deploy gate, success)
- Sentry watch (SINCE 00:07:26Z, 30 min covered in windows): window 1 healthy (6 checks, 9 min); window 2 killed by my own shell timeout, no verdict; window 3 healthy (5 checks, 8 min, ended 00:38:35Z). No regression.
- Undone: nothing. Status: released
