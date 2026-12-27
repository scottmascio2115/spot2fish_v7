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
Verdict: changes (round 1, head 4e7f3492ed5568256e3903639811c2053cc66b1e, base e120b3e6c0df7fba72983c9d6063caef06c1b71b). The script size budget is with the judge and is not a finding here.

1. `config/initializers/sentry.rb:38`: some near misses still send a working token, against criterion 1 ("a near miss that answers 404 but still carries a working token"). Run through the real SDK pipeline with tracing on, `/%63/<token>`, `/%43/<token>`, `/c%252F<token>`, `/c%5C<token>`, `/c;x/<token>`, `/c.<token>`, `/c-<token>`, `/s/<token>` and `/<token>` each answer 404 and send the whole token in `transaction` and `request.url`. The code follows the card's fixed pattern, so the judge has to widen that decision or narrow the criterion; the developer should not choose alone. Low exposure: the address must be altered by hand or by a link wrapper, and only people with Sentry access see it.
   Done: the filter also removes the token by its own shape, whatever is in front of it. `/[^\/?#\s]*(?:-|%2D){2}\h{64}/i` after the present pattern removed it from the samples I tried (`/%63/`, `/c%252F`, `/c%5C`, `/s/`, plain text) and left ordinary addresses alone; and "matches no route" in `request_reporting_spec.rb` covers `/%63/<token>` and `/c%252F<token>`. Or the criterion says which near misses count.
2. CI: `CI gate` is red on this head. Besides the budget, `e2e/journeys.spec.ts:706` (trips, phone) timed out after 2 minutes. The diff touches no trip code, and I did not find the cause.
   Done: `CI gate` green on the final head.

Optional:
- Exception messages are not filtered: an error whose text holds the address or token is sent with it (shown with an invented `ArgumentError`; I found no code that raises one today). `docs/operations.md:130` says no event carries a shared link, which is too strong until `event.exception` values are filtered too. Worth doing with finding 1.
- `catch_shares_controller.rb:14`: real screening decodes the photo with the same ImageMagick before calling it safe, so a safe photo that fails here is more likely a timeout or a full disk than a bad file, and nothing reports it any more. The card rules this out on purpose; the judge may want a warning log line. A missing ImageMagick program is not covered by the rescue.
- `filter_link` raises on a UTF-16 string (`Encoding::CompatibilityError`). I know of no way a request produces one.
- Screen readers: the line sits in the existing `role="status"`, but the sheet takes focus in the same tick, so it may not be spoken. It can still be read after the sheet closes. Not tested with a screen reader.

Checked: page, photo, HEAD, POST, throttled, unrouted, invalid bytes, `%2F`, template, database and disk errors send no token; the envelope check in the new spec passes; there is no browser-side or iOS Sentry. `strip_query` only gained `scrub`. A 200,000-character path takes about 10 ms. The sentence is true for every catch `CatchShare` opens (no account needed; any spot not publicly listed is "a secret spot"). The line stays after the sheet closes, belongs to its own card, and `connect()` clears it on a Turbo restore. The policy diff is the date only. The four Ruby spec files: 131 examples, 0 failures; with the old Ruby code and view, 6 fail, the ones the card names. Vitest and Playwright were not run here: CI's Vitest is green, and I read the sheet and copy-failed phone screenshots. Tests were committed before the code; the later spec edit in 9cd0d716 is indentation only. No test was removed or loosened; no file outside the card's list.

Review-only principles: 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 ok (nothing new to see; `open_to?` unchanged), 11 ok (journeys run at phone and desktop width), 12 ok

## Log
- 2026-12-27 refiner: created
- 2026-12-27 judge: approve (gate 1). Criterion 2 rewritten at the orchestrator's request: one tap opens the sheet and shows the line; the extra "Tap Share again" tap and its `localStorage` memory are out. Policy date 2026-12-26 is right: it went live 2026-12-27 03:48Z, 22:48 on the 26th in Ohio, and Scott's approval covered "the new date". No stage change: members still need Scott's separate yes
- 2026-12-27 developer: PR #480 opened; blocked on the application.js size budget (83 B over)
- 2026-12-27 judge: raise the `application.js` limit to 166,800 B (from 166,700), text stays in the script: moving it to the HTML still measures at least 166,722 B, needs the same limit, and repeats the sentence on every card with a Share button. Comment wording and ceiling under Design decisions, "Script size budget"
- 2026-12-27 reviewer: changes (round 1, 4e7f3492): 2 findings: near-miss addresses still send the token to Sentry (needs the judge, the card fixes the pattern); CI gate red
- 2026-12-27 judge: review round 1. (1) Widen: also filter the token by its own shape; criterion 1 now says which near misses count. (2) Filter exception messages too, and make `docs/operations.md` say so. (3) One warning log line with the error class only when a safe photo can't be read. All in files and examples the card already names; details under Design decisions, Sentry and Photo
- 2026-12-27 developer: review round 1 answered, head 7d32420a
