---
id: S2F-175
title: "Before members can share: links stay out of Sentry and the button says what a link shows"
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021             # carries I-133 and I-175
branch: card/S2F-175-before-members-can-share-links
depends_on: []
touches_schema: false
ios: false
flag: catch_share_link  # existing flag, at admins; this card moves no stage
hard_stop: []
overlaps: [S2F-176]     # docs/app_map.yml and e2e/journeys.spec.ts, different blocks of each; can be built in parallel
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: https://github.com/scottmascio2115/spot2fish_v7/pull/480
---

## Why
`catch_share_link` is on for admins. Its reviews listed what must be fixed before members get it:
Sentry can receive a working link (I-133), nothing tells the angler what a link reveals, and a
photo ImageMagick can't read is a 500 (both I-175). The privacy policy also shows the wrong date.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When a shared catch page or photo is opened, or fails with an error, nothing sent to Sentry (error or trace) contains the link's token. This holds for every spelling `CatchShare.link?` knows, for a throttled request (429), and for a near miss that answers 404 but still carries a working token (`/c/<token>/more`). The event still says which action ran.
   Verify: integration: `spec/sentry/request_reporting_spec.rb` "sends no shared catch token in a trace, page or photo, at any spelling", "sends no shared catch token with an error, page or photo", "sends no shared catch token when the request is throttled or matches no route" (all fail before the fix) · unit: `spec/initializers/sentry_spec.rb` "filters what follows /c/ in the request URL, transaction name, breadcrumbs and spans", "leaves other addresses alone"
2. Where the browser has a share sheet, every tap on Share opens it, the first one too. The same tap puts "Anyone with the link can see this catch. Private spots stay secret." below the buttons, before the sheet is asked to open, and the line is still there when the sheet closes, whether or not anything was sent. No button of that card moves.
   Verify: e2e: `e2e/journeys.spec.ts` "share a catch: the owner shares a public catch and the link opens signed out" · unit: `spec/javascript/controllers/share_controller.test.js` "says what the link shows as the sheet opens" (new, fails before the change), "opens the share sheet", "ignores a dismissed sheet"
3. Where there is no share sheet, one tap copies the link and says "Link copied. Anyone with the link can see this catch. Private spots stay secret." If copying fails, the selected link field appears with "Anyone with the link can see this catch. Private spots stay secret." No button of that card moves.
   Verify: e2e: `e2e/journeys.spec.ts` "share a catch: copies the link where there is no share sheet" · unit: `spec/javascript/controllers/share_controller.test.js` "copies and confirms", "shows the link when copying fails"
4. A shared photo that ImageMagick can't read answers with the same empty 404 and headers as any other closed photo, not a 500.
   Verify: integration: `spec/requests/catch_share_photos_spec.rb` "404s a photo ImageMagick cannot read" (fails before the fix)
5. The privacy policy ends with "Last Edited on 2026-12-26". No other word of it changes.
   Verify: integration: `spec/requests/home_spec.rb` "privacy policy shows the new last edited date" · QA: the diff of `privacy_policy.html.erb` is that one date

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

**Sentry**
- Extend `scrub_event` in `config/initializers/sentry.rb`; it already serves errors and traces. Do not use `CatchShare::LINK_PATH`: it is private, matches a bare path only, and misses `/c/<token>/more`.
- Pattern: `%r{((?:/|%2f)c(?:/|%2f)+)[^?#\s]+}i`, replaced by `\1[Filtered]`. Everything after `/c/` goes, `/photo` too: the action name already tells page from photo.
- Apply it to `event.request.url`, `event.transaction`, each breadcrumb's message and string data values, and each span's description and string data values (nested hashes too). Keep the existing query, Referer and cache-key rules.
- The hook must not raise: the SDK would drop the event. Skip anything that is not a string, and `scrub` invalid UTF-8 before matching.
- `event.transaction` matters: Sentry names a request by its raw path until a controller runs, so throttled and unrouted requests carry the token there.

