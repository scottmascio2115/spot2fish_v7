---
id: S2F-220
title: A spot's page shows today's and tomorrow's first light, sunrise, sunset, last light and moon
status: released       # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-038
branch: card/S2F-220-spot-light-and-moon-card
depends_on: []
touches_schema: false
ios: false              # Rails only; the app shows the same page
flag: spot_light_times
hard_stop: []           # the one new docs/feature_flags.yml entry is off, class ui: inside the NewFlagEntries exemption
overlaps: [S2F-202, S2F-203, S2F-221]   # S2F-202/203: application.js size, script/bundle_budget.mjs, controllers/index.js, docs/feature_flags.yml, docs/app_map.yml, e2e/journeys.spec.ts; S2F-221: light_times.rb, docs/app_map.yml, e2e/journeys.spec.ts
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/medium
pr: 466
---

## Why
An angler planning the night before leaves for another app to learn when it gets light at that
water (I-038, strategy theme 2: "useful context at a spot ... sun, moon"). The spot page has the
pin, notes and photos, but no light or moon. This is a creative bet with thin evidence, so it is
one small card behind a flag, with no API, no migration and no new host.

The judge's notes (work/decisions.md, 2026-12-25) fix the shape: the server works out the times,
the page script only formats them in the phone's time zone.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With `spot_light_times` on, anyone who can open a spot's page sees a "Light and moon" card under the spot card. It has two blocks, "Today" and "Tomorrow", each with first light, sunrise, sunset, last light, and a moon line such as "Waxing gibbous, about 82% lit". With the flag off the page is unchanged. A spot without a usable position (missing, not a number, or outside ±90/±180) opens normally with no card. When a bite report is refused and the spot page comes back with its errors (422), the card is still there and correct.
   Verify: e2e: `e2e/journeys.spec.ts` "light and moon: today and tomorrow in the phone's time zone" · integration: `spec/requests/spot_light_times_spec.rb` "shows the card to an owner, a shared-with angler and a viewer of a public spot", "shows nothing with spot_light_times off", "a spot with an out-of-range position opens without the card" and "keeps the card when a bite report is refused" · unit: `spec/services/light_times_spec.rb` "nil without a usable position, for an owner and for a non-owner"
2. Times are shown in the phone's own time zone, and the card says so: "Times are in your device's time zone." The same spot opened on a phone in Chicago and one in Tokyo shows different clock times for the same moments. On the two clock-change days, each time uses the offset in force at that moment, and "Tomorrow" is the next calendar day, not 24 hours later. Until the script has run, times read as UTC and the card says "Times are in UTC."
   Verify: e2e: the test in 1, run with `timezoneId` America/Chicago and Asia/Tokyo · unit: `spec/javascript/controllers/light_times_controller.test.js` "formats each time in the device's zone", "spring forward: today and tomorrow use their own offset", "fall back: tomorrow is the next calendar day" · integration: `spec/requests/spot_light_times_spec.rb` "renders UTC times and says so without the script"
3. "Today" is the angler's today, not the server's UTC date. At 9 pm on December 25 in Minnesota (03:00 UTC on the 26th) the card shows December 25 as Today and the 26th as Tomorrow, and it holds for zones ahead of UTC too. A page left open past midnight corrects itself when the angler comes back to it. If it was open so long that its days have run out, it says "Refresh the page for today's times." and shows no old times.
   Verify: unit: `spec/services/light_times_spec.rb` "covers the day before to two days after the spot's own solar date, at 03:00 UTC and at 23:00 UTC" · `spec/javascript/controllers/light_times_controller.test.js` "9 pm in Chicago is still today", "early morning in Tokyo is already the next day", "picks again when the page becomes visible after midnight", "asks for a refresh when the days have run out", "gives the same result when connected twice (Turbo's cached page)"
4. Where the sun does not rise or set, the card says so and never shows NaN, an empty time or an error: "Sun up all day"; "Sun stays down all day" with first and last light when there is any; "Sun stays down all day, no first light" when there is none. Where the sun sets but it never gets dark, it shows sunrise and sunset and "Light all night".
   Verify: unit: `spec/services/light_times_spec.rb` "polar day", "polar night with twilight", "polar night without twilight", "sunset but light all night", "the poles and both date-line longitudes never raise" · integration: `spec/requests/spot_light_times_spec.rb` "shows words, not times, for polar day and polar night"
5. Sunrise and sunset are within 1 minute of published tables in both hemispheres.
   Verify: unit: `spec/services/light_times_spec.rb` "matches the published tables" (table in Design decisions) and "civil twilight at the equator on an equinox lasts about 21 minutes" (give or take 1 minute)
