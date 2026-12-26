---
id: S2F-203
title: The catch form keeps a simple catch when the signal drops
status: in_qa        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 1, qa: 1, tests: 0, conflicts: 0, refine: 1 }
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
Round 4, 2026-12-26, answer to `## Visual` round 1. PR https://github.com/scottmascio2115/spot2fish_v7/pull/470, head d637ddcb on main f1b168de (nothing newer on main).
- `CI gate`: **not read** on this head; it had just started.
- Checks: `bin/verify --fast` (3537 examples, 0 failures, 64 pending), Vitest 550, `bin/lint`, `bin/tests-accompany-code`, changed JS lines 72 of 72 and arms 64 of 64: green. The two request spec files pass under the four `SPEC_CLOCK` values. `bin/e2e`, desktop and mobile, the same set as before plus the new journey: 133 passed, 1 skipped (the budget gate, desktop only).
- Budgets: `application.js` 166,697 B (+907 over main), limit unchanged at 166,700, 3 B left. `application.css` 20,922, unchanged.

**The message off screen in the logbook: fixed**, for all three messages. Half a second after the message is set, the form has the logbook draw its waiting card, then scrolls the message to the middle of the screen.
- The half second is for the double tap: an earlier scroll would put something else under the second tap.
- It always scrolls to the centre, also when the message was visible already: checking first costs bytes.
- The scroll is a jump, not an animation, so there is nothing to reduce for reduced motion. Focus stays where it was. On a real phone the keyboard was not checked.
- This also covers notes 1 and 2 of `## Visual`. Notes 3 and 4 are unchanged.
- To make room, the length and weight checks and two constants were written shorter; same rules.

Tests: unit "brings the message into view" (all three messages, no scroll on opening or on an answered save, no logbook on the page) and "a length of 0" (a gap found by a deliberate break); journey "in the logbook the message is on the screen, clear of the bars", 1280x720 and phone, `overflow-anchor: none`: every corner of the text is on top at its place, a double tap stores one catch, and focus stays in the weight field.

Red first, round 4 (test commit before the fix):
- Vitest, 4 failed: three times `expected [] to deeply equal [ 'card', [ 'status', ...(2) ] ]`, once `expected [] to deeply equal [ [ 'status', ...(2) ] ]`. "not for a page that opens or a save that is answered" passed already (guard).
- `bin/e2e`, 2 failed: `expect(await readable()).toBe(true)`: Expected true, Received false.

Deliberate breaks in the changed code: 19; 18 caught, the last one by the added "a length of 0".
Screenshots: `S2F-203-logbook-message-{phone,desktop}.png` in the project folder.

Round 3, 2026-12-26 (its head, CI result and budgets are replaced by the above), answers to the privacy re-read of e6e8a878 and the reviewer's optional point. Head 51b4bdbf on main f1b168de (nothing newer on main).
- `CI gate`: **not read** on this head; it had just started.
- Checks: `bin/verify --fast` (3537 examples, 0 failures, 64 pending), Vitest 544, `bin/lint`, `bin/tests-accompany-code`, changed JS lines 70 of 70 and arms 65 of 65: green. The two request spec files pass under the four `SPEC_CLOCK` values. `bin/e2e`, desktop and mobile, the same set as before: 131 passed, 1 skipped (the budget gate, desktop only).
- Budgets: `application.js` 166,694 B (+904 over main), limit unchanged at 166,700, 6 B left. `application.css` 20,922, unchanged.

1. **Share tick: fixed.** Whenever a catch is queued, the tick goes, unless the box is ticked now and was not when Save was tapped.
   Tests: unit "the tick untouched and the weight changed...", "the box ticked and the weight changed: both stay", and the two share box cases from round 2; journey "what changes while Save waits is neither sent nor lost" has a third fish: tick untouched, weight changed.
2. **Old values after Back: fixed for this path too.** Whenever a catch is queued, the attributes of every text field (the species box included) and the tick are dropped, and the screen keeps what it shows. "When?" gets the current time as its attribute.
   One value stays by design: a species still picked in the kept form is picked after Back as well, because a hidden field has no value apart from its attribute.
   Tests: unit "a copy of the page has none of the refused values, and the screen all it had"; journey "Back after a refused save ..., also when something changed while Save waited".
3. **Leaving a field: settled.** The form is compared with what it held at the tap, instead of listening for `input` and `change`. The same comparison replaces the flag behind the second tap. A change that is undone before the save is given up counts as no change.
   Test: unit "nothing but the focus: the form is cleared as always".

The "changed since" message stays true: the tick that goes was not a change.

