---
id: S2F-203
title: The catch form keeps a simple catch when the signal drops
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-036             # the work/ideas.md entry this came from
branch: card/S2F-203-catch-form-offline-queue
depends_on: [S2F-201, S2F-202]
touches_schema: false
ios: false
flag: offline_catch_queue
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-167, S2F-164, S2F-072, S2F-201, S2F-202]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: null
---

## Why
Anglers who log with the full form lose the catch the same way when Save fails (I-036). Species, spot, size, bait and time can wait on the phone. A photo, notes and conditions can't, so for those the form must say plainly that nothing is saved yet.

## Acceptance criteria
1. An angler opens the catch form with signal, loses it, fills in species, spot, size, bait, time and the share choice, and taps Save. The page says "Saved on this phone. It will be sent when you have signal." and clears the form. When the signal returns, the logbook holds that catch once, with the same values and share choice.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a simple catch waits and is logged once" (journeys-mobile) · unit: spec/javascript/controllers/offline_catch_form_controller.test.js "stores only the allowed fields"
2. If the form has a photo, notes or conditions, or a time that is in the future or more than 7 days old, a save without signal keeps nothing on the phone. Everything stays filled in, and the page says "Not saved yet. Keep this page open and tap Save again when you have signal." Tapping Save again with signal logs the catch once, with its photo and notes.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a photo or notes keeps the form open and says it isn't saved" · unit: spec/javascript/controllers/offline_catch_form_controller.test.js "does not queue" (one case each: photo, notes, conditions, future, too old)
3. If the server saved the catch but the reply was lost, the angler ends up with one catch, whether the phone sends it again or they tap Save again on the same form.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a lost reply still logs one catch" · integration: spec/requests/catch_client_uuid_spec.rb "form HTML repeat" (from S2F-200)
4. Two separate catches are never mistaken for one. After a save, logging an identical second fish, including by going back to the form with the browser's Back button, logs two catches.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: the next fish is a new catch, also after Back" · unit: spec/javascript/controllers/offline_catch_form_controller.test.js "a new uuid on connect, on pageshow and after a save"
5. On a signal too weak to answer within 20 seconds, Save stops waiting and does what criterion 1 or 2 says, and the button works again.
   Verify: unit: spec/javascript/controllers/offline_catch_form_controller.test.js "stops after 20 seconds, then queues or keeps the form"
6. With the flag off, or when editing an existing catch, the form is what it is today. A catch from the form that is already waiting is still sent.
   Verify: integration: spec/requests/offline_catch_queue_spec.rb "flag off renders today's catch form", "the edit form never queues" · unit: spec/javascript/offline_queue/sender.test.js "sends a waiting form catch without the form controller"

## Design decisions
- **With signal nothing changes:** the form still submits through Turbo. The controller only adds a hidden top-level `client_uuid`, so the UUID is on the first attempt.
- **Failure** is `turbo:fetch-request-error` on this form, or the 20-second timer, which stops the submission itself. An aborted request may not raise that event, so call the same handler directly. A server answer of any kind, including 422 and 500, is not a lost signal and behaves as today.
- **A waiting form catch** is sent by S2F-201's sender as JSON to `POST /catches` with `late=1`, using only `fish_id`, `spot_id`, `bait_used`, `length`, `weight`, `caught_at` and `public`. Mark it `attempted`, since the first request may have landed.
- **The time is the form's "When?" field as shown**, sent as written, not the moment of the Save tap. The angler can see and change it, and today's form saves the same value.
- **The UUID is replaced** when the controller connects (a Turbo cached page reconnects), on `pageshow` from the back-forward cache, and after a successful save or a queued catch. It stays the same after a failure that wasn't queued, so tapping Save again can't log two.
- If that second Save finds the catch already saved, S2F-200's notice applies: "This catch was already saved. Open it to make changes." Later edits on the form are not applied silently.
- `from` and `prefill` are not stored, so a catch sent late has no `spot_patterns` or smart-form marker in `logged_via`. This is accepted: storing them would add fields beyond the agreed list, and S2F-204 counts late catches from `sent_late`.
- Next to Save, with the flag on, show: "No signal? A catch without a photo, notes or conditions is saved on this phone and sent later. You need signal to open this page."
- Messages use an inline `role="status"` area on the form, not a snackbar.
- Judge: losing the `logged_via` marker on a late form catch is accepted. It slightly lowers the What works here and Smart catch form counts, and storing `from` and `prefill` isn't worth more data on the phone.

## Out of scope
- Keeping photos, notes or conditions on the phone.
- The edit form, the spot form, "Mark Spot" and posts.
- Warning before leaving a form that isn't saved.
- Any edit to `docs/feature_flags.yml`.

## Notes for the developer
- Files: `app/views/catches/_form.html.erb`, a new `offline_catch_form_controller.js` and `controllers/index.js`, `app/javascript/offline_queue/`, `docs/app_map.yml`.
- The form already runs `file-preview` (which disables Save while sending) and `catch-prefill`; Save must be usable again after every failure. The species field is a combobox, so clear it through its controller.
- The hidden `catch[public]=0` precedes the checkbox: read the checkbox's state, not the first value.
- In the iOS app the form is a modal. Plain web behaviour is enough; change nothing under `ios/`.
- PR 440 changes how `CatchesController#create` answers and touches `controllers/index.js`; its journeys and those in PRs 437, 407 and 334 share `e2e/journeys.spec.ts`.
- Release this before the flag goes past admins, or the form change would reach members without its own soak.
- Invariants: `catch_params` and the own-spot rule unchanged, spot privacy, prosopite.

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: revise (round 1). Fixes:
  1. Criterion 5's 20-second limit must not apply when a photo is attached. A photo on a slow signal can take longer than that and saves today; with the limit every try would be cut off and it could never be saved. Reword criterion 5 and the "Failure" design line, and add a unit example that a form with a photo is never stopped by the timer.
  2. Say that the "When?" field is read as UTC when checking for "in the future" and "more than 7 days old". The app runs in UTC: the form opens with the current UTC time and the server reads the field back as UTC. Read as phone time, the untouched default is hours in the future for every US angler, so criterion 2 would refuse to keep the simple catch in criterion 1. Allow about 5 minutes for a phone clock that runs slow (the server already turns a future time into now). Add unit examples that run in a US time zone, for the untouched default and for a time over 7 days old; Playwright on a UTC machine won't catch this.
