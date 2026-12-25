---
id: S2F-220
title: A spot's page shows today's and tomorrow's first light, sunrise, sunset, last light and moon
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
pr: null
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

## Log
- 2026-12-25 refiner: created
- 2026-12-25 judge: revise (gate 1 round 1): 1) 8 criteria, cap 6: fold 7 (no usable position, no card) and 8 (card still there after a refused bite report) into 1, keeping all their Verify tests; 2) add the equinox twilight example to the Verify line of criterion 5; 3) bring the View and Flag entry paragraphs in line with the `Judge:` lines (`LightTimes.visible_to?`, the `code:` list, both conditions in `metric:`), so the card does not say two things. Nothing else needs to change: scope, days rule, privacy and script size are accepted. Both open questions are answered. hard_stop stays [].
- 2026-12-25 judge: approve (gate 1 round 2): all three round-1 fixes are in (6 criteria, with old 7 and 8 and their tests folded into 1; the equinox example on criterion 5's Verify line; View and Flag entry match the `Judge:` lines). One `Judge:` line added to settle the stale "only entry point" wording. hard_stop stays [].