Red first, round 3 (test commit before the fix):
- Vitest with the old event wiring in the fixture, 3 failed: tick untouched `- false, + true`; focus `- "Saved on this phone. It will be sent...", + "Saved on this phone as it was when you tapped Save..."`; copy of the page `expected '3.5' to be ''`. "the box ticked and the weight changed" passed already (guard). The committed fixture has the new wiring, so 11 fail at that commit.
- `bin/e2e`, 4 failed (the two journeys above, both viewports): share box `Expected: false Received: true`.
- One step of the new Back journey was corrected after the fix: the test had left the phone's own first try hanging.

Deliberate breaks in the changed code: 20, all caught by the unit tests.

Round 2, 2026-12-26 (its head, CI result and budgets are replaced by the above), answers to `## Review` round 1 and `## Privacy` LOW 1 and 2. Head e6e8a878 on main f1b168de (nothing newer on main).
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

Round 2, 2026-12-26, e6e8a878: both round 1 findings closed; 0 high, 0 medium, 2 new low, both where something changed while Save waited. LOW 1: an untouched share tick stays for the next fish, against the Judge line on share choice. LOW 2: that path skips the attribute reset, so Back may bring old values and the tick back. Both go back to the developer.

Round 3, 2026-12-26, 51b4bdbf: no findings; both round 2 findings closed.

## Review
Verdict: approve

Round 3, 2026-12-26, head 51b4bdbf on main f1b168de (delta from e6e8a878). No blocking findings. `CI gate`: in progress at 04:06 UTC; every check that has finished passed. It must be green on the head that merges.

Earlier: round 1, 879d438e, changes, 1 finding (a second tap on Save replaced "Saved on this phone" with "Not saved yet"). Round 2, e6e8a878, approve, 2 optional points.

**The comparison is right for every field.** It reads the whole form as it would be sent, plus the text in the species box, and Material's fields update that at once.
- Seen as a change, one at a time in the browser at both widths: the time, the spot (the bait follows it), a species typed but not picked, the bait, a photo. The share box, length and weight are in the card's own journeys. What was changed stayed in the form each time.
- Not taken for a change: leaving a field, opening the species list, the page's own hidden fields. The false "What you changed since" message from round 2 is gone: the same steps now clear the form.
- The hidden 0 before the share box can't mislead it: a ticked box adds its 1 after it, and the tick is read and removed on the box itself.
- A change undone before the save is given up counts as none. That is right: the form then holds what was stored.
- The one change it can't see is a photo swapped for another with the same file name. That is harmless: a save with a photo is never queued.

**The share tick** stays only when it was set after the tap. In doubt the next fish is private, which is the safe side.

**The second tap still sends nothing.** Tried after a refused save with every field filled and the box ticked, on web and in the iOS variant, at both widths: one request, one catch stored, "Saved on this phone..." stays. The same fish logged twice more right after it was kept both times. The block can't stop a real fish, because the emptied form it compares with has no species. Back gives the form a new uuid, so nothing is blocked there.

**The species that is still picked after Back: acceptable.** It happens only on a form that was kept because the angler changed something. The box shows the species by name, the rest is empty and unshared, and nothing is logged without another Save. A hidden field has always behaved like this on Back.

Optional (not blocking), from reading: on a prefilled form kept after a change, Back shows an empty bait box while the note still says "Bait from your last catch there: ...", and the bait doesn't follow a new spot. Nothing wrong is saved. It fits the follow-up for the "Please fix the highlighted fields below." line (round 2: not needed here).

Checked:
- 12 single breaks in the changed code, all caught by the unit tests. Vitest for the controllers and the queue 483 of 483, `bin/app-map --check`, the budget (166,700 limit unchanged).
- The card's journeys this delta touches (double tap, change while waiting, both Back ones, the simple catch): 10 of 10 on desktop and phone.
- The failing tests (3e9fcad1) come before the fix. No check was loosened: the Back journey gained a second case, whose species exception is the one named in `## Dev`. The request spec now pins which fields are emptied.
- Still valid from earlier rounds: the departures in `## Dev` are acceptable, and the replaced S2F-205 assertion protects what it did.

Not checked: Safari, the iOS app itself, a real phone. The request specs were left to CI, where RSpec passed on this head.

