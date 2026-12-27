---
id: S2F-175
title: "Before members can share: links stay out of Sentry and the button says what a link shows"
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/medium
pr: https://github.com/scottmascio2115/spot2fish_v7/pull/480
---

## Why
`catch_share_link` is on for admins. Its reviews listed what must be fixed before members get it:
Sentry can receive a working link (I-133), nothing tells the angler what a link reveals, and a
photo ImageMagick can't read is a 500 (both I-175). The privacy policy also shows the wrong date.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When a shared catch page or photo is opened, or fails with an error, nothing sent to Sentry (error or trace) contains the link's token. This holds for every spelling `CatchShare.link?` knows, for a throttled request (429), and for a near miss that answers 404 but still carries a working token: anything after `/c/` (`/c/<token>/more`), and at any other address the token as the app writes it, its dashes plain or as `%2D` (`/%63/<token>`, `/c%252F<token>`, `/<token>`). It also holds for an exception message that quotes such an address. The event still says which action ran.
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
- Judge (2026-12-27, review finding 1): widen, don't narrow. The token opens the catch whatever stands in front of it, and one more pattern covers that. After the pattern above, in the same `filter_link`, also replace `%r{(?<![^/?#\s])[^/?#\s]*(?:-|%2D){2}\h{64}}i` with `[Filtered]`: the reviewer's pattern, plus a look-behind so a long run of dashes is not scanned again from every character. Any other signed value of that shape is filtered too; that is fine. Spellings beyond criterion 1 (a token with its own letters percent-encoded outside `/c/`) are an accepted limit.
- Judge: filter exception messages too (each `event.exception.values` entry's `value`, with `filter_link`, skipping what is missing). Criterion 1 says nothing sent carries the token, so the code should make that true. Then `docs/operations.md` near line 130 only needs to say how: what follows `/c/` in an address, and the token wherever it stands, are sent as `[Filtered]`, exception messages included.
- Judge: tests go into the examples criterion 1 names, no new ones: `/%63/<token>`, `/c%252F<token>` and `/<token>` in "matches no route"; an error whose message quotes the address in "with an error, page or photo"; in the unit spec the shape pattern, and in "leaves other addresses alone" a `--` without 64 hex digits and 64 hex digits without `--`.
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
- Rescue `MiniMagick::Error` (how: next line). Only that class: its `TimeoutError` is a subclass. Nothing extra is reported to Sentry.
- Judge (2026-12-27, review optional): log it. The first reason for silence ("the screening job already reports files it can't read") does not hold here: only a photo that screening decoded and called safe gets this far, so a failure more likely means a timeout or a full disk. Rescue `MiniMagick::Error` on its own, before the shared rescue, with one `Rails.logger.warn("[catch_share] photo not readable: #{error.class}")` and the same empty 404. Class name only: no message (it holds the command line), token, address or catch id. `NO_PHOTO_ERRORS` then goes back to what it was, comment too. The existing example in `catch_share_photos_spec.rb` also expects the line, without the token.

**Flag file**
- Do not edit `docs/feature_flags.yml`. No flag is added, every path in the entry still exists, and an edit to an existing entry is a `gate_integrity` stop.

**Script size budget**
- Judge (2026-12-27): raise it, keep the text in `share_controller.js`. In `script/bundle_budget.mjs` set only the `application.js` limit, 166,700 to 166,800 (measured 166,783 B, rounded up to the next 100). This adds that one file to the card's file list.
- Judge: why not the page's HTML. Measured on a scratch copy of 4e7f3492: with the note in a `data-share-note-value`, the script is still 166,722 to 166,730 B in five variants, so it needs the same 166,800 limit. It would save about 55 B in a script browsers cache, and add 92 B before compression (if gzipped, roughly 40 for the first card and 5 for each further one, on synthetic cards) to every own public catch card with a Share button, on every load, up to 20 a page. S2F-202 and S2F-203 moved far more than one sentence. The 166,743 rewrite is not needed either: same limit.
- Judge: end the comment above that line with: "+100 for S2F-175, which adds 86 B (the Share button says what a link shows); moving that sentence to the page's HTML saved about 55 B, still over the old limit, and would repeat it on every shared card." Give the same reason in the commit.
- Judge: measure again with the latest `main` merged in. The ceiling is 166,800 for this card; anything over comes back to the judge. Do not touch the other numbers, the measuring code or `e2e/gates/bundle_budget.spec.ts`. No view, text or test changes for this.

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
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/480, head 7d32420a7e6fca3afad75fd394df5abba561de25 (round 2; main e120b3e6 merged in, still the latest).

Answers to the review of round 1:
1. Near misses: done as the judge ruled. `filter_link` also removes the token by its own shape. "matches no route" now asks for `/c/<token>/more`, `/%63/<token>`, `/c%252F<token>` and `/<token>`; the unit examples cover the shape, a `--` without 64 hex digits and 64 hex digits without `--`.
2. CI: `CI gate` green on 7d32420a, with Playwright (352 passed, 1 skipped) and XCUITest. The phone trips journey passed in 17.9 s, so there was no new failure to trace: the cause of the round 1 stall is still unknown (I-081).
- Optional, exception messages: filtered with `filter_link`; "with an error, page or photo" raises an error that quotes the address and the bare token. `docs/operations.md` says what is filtered.
- Optional, log line: `MiniMagick::Error` has its own rescue with the one warning line; `NO_PHOTO_ERRORS` and its comment are as on main.
- Budget: `application.js` limit 166,700 to 166,800, with the judge's comment. Measured 166,783 B with the latest main.
- UTF-16 strings and screen readers: nothing changed.

Quick checks on this head, 2026-12-27: `bin/verify --fast` 3472 examples, 0 failures, 64 pending, vitest 73; `bin/lint`, `bin/tests-accompany-code`, `bin/test-hygiene` and `yarn budget` pass; changed Ruby lines 2 of 2; the three changed spec files pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
`bin/e2e` with the share and shared-catch journeys and the budget check: 27 passed, 1 skipped (the budget check runs on desktop only).

Red first, round 2 (committed on their own before the code):
- `bin/rspec spec/sentry/request_reporting_spec.rb`, throttled or no route: `expected: ["/c/[Filtered]", "/%63/[Filtered]", "/[Filtered]", "/[Filtered]"] got: ["/c/[Filtered]", "/%63/eyJfcmFpbHMi...`
- same file, error: `expected ["cannot open http://www.example.com/c/eyJfcmFpbHMi... to all start with "cannot open http://www.example.com/c/[Filtered]...`
- `bin/rspec spec/initializers/sentry_spec.rb`, filters what follows /c/: `expected: "https://www.example.com/%63/[Filtered]" got: "https://www.example.com/%63/tok--a1B2...`
- `bin/rspec spec/requests/catch_share_photos_spec.rb`, 404s a photo ImageMagick cannot read: `expected: 2 times with arguments: ("[catch_share] photo not readable: MiniMagick::Error") received: 0 times`

Red first, round 1:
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

Files: `config/initializers/sentry.rb`, `share_controller.js`, `catch_shares_controller.rb`, `privacy_policy.html.erb`, `docs/app_map.yml`, `docs/operations.md`, `script/bundle_budget.mjs`, the six test files.

For the reviewer:
- The Sentry filter also covers strings inside arrays; the card names strings and nested hashes.
- `strip_query` now scrubs invalid UTF-8: it raised on such a path, which would have dropped the event.
- If the sheet refuses to open, the line is cleared until the copy succeeds or fails (the card's copy-path rule).
- Screenshots: `/mnt/project-files/catch-share-link/share-note-{sheet,copied,copy-failed}-{phone,desktop}.png`. No headless browser has a share sheet, so it is a stand-in there.

## Review
Verdict: approve (round 2, head 7d32420a7e6fca3afad75fd394df5abba561de25, base e120b3e6c0df7fba72983c9d6063caef06c1b71b, still the latest main)

History: round 1 (4e7f3492) changes: altered addresses sent the token to Sentry; CI gate red. Both are resolved.

No blocking findings.

- Altered addresses, through the real SDK pipeline with tracing on: all nine from round 1 are clean (`/%63/`, `/%43/`, `/c%252F`, `/c%5C`, `/c;x/`, `/c.`, `/c-`, `/s/` and `/` before the token). So are `%2D%2d` dashes, `.html`, `/photo` or `%20` after the token, and a POST. The ordinary page and photo spellings I repeated stay clean and keep their action name.
- Exception messages: clean for a bare token, a quoted address, several lines, binary and invalid UTF-8 text, and the cause of an error. Nothing raised and no event was dropped. Worst-case long strings (over 100,000 characters) take under 20 ms.
- Photo: `MiniMagick::Error` and its `TimeoutError` give the empty 404 with the no-store and noindex headers and one warning line with the class only. A missing file is a 404 with no line, as before. Other faults (`MiniMagick::Invalid`, `Errno::ENOENT`) still raise and reach Sentry, with the token filtered. `NO_PHOTO_ERRORS` and its comment are as on main.
- Budget: only the `application.js` limit changed, to 166,800, with the judge's comment. `CI gate` is green on this head, including Playwright (which holds the budget check) and XCUITest. I did not measure the bundle myself.
- Tests: the four Ruby spec files pass (131 examples); with round 1's Sentry and controller code, 4 fail, the ones that cover this round. They were committed before the code. No test was removed or loosened. No file is outside the card's list plus the budget script the judge added.
- `share_controller.js`, the policy date and the journeys are unchanged since round 1, where they had no findings.

Optional, nothing to do now:
- Accepted limit, confirmed: outside `/c/`, a token with its dashes double-encoded (`%252D`) or a signature character percent-encoded is still sent. The judge ruled this out of criterion 1.
- The SDK cuts an error message at 8 KB before the filter runs, so a token across the cut leaves a fragment. Its signature is incomplete, so it opens nothing.
- Screen readers may not speak the line while the sheet takes focus (round 1). Still not tested with one.

Review-only principles: 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 ok (nothing new to see; `open_to?` unchanged), 11 ok (journeys run at phone and desktop width), 12 ok (the new log line holds the error class only)

## Visual
Round 1, 2026-12-27. Head `7d32420a`, baseline main `e120b3e6` (both still the latest). Same scratch database and port for both, `FEATURE_CATCH_SHARE_LINK=admins`, `FEATURE_SHARE_RECHECK_NOTE=off`.

Verdict: pass

**Before a tap, against main:** only the policy date differs.
- Standard suite plus the privacy policy and FAQ, 12 pages, desktop 1280 and phone 412: 24 of 24 passed, twice.
- Compared again with no pixel difference allowed, light and dark, twice: as admin the logbook (8 catches: 5 public, 3 private), three catch pages (public with photo, public without, private) and the feed; signed out the landing page, privacy policy and two shared catch pages. 31 of 36 passed each time.

| Difference | Class | Why |
| --- | --- | --- |
| Privacy policy, both widths and themes | intended | Criterion 5: 27 pixels, the last digit of the date, 23 to 26. The text around it does not move |
| Two pixels on the left edge of a catch card, phone, dark | noise | One colour step out of 255, on a different page in each run, gone in the other |

**After a tap on Share** (criteria 2 and 3), at 1280, 390 and 320 px, light and dark, with the sheet closed, the link copied, and copying failed:
- Placement: left-aligned under the buttons, 8 px below Share, inside the card, in the card's small grey text. The link field sits under the line. On a card whose photo is not screened, the line and "The link shows your photo only after ..." read as two separate lines.
- Wrapping: two lines at every width. "Link copied. ..." takes three at 320 px. Nothing is cut off and no page scrolls sideways.
- Contrast: 6.2 to 1 in light, 8.9 to 1 in dark (4.5 needed).
- The card's buttons do not move. On a phone the card grows by 47 px (67 px for the three-line text, 95 px with the link field) and every card below moves down by exactly that; the gaps between cards stay the same, also with every Share tapped. On desktop a card with a photo does not grow.
- The line was already on the page when the sheet was asked to open.

Cosmetic, nothing to do: on desktop "secret." stands alone on the second line.

Not checked: a real share sheet (a stand-in here), Safari, the iOS app. The onboarding tour covers part of the admin feed, and map tiles and videos are blocked here and masked. Photos are drawn. The scroll bar took 15 px, so the phone text had slightly less room than on a real phone.

Screenshots: `tmp/visual/S2F-175/tap/` (`all-tapped-{light,dark}-{1280,390,320}.png`, `{theme}-{width}-{sheet,copied,failed}-catches-card.png`); against main in `tmp/visual/S2F-175/strict/branch-run{1,2}/`.

## QA
Verdict: pass (round 1, head 7d32420a7e6fca3afad75fd394df5abba561de25). No test or code was added to the branch.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. No token in Sentry | pass | The five named examples pass. My own check through the test SDK pipeline with tracing on: 11 other addresses (`/c/<token>/more/x`, `/x/y/<token>/z`, `/users/<token>`, mixed `%2d%2D` dashes and so on), HEAD, POST, a query with a Referer, and an error quoting the address. Neither half of the token was sent. Page and photo keep their action name. |
| 2. Share sheet and line | pass | Vitest 10 of 10; journey "the owner shares a public catch" on desktop and phone. Walk: 5 shared catches on one page, sheet sent and dismissed. Each tap asked for the sheet with the tap still active and the line already set, only on the tapped card and below its buttons. No button moved. |
| 3. No sheet, or copying refused | pass | Journey "copies the link where there is no share sheet" on both. Walk: the clipboard held the right link for all 5 catches; with copying refused, the field was focused and selected, with the line. No button moved. A sheet that refuses to open ends in a copy. |
| 4. Unreadable photo | pass | Named example passes. In the running app, `corrupt.png` marked safe gives an empty 404 with the same headers as a catch without a photo (session cookie, request id, timing, CSP and the test-only query count left out of the comparison). The log line holds the class only. |
| 5. Policy date | pass | Named example passes; `/privacy-policy` shows 2026-12-26; the diff is that one date. |

- Walk: `FEATURE_CATCH_SHARE_LINK=admins`, desktop and Pixel 7 size, light and dark, 4 of 4 passed. Leaving through a link and coming back clears the line and the field, and Share works again. axe found nothing on the Share parts. The page never got wider than the screen.
- Flag at admins: a member who isn't an admin has no Share button in the logbook or on the catch page, and their link is a 404. A private catch has no button and its link is a 404.
- The page and a normal photo still work signed out. A private spot shows as "a secret spot"; its name, city and coordinates are not in the page.
- Share and shared-catch journeys: 26 of 26. Clocks utc-midnight, month-end, year-end and leap-day: 287 examples each, 0 failures. `bin/verify --fast` passed; `bin/spec-for --no-system`: 3472 examples, 0 failures, 64 pending, vitest 73. The mapped browser specs were not run here (`CI gate`, `Tests accompany code` and `Changed JS lines are tested` are green on this head). No changed file is in `config/mutation.yml`. I did not revert the code to see the tests fail; the red runs are the developer's, under Dev.
- Screenshots: `/tmp/qa175/shots/` (temporary).

Not tested: a real share sheet, which no headless browser has, and a real tap in the iOS app (already listed as a check before members). With the iOS app's user agent and a stand-in sheet the line shows.

Seen, not this card's findings:
- A species name of about 50 letters with no space is cut off at the card's edge on a phone. That title markup is not changed here.
- The share page shows a broken image when its photo can't be read (out of scope above).
- The filter does not cover the text of a plain `Sentry.capture_message`. In a test, one quoting the address was sent with its token. Nothing on the shared catch page or photo sends one today; the existing calls are in jobs, sweeps and reports.

## Log
- 2026-12-27 refiner: created
- 2026-12-27 judge: approve (gate 1). Criterion 2 rewritten at the orchestrator's request: one tap opens the sheet and shows the line; the extra "Tap Share again" tap and its `localStorage` memory are out. Policy date 2026-12-26 is right: it went live 2026-12-27 03:48Z, 22:48 on the 26th in Ohio, and Scott's approval covered "the new date". No stage change: members still need Scott's separate yes
- 2026-12-27 developer: PR #480 opened; blocked on the application.js size budget (83 B over)
- 2026-12-27 judge: raise the `application.js` limit to 166,800 B (from 166,700), text stays in the script: moving it to the HTML still measures at least 166,722 B, needs the same limit, and repeats the sentence on every card with a Share button. Comment wording and ceiling under Design decisions, "Script size budget"
- 2026-12-27 reviewer: changes (round 1, 4e7f3492): 2 findings: near-miss addresses still send the token to Sentry (needs the judge, the card fixes the pattern); CI gate red
- 2026-12-27 judge: review round 1. (1) Widen: also filter the token by its own shape; criterion 1 now says which near misses count. (2) Filter exception messages too, and make `docs/operations.md` say so. (3) One warning log line with the error class only when a safe photo can't be read. All in files and examples the card already names; details under Design decisions, Sentry and Photo
- 2026-12-27 developer: review round 1 answered, head 7d32420a
- 2026-12-27 reviewer: approve (round 2, 7d32420a): no findings; altered addresses and exception messages send no token, beyond the limit the judge accepted
- 2026-12-27 visual-reviewer: pass (7d32420a): only the policy date differs before a tap; the new line sits well at 1280, 390 and 320 px in both themes
- 2026-12-27 qa: pass (round 1, 7d32420a): all 5 criteria, walked with the flag at admins on phone and desktop in both themes; a real share sheet is not tested
- 2026-12-27 risk-scorer: auto_merge, medium (7d32420a on main e120b3e6): changed lines covered, no gaps, no hard stop, CI gate green

## Privacy
Verdict: pass, no blocker, 3 low findings (privacy-auditor, 2026-12-27, `7d32420a`).
- The app log can carry a working token for altered addresses (`RoutingError` lines, `lib/structured_log.rb:59`). Not from this card; idea I-177, before members.
- `Sentry.capture_message`, tags and extra are not filtered; nothing puts an address there today. Also in I-177.
- The photo can show a recognisable place. "Private spots stay secret." is true of everything the app writes, in every spot state.

## Risk
- Verdict: auto_merge
- Head 7d32420a7e6fca3afad75fd394df5abba561de25, base e120b3e6c0df7fba72983c9d6063caef06c1b71b (both still the latest on 2026-12-27; PR 480 mergeable, clean).
- Tier medium, 27 structural points: config 15 (`config/initializers/sentry.rb`), size 12 (13 files, 347 lines).
- Changed-line coverage: 100%, the tier needs 90%. `bin/risk-score` counts `app/` and `lib/` Ruby: 2 of 2 (`catch_shares_controller.rb`). Checked by hand: `config/initializers/sentry.rb` 23 of 23. JavaScript (`share_controller.js`): 8 of 8 lines, 2 of 2 branch arms.
- Coverage run: only the specs for the changed files (`spec/initializers/sentry_spec.rb`, `spec/sentry/`, `spec/requests/catch_share*_spec.rb`, `spec/requests/home_spec.rb`: 234 examples, 0 failures; `share_controller.test.js`: 10 of 10), not the whole suite or the system specs. CI ran those.
- CI: `CI gate` success on the head; 26 check runs succeeded, 8 skipped ("Already passed on its pull request?"), none failed. The first iOS UI attempt was cancelled because no macOS runner picked it up; attempt 2 passed.
- Gaps: none.
- Hard stops: none.
  - `script/bundle_budget.mjs` (`application.js` 166,700 to 166,800 B): not in the `gate_integrity` list in `docs/agent_workflow.md` and not flagged by the script. The file's own rule for raising a number is met: same change, reason in the commit (7d32420a), ruled by the judge. Not raised to a stop.
  - `docs/feature_flags.yml` is unchanged and no flag stage moves. No test file is deleted, skipped or focused.
- Policy date: the one-line diff says 2026-12-26. PR 418, which put the words on main, merged 2026-12-27T03:32:42Z and was deployed at 03:47:14Z (GitHub deployment of f2fc6adc): 22:47 on 2026-12-26 in Ohio. The date matches.
