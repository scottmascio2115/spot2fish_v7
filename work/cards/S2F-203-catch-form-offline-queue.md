---
id: S2F-203
title: The catch form keeps a simple catch when the signal drops
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-036             # the work/ideas.md entry this came from
branch: card/S2F-203-catch-form-offline-queue
depends_on: [S2F-201, S2F-202]
touches_schema: false
ios: false
flag: offline_catch_queue
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-167, S2F-164, S2F-072, S2F-201, S2F-202, S2F-204]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: 470
---

## Why
Anglers who log with the full form lose the catch the same way when Save fails (I-036). Species, spot, size, bait and time can wait on the phone. A photo, notes and conditions can't, so for those the form must say plainly that nothing is saved yet.

## Acceptance criteria
1. An angler opens the catch form with signal, loses it, fills in species, spot, size, bait, time and the share choice, and taps Save. The page says "Saved on this phone. It will be sent when you have signal." and clears the form. When the signal returns, the logbook holds that catch once, with the same values and share choice. This works in every US time zone with the "When?" field left as it opened.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a simple catch waits and is logged once" (journeys-mobile) · unit: spec/javascript/controllers/offline_catch_form_controller.test.js "stores only the allowed fields", "queues the untouched default time on a phone in Los Angeles"
2. If the form has a photo, notes or conditions, or a "When?" time that is in the future or more than 7 days old (read as UTC, as the server reads it), a save without signal keeps nothing on the phone. Everything stays filled in, and the page says "Not saved yet. Keep this page open and tap Save again when you have signal." Tapping Save again with signal logs the catch once, with its photo and notes.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a photo or notes keeps the form open and says it isn't saved" · unit: spec/javascript/controllers/offline_catch_form_controller.test.js "does not queue" (one case each: photo, notes, conditions, no species, a size of 0, future, too old), "a time over 7 days old is not queued on a phone in Los Angeles", "allows a phone clock up to 5 minutes slow"
3. If the server saved the catch but the reply was lost, the angler ends up with one catch, whether the phone sends it again or they tap Save again on the same form.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a lost reply still logs one catch" · integration: spec/requests/catch_client_uuid_spec.rb "a repeated uuid logs one catch and answers already_saved (bite mode, form JSON, form HTML)" (from S2F-200)
4. Two separate catches are never mistaken for one. After a save, logging an identical second fish, including by going back to the form with the browser's Back button, logs two catches.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: the next fish is a new catch, also after Back" · unit: spec/javascript/controllers/offline_catch_form_controller.test.js "a new uuid on connect, on pageshow and after a save"
5. Without a photo, on a signal too weak to answer within 20 seconds, Save stops waiting, does what criterion 1 or 2 says, and the button works again. With a photo, Save has no time limit: a slow upload carries on as it does today, and criterion 2 applies only if the request itself fails.
   Verify: unit: spec/javascript/controllers/offline_catch_form_controller.test.js "without a photo, stops after 20 seconds, then queues or keeps the form", "a form with a photo is never stopped by the timer"
6. With the flag off, or when editing an existing catch, the form is what it is today. A catch from the form that is already waiting is still sent.
   Verify: integration: spec/requests/offline_catch_queue_spec.rb "flag off renders today's catch form", "the edit form never queues" · unit: spec/javascript/offline_queue/sender.test.js "sends a waiting form catch to POST /catches without the form controller"