Review-only principles: 1 ok (only the spot's id is stored), 2 n/a, 3 n/a (no disabled check), 4 n/a, 5 ok, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 ok, 11 ok (journeys run at both widths), 12 ok.

## Visual
Verdict: fail

Round 1, 2026-12-26, head 51b4bdbf against main f1b168de. One breakage.

**Covered**
- `playwright.visual.config.ts`: the default pages plus `/catches/new` and `/catches/1/edit`, desktop and Pixel 7, compared twice with the flag off and twice with it on (with `smart_catch_form` and `bite_mode`).
- By hand: the form on its own page and opened in the logbook. 360x640, 390x664, 412x915 and 1280x720; light and dark; web and the iOS variant (user agent only). Also validation errors, a photo, a 76-character species name, text at 130, 150 and 200%, and Save tapped at many scroll positions.
- Screenshots: `/tmp/visual/S2F-203/` (`on/results/` for the diffs, `shots/` for the rest). They are on this machine only.

**Breakage: in the logbook, "Saved on this phone" can land off screen**
"Log a Catch" on `/catches` opens the form inside the logbook. Queueing the first catch makes the "1 catch waiting" banner (S2F-202) appear above the form, which pushes the form down 131 px on desktop and 183 to 207 px on a phone. The message goes down with it.
- Chrome, 1280x720, page not scrolled: Save is at y=636 when the form opens. After the tap the message is at y=767, below the window. The banner at the top is visible there. `shots/log-landing-saved-1280.png`
- Phone browser without scroll anchoring (emulated with `overflow-anchor: none`; I believe iPhone Safari is one, not checked on a real one): with Save in the lower half of the screen the message ends up behind the floating buttons and bottom bar or below the screen. The banner is out of view above. The angler sees an emptied form and no word that the catch was kept. 390x664, Save at y=470: message at y=653, 0% readable (`shots/shift-n-390-470.png`). 360x640, Save at 390: y=597, 0%. 412x915, Save at 710: y=893, 0%.
- Chrome on a phone keeps the place when the page is scrolled: message 100% readable (`shots/shift-a-390-470.png`).
- Only the first waiting catch does this; with the banner already there the message was readable, but for one spot right under the app bar.
- Suggested: after a message is set and the banner is drawn, bring the message into view clear of the app bar, floating buttons and bottom bar. That would also settle notes 1 and 2. `application.js` has 6 B left under its limit, 44 B under the ceiling.

**Differences against main**
- Intended: `/catches/new` with the flag on, the hint above Save ("Next to Save, with the flag on, show: ..."). It moves Save down 64 px on desktop, 88 to 112 px on phones. With the hint and message area taken out the page is pixel-identical to main. `on/results/visual-angler-angler-catches-new-{desktop,mobile}/`
- Intended: the repeated deleted catch on an empty logbook. Main leaves an empty white card, the branch shows "No catches logged yet" with the notice, light and dark. `shots/deleted-{main,branch}-{360,412,1280}.png`
- Noise: the "When?" minute on `/catches/new`, the clock between two runs. Gone with the field set to a fixed time.
- None: the form with the flag off, the edit form with the flag off and on, the empty logbook and a logbook with catches: 0 pixels different, all widths, light and dark, web and iOS variant. The other default pages passed both runs.

**The messages**
- All three read well, light and dark, no sideways scroll from them, no contrast finding (axe). The long species name wraps in the list and is cut in the box, as on main.
- Apart from the banner, at normal text size the message is fully readable whenever the whole Save button was in view at the tap.

**Notes, not blocking**
1. If Save was only partly in view at the tap, the message is partly hidden behind the bottom bar or, in the logbook, behind "Mark Spot" and "Log a Catch" (`shots/log-360-save534.png`). At 200% text on 360 px about 60% of it shows even with the page at its end; it can be scrolled to.
2. "Saved ... as it was when you tapped Save": if the angler is up at the weight field when Save gives up, the message is off screen, up to about 900 px below (`shots/edited-field-web-360-light.png`). It is in view above Save when they scroll back to it.
3. After a refused save, the red "Please fix the highlighted fields below." stays above the emptied form when the catch is then stored (`shots/errors-saved-web-360-light.png`). Already in `## Dev`; it contradicts "Saved on this phone".
4. Same on main: the trophy hint breaks into three narrow columns, the species field is not marked after a refused save, the page scrolls sideways at 768 px, and "Cancel" is cut at 200% text.

Not checked: the iOS app itself, Safari, a real phone or its keyboard (only a shorter window), the system's own text size setting, a screen reader. In the iOS variant the deleted-catch notice goes through the app's refresh page, so only the web shows it here. Map tiles and videos were blocked.

## QA
Verdict: pass

Round 1, 2026-12-26, head 51b4bdbf on main f1b168de. `CI gate` is green on this head, as are `Tests accompany code` and `Changed JS lines are tested`. No tests were pushed, so the head is unchanged.

How: 49 scenarios of my own in a real browser, each on desktop and phone width, plus 2 with the flag off. After each one the rows in the database were read back (count, values, time, share choice).

| # | Result | Evidence |
|---|---|---|
| 1 | pass | Seven US time zones (Honolulu to New York). "When?" untouched: the same species, spot, size, bait, time and share choice were logged, once. Second fish with a typed time: also exact. Also in the iOS page variant and with the form open inside the logbook. Journey "a simple catch waits and is logged once"; units "stores only the allowed fields", "queues the untouched default time on a phone in Los Angeles". |
| 2 | pass | Kept open, nothing stored, every value still there: photo, notes, conditions, no species, species typed but not picked, weight 0, length 0, 7 minutes and 1 hour ahead, 7 days and 2 minutes old. Save with signal then logged the valid ones once, photo and notes included. Just inside both time limits it is queued. An empty "When?" is stopped earlier by the field itself ("Please fill out this field."). Full storage and two kinds of blocked storage: "Not saved yet", then saved with signal. Journey "a photo or notes keeps the form open..."; units "does not queue", "a time over 7 days old...", "allows a phone clock up to 5 minutes slow". |
| 3 | pass | One catch each time: reply lost; answer cut off half way on a real connection; first save arriving 6 seconds after the phone had sent it again; Save tapped three times on the same form. Journey "a lost reply still logs one catch"; request spec "a repeated uuid logs one catch...". |
| 4 | pass | Two tabs with the same fish, with signal and without, each with a double tap: 6 fish, 6 catches. Two fish in a row and the same fish after Back: separate catches. Journey "the next fish is a new catch, also after Back"; unit for the new uuid. |
| 5 | pass | Real time on a slowed line: Save gave up after 20.1 to 20.6 s, with and without notes, and worked again. A photo upload of 33 s was not stopped and was saved. A photo upload cut after 22 s: "Not saved yet", photo kept, then saved once. Both named units. |
| 6 | pass | Flag off: no hint, no uuid, nothing stored, and a waiting form catch is sent with its exact values. Edit form: nothing stored without signal, saved with it. Both request examples and the sender unit. |

Also checked, all as they should be:
- **Prefilled form:** the prefilled bait and spot are stored, the form is emptied, and the bait follows the spot again.
- **Changes while Save waits** (spot, bait, a photo): two catches, each with its own values.
- **Sessions:** a waiting catch survives an expired session. A second angler never sees or sends it, also from a form left open. Sign-out asks first; No keeps the catches, Yes clears them.
- **Phone clock:** 3 minutes slow is queued; 10 minutes or a day slow is "Not saved yet"; an hour or a day fast is queued with the right time.
- **Bite mode mixed with form catches:** both are counted, Undo last takes back only taps (waiting and saved), and the waiting card lists both.
- **Server answers 422, 429 and 500** are not taken for a lost signal. A spot deleted meanwhile: "couldn't send", with Remove.

Tests: the branch's offline, bite mode, waiting and smart form journeys 72 of 72; Vitest 483 of 483; both request spec files 112 of 112, also under the four `SPEC_CLOCK` values. 12 single breaks in the changed code, all caught by the unit tests. `bin/verify --fast` (3537 examples, 0 failures, 64 pending) and `bin/spec-for --no-system` over the card's files ran and passed. No file of `config/mutation.yml` is touched.

Findings, none blocking:
1. Low, not new: leaving the page while Save waits loses the catch if it had not reached the server, and Back then shows Save stuck on "Saving…" until a reload. The same with the flag off. Warning before leaving is out of scope.
2. Low, by design: on a phone whose clock runs fast, "When?" for the second fish shows the phone's wrong time. The logbook gets the time it was sent.
3. Low, known from `## Dev`: "Please fix the highlighted fields below." stays above the emptied form after the corrected catch is stored.
4. Low, by design: in the waiting card a form catch shows its UTC time and a bite-mode tap the phone's time, so two fish caught together can look hours apart (4:14 AM and 8:14 PM in Los Angeles).

Not checked: a page restored from the browser's back-forward cache (Chromium would not keep it here; unit test only), Safari, the iOS app itself, a real phone, a screen reader.

## Privacy
Round 1, 2026-12-26, 879d438e: 0 high, 0 medium, 2 low. LOW 1: the share choice is read when Save gives up, not when it was tapped, so a change during the wait can publish a private catch or leave a shared one shared. LOW 2: after a refused save with share ticked, then a lost signal, then Back, the old values and the tick may come back (from reading, not reproduced). Both go back to the developer. Stored fields, angler separation, spot ownership and logs: no finding.