6. A viewer who only sees a spot's approximate position gets times worked out from that approximate position. The card holds no coordinate, map or link, and neither the position nor the times are logged.
   Verify: unit: `spec/services/light_times_spec.rb` "uses the rounded position for a non-owner and the exact one for the owner, a shared-with angler and a verified public spot" · integration: `spec/requests/spot_light_times_spec.rb` "the card holds no coordinate" and "logs no position" · `spec/routing/location_privacy_sweep_spec.rb` (existing `spots#show` sweep, flag on)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

**Service.** `app/services/light_times.rb`, plain Ruby, no gem, no I/O, no logging.
- `LightTimes.for_spot(spot, viewer, now: Time.current)` returns 4 days, or nil without a usable position. It is the only entry point the view uses.
- Check `spot.lat`/`spot.long` for nil, non-finite and out-of-range *before* asking for display values: `display_lat` turns a nil into `0.0` for a non-owner, which would show times for the Gulf of Guinea. The raw values are used for that check only. The sums use `display_lat(viewer)`/`display_long(viewer)`, each called once.
- `lat`/`long` are NOT NULL in the database, but nothing validates their range, so out-of-range rows are the realistic case. Cover nil with an unsaved `Spot`.

**Which days.** The server knows neither the phone's nor the spot's time zone, and must not guess one or look one up.
- The spot's solar date is `(now.utc + long * 240 seconds).to_date`. Work out four days, from the day before it to two days after it. That always contains the phone's today and tomorrow, in any zone.
- Never use `Date.current` or `Date.tomorrow` here: the app runs in UTC.
- Each day carries its solar noon as an instant. The script's Today is the first day whose solar noon falls on or after the phone's current calendar date; Tomorrow is the next one in the list. Never add 24 hours.
- Accepted: on a phone about 12 hours away from the spot, solar noon is near midnight and the split between days can look odd. The time zone line covers it.

**Sun maths.** NOAA's solar equations.
- Solar noon is 12:00 UTC on the solar date, minus 4 minutes per degree of longitude, minus the equation of time.
- Sunrise and sunset use a zenith of 90.833°. First and last light are civil twilight, 96°.
- Decide "never rises", "never sets" and "light all night" from the sun's declination at solar noon. Then refine each event by re-evaluating at its own estimated time (3 or 4 rounds), clamping the cosine to -1..1.
- Round every instant to the minute. An evening event can fall on the next calendar date (Fairbanks in June); that is correct, it stays with its day.

**Published values** (UTC). NREL Solar Position Algorithm report, NREL/TP-560-34302, longitude 0:

| Date | Latitude | Sunrise | Sunset |
|---|---|---|---|
| 1994-01-02 | 35 | 07:08 | 17:00 |
| 1996-07-05 | -35 | 07:08 | 17:01 |
| 2004-12-04 | -35 | 04:39 | 19:02 |

The refiner wrote these from memory, because this environment blocks outside sites. A separate trial of the maths above matched all three to the second. Check them against the report if you can reach it. They cover sunrise and sunset, not twilight (open question 2).

**Moon.** `MoonPhase.for(day's date)`, one per day, so the moon always belongs to the day shown. Phase name with only its first letter capital, then "about N% lit". "About", because `MoonPhase` uses an average month and can be several points off near the quarters. Never show `rating`. Do not change `MoonPhase`.

**View.** `app/views/spots/_light_times.html.erb`, rendered from `spots/show` straight after `spots/spot` and before "What works here", when `LightTimes.visible_to?(viewer, spot)` is true. That one method checks both the flag and the usable position, as in `SpotPatterns`; the days themselves come from `for_spot`. Call the service from the view, not from `SpotsController#show`: `SpotReportsController#create` renders the same template and would miss it.
- The markup needs id `light_times`, `<time datetime="...Z">` for each time, and the day's solar noon as a data attribute.
- The server renders all four days. The spot's solar today and the day after are visible, headed by date ("Fri, Dec 25"), with times such as "14:02 UTC"; the other two have the `hidden` attribute.
- Use existing classes only (`card mb-2`, `card-header`, `card-body`, `md-typescale-title-small`, `text-muted`) and no new SCSS: `application.css` is at 20.9 of 21.0 kB. Use an icon already in `app/assets/fonts/material-symbols-icons.txt` (`light_mode`).