**The line about the link**
- Texts exactly as in criteria 2 and 3, as constants in `share_controller.js`, shown in the existing `status` target. No new markup.
- Judge: no extra tap. A first tap that opens no sheet looks like a broken button, and the reason would sit in small text under it. The stakes don't justify it: the catch is already public, the link shows no private spot, and making the catch private closes it.
- Judge: not a fixed line on the card (it would repeat on every public catch in the logbook), not a line on the catch form (wrong moment: ticking the box makes no link, and catches that are already public would never show it), and not a message only after the sheet closes (setting it first costs the same and can be read sooner). Not in `navigator.share`'s `text` either: that is sent to the friend.
- Judge: accepted limit: the sheet can cover the line while it is open. That is why the line stays afterwards.
- Set the line in the same tick, just before `navigator.share(...)`, with nothing awaited in between: the browser opens the sheet only straight from a tap. Nothing is remembered: no `localStorage`, no "first time" state, no server call, no column.
- `reset()` on connect still clears the line. In the copy path the status stays empty until the copy succeeds or fails, as today.
- If the sheet refuses to open (not `AbortError`), fall through to copying, as today; the status then ends as in criterion 3.
- The words are true of `CatchShare`: `open_to?` needs no account, and `place` says "a secret spot" for any spot that is not publicly listed. A listed public spot shows city and state only.

**Photo**
- Add `MiniMagick::Error` to `NO_PHOTO_ERRORS` and update its comment. Only that class: its `TimeoutError` is a subclass. Nothing extra is reported to Sentry; the screening job already reports files it can't read.

**Flag file**
- Do not edit `docs/feature_flags.yml`. No flag is added, every path in the entry still exists, and an edit to an existing entry is a `gate_integrity` stop.

## Out of scope
- Any stage change of `catch_share_link` (Scott decides), and the other pre-member checks in `work/decisions.md` (Google Analytics outbound clicks, Heroku router log, a real tap in the iOS app).
- Any other privacy policy wording: Scott approved it word for word.
- Hiding the broken image on the share page when its photo can't be read.
- Tokens already stored in Sentry.

## Notes for the developer
- Files, and no others: `config/initializers/sentry.rb`, `app/javascript/controllers/share_controller.js`, `app/controllers/catch_shares_controller.rb`, `app/views/home/privacy_policy.html.erb`, `docs/app_map.yml` (the `catch_share` notes only), `docs/operations.md` (the sentence near line 124 on what the hook removes), and the six test files named above.
- Sentry specs: use the `:sentry_capture` and `sentry_traces: 1.0` tags, and assert on `everything_sent`. For the error case make the page and the photo raise. For the throttled case copy the setup of `spec/requests/catch_share_throttle_spec.rb`.
- Photo spec: `corrupt.png` with a `safe` verdict. Check that it raises `MiniMagick::Error` before the fix.
- The two journeys need the new texts, and still one tap per share. The first one also checks that the line stays after a dismissed sheet and that no button of the card moves (`buttonPlaces` is local to the second journey today; share it).
- Keep the names of the existing `share_controller` examples and change only what they expect: a removed test is a `gate_integrity` stop.
- `application.js` has a size budget (`script/bundle_budget.mjs`). Check it before raising it.
- Invariants: spot privacy (never name the spot in these texts); no `<a>` to `/c/`.

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/480, head 4e7f3492ed5568256e3903639811c2053cc66b1e (main e120b3e6 merged in).

**Blocker: bundle size budget.** `application.js` is 166,783 B gzipped, the budget is 166,700 (`script/bundle_budget.mjs`). Main is at 166,697, so 3 B were free; this card adds 86, mostly the approved text. A tighter rewrite of `share_controller.js` still came to 166,743. Not raised: the script is outside the card's file list, the developer was told to touch no gate file, and the judge's ruling of 2026-12-25 on S2F-202/203 sends more to the judge. `e2e/gates/bundle_budget.spec.ts` stays red until the limit is raised (166,800 fits) or 83 B are saved elsewhere.