## Design decisions
- **With signal nothing changes:** the form still submits through Turbo. The controller only adds a hidden top-level `client_uuid`, so the UUID is on the first attempt.
- **Failure** is `turbo:fetch-request-error` on this form, or the 20-second timer, which stops the submission itself. Never start the timer when a photo is attached: a photo on a slow signal can take longer than that and still save. Turbo doesn't raise that event for a request the timer stopped, so call the same handler directly. A server answer of any kind, including 422 and 500, is not a lost signal and behaves as today.
- **A waiting form catch** is sent by S2F-201's sender as JSON to `POST /catches` with `late=1`, using only `fish_id`, `spot_id`, `bait_used`, `length`, `weight`, `caught_at` and `public`. Mark it `attempted`, since the first request may have landed.
- **What can be queued:** a form with a species and, if a length or weight is filled in, a value above 0. Otherwise the server would refuse the catch after the form was cleared, so treat it as criterion 2. Do the same if the phone refuses to store.
- **Telling form catches from bite-mode taps:** S2F-201's stored list is final, so add no field. A form catch is the item that has a share choice (true or false); a bite-mode tap has none. The sender picks the address by it, and bite mode's "Undo last" skips form catches, because S2F-200's undo by UUID only removes bite-mode catches. Add a unit example for the skip to `queue.test.js`.
- **The time is the form's "When?" field as shown**, sent as written, not the moment of the Save tap. The angler can see and change it, and today's form saves the same value. Store it exactly as typed, with no time zone added (S2F-202 shows it that way).
- **"When?" is UTC.** The app runs in UTC: the form opens with the current UTC time and the server reads the field back as UTC. Everything on the phone that compares or sorts this value reads it as UTC (add `Z` before parsing; without it JavaScript uses the phone's zone). Compare with the phone's `Date.now()`: more than 5 minutes ahead is "in the future", and more than 7 days back is too old (exactly 7 days is kept, as on the server). The 5 minutes allow for a phone clock that runs slow; the server turns a slightly future time into now.
- **After a catch is queued,** the cleared form's "When?" is the current UTC time in the field's own format, not the time the page opened, so the next fish isn't saved with an old time.
- **The UUID is replaced** when the controller connects (a Turbo cached page reconnects), on `pageshow` from the back-forward cache, and after a successful save or a queued catch. It stays the same after a failure that wasn't queued, so tapping Save again can't log two.
- If that second Save finds the catch already saved, S2F-200's notice applies: "This catch was already saved. Open it to make changes." Later edits on the form are not applied silently.
- `from` and `prefill` are not stored, so a catch sent late has no `spot_patterns` or smart-form marker in `logged_via`. This is accepted: storing them would add fields beyond the agreed list, and S2F-204 counts late catches from `sent_late`.
- Next to Save, with the flag on, show: "No signal? A catch without a photo, notes or conditions is saved on this phone and sent later. You need signal to open this page."
- Messages use an inline `role="status"` area on the form, not a snackbar.
- Judge: losing the `logged_via` marker on a late form catch is accepted. It slightly lowers the What works here and Smart catch form counts, and storing `from` and `prefill` isn't worth more data on the phone.
- Judge: a form with no species, a size of 0 or less, or a phone that refuses to store stays open, filled in, with criterion 2's "Not saved yet" message. Do the same when "When?" is empty or can't be read, because the server refuses a late form catch without a time (`invalid`). Clear the form only after the item is confirmed stored. Add unit examples to "does not queue" for a refused store and an empty "When?".
- Judge: after a catch is queued, "When?" becomes the current UTC time, as a freshly opened form shows. Keep the field's own format (`YYYY-MM-DDTHH:MM`, no zone); the server reads that as UTC.
- Judge: "clears the form" means species, size and bait are empty and "Share this catch with your crew" is unticked, so one fish's share choice never carries over to the next. The spot may stay. Remove the hidden `from` and `prefill` fields too, so the next catch isn't counted as coming from them, and keep `catch-prefill` working after the clear. Add a unit example for the unticked share choice.
- Judge: from S2F-200 as built: compare UUIDs in lower case. Only the sender's JSON carries `late=1`; the form's own Turbo submit never does, and a second tap on Save with signal is an ordinary save.
- Judge: `application.js` budget. S2F-201 leaves 1,140 B (163,860 of 165,000). `script/bundle_budget.mjs` is still not a `gate_integrity` path for the `application.js` number: it matches no path in `script/agent_loop/risk_score.rb` and is not named in `docs/agent_workflow.md`'s hard-stop table, and the file's own header lets the change that needs it raise a number with a reason. Trim this card's own code first (share helpers with `offline_queue/`, no repeated strings). If `yarn budget`, run with the latest `main` merged in, is still over, raise only the `application.js` number, to the measured size rounded up to the next 100 B and never above 166,500, with the card id, the bytes added and what was trimmed on its line and in the commit. That ceiling covers both cards, so it includes whatever S2F-202 raised; start from the number on `main`, not from 165,000. Do not lazy-load or add a second bundle for this: esbuild runs without code splitting here, so `import()` saves nothing, and a second bundle would carry its own copy of the sender. Do not trim other features' code in this card. Do not touch the other numbers, the measuring code or `e2e/gates/bundle_budget.spec.ts`. If it needs more, stop and return the card to the judge.

## Out of scope
- Keeping photos, notes or conditions on the phone.
- The edit form, the spot form, "Mark Spot" and posts.
- Warning before leaving a form that isn't saved.
- Any edit to `docs/feature_flags.yml`.

## Notes for the developer
- Files: `app/views/catches/_form.html.erb`, a new `offline_catch_form_controller.js` and `controllers/index.js`, `app/javascript/offline_queue/`, `docs/app_map.yml`.
- The form already runs `file-preview` (which disables Save while sending) and `catch-prefill`; Save must be usable again after every failure. The species field is a combobox, so clear it through its controller.
- The hidden `catch[public]=0` precedes the checkbox: read the checkbox's state, not the first value.
- Time zone examples: set `process.env.TZ = "America/Los_Angeles"` inside the test, restore it after, and assert `new Date().getTimezoneOffset()` is not 0 so they can't pass on UTC by accident. Playwright on a UTC machine won't catch this mistake.
- `application.css` has no room (`yarn budget`): reuse existing classes. Don't start a line in a test file with the word `pending`: `bin/risk-score` reads it as a switched-off test.
- In the iOS app the form is a modal. Plain web behaviour is enough; change nothing under `ios/`.
- PR 440 changes how `CatchesController#create` answers and touches `controllers/index.js`; its journeys and those in PRs 437, 407 and 334 share `e2e/journeys.spec.ts`.
- Release this before the flag goes past admins, or the form change would reach members without its own soak.
- Invariants: `catch_params` and the own-spot rule unchanged, spot privacy, prosopite.
- Judge ruling on the shared script budget (2026-12-25, passed on by the Friday run): if S2F-220 merges before this card, the 166,500 byte ceiling for application.js rises by the bytes S2F-220 measured, never above 166,800. If this card merges first, the ceiling stays 166,500. S2F-220 merged first on 2026-12-25 (+238 B), so the ceiling is now 166,738.

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: revise (round 1). Fixes:
  1. Criterion 5's 20-second limit must not apply when a photo is attached. A photo on a slow signal can take longer than that and saves today; with the limit every try would be cut off and it could never be saved. Reword criterion 5 and the "Failure" design line, and add a unit example that a form with a photo is never stopped by the timer.
  2. Say that the "When?" field is read as UTC when checking for "in the future" and "more than 7 days old". The app runs in UTC: the form opens with the current UTC time and the server reads the field back as UTC. Read as phone time, the untouched default is hours in the future for every US angler, so criterion 2 would refuse to keep the simple catch in criterion 1. Allow about 5 minutes for a phone clock that runs slow (the server already turns a future time into now). Add unit examples that run in a US time zone, for the untouched default and for a time over 7 days old; Playwright on a UTC machine won't catch this.
- 2026-12-23 refiner: revised (round 1). Fix 1: criterion 5, the "Failure" line and a photo unit example. Fix 2: criteria 1 and 2, the "When? is UTC" line and Los Angeles unit examples. Matched to S2F-200, S2F-201 and S2F-202: how a form catch is told from a bite-mode tap within the final stored list, the time stored as typed, and the name of S2F-200's repeat example. Also settled: no species or a size of 0 keeps the form open, and "When?" is reset to the current UTC time after a catch is queued.
- 2026-12-23 judge: approve (round 2; with the Judge: lines above, the developer follows them)
- 2026-12-23 orchestrator, from S2F-200 review and QA: treat any 5xx as not confirmed and never retry it for ever (a null byte in bait/notes gives a 500); always send ISO 8601 times (without late=1 "junk" parses as 1 June); always send `Accept: application/json` (a JSON Content-Type alone gets an HTML redirect that ignores the uuid); answers name the uuid in lower case.
- 2026-12-24 orchestrator, from the S2F-205 privacy audit: send `client_uuid` in the request body, never in a query string (router logs).
- 2026-12-24 orchestrator, from S2F-205 QA: when a page form repeats a deleted catch and the logbook is otherwise empty, the notice leaves an empty white card until the next load. This card is the first to send a UUID from that form, so handle it here.
- 2026-12-24 orchestrator: after PR 440 and S2F-201, `application.css` is 20,925 of 21,000 B and `application.js` 164,097 of 165,000 B. The ceilings for `application.js` stand; CSS has 75 B left, so reuse existing classes.

## Dev
Round 2, 2026-12-26, answers to `## Review` round 1 and `## Privacy` LOW 1 and 2. Head e6e8a878 on main f1b168de (nothing newer on main).
- `CI gate`: **not read** on this head; it had just started. It was green on 879d438e.
- Checks: `bin/verify --fast` (3537 examples, 0 failures, 64 pending), Vitest 540, `bin/lint`, `bin/tests-accompany-code`, changed JS lines 71 of 71 and arms 59 of 59: green. The two request spec files pass under the four `SPEC_CLOCK` values. `bin/e2e`, desktop and mobile, the same set as round 1: 131 passed (two are a temporary screenshot script, not committed), 1 skipped (the budget gate, desktop only).
- Budgets: `application.js` 166,692 B, limit unchanged at 166,700 (8 B left; ceiling 166,738). The three texts moved to the page's HTML to make room. `application.css` 20,922, unchanged.

1. **Second tap: fixed.** After a catch is stored and the form cleared, Save sends nothing until something in the form is changed. It is not a time limit, so it holds wherever the button lands and also once the signal is back. A Save after any change goes through as usual.
   Tests: three unit examples under "a second tap on Save right after a catch was stored"; journey "a double tap on Save keeps the catch and the message" on a prefilled form (same place, the button's new place, then with signal: one submit in all, then a real next fish).
2. **Values at the tap: fixed.** The queued copy is read from the request Turbo sent, uuid included. If anything in the form was changed during the wait, the form is not cleared, and the page says: "Saved on this phone as it was when you tapped Save. What you changed since is still here: Save logs it as another catch." The form then has a new uuid. If the sent catch can't be queued, "Not saved yet" and the same uuid, as before.
   So a share box unticked during the wait does not stop the shared copy, which may already have reached the server; the message says the change isn't in it.
   Tests: six unit examples under "something changed while Save was waiting" (seven cases: share box both ways, a field, a species typed but not picked, a photo, deleted notes, only since the last tap); journey "what changes while Save waits is neither sent nor lost" (share box both ways, checked in the logbook).
3. **Old values after Back: it did happen, fixed.** In Chromium, desktop and phone, the weight from the refused save came back; the journey stopped there. `clear()` now resets the attributes as well, for all fields but the spot, for the species box and for the prefilled bait.
   Tests: journey "Back after a refused save brings nothing of the last fish back"; unit "after the clear, a copy of the page has none of the old values either".

Red first, round 2 (test commit before the fix):
- `bin/e2e`, the three new journeys, 6 of 6 failed: double tap `Expected: "Saved on this phone. It will be sent..." Received: ""`; changes `Expected: "Saved on this phone as it was when you tapped Save..." Received: "Saved on this phone. It will be sent..."`; Back `weight Expected: "" Received: "3.5"`.
- Vitest, 8 failed: second tap `expected 'Not saved yet...' to be 'Saved on this phone...'`; share box, both ways: the stored catch did not match what was sent; a field `expected [ '5' ] to deeply equal [ '3.5', '5' ]`; a photo `expected 'Not saved yet...' to be 'Saved on this phone as it was...'`; typed species, deleted notes and the copy of the page also failed.
- `bin/rspec spec/requests/offline_catch_queue_spec.rb`, 2 failures: the new actions and texts were not in the page.
- Passed before the fix (guards): "is sent again as soon as something is filled in", "on the page the browser kept...", "is only what changed since the last tap".

Deliberate breaks in the new code: 21, all caught by the unit tests.

Seen, not changed: after a refused save, "Please fix the highlighted fields below." stays above the form when the corrected catch is then stored on the phone.
Screenshots added: `S2F-203-form-changed-while-waiting-{phone,desktop}.png`.

Round 1, 2026-12-26 (its head, CI result and budgets are replaced by the above):
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/470, head 879d438e on main f1b168de (nothing newer on main at hand-off).
- `CI gate`: **not read**; it had just started when this was written.
- Checks, 2026-12-26: `bin/verify --fast` (3537 examples, 0 failures, 64 pending), Vitest 529, `bin/lint`, `bin/tests-accompany-code`, changed JS lines 64 of 64 and arms 47 of 47: green. The two changed request spec files also pass under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day (112 each). `bin/e2e`, desktop and mobile: 125 passed, 1 skipped, covering "catch form offline" (7 journeys), "bite mode offline", "waiting catches", logbook, smart catch form, account deletion and sign-out.
- Budgets: `application.js` 166,647 B (+857), limit 165,800 to 166,700 (ceiling 166,738, 91 B left). `application.css` 20,922, unchanged.

Built:
1. `offline_catch_form_controller.js`, only on a new catch's form with the flag. It fills in `client_uuid`, runs the 20-second timer, and on a lost request queues the catch or says "Not saved yet".
2. `offline_queue/`: `fromForm` (has a share choice) and `timeOf` (reads "When?" as UTC). The sender posts form catches to `/catches`. Bite mode counts them as waiting, and Undo last skips them.
3. `clear()` on the combobox and on `catch-prefill`, called through Stimulus outlets limited to this form.
4. The empty white card: a repeated deleted catch puts "No catches logged yet" back when the logbook is empty.

Different from the card, or to look at:
- **How a failure is heard.** The controller listens to `turbo:submit-end` and reads its `error`, not `turbo:fetch-request-error`. Turbo sets both for the same failure, and submit-end also comes for a request the timer stopped, so there is one handler.
- **One more case counts as lost:** the answer started but was cut off before its text arrived. Taking that for a save would have changed the uuid and allowed a duplicate.
- **The page's spinner** is hidden after a loss, because Turbo leaves it turning. Edit and flag-off forms still have that old fault.
- **The stored species name** comes from the list, not from the text box, which may hold anything typed since.
- **Undo skip:** `queue.test.js` covers how a form catch is told apart; the skip itself is in `offline_bite_controller.test.js`.
- **Old fault, not touched:** in the app's pages, Chromium's Back puts back the typed species text but not the species picked, so Save answers "Please fix the highlighted fields".
- One existing S2F-205 assertion was replaced: it expected an empty form slot on an empty logbook, which is the white card. The empty slot is still checked when another catch exists.

Red first (test commit before the code; Vitest ran against an empty stub controller, which was not committed):
- `bin/e2e e2e/journeys.spec.ts -g 'catch form offline'`, 14 of 14 failed:
  - "a simple catch...": expected substring "No signal? A catch without a photo...", not there
  - "a photo or notes...", "a catch deleted since...": `Expected: "Not saved yet..."`, element(s) not found
  - "a lost reply...", "the edit form never queues...": `Expected: "Saved on this phone..."`, element(s) not found
  - "Save stops waiting...": status element(s) not found
  - "the next fish...": timed out waiting for `[name="client_uuid"]`
- `npx vitest run spec/javascript/controllers spec/javascript/offline_queue`, 42 failed (3 of them only because the stub was not in the manifest). Among them:
  - "stores only the allowed fields": `expected Storage{ …(1) } to have a length of 1 but got +0`
  - "does not queue" (11 cases): `expected '' to be 'Not saved yet. Keep this page open an…'`
  - "queues the untouched default time on a phone in Los Angeles": `expected [] to match object [ { caught_at: '2026-06-01T06:00' } ]`
  - "without a photo, stops after 20 seconds...": `expected '' to be 'Saved on this phone. It will be sent …'`
  - sender "sends a waiting form catch to POST /catches...": `expected [ '/catches/bite', …] to deeply equal [ '/catches', …]`
  - bite mode "skips a form catch...": `expected false to be true`
  - queue "tells a form catch...": `fromForm is not a function`; prefill and combobox: `clear is not a function`
- `bin/rspec` on the two request spec files, 4 failures: no hint, no controller on the form (2), and `undefined method 'text' for nil` for the empty logbook.
- Green before the code (guards): "flag off renders today's catch form", "the edit form never queues", the two "late form catch" examples.
- Written after the code: the Back part of the "next fish" journey was reworked to fit what browsers restore, and two unit examples ("an answer after a save that was stopped...", "the 20 seconds of a save tapped earlier...") were added.

Deliberate breaks: 48 single changes to the controller, queue, sender and bite mode, run against the unit tests. 42 were caught at once. Five more are caught after tests were added or tightened. The last was a line with no effect, now removed.

Not checked: the iOS app itself, Safari, a real phone, a screen reader, and a real page restored from the browser's back-forward cache (unit test only).

Files: `app/views/catches/_form.html.erb`, `app/controllers/concerns/catch_form_from_phone.rb`, `app/javascript/controllers/{offline_catch_form,offline_bite,combobox,catch_prefill}_controller.js`, `controllers/index.js`, `app/javascript/offline_queue/{queue,reasons,sender}.js`, `script/bundle_budget.mjs`, `docs/app_map.yml`, and the specs.
Screenshots: `/mnt/project-files/feature-loop-2026-12-23/S2F-203-form-{hint,saved-on-phone,not-saved-yet}-{phone,desktop}.png`.

## Review
Verdict: changes

Round 1, 2026-12-26, head 879d438e on main f1b168de. One blocking finding.

1. **`app/javascript/controllers/offline_catch_form_controller.js:65-73` (`lost`): a double tap on Save says "Not saved yet" about a catch that is saved on the phone.** Without signal the request fails at once, so the first tap stores the catch, clears the form and gives Save back within the double tap. The second tap submits the cleared form; it has no species, so "Saved on this phone..." is replaced by "Not saved yet. Keep this page open and tap Save again when you have signal." An angler who believes that logs the fish again under a new uuid: two catches (criteria 1 and 4).
   - Reproduce: log one catch at a spot with a bait, so the next form opens prefilled. Open `/catches/new`, go offline, pick a species, click Save, wait 200 ms, click the same place. In Chromium on the web page, desktop and phone width, at the middle and the lower part of the button, 4 of 4: 1 catch stored, and the status goes from "Saved on this phone..." to "" to "Not saved yet...". With the prefill the hidden bait note makes room for the status line, so Save stays under the finger. Without it Save moved 40 to 64 px down and the second tap missed; that is luck, not a guard. By reading, a second tap that does have signal sends the empty form too, and its 422 replaces the "Saved" message.
   - Done: a second tap right after a catch was stored sends nothing and leaves "Saved on this phone..." standing, on every layout, while a real next fish can still be saved. A unit example and a journey on a prefilled form fail without the fix. `application.js` has 53 B left under its limit and 91 B under the judge's ceiling.

Optional (not blocking):
- `offline_catch_form_controller.js:79-91`: the stored catch is read from the form when the save is given up, not as it was sent, and the fields can be edited during the 20 seconds. If the first request had landed, an edit made meanwhile is dropped without a word. Unit probe: sent weight 3, changed to 5 while waiting, server answers `already_saved`: the page says "Saved on this phone", the logbook keeps 3. It needs a lost reply and an edit in the same 20 seconds, and no catch is lost or doubled. Worth settling in the same fix if it fits.

Departures in `## Dev`: all acceptable. `turbo:submit-end` with `error` covers Turbo's failure and the stopped request in one handler, checked in Turbo 8.0.23. A cut-off answer as lost is right: the same uuid is sent again. Hiding the spinner, the species name from the list and the place of the Undo test are fine. The Back fault with the species box is older than this card.

The replaced S2F-205 assertion still protects what it did: the order of the two streams stays pinned, and the empty slot is still checked when another catch exists. Always rendering an empty slot, or always "No catches logged yet", fails the new example.

Checked and good:
- 23 single breaks in the controller, queue, sender and bite mode: all caught by the unit tests. Dropping the new-record rule or the flag from the form: caught by the request specs.
- The card's 7 journeys on desktop and phone: 14 of 14. Vitest 529 of 529, the two request spec files 112 of 112, `bin/lint`, `bin/app-map --check`, the budget (166.6 of 166.7 kB).
- Extra browser probes: a double click offline in the iOS variant stores one catch; a double click with signal logs one (the notice may be "This catch was already saved"); the form opened inside the logbook updates the waiting card and an identical second fish is a second catch; an answer whose text stalls is given up at 20 seconds and logged once.
- Test commit a6a3dff3 comes before the code; `## Dev` has the Red first lines. Scope is the card's. Nothing under `ios/`, `.github/` or `docs/feature_flags.yml`.
- `CI gate` on 879d438e: success.

Not checked: Safari, the iOS app itself, a real phone.

Review-only principles: 1 ok (only the spot's id is stored), 2 n/a, 3 n/a (no disabled check), 4 n/a, 5 ok, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 ok, 11 ok (journeys run at both widths), 12 ok.

## Privacy
Round 1, 2026-12-26, 879d438e: 0 high, 0 medium, 2 low. LOW 1: the share choice is read when Save gives up, not when it was tapped, so a change during the wait can publish a private catch or leave a shared one shared. LOW 2: after a refused save with share ticked, then a lost signal, then Back, the old values and the tick may come back (from reading, not reproduced). Both go back to the developer. Stored fields, angler separation, spot ownership and logs: no finding.