**Script.** `app/javascript/controllers/light_times_controller.js`, registered with `bin/rails stimulus:manifest:update`. It picks the two days, writes "Today" and "Tomorrow", formats each `<time>` with `toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })` (so the phone's own 12/24-hour setting applies) and swaps the time zone line. No sun maths, no request, nothing stored.
- It always works from the attributes, never from the shown text, so Turbo's cached page comes out right.
- It runs on `connect` and on `visibilitychange@document` through `data-action`.
- Compare days by local midnight (`setHours(0, 0, 0, 0)`), not by formatted strings.

**Script size.** A trial controller doing all of this except the visibility action added 229 bytes gzipped to `application.js`. Keep it at or under 300. See open question 1 before touching `script/bundle_budget.mjs`.

**Flag entry** in `docs/feature_flags.yml` (pure addition at the end): class `ui`. It must be final in this card, because S2F-221 may not edit it.
- `code:` lists `app/services/light_times.rb`, `app/views/spots/_light_times.html.erb`, `app/views/spots/show.html.erb` and `app/javascript/controllers/light_times_controller.js`.
- `metric:` "none yet; /admin Light and moon panel (S2F-221) is required before spot_light_times goes past admins, and a comparison of one spot's first and last light with a published civil twilight table is required before 25%".

- Judge (question 1, `application.js` budget): `script/bundle_budget.mjs` is not a hard stop. It is not in the `gate_integrity` row of `docs/agent_workflow.md`, matches no path in `script/agent_loop/risk_score.rb`, and its own header lets the change that needs it raise a number with a reason (same ruling as S2F-155, S2F-201, S2F-202 and S2F-203). Accepted as proposed, with limits: this card may add at most 300 B gzipped to `application.js`. With the latest `main` merged in, if `yarn budget` passes, do not touch the file. If it is over, trim this card's own code first, then raise only the `application.js` number, to the measured size rounded up to the next 100 B and never above 166,800, with the card id and bytes added on its line and in the commit. This 300 B is on top of the S2F-202/203 allowance: if this card merges before S2F-203, that card's 166,500 ceiling goes up by the bytes this card measured. The `application.css` number, the measuring code and `e2e/gates/bundle_budget.spec.ts` stay as they are. Anything more comes back to the judge.
- Judge (question 2, published values): the three sunrise and sunset rows stand. The judge ran the same NOAA equations separately and got the same minutes (07:08:12/16:59:55, 07:08:16/17:01:04, 04:38:58/19:02:03). Nobody has seen the report itself from here, so the spec comment says "values as cited from NREL/TP-560-34302, not re-read", unless the developer does read it. Outside hosts are blocked here: do not hunt for a way round that.
- Judge (question 2, twilight): no published row is needed to merge. Add a unit example that needs no table, "civil twilight at the equator on an equinox lasts about 21 minutes" (5.167 degrees at 4 minutes a degree, give or take 1 minute). Comparing one spot's first and last light with a published civil twilight table is required before the flag goes to 25%. Scott can do it while the flag is at admins, or an agent that can reach a table.
- Judge (flag check in one place): the flag and the usable-position check live together in `LightTimes.visible_to?(viewer, spot)`, as in `SpotPatterns`, and the view asks that. S2F-221 records through the same method.
- Judge (flag entry): it must be final in this card, because S2F-221 may not edit it (editing an existing entry is a `gate_integrity` stop). `code:` lists `app/services/light_times.rb`, `app/views/spots/_light_times.html.erb`, `app/views/spots/show.html.erb` and `app/javascript/controllers/light_times_controller.js`. `metric:` names both conditions: the /admin Light and moon panel (S2F-221) before it goes past admins, and the civil twilight comparison before 25%.
- Judge (service entry points): this replaces "the only entry point the view uses" in the Service paragraph. The view calls two methods, `LightTimes.visible_to?(viewer, spot)` to decide whether to show the card and `LightTimes.for_spot(spot, viewer)` for the days, and nothing else in the service.

## Open questions
All answered by the judge on 2026-12-25; see the `Judge:` lines in Design decisions.
1. **`application.js` budget (judge).** `main` is at 164.1 of 165.0 kB, so this card fits today. S2F-202 (in checks) takes the file to 165,595 of a raised 165,600, and S2F-203 may go up to 166,500, so after either one merges this card will be over. Proposed answer: this card may raise only the `application.js` number, by its own measured bytes and 300 at most, on top of whatever `main` has then, without using S2F-203's allowance. If `main` still has room when this card merges, no raise.
2. **Twilight values (judge).** There is no published first or last light value to test against here. Proposed answer: the developer adds one US Naval Observatory row for civil twilight if the site is reachable. If not, twilight rests on the same code path as sunrise, and Scott compares one spot with a published table while the flag is at admins. That comparison is required before 25%.

## Out of scope
- The bite-mode "Sunset in 47 min" line and the 7-day strip (idea slice 2).
- The admin number: S2F-221.
- Moonrise and moonset, solunar or "best time" ratings, tides, weather.
- A time zone lookup for the spot, or a choice of time zone.
- Trip pages, spot lists, feed, public no-login spot pages, emails, native Swift.
- Validating `lat`/`long` ranges on `Spot`.
- `catches_controller`, the catch form, bite mode, the logbook index and `app/javascript/offline_queue`: do not touch.

## Notes for the developer
- Reuse from the trip forecast: only its conventions (a plain service, `Data.define` values, a frozen clock passed in). It holds nothing to share for time zones: National Weather Service times arrive with the local offset already in them, and `TripForecast` counts days from the UTC date. It also sends `spot.lat` rounded by its own client; this card uses `display_lat/long`.
- Invariants: spot privacy (above). N+1: for a non-owner, each `display_*` call can run ownership and share queries; if prosopite raises, fix the call and do not add to the allowlist. `ensure_eula!` and the viewability rules of `spots#show` stay as they are. Feed seed/anchor and Skipper caps do not apply.
- Vitest: setting `process.env.TZ` inside a test works with this repo's setup (checked); restore it in `afterEach`, and use fake timers for "now". Clock changes to cover: 2027-03-14 and 2027-11-07 in America/Chicago.
- Playwright: `VisitorOptions` in `e2e/support/journey.ts` needs an optional `timezoneId`. The server clock cannot be frozen there, so read each `datetime` attribute and compare the text with the same instant formatted in that zone. Allow for the narrow space before AM/PM.
- Freeze time in every dated Ruby example. Useful places: 46.87, -94.42 (Minnesota); 64.84, -147.72 on June 21 (sunset, light all night); 71.29, -156.79 on June 21 (sun up all day) and December 21 (down, with twilight); 78.2, 15.6 on December 21 (no first light); 1.87, -157.4 (its calendar runs a day ahead of its longitude).
- `docs/app_map.yml`: add the new files to `spots`, with a summary line and a note.
- Privacy: run `/privacy-audit` on the diff.

## Privacy
Privacy auditor on 808442e8 vs 0c253af5: 0 high, 0 medium, 1 low.
- LOW spec/requests/spot_light_times_spec.rb (wiring at app/views/spots/show.html.erb:46-47): no request spec proves a stranger's page shows times for the rounded position; a view that passed the owner instead of `current_user` would still pass. Add one with `stub_const('Spot::APPROX_LOCATION_PRECISION', 0)` comparing the stranger's `datetime` values with an owned spot at the rounded position, and differing from the owner's.
- No leak: every value comes from `display_lat/display_long(viewer)`; no logs, params or URLs carry coordinates; no caching serves one viewer's card to another.

## Log
- 2026-12-25 refiner: created
- 2026-12-25 judge: revise (gate 1 round 1): 1) 8 criteria, cap 6: fold 7 (no usable position, no card) and 8 (card still there after a refused bite report) into 1, keeping all their Verify tests; 2) add the equinox twilight example to the Verify line of criterion 5; 3) bring the View and Flag entry paragraphs in line with the `Judge:` lines (`LightTimes.visible_to?`, the `code:` list, both conditions in `metric:`), so the card does not say two things. Nothing else needs to change: scope, days rule, privacy and script size are accepted. Both open questions are answered. hard_stop stays [].
- 2026-12-25 judge: approve (gate 1 round 2): all three round-1 fixes are in (6 criteria, with old 7 and 8 and their tests folded into 1; the equinox example on criterion 5's Verify line; View and Flag entry match the `Judge:` lines). One `Judge:` line added to settle the stale "only entry point" wording. hard_stop stays [].

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/466, head `808442e8a1f94f308135765bda0789d6fd45eb04`.

Quick checks (2026-12-25):
- `bin/verify --fast`: passed (3,153 examples, 0 failures, 64 pending because Azurite is not running here). Run before the last commit, which only changes spacing classes in `_light_times.html.erb`; after it, the request spec, `bin/lint` and the e2e journey were run again and passed.
- `bin/lint`, `bin/tests-accompany-code`, `bundle exec brakeman` (0 warnings): passed. `yarn test:coverage`: 433 passed.
- `bin/changed-lines-coverage`: Ruby 81/81 lines, 16/16 arms; JS 10/10 lines, 7/7 arms.
- New Ruby specs under `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day: 28 examples, 0 failures each time.
- `yarn budget`: passed. `application.js` 164,097 -> 164,335 bytes (+238), so `script/bundle_budget.mjs` is untouched.
- `bin/e2e e2e/journeys.spec.ts -g "light and moon"`: passed on desktop and mobile (it does run here). The bite reports and spot patterns journeys passed too.
- Not run: the full suite, system specs, `bin/secret-scan` (gitleaks is not installed) and the `/privacy-audit` agent. I only read the diff against the spot-privacy rules, so the audit still needs doing.
- `CI gate`: not waited for, as asked. Still to be confirmed green on the head.

Red first (run with an empty `LightTimes` class and an empty controller, never committed, so each example failed by itself):
- `bin/rspec spec/services/light_times_spec.rb`, all 17 failed:
  - "covers the day before to two days after ...": expected [Dec 24..27], got []
  - "puts each day's solar noon ...": `America/Chicago at 2026-12-25 00:30:00 UTC`, got []
  - "uses the current time unless told otherwise": undefined method 'travel_to' (a missing include in the spec, fixed before the commit; not watched failing again after that)
  - "matches the published tables", "civil twilight at the equator ...": undefined method 'sunrise' for nil
  - "rounds every time to the minute ...", "polar day", "polar night with twilight", "polar night without twilight", "sunset but light all night", "down all day and light all night at a pole ...": undefined method 'first_light' or 'sunrise' for nil
  - "the poles and both date-line longitudes never raise": expected 4, got 0
  - "names each day's own moon ...": expected > 1, got 0
  - "nil without a usable position ...": expected nil, got []
  - "takes the very edges of the map as usable", ".visible_to? is true with the flag on ...": expected true, got nil
  - "uses the rounded position for a non-owner ...": expected value != [], got []
- `bin/rspec spec/requests/spot_light_times_spec.rb`, 9 of 11 failed: "puts the card right after the spot card ..." got ["spot_9", "spot_patterns"]; the other eight failed on a nil card. "shows nothing with spot_light_times off" and "a spot with an out-of-range position opens without the card" passed from the start: they guard the old behaviour.
- `npx vitest run spec/javascript/controllers/light_times_controller.test.js`, 10 of 10 failed, e.g. expected [["Server date 1", ...]] to deeply equal [["Today", ...]].
- `bin/e2e e2e/journeys.spec.ts -g "light and moon"`, failed on both viewports: "Times are in your device's time zone." element(s) not found.

Files: `app/services/light_times.rb`, `app/views/spots/_light_times.html.erb`, `app/views/spots/show.html.erb`, `app/javascript/controllers/light_times_controller.js`, `app/javascript/controllers/index.js`, `docs/feature_flags.yml`, `docs/app_map.yml`, `e2e/journeys.spec.ts`, `e2e/support/journey.ts`, and the three new spec files.

For the reviewer:
- Case the card does not name: at a pole close to an equinox the sun is down all day but it never gets dark. The card shows "Sun stays down all day" and "Light all night".
- "Existing classes only": besides the listed ones the view uses `row`, `col-6`, `mt-0`, `mt-3` and `my-1`, all already in the stylesheet. Days sit side by side on desktop and stack on a phone.
- The script writes only "Today" and "Tomorrow", as the card says, so the date disappears once it has run.
- Published values: as cited on the card, not re-read; the spec comment says so.
- A phone about 12 hours from the spot shows sunrise late in the evening under "Today" (seen in Tokyo for a Minnesota spot). The card accepts this.

## Review
History: round 1 (2026-12-25), PR 466, range `0c253af5..808442e8`: approve, no findings. Its full-diff check (criteria, sun maths, privacy, red first, scope) stands for the app code, which has not changed since.

Round 2 (2026-12-25), PR 466: diff identity after the catch-up merge, plus a review of QA's test-only commit `3c56da6c`.

Diff identity: same
- old base `0c253af5e470f35146b157d6f9a43aecc0a8b1b8`
- old head `3c56da6cc50dcbce56966d6103c48f238f3c115f`
- new main `32adf9ac39c8fe34a854630ecd54240b6e3d6a60`
- new head `587f16e3f3888497b020c1683e9ceb5d01dc6756`
- `bin/catch-up-check` exit 0, "Catch-up: clean". A separate comparison of the two diffs without `index` lines was also identical, `docs/app_map.yml` included. The new head's parents are the old head and the new main. Main's side changed only files under `work/`.

Verdict: approve

Findings: none blocking.

Commit `3c56da6c` (only `spec/requests/spot_light_times_spec.rb`, +22/-2):
- "shows a stranger the times for the rounded position, not the owner's" closes the LOW in `## Privacy`. I ran the file on the new head: 12 examples, 0 failures. With `LightTimes.for_spot` handed the owner instead of the viewer (patched at load time, no file edited), this was the only one of the 12 to fail.
- Its `stub_const` only makes the existing rounding coarser, so the two sets of times differ clearly. `display_lat`/`display_long` and `LightTimes` run for real.
- "logs no position" now removes `<number>ms` durations before matching. This is not a loosened test: every original assertion remains, and a coordinate is not logged with an `ms` suffix.

CI: `CI gate` on 587f16e3 was still in progress at the last read; no completed check had failed. This approval is of the code, not a CI pass: the gate must be read green on this sha before the card moves to ready_to_release. The red gate in `## Risk` is for 3c56da6c.

Optional:
1. `app/javascript/controllers/light_times_controller.js:22`: "Today" and "Tomorrow" replace the date, as the card specifies. Keeping the date beside them would help when phone and spot are many hours apart.

Review-only principles: 1 ok (no URL, distance or coordinate; times come from the rounded position for non-owners); 2 n/a (signed-in page only); 3 n/a (no disabled check); 4 n/a (no Azure call); 5 n/a (no new form); 6 n/a (no feed code); 7 n/a (no admin query); 8 n/a (no backfill or migration); 9 ok (flag stub only in the flag tests; the precision stub only widens the rounding; the new example was seen failing with the wrong viewer); 10 ok (behind the existing `spots#show` block and review rules); 11 ok (stacks below the small breakpoint; the Playwright journey runs on desktop and mobile with `expectFitsScreen`; no system spec was added, so `across_viewports` does not apply); 12 ok (no names, emails or account details in commits, code or logs; the PR description opens with the thread tool's own requester line).

## QA
Round 1 (2026-12-25), PR 466. Tested on 808442e8 plus one test-only commit, `3c56da6cc50dcbce56966d6103c48f238f3c115f` (pushed). No app code changed. **Risk must be scored on the new head.**

| Criterion | Result | Evidence |
|---|---|---|
| 1. Card shown, flag off, no position, refused report | pass | `spec/requests/spot_light_times_spec.rb` and the unit example pass; `e2e/journeys.spec.ts` "light and moon" passes on desktop and mobile. Browser probe: card on a public spot; a refused bite report answers 422 with the card in it; latitude 95 answers 200 with no card; flag off (`FEATURE_SPOT_LIGHT_TIMES=off`) answers 200 with no card. |
| 2. Device's time zone, clock changes, UTC fallback | pass | Vitest 10 of 10, including both 2027 clock changes; the journey in Chicago and Tokyo; probe in a half-hour zone (Asia/Kolkata). |
| 3. The angler's own today | pass | Unit and Vitest examples. Probe: Turbo back shows the same two days; one day later the card moves on a day; six days later it shows only "Refresh the page for today's times.". |
| 4. Polar words | pass | Unit and request examples; probe at 78.2 N shows "Sun stays down all day, no first light". |
| 5. Within 1 minute of published tables | pass, against the cited values | The three cited rows and the equinox example pass. The report was not read here. A separate low-precision sun formula, at six places in both hemispheres, agreed to within about 90 seconds, twilight included. The published twilight comparison is still owed before 25%. |
| 6. Approximate position only, nothing logged | pass | Unit example, "the card holds no coordinate", "logs no position", `location_privacy_sweep_spec` (114 examples), and the new example below. |

Tests added or changed (`spec/requests/spot_light_times_spec.rb`):
- New: "shows a stranger the times for the rounded position, not the owner's" closes the LOW finding in `## Privacy`. Proven: with `show.html.erb` passing the owner instead of `current_user`, it was the only one of 12 examples to fail; the view was then restored.
- Fixed: "logs no position" could fail by chance, because `/46\.8|94\.4/` also matches a render time such as "46.8ms" (seen once in 300 logged requests). It now removes durations first. Proven: it passes with "46.8ms" in the log and still fails with "46.87" or the full position.

Unhappy paths: signed out goes to sign-in; another angler's private spot goes to `/spots`; no page errors; fits a phone screen. Blocks: existing block specs and `spots_spec.rb:258` pass (53 examples).

Clock: `utc-midnight` had 1 failure in 29 on the first run, before the fix; month-end, year-end and leap-day were clean. I kept only the summary line of that run, so the failing example is not known. The log check above is the likely cause, not a confirmed one. It did not come back in 69 more runs of both files before the fix, nor in 80 repeats of both files after it (2,002 examples, 0 failures).

Checks on 3c56da6c:
- `bin/verify --fast`: passed (3,154 examples, 0 failures, 64 pending).
- `bin/spec-for`: 3,201 examples, 1 failure, 64 pending: `spec/system/native_app_variant_spec.rb:53` (sign out from the More menu). Not this card: run alone it failed 13 of 14 times here with the base versions of the view and script, and 13 of 14 with the branch's. CI's system leg passed on this head. The cause was not looked into.
- Mutation: the diff touches no file in `config/mutation.yml`.
- `CI gate`: still in progress at the last read, with XCUITest queued. RSpec, Playwright, Vitest, changed JS lines and tests-accompany-code were green. It must be read green before gate 2.

Not blocking: with the phone about 12 hours from the spot, "Today" lists sunrise at 7:32 PM and sunset at 4:04 AM. The card accepts this.

Screenshots: `/mnt/project-files/feature-loop-2026-12-25/S2F-220/qa/`.

Verdict: pass

## Visual
Round 1 (2026-12-25), PR 466, head `808442e8a1f94f308135765bda0789d6fd45eb04` against main `0c253af5`, one scratch database for both.

Screenshots: `/mnt/project-files/feature-loop-2026-12-25/S2F-220/`.

Covered:
- Harness, desktop (1280x720) and mobile (Pixel 7), light: `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, `/spots/9`, `/spots/12` (83 N, polar night). Two runs with the flag off and two with it on.
- Own captures, signed in as the owner (QA Angler), light and dark, desktop, phone (412 px) and narrow phone (320 px): the three QA spots with the flag on; desktop and phone with it off and on main.
- Also looked at: a phone in Tokyo, the page without its script, polar day and polar night at 320 px. Captured, and only text and page width checked: a shared-with angler and a public-spot viewer on a phone.

Differences:
- Flag off, harness: 24 of 24 passed in both runs. Own captures of the three QA spots: 10 of 12 are pixel-identical to main. The other two (`/spots/508` and `/spots/509`, desktop dark) differ only in a 20x2 px patch in the nav bar, by at most 4 of 255 levels (measured on 509): **noise**, not visible and nowhere near the spot page's content.
- Flag on, `/spots/9` and `/spots/12`, both viewports, both runs: **intended**, criterion 1 ("sees a "Light and moon" card under the spot card"). The page is only longer by the card; everything above it is unchanged. `compare-spots-{9,12}-{desktop,mobile}-{expected,actual,diff}.png`.
- `/profiles` mobile, one of two flag-on runs: **noise**. The same page also failed when main was compared with itself; the anglers are in a different order (per-login ranking). `noise-profiles-mobile-*.png`.

The card itself (`card-{desktop,phone,narrow}-{light,dark}.png`):
- Header, icon, corners and borders match the app's other cards in light and dark; text and the muted time zone line are readable in both.
- Two columns on desktop, stacked on phones. No horizontal scroll at 1280, 412 or 320 px. Only the time zone line wraps at 320 px.
- Polar words, UTC fallback and "Times are in UTC." all lay out cleanly.

Not a finding: the floating "Mark Spot" button covers part of the card at some scroll positions (on desktop it hides the "Today" heading before scrolling, `page-top-desktop-light.png`). It is the existing app-wide button and covers the comment box on main in the same way; scrolled to the end, the whole card is clear of it at all three widths (`page-scrolled-*.png`).

Not seen: map tiles (the host is blocked here, maps are masked) and the iOS shell.

Verdict: pass

## Risk
History: round 1 (2026-12-25), head `3c56da6c` against main `0c253af5`: red/medium, only because `CI gate` failed when XCUITest never got a runner; script `auto_merge`, 100% coverage, no gaps.

Round 2 (2026-12-25), PR 466, head `587f16e3f3888497b020c1683e9ceb5d01dc6756` against main `32adf9ac39c8fe34a854630ecd54240b6e3d6a60`.

Verdict: auto_merge

- Script: `auto_merge`, exit 0. Tier medium, 40 structural points (the top of medium): +20 spot_privacy (`app/views/spots/_light_times.html.erb`, `app/views/spots/show.html.erb`), +20 size (12 files, 877 lines).
- Changed-line coverage: 100% (81/81), tier needs 90%. `bin/changed-lines-coverage`: Ruby 81/81 lines and 16/16 arms, JS 10/10 lines and 7/7 arms.
- Gaps: none.
- Hard stops: none.
- No raise: the branch's diff against main is identical, `index` lines aside, to the one scored in round 1.
- Local run (cloud session, system specs excluded because Chrome cannot start): `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`, 6,812 examples, 0 failures, 64 pending. `yarn test:coverage`: 433 passed. System specs rely on CI: `RSpec (system)` succeeded on this head.
- CI: `CI gate` `success` on this head, with no failed check (XCUITest ran and succeeded).

## Conflicts
History: round 1 (2026-12-25), catch-up with main 32adf9ac, clean.

Files: none conflicted. Main's side since the old base is records only (`work/cards/S2F-220*`, `work/cards/S2F-221*`, `work/decisions.md`, `work/ideas.md`, `work/triage/2026-12-25-signals.md`); this branch's side is the Light and moon card. No file is in both, and nothing was edited by hand.

Quick checks on the new head: `bin/verify --fast` passed (3,154 examples, 0 failures, 64 pending), with the card's request, service and privacy sweep specs in it; the light times Vitest file passed 10 of 10. `CI gate` on the new head was not waited for.

Catch-up: clean
- old base `0c253af5e470f35146b157d6f9a43aecc0a8b1b8`
- old head `3c56da6cc50dcbce56966d6103c48f238f3c115f`
- new main `32adf9ac39c8fe34a854630ecd54240b6e3d6a60`
- new head `587f16e3f3888497b020c1683e9ceb5d01dc6756`
- `bin/catch-up-check` exit 0, no reasons listed.

Verdict: resolved

## Release
2026-12-25. Live before the merge (rollback target): Heroku v309, commit 32adf9ac39c8fe34a854630ecd54240b6e3d6a60 (a FEATURE_DELETE_CONFIRM config change; watch ended healthy 10:32Z).
Merged 2026-12-25 by the releaser: PR 466 squash-merged as cd18eecd19133f229dea059ca00bf9bb8c18cf22 (head 587f16e3f3888497b020c1683e9ceb5d01dc6756). Heroku release, post-deploy gate and Sentry watch are with the release-watcher.

Release watcher, 2026-12-25: **not released**.
- Merge sha cd18eecd19133f229dea059ca00bf9bb8c18cf22. New Heroku release: none. Live and previous: v309 (32adf9ac), confirmed 11:13Z.
- Heroku: no release of the sha by 11:12Z (35-minute release wait passed; one first read failed on a dropped proxy connection, the retry worked).
- CI gate on the merge commit: failure at 11:03Z, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51771173221. Only failed job: XCUITest, cancelled on both attempts with no Mac runner and no step run, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51771173302. So auto-deploy held the release.
- The merge tree (1f7c8832) is identical to PR head 587f16e3, which passed XCUITest and CI gate at 09:55Z.
- Post-deploy gate: not run (nothing released). Sentry watch: not run (nothing released).
- Sentry read at 11:13Z: 0 issues seen in 24h, so no uptime issue; the newest error event returned is 2026-12-17T17:21:34Z, none since (I-163).
- `/up/ready`: not checked, this session's network settings refuse spot2fish.com. Latest monitor.yml run (2026-12-24 17:54Z, before the merge) was green.
- Undone: nothing (no rollback, no flag change; spot_light_times stays off).
- Fix idea: I-205.
- Needs Scott: re-run iOS UI, then CI gate, on cd18eecd. Otherwise the next merge to main with a green gate deploys this code too and must be watched.

Status: needs_scott

Release watcher, 2026-12-26: **released** (replaces the 2026-12-25 "not released" above).
- Deployed 904f3b9d809676cb42f75cf5625e0c6f3b3e71be (records PR 469, merged by Scott 01:42:06Z; carries cd18eecd) as Heroku v310, live 01:45:44Z. Previous: v309 (32adf9ac).
- CI gate on 904f3b9d: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51879058608/job/160393869277
- Post-deploy gate: success (curl checks and Playwright smoke), https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51879493523
- Sentry watch since 01:45:44Z, all healthy, no reasons: windows ending 01:56:32Z (9 min, 6 checks), 02:05:39Z (8 min, 5), 02:15:17Z (8 min, 5), 02:17:23Z (1 min, 2; covers minute 30).
- Standing signals: no uptime issue seen since the release; latest monitor.yml run (2026-12-25 17:55Z, before the release) green.
- I-163: no application error event seen. The newest error event returned is 2026-12-17T17:21:34Z, so "healthy" carries little error signal.
- Flag: spot_light_times is off; no flag changed during the watch (Heroku still on v310 at 02:17Z). Nothing undone. No new fix idea.

Status: released