Quick checks, 2026-12-27: `bin/verify --fast` 3472 examples, 0 failures, 64 pending, vitest 73; `bin/lint`, `bin/tests-accompany-code`, `bin/app-map --check`, `bin/test-hygiene` pass; `yarn test` 551 pass; changed JS lines 8 of 8, arms 2 of 2; the four Ruby spec files pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. `yarn budget` fails (above). After those runs only main's records commit and the date check in `home_spec.rb` (rerun, 26 pass) were added.
`bin/e2e e2e/journeys.spec.ts -g "share a catch|shared catch"`: 26 passed, phone and desktop. An earlier run failed 4 photo journeys because the content-safety stub was not on port 4010, which `bin/e2e` hard-codes; it passed with the stub there.
CI gate: red on 4e7f3492: only `Playwright e2e` failed (350 passed, 2 failed; job 160963396817). (1) `bundle_budget.spec.ts`, the blocker above. (2) journeys-mobile "trips: create with spots, no emails field, only the creator can delete", 2-minute timeout at `chooseSpot(1, ...)`: the same stall as I-081 (seen on PR #337). This card touches no trip code and the test passed 8 of 8 locally on this head (`--repeat-each 4`), so it looks like that flake; cause not found, job not re-run. `XCUITest (app + dev server)` was still queued.

Red first:
- `bin/rspec spec/sentry/request_reporting_spec.rb`, trace: `expected "[{"event_id"...` `not to include "eyJfcmFpbHMi..."` (the token)
- same file, error: the same failure
- same file, throttled or no route: `expected ["/c/eyJfcmFpbHMi.../more", ...] to all eq "/c/[Filtered]"`
- `bin/rspec spec/initializers/sentry_spec.rb`, filters what follows /c/: `expected: "https://www.example.com/c/[Filtered]" got: "https://www.example.com/c/tok\xFF--sig"`
- `bin/rspec spec/requests/catch_share_photos_spec.rb`, 404s a photo ImageMagick cannot read: `MiniMagick::Error: convert ... failed with status: 1 ... IDAT: CRC error`
- `bin/rspec spec/requests/home_spec.rb`, date: `expected ... "Last Edited on 2026-12-23" to include "Last Edited on 2026-12-26"`
- `npx vitest run spec/javascript/controllers/share_controller.test.js`: 8 of 10 failed, e.g. says what the link shows as the sheet opens: `expected [ '' ] to deeply equal [ Array(1) ]`
- `bin/e2e`, the owner shares: `Expected: "Anyone with the link can see this catch. Private spots stay secret." Received: ""`
- `bin/e2e`, copies the link: `Expected: "Link copied. Anyone with..." Received: "Link copied"`
- Passed before the change too, as guards: "leaves other addresses alone", "never raises on an event with parts missing".

Files: `config/initializers/sentry.rb`, `share_controller.js`, `catch_shares_controller.rb`, `privacy_policy.html.erb`, `docs/app_map.yml`, `docs/operations.md`, the six test files.

For the reviewer:
- The Sentry filter also covers strings inside arrays; the card names strings and nested hashes.
- `strip_query` now scrubs invalid UTF-8: it raised on such a path, which would have dropped the event.
- If the sheet refuses to open, the line is cleared until the copy succeeds or fails (the card's copy-path rule).
- Screenshots: `/mnt/project-files/catch-share-link/share-note-{sheet,copied,copy-failed}-{phone,desktop}.png`. No headless browser has a share sheet, so it is a stand-in there.

## Log
- 2026-12-27 refiner: created
- 2026-12-27 judge: approve (gate 1). Criterion 2 rewritten at the orchestrator's request: one tap opens the sheet and shows the line; the extra "Tap Share again" tap and its `localStorage` memory are out. Policy date 2026-12-26 is right: it went live 2026-12-27 03:48Z, 22:48 on the 26th in Ohio, and Scott's approval covered "the new date". No stage change: members still need Scott's separate yes
- 2026-12-27 developer: PR #480 opened; blocked on the application.js size budget (83 B over)
