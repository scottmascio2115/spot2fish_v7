---
id: S2F-201
title: Bite mode keeps your taps when the signal drops and sends them later
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-036             # the work/ideas.md entry this came from
branch: card/S2F-201-bite-mode-offline-queue
depends_on: [S2F-200]
touches_schema: false
ios: false
flag: offline_catch_queue
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-167, S2F-164, S2F-072, S2F-202, S2F-203]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 2, qa: 0, tests: 0, conflicts: 2, refine: 0 }
risk: auto_merge/medium
pr: 446
---

## Why
In bite mode today, a tap with no signal logs nothing and says nothing (I-036). With this card each tap is kept on the phone first, then sent, so a dropped signal costs the angler nothing. This is the most valuable part of the idea.

The judge's "bite-mode queue" is split in two because it needs more than six criteria. This card is the queue itself. S2F-202 covers refusals, expired sessions and sign-out. The flag stays off until both are released.

## Acceptance criteria
1. On a phone, an angler opens bite mode with signal, loses it, and taps three species plus one of them again more than 3 seconds later. The page says "Saved on this phone. 4 waiting for signal." When the signal returns, the waiting line clears without a tap. The logbook then holds exactly four private catches, each with the time it was tapped.
   Verify: e2e: e2e/journeys.spec.ts "bite mode offline: taps wait on the phone and each fish is logged once" (journeys-mobile) · unit: spec/javascript/offline_queue/queue.test.js "sends oldest first and keeps the tap time"
2. A fish is logged once when the server saves it but the reply is lost, when the page is closed and reopened before it is sent, and when two tabs send at the same time. A waiting catch leaves the phone only when the answer is JSON that names its UUID as `saved` or `already_saved`. A redirect, a sign-in page, an error or a timeout leaves it waiting.
   Verify: e2e: e2e/journeys.spec.ts "bite mode offline: a lost reply and two tabs still log one fish" · unit: spec/javascript/offline_queue/sender.test.js "removes an item only for a confirmed uuid" (one case per other answer)
3. An accidental double tap (same species within 3 seconds) logs one fish, with or without signal. Two different species tapped quickly log two.
   Verify: e2e: e2e/journeys.spec.ts "bite mode offline: a double tap is one fish" · unit: spec/javascript/controllers/offline_bite_controller.test.js "ignores the same species within three seconds"
4. "Undo last" takes back the newest fish from this session, whether it is waiting or saved. If the fish was waiting and may already have reached the server, it does not appear in the logbook after the signal returns. If the newest fish is saved and there is no signal, nothing is removed and the page says "Can't undo a saved catch without signal. You can delete it from your logbook later."
   Verify: e2e: e2e/journeys.spec.ts "bite mode offline: undo takes back a waiting fish, then a saved one" · unit: spec/javascript/offline_queue/queue.test.js "an attempted item is removed on the server too"
5. On a phone, the species buttons stay in the same place from page load through the first tap, a waiting tap and the send. Before any tap, the page says "Keep this page open. If the signal drops, your taps are saved on this phone. You need signal to open it."
   Verify: e2e: e2e/journeys.spec.ts "bite mode offline: the species buttons never move" (compares the first button's top edge at 360 and 412 px)
6. With the flag off, bite mode works as it does today and keeps nothing on the phone. Catches already waiting are still sent from the next page the same angler opens while signed in.
   Verify: integration: spec/requests/offline_catch_queue_spec.rb "flag off renders today's bite page", "signed-in pages carry the angler id whatever the flag" · unit: spec/javascript/offline_queue/sender.test.js "sends waiting items on a page without the bite controller"

## Design decisions
- **Keep first, then send.** With the flag on, `offline_bite_controller.js` intercepts the species buttons and the "Other species" form. For each tap it makes the UUID, stores the item, and only then sends it with `fetch` as JSON (S2F-200). So the UUID is on the first attempt and there is one code path. Without JavaScript the forms work as today.
- **When to say it is waiting:** as soon as an attempt fails, or after 2 seconds without an answer. Give up on an attempt after 15 seconds. Do not block other taps while one is sending.
- **Storage:** one `localStorage` entry per fish, key `s2f:catch-queue:<user id>:<uuid>`. Never store one shared list: two tabs would overwrite each other. An item holds species id and name, spot id, bait, size (S2F-203), caught time, UUID and share choice (S2F-203). It also holds three bookkeeping values: `attempted`, `undone` and the last error code. A unit test pins this exact list. Never store spot names, coordinates, notes or `since`.
- If the phone refuses to store (full or private browsing), still send. If that fails too, say "Not saved. Try again when you have signal."
- **Sender:** `app/javascript/offline_queue/` (`queue.js`, `sender.js`), started from `application.js` on every signed-in page, whatever the flag. That is how the flag can go off without stranding catches. It sends one item at a time, oldest first, on page load, on `online`, when the page becomes visible, after a new tap, and every 30 seconds while the page is visible and something is waiting. Use `navigator.locks` where it exists; the unique index covers the rest.
- **Requests:** `redirect: 'manual'`, the page's CSRF token, `angler_id`, and `late=1` on every attempt after an item's first, or on its first if the tap was made with no signal. Add the page's `since` only for items from this page's spot, and use `tally_html` only for those.
- **Refusals (4xx with an `error`)** record the code, and the sender moves on to the next item. The item stays on the phone and counts as waiting until S2F-202 shows the reason. A network error, 429 or 5xx ends the pass until the next trigger.
- **Whose queue:** `<meta name="angler-id">` in `layouts/application.html.erb` and `application.html+app.erb`, only when signed in. Do not put it in `_meta` or `_turbo_meta`: public, shared-cacheable pages render those. With no meta tag, send nothing.
- **Undo:** an item never attempted is deleted from the phone. An attempted one is marked `undone`, leaves the count, and is sent as an undo by UUID, then removed on `removed`. With nothing waiting, the existing server undo runs.
- **Layout:** with the flag on, `Undo last` is always shown (disabled before the first catch), and the "Logged ..." line and a two-line waiting area have reserved height. Do this in CSS for the bite page. This also fixes I-076 where the flag is on.
- **Flag entry:** add only this to `docs/feature_flags.yml`, directly after `bite_mode` (PR 440 appends at the end, PR 334 removes a later entry). Change no other line. Later cards cannot edit it, so it already covers their files:

  ```yaml
    offline_catch_queue:
      added: "<date of this PR>"
      summary: Catches tapped or saved without signal wait on the phone and are sent later, once each (S2F-200 to S2F-204). Off stops new waiting catches; ones already waiting are still sent.
      class: ui
      code:
        - app/javascript/offline_queue/**
        - app/javascript/controllers/offline_*_controller.js
        - app/javascript/application.js
        - app/services/client_catch.rb
        - app/controllers/bite_mode_controller.rb
        - app/controllers/catches_controller.rb
        - app/views/bite_mode/**
        - app/views/catches/**
        - app/views/layouts/application.html*.erb
        - app/views/menu/show.html.erb
        - app/views/devise/registrations/edit.html.erb
        - app/assets/stylesheets/components/_bite_mode.scss
        - app/services/admin_metrics.rb
        - app/views/admin/dashboard/**
      metric: /admin Catches sent late panel (S2F-204). Stay off until S2F-202 is released, and at admins until S2F-203 and S2F-204 are.
  ```
- Judge: five cards, not four, is right: the queue needs more than six criteria. The flag stays off until S2F-202 is released.
- Judge: the sender may run on every signed-in page whatever the flag, because turning the flag off must not strand a fish. With nothing waiting for this angler it sends no request and starts no timer, and unreadable `localStorage` never raises an error. Add a unit example for each to `sender.test.js`.
- Judge: the extra stored values (species name, share choice, `attempted`, `undone`, last error code) are accepted. None says where the angler was beyond the spot id already agreed. The pinned list is final: anything more comes back to the judge.
- Judge: `script/bundle_budget.mjs` is not a `gate_integrity` path. It is in neither the hard-stop table in `docs/agent_workflow.md` nor the paths in `script/agent_loop/risk_score.rb` (same ruling as S2F-155). First reuse existing classes and trim. Raise only `application.css`, only by what is still needed and by 200 B at most, with the reason on its line and in the commit. If more is needed, stop and return the card to the judge. Do not edit `e2e/gates/bundle_budget.spec.ts`.
- Judge: the flag entry qualifies for the new-entry exemption (checked with `NewFlagEntries` against today's file). It stops qualifying if any other line of that file changes, or if the flag's environment variable name (the `FEATURE_` form) appears anywhere in the diff outside `spec/` and `e2e/`, this card's log included.
- Judge: changing an assertion in place to match the new page is not deleting a test. Removing an example, skipping it or weakening it beyond the lines named here is. Flags are on in request specs too, so `spec/requests/bite_mode_spec.rb` (the page example that expects no "Undo last") also changes: expect it disabled there, and assert its absence in the "flag off renders today's bite page" example.
- Judge: keep every other bite-mode assertion unedited. Reserve the "Logged ..." space with a wrapper and render `.m3-bite-mode__last-action` only when it has text, so the examples and the "fast taps" journey that expect it absent still pass. Put the waiting area outside `#bite_tally`, which must keep its single `role="status"`. This replaces the Notes line that changes the "Logged" assertions to "empty".
- Judge: do not start a line in a test file with the word `pending` (a variable name, for example). `bin/risk-score` reads it as a switched-off test, which is a hard stop.

## Out of scope
- Opening a page with no signal, service workers, and anything under `ios/`.
- The reasons shown for refused catches, the logbook list, sign-out handling (S2F-202); the catch form (S2F-203).
- Undoing a saved catch while offline.

## Notes for the developer
- Files: those in the flag entry, plus `app/javascript/controllers/index.js` (regenerate it), `docs/app_map.yml`, `e2e/journeys.spec.ts`.
- Use `context.setOffline(true)` in Playwright. For a lost reply, let the request through and drop the response in a route handler. Check `e2e/guard.ts` for how expected network errors are allowed.
- Two existing journeys assert that Undo and the "Logged" line are absent before the first tap ("bite mode: log three fish in three taps...", "bite mode: fast taps..."). Flags are on in tests, so change those lines to "disabled" and "empty". Remove no test.
- `application.css` is at its limit (21.1 of 21.1 kB gzipped, `yarn budget`). PR 440 frees room and lowers the limit to 21.0 kB. If this card still goes over, raise the number in `script/bundle_budget.mjs` with the reason. `application.js` has about 4 kB left.
- Overlaps: PR 440 (`catches_controller.rb`, `controllers/index.js`, flag file, journeys, budget) and PR 334 (flag file, journeys). PRs 437, 407, 425 and 430 share only `docs/app_map.yml` or `e2e/` files.
- Show stored text with `textContent` only. Invariants: spot privacy (nothing about the place on the phone beyond the spot id), bite-mode catches private, prosopite.

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: approve (with the Judge: lines above; the developer follows them)
- 2026-12-23 orchestrator, from S2F-200 review and QA: treat any 5xx as not confirmed and never retry it for ever (a null byte in bait/notes gives a 500); always send ISO 8601 times (without late=1 "junk" parses as 1 June); always send `Accept: application/json` (a JSON Content-Type alone gets an HTML redirect that ignores the uuid); answers name the uuid in lower case.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/446
Round 5, 2026-12-23, answer to `## Review` round 4. Tests only, no app code changed.
- Head dc880898: a plain merge of the test commit 344bffcb and origin/main 623ff3f7, pushed together.
- **Finding 1 ("+N more" counts fish, not species): fixed.** New example in `spec/services/bite_mode_session_spec.rb`, "counts every fish of a species it leaves out that was caught more than once": 3 Lingcod, 2 Greater Amberjack, 2 Smallmouth Bass with one shown is "7 fish: 3 Lingcod, +4 more".
- Not red first in the usual sense: the code was already right, so it passed at once. Seen to fail with `total_and_first` changed to `tally.size - shown`: `expected: "7 fish: 3 Lingcod, +4 more" got: "7 fish: 3 Lingcod, +2 more"`, the only failure of 28. The code was then restored. Green under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
- `bin/catch-up-check --old-base 85343cba --old-head 344bffcb --new-main 623ff3f7 --new-head dc880898`: `Catch-up: clean`. It covers the merge only; the new example comes before it.
- Quick checks on dc880898: `bin/verify --fast` (3139 examples, 236 Vitest), `bin/lint`, `bin/tests-accompany-code`: green. `bin/e2e` not run here; no e2e or app file of this card changed.
- `CI gate`: **red on dc880898**, for one check: XCUITest (iOS UI run 51388102217). Every other check that applies passed, Playwright (job 158775209574, trips journey included) and RSpec too. No macOS runner picked XCUITest up, on the first attempt (job 158775206194) or on the repository's automatic second one (job 158786496796): "The job was not acquired by Runner of type hosted even after multiple attempts". 0 steps ran, so this card did not cause it, but XCUITest has still not run on the round 3, 4 or 5 code (last pass: cc4998c2). Not re-run by me. `docs/ci.md` ("No macOS runner") says what is next: re-run the iOS UI run by hand, then the gate.
- The optional items of `## Review` are left alone.

Round 4 (its CI result is replaced by the one above):
- Head 0af16564 (round 4, 2026-12-23). origin/main is still 85343cba, already merged in.
- Quick checks on 0af16564: `bin/verify --fast` (3137 examples; 236 Vitest), `bin/lint`: green. `bin/changed-lines-coverage`: Ruby 11 of 11 lines on this head, JS 249 of 249 on 4ac0b8ca (no JS change since). `bin/tests-accompany-code` and `yarn budget` passed before the last refactor commit (Ruby and specs only). `short_summary` and offline queue specs also green under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. `bin/risk-score`: `auto_merge`, tier medium, 35 points, no gaps.
- `bin/e2e e2e/journeys.spec.ts -g "bite mode|bite-mode" --repeat-each=2`: 64 of 64, desktop and mobile, with the installed Chromium 1243 in place of 1259.
- `CI gate`: **red on 0af16564**, for two checks. Everything else that ran is green, RSpec, Vitest and every bite mode journey in CI included.
  1. **Playwright e2e**: 266 passed, 1 failed: `journeys.spec.ts:691` "trips: create with spots..." [journeys-mobile], `expected flash Trip was successfully created. is not on the page` (job 158742498776). This card touches no trip code. The same journey run here: 24 of 24 (12 repeats, both viewports). I-081 is an open idea about the same journey, but it stalls one step earlier (after "Add Spot"). A submit click lost while the spot menu closes, I-081's unproven theory, would fit this too. I could not see the trace (the artifact host is blocked here), so the cause is not proven. **Add this run to I-081.**
  2. **XCUITest**: a runner was found this time, but xcodebuild stopped before any test: `Unable to find a device matching the provided destination specifier` (job 158742497336, 0 tests run). So XCUITest has still not run on the round 3 or round 4 code.
  Neither was re-run and nothing was pushed to get a new run.

Round 4, answers to `## Visual` round 2 and optional item 1 of `## Review`:
1. **Counts cut off: fixed, flag on only.** The counts, "Undo last" and "Logged ..." are now one box of four lines, the same height as before, with the text running beside and below the button. "2 Lingcod, 1 Greater Amberjack, 1 Smallmouth Bass this session" shows whole at 360, 393 and 412 px.
   - Longer counts (over 64 characters) become "9 fish: 2 Lingcod, 1 Greater Amberjack, +6 more". N is fish, not species, so the numbers add up to the total. Screen readers get the full list in the same live region, and the short one is hidden from them.
   - The server shortens by characters, not by the real width, so 412 px and desktop also show "+N more" where a longer list would fit.
   - How 64 was chosen: 40,000 random tallies of the real species list at 360 px, none too tall at 64 or 65; a few were at 66 and more. When "Logged ..." needs two lines ("First catch at a spot from your list!") the counts get 34 characters, measured the same way.
   - If text is still too tall (a phone set to larger text, not tried), the box scrolls and the "Logged ..." line goes out of view first, not the counts.
   - "Undo last" now comes before the counts in the page's order with the flag on, because it floats.
2. **Buttons:** all three 100% tappable at the six sizes in "nothing covers a species button", and in "the counts are never cut off" at 360x640, 390x664, 393x727 and 412x839 with three and seven species. "The species buttons never move" passes.
3. **Flag off:** the tally rendered with main's view and with this one is the same markup, before a catch and with eight species. No new screenshots were compared with the flag off.
4. **Waiting line up to 2 seconds late: fixed.** Each tap keeps its own redraw; all are cleared when the page is left.
5. Screenshots looked at: web and the iOS variant (its user agent in Chromium), light and dark, mainly at 360 px, before a tap, three species, eight species and one waiting; a sample at 393, 412 and 1280 px. Nothing cut, no overlap.

Red first, round 4 (commit 79792997, before the code):
- `bin/e2e e2e/journeys.spec.ts -g "nothing covers|counts are never"`: 3 failed. "nothing covers" [mobile], now also checking `.m3-bite-mode__summary`; "the counts are never cut off..." [mobile]: `Error: text cut off at 360, three species` (also 390, 393 and 412); [desktop and mobile]: `Expected: "8 fish: 2 Lingcod, ..., +4 more" Received: "2 Lingcod, 1 Greater Amberjack, ..."`. That journey's third species and the short text were changed when the limit became 64.
- `bin/rspec spec/services/bite_mode_session_spec.rb spec/requests/offline_catch_queue_spec.rb`: 6 failures: `undefined method 'short_summary'` (4) and the two "when there are more than fit" examples. The "Want to try" one also had a mistake of its own (a double tap), fixed with the code. "flag off lists them all, once" and "shows counts that fit as they are, once" were green before; they guard.
- Vitest "says the first tap is waiting after two seconds, however soon another follows": `expected [ '', ...(2) ] to deeply equal [ ...(3) ]`, the first being "1 waiting for signal."

Round 4 files: `app/services/bite_mode_session.rb`, `app/views/bite_mode/_tally.html.erb`, `_bite_mode.scss`, `offline_bite_controller.js`, `docs/app_map.yml`, `e2e/support/backdoor/bite_history.rb` (can plant named species) and the specs. `bite_mode_session.rb` is not in the flag entry's list; it does not read the flag.
Still open: optional item 2 of `## Review`, I-157 and QA finding 2.

Round 3, answers to `## Visual`, `## QA` finding 1 and `## Privacy` LOW 3:
1. **Mark Spot covering a species button: fixed, flag on only.** The bite page has no Mark Spot button (web and iOS), and reserves less room above the species buttons. The first one is now at 322 px in every state (it was 442). Share of buttons 1/2/3 that can be tapped, page at the top, spot name on one line:

| Phone viewport | Main, before a catch | Main, after one | Flag on, every state |
| --- | --- | --- | --- |
| 360x640 | 100/100/93 | 100/83/17 | 100/100/100 |
| 360x740 | 100/100/100 | 91/100/93 | 100/100/100 |
| 360x780 | 100/100/100 | 84/100/100 | 100/100/100 |
| 390x664 | 100/100/100 | 98/100/61 | 100/100/100 |
| 393x727 | 100/100/100 | 89/100/99 | 100/100/100 |
| 412x839 | 100/100/100 | 83/97/100 | 100/100/100 |

   "Every state" is before a tap, after one, one waiting, and undo refused offline. Main's button 1 figures after a catch varied from run to run (89, then 100, at 393x727), so do not read much into them. With a spot name on two lines, the flag-on page is 100/100/100 except at 360x640: 100/100/75, the same as main before a catch (main after one: 100/58/0). There the bottom bar covers the third button, not Mark Spot. Journey "a two-line spot name still leaves the buttons on a small phone" checks 360x640 and 390x664.
   What it cost: with the flag on, the waiting line and "Logged ..." are 13 px instead of 14, the counts 14 instead of 16, and the spot's name 22 instead of 28. The counts had two lines beside "Undo last"; round 4 replaced that.
   Flag off: button positions equal to main in all 24 measurements, and the 12 "before a catch" screenshots differ from main only in the test run's species names.
2. **Waiting count after a quick reload: fixed.** The page now redraws the count 2 seconds after it opens, as it does after a tap.
3. **LOW 3: fixed as proposed.** The sender tells the page only when it is still signed in as the angler whose fish it was.
Left alone: I-157 and QA finding 2 (Back shows an old tally).

Red first, round 3 (before the code):
- `bin/e2e e2e/journeys.spec.ts -g "nothing covers"`: `Error: button 3 at 360x640, before any tap ... Expected: 1 Received: 0`, and `Received: 0.5725` at 360x740, `0.86` at 360x780, `0` at 390x664, `0.5075` at 393x727. The text check in it was added midway, and failed against my first layout: `text cut off at 360x640, before any tap`.
- `bin/e2e e2e/journeys.spec.ts -g "quick reload"`: `Expected: "Saved on this phone. 3 waiting for signal." Received: "Saved on this phone. 2 waiting for signal."`
- Vitest: "after a quick reload it counts every waiting fish...": `expected 'Saved on this phone. 1 waiting...' to be '...2 waiting...'`; "a page left within two seconds is not drawn again": `expected "countsAsWaiting" to not be called at all, but actually been called 1 times`; "a page of another angler is not told...": `expected "vi.fn()" to not be called at all, but actually been called 1 times`
- `bin/rspec` offline_catch_queue_spec "has no Mark Spot button over the species buttons...": `to be_empty ... got false`; application_helper_spec "leaves it out on a page that asks for that": `expected false got true`
- "a two-line spot name..." was written after the code; run against the old layout it fails: `button 1 at 360x640 ... Received: 0.8025`.
- Green before the code: "flag off keeps the Mark Spot button", "shows the button to a signed-in angler" (both guard today's behaviour).

Round 3 files: `app/helpers/application_helper.rb`, `app/views/bite_mode/{show,_tally}.html.erb`, `_bite_mode.scss`, `offline_bite_controller.js`, `sender.js`, `script/bundle_budget.mjs`, `docs/app_map.yml`, and the specs. The helper reads `content_for :no_mark_spot_fab`, set by the bite page, so the flag itself is still only read in files its entry lists.

Round 2, answers to `## Review`:
1. **Finding 1 (Undo and the tally when another tab sent the fish): fixed.** The bite page reads the browser's `storage` event, which carries the fish as it was last kept. A fish of this session that was sent and left with no error is counted as saved, in tap order, so Undo takes the right one and is enabled. The tally is read again from the bite page's own GET 250 ms later; nothing is POSTed. A tally read before a newer answer never replaces it, and with no signal it is read again every 30 seconds. A fish undone, deleted unsent or removed after a refusal is not counted. To tell those apart the sender clears the fish's last error just before removing a confirmed one; the stored fields are unchanged.
2. **Optional, Undo after a reload: fixed.** The tally's `data-saved` is now the time of the catch the server's undo would remove (empty for none), so an older refused fish no longer goes first.
3. **Optional, double tap while asleep: fixed.** A tap is ignored only when both clocks say under 3 seconds and neither went backwards. The sleep itself is simulated in the unit test, not tried on a phone.
4. **Optional, Undo disabled after today's undo: fixed.** Any swap of the tally redraws the Undo button.
None was left out. For S2F-202: code that takes an unsent fish off the phone (Remove, sign-out) must leave its `error` or `undone` set, or an open bite page counts it as saved. This is in the app map.

Red first, round 2 (commit "failing specs for the review findings", before the code):
- `bin/e2e e2e/journeys.spec.ts -g "another tab sent"`: 2 failed, `Expected substring "1 Bitefish ... A this session"`, received `No fish yet this session`
- `npx vitest run spec/javascript/offline_queue spec/javascript/controllers/offline_bite_controller.test.js`: 13 failed. Among them "sent the newest fish: Undo takes that one back" (the wrong UUID was removed), "sent the first fish" (`expected '0 this session...' to contain '1 this session'`), "two taps are a double tap only when both clocks say so" (`expected 1 to be 2`), "after a reload, a refused fish does not go before a newer saved one" (`expected [] to deeply equal [ StringContaining{…} ]`), "a fish confirmed after an error leaves the phone without the error".
- `bin/rspec spec/requests/offline_catch_queue_spec.rb`: 3 failures, `expected: "2026-06-01T05:59:30.250Z" got: "true"`
- Green before the code, so not seen red: "sent an older fish", "undid a waiting fish: it is not counted as saved, nor sent again" (both guard the new code). "stays there for a waiting fish when today's undo swaps the tally" first passed too; corrected in a later commit and seen to fail against the round 1 code (`expected true to be false`). "a read that fails after the page is gone" was added after the code.

Red first, round 1 (commit f5c8cffd, before any app code):
- `bin/e2e e2e/journeys.spec.ts -g "bite mode offline"`: 10 failed (5 journeys, 2 viewports), each `Error: expect(locator).toHaveText(expected) failed ... Expected: "Keep this page open. If the signal drops, ..." ... element(s) not found`
- `bin/rspec spec/requests/offline_catch_queue_spec.rb spec/requests/bite_mode_spec.rb`: 8 failures. The bite page example: `expected {"class" => "m3-bite-mode"} to include {"data-controller" => "offline-bite", ...}`. Undo: `expected {} to include "disabled"`. Angler id: `expected: ["58"] got: []`. The reserved line and the iOS page failed on the missing markup. One of the 8 (the late tap and its undo) failed on a mistake in the spec, a cached association, fixed before that commit; it and the two "flag off" examples describe behaviour that already held, so they were green before the code.
- `npx vitest run spec/javascript/offline_queue spec/javascript/controllers/offline_bite_controller.test.js`: `Failed to resolve import "../../../app/javascript/offline_queue/queue.js" ... Does the file exist?` (the modules are the missing behaviour)
- `npx vitest run spec/javascript/application.test.js`: "sends what waits on the phone from any signed-in page": `AssertionError: expected 1 to be +0`
- Added after the code, so never red: "carries on when the flag goes off under an open page", "a page that fails to redraw is not mistaken for a tab that never let go".

Files: `app/javascript/offline_queue/{queue,sender}.js`, `app/javascript/controllers/offline_bite_controller.js`, `controllers/index.js` (generated), `application.js`, `app/views/bite_mode/{show,_tally}.html.erb`, both `application` layouts, `_bite_mode.scss`, `script/bundle_budget.mjs`, `docs/feature_flags.yml` (new entry only), `docs/app_map.yml`, and the specs.

For the reviewer:
1. **Unclear answers (orchestrator note on 5xx).** A 5xx, redirect or sign-in page ends the pass the first time a fish meets it; after that the sender moves on, so one bad fish cannot block the rest. After 3 such answers, or one refusal, the timer and taps leave that fish alone until a page load, the signal returning or a look at the page. No signal, a timeout and 429 keep retrying every 30 seconds.
2. **The waiting area is two lines** (round 3; it was three). The criterion 5 text just fits at 360 px in 13 px type. It sits inside `.header`, so the existing assertion on the page's order stays unedited. For the counts see round 4.
3. **Undo of a fish saved on this page goes by its UUID**, not through the session undo, so a lost reply followed by a second press never removes a second fish. After a reload the page no longer knows the UUID and today's undo runs; there, a lost reply can still cost a second fish, as it can now.
4. After an undo, the button is disabled for half a second, so a double tap takes back one fish.
5. With `navigator.onLine` false nothing is sent, so those fish stay unattempted and Undo simply deletes them.
6. **Known limits.** A bite page the browser had frozen in its back-forward cache gets no `storage` events, so a fish sent meanwhile is missed there until a tap or a reload. Not tried in the iOS app, where it matters that separate web views pass `storage` events to each other. After a reload, a fish tapped before a saved one but sent after it is the first Undo takes back, as the server's own undo does. If a request given up after 15 seconds is still on its way and lands after the undo, the fish would be logged; the server keeps no record of undone UUIDs.
7. **Budgets.** `application.css` +40 B in total (21,139 B now, budget 21,140: 1 byte left) after merging two pairs of duplicate rules. PR 440 lowers the same line, so expect a conflict there. `application.js` is 163,902 B of 165,000 B: round 2 added 358 B, so **1.1 kB is left for S2F-202 and S2F-203, not the 1.5 kB planned**. I trimmed what I could in this card's own code (a shared parser, a shorter UUID maker).
8. Two existing assertions changed in place (Undo is disabled instead of absent), as the Judge lines allow. No example was removed. In round 2, this card's own `data-saved` assertions changed from true/false to the time.

## Review
Verdict: approve

Catch-up check, 2026-12-24, head 2638d7b5. Findings: none. The round 6 verdict is kept.
Diff identity: same
- old: 43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb..3dadace3f9980649951a4741ad19d545166800d4
- new: 1ff45dca9b6d050452b9a5566343c58056ef0077..2638d7b5c0242499dd504c1b4d336715c25b1ec0
- `bin/catch-up-check`: `Catch-up: clean`, exit 0. A separate `diff` of the two diffs without `index` lines is empty (26 files, `docs/app_map.yml` included).
- The merge commit's tree is exactly git's automatic merge of 3dadace3 and 1ff45dca (c5f44385). Main brought only #456, nine record files under `work/`; none is in the card's diff, and outside `work/` the old and new heads are the same.
- **`CI gate` had not finished on 2638d7b5** at 07:33 UTC: Playwright and RSpec (non-system) were running, XCUITest was queued, nothing had failed. It must be green on 2638d7b5 before the merge. On 3dadace3 the gate ended red; the only check there that did not pass was Storage production mode (cancelled, job 159236374199), which is green on 2638d7b5.

Review-only principles (carried over from round 6, the diff being the same): 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 ok, 12 ok

Earlier rounds, as written then:

Round 6, 2026-12-24, head 3dadace3. Findings: none.
- old: d770072bc00bd579a06f0a4b8ab42c1a7b24cfb9..058b6252a3e89da176b3fddc0bbe30cfbbb2300d
- new: 43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb..3dadace3f9980649951a4741ad19d545166800d4
- **The card's own change is the same.** `bin/catch-up-check` says "not clean" because main also edited `docs/feature_flags.yml` and `e2e/journeys.spec.ts`. The added and removed lines are identical in all 26 files, and identical to round 5 (623ff3f7..dc880898). Only hunk line numbers moved, plus one unchanged context line in `docs/app_map.yml` (S2F-210 reworded the text beside it).
- **Nothing was resolved by hand.** The merge commit's tree is exactly what git's automatic merge of 058b6252 and 43a3cb5b gives (ea57e22a).
- **delete_confirm and Undo:** no conflict. The question is only on the Delete links of the catch and spot edit pages and the trip page. "Undo last" is a separate form without it, and the undo journeys pass with no dialog.
- **delete_confirm and the sender:** no conflict. Tried in a temporary journey (since removed), desktop and mobile: a waiting fish was being sent while "Delete this catch?" stayed open for 17 seconds, past the sender's 15-second limit. The fish was sent twice (`saved`, then `already_saved`), logged once and left the phone; the deleted catch stayed deleted.
- **Mark Spot:** main does not touch the helper or the bite page. The spot and catch edit pages hide the button already; the trip page still shows it, as on main.
- **Blocks, trophies and the admin panel (S2F-211, S2F-164):** no file or code path shared with the bite page or the queue.
- **Flag file:** both entries are there, `offline_catch_queue` right after `bite_mode`, `delete_confirm` last. `bin/risk-score`: `auto_merge`, medium, 35 points.
- **Run on 3dadace3:** 40 of 40 journeys (bite mode, the three "asks first", the reported trophy spot; both viewports), 396 request, service and helper examples, 121 Vitest, `bin/app-map --check`, `tsc`, RuboCop on the changed Ruby files, `yarn budget`: all green.
- **`CI gate` had not finished** at 06:20 UTC: RSpec (non-system), Playwright and Storage production mode were running and XCUITest was still queued. Nothing had failed. This verdict does not replace the gate; it must be green on 3dadace3 before the merge.

Optional, for S2F-202: deleting a spot that still has a fish waiting leaves that fish on the phone with the error `spot_gone` (seen in the same temporary journey). That is this card's design, and S2F-202 shows the reason. Its text should cover a spot the angler deleted, since the delete question does not mention waiting fish.

Review-only principles (the card's lines being the same, carried over from round 5): 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 ok, 12 ok

Earlier rounds, as written then:

Catch-up check, 2026-12-23. Findings: none. The round 5 verdict is kept.
Diff identity: same
- old: 623ff3f74d34057b0ce7d7a941b5fc720ae9bee5..dc880898d05ff04a5ab57e964ff97a80834d412a
- new: 1f29414801daff4918e65105bd12b9573c4181cd..c5df657c1bbbd50e808188e0a2b678c86ad6f96e
- `bin/catch-up-check`: `Catch-up: clean`, exit 0. A separate `diff` of the two diffs without `index` lines is empty, `docs/app_map.yml` included. That is the only file both this card and the new main commits change, in different entries.
- **`CI gate` is red on c5df657c, so the PR must not merge until it is green.** The only check that did not pass is XCUITest, cancelled on its second attempt with 0 steps run (job 158880325046): "The job was not acquired by Runner of type hosted even after multiple attempts". Playwright, RSpec, Vitest and RuboCop are green there. XCUITest must run and pass, then the gate must be run again.

Round 5, 2026-12-23, range 623ff3f7..dc880898, as written then:
History: round 1 (11e4e1fb): changes, 1 finding (Undo and the tally when another tab sent the newest fish). Round 2 (296be49c): approve. Catch-up check (cc4998c2): approve. Round 3 (cac15140): approve. Round 4 (0af16564): changes, 1 finding (no test proved that "+N more" counts fish), fixed here.

- **Round 4 finding: fixed.** `spec/services/bite_mode_session_spec.rb:84-89` logs 3 Lingcod, 2 Greater Amberjack and 2 Smallmouth Bass and expects "7 fish: 3 Lingcod, +4 more". With `BiteModeSession#total_and_first` changed to print `tally.size - shown`, it is the only failure of the 97 examples in the three bite mode spec files (`got: "7 fish: 3 Lingcod, +2 more"`). With the real code all 97 pass.
- **Nothing else in the card's diff changed.** `git diff 85343cba 0af16564` and `git diff 623ff3f7 dc880898`, compared without `index` lines, differ only by that example (7 added lines and the line count in its hunk header). `bin/catch-up-check` on the same four shas says "not clean" and names only that spec file, as expected: the example was committed (344bffcb) before the merge.
- **The merge from main** brings only S2F-171 (video embed addresses and the content security policy); it shares no file with this card.
- **CI on dc880898:** the only check that did not pass is XCUITest, cancelled twice (jobs 158775206194 and 158786496796): "The job was not acquired by Runner of type hosted even after multiple attempts". Playwright, RSpec and Vitest are green. The branch changes nothing in `ios/`, `bin/` or `.github/`, but XCUITest has not run on the round 3 to 5 code, which changes the bite page in the app too. It must run and pass, then the gate must be run again.

Optional (carried over, none blocking):
1. Send the trips journey's Save through `submitForm` (`e2e/support/journey.ts`), as its own change under I-081.
2. `readTally` does not ask again after a 429 or 5xx, and a fish another tab sends while the page is loading is missed until a tap or reload.

Before the flag goes past admins (from round 2, still open): a create that lands after its undo; Undo after the browser's Back cache restores the page; and whether the iOS app's web views pass `storage` events to each other.

Review-only principles (1 to 8 and 10 to 11 carried over from round 4, the diff being the same): 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 ok, 12 ok

## QA
Verdict: pass

Round 3, 2026-12-24, on 3dadace3 (main 43a3cb5b merged in). No commits added. All six criteria pass. One new finding, not blocking (finding 1). The card's code files are byte for byte those of dc880898 (`git diff` over them is empty).

| # | Criterion | Result | Evidence, all run on 3dadace3 |
|---|---|---|---|
| 1 | Offline taps wait, then send at their own time | pass | Journey "taps wait on the phone and each fish is logged once"; Vitest "sends oldest first and keeps the tap time" |
| 2 | Logged once; only a confirmed UUID leaves the phone | pass | Journeys "a lost reply and two tabs...", "bad answers, reloads and a second tab..."; Vitest "removes an item only for a confirmed uuid" (18 cases). See finding 1 for a fish the angler deletes in between |
| 3 | A double tap is one fish, two species are two | pass | Journey "a double tap is one fish"; Vitest "ignores the same species within three seconds" |
| 4 | Undo takes the newest, waiting or saved | pass | Journeys "undo takes back a waiting fish, then a saved one", "a fish another tab sent...", "undo while the fish is being sent..."; Vitest "an attempted item is removed on the server too" |
| 5 | Buttons never move, hint before any tap | pass | Journeys "the species buttons never move", "nothing covers a species button..."; first button at one height at 360 and 412 px in my own run too; screenshots |
| 6 | Flag off: today's page, waiting fish still sent | pass | Both named request specs; Vitest "sends waiting items on a page without the bite controller". App run with the flag off: today's page with Mark Spot, a tap keeps nothing on the phone, a planted waiting fish was sent once from the catch edit page |

**With `delete_confirm`** (temporary journeys, since removed; desktop and mobile):
- **Both on:** Undo last never asks a question. A saved bite fish deleted from the logbook (question first dismissed, then accepted), then Undo last on the open bite page: no other fish is removed, and the next Undo takes the right one.
- **Delete accepted with no signal:** nothing is deleted, and the waiting fish is still logged once when the signal returns.
- **Trip page, question dismissed:** the waiting fish was sent from that page.
- **Spot deleted while a fish waits for it:** the fish stays on the phone and is refused as `spot_gone` at the next page load. That is this card's design; S2F-202 shows the reason.
- **Queue off, question on:** main's own bite-mode and "asks first" journeys, unedited, and my flag-off check: 14 of 14. **Queue on, question off:** 32 of 32 bite-mode journeys.

Findings, not blocking:
1. **A deleted fish can come back.** The server saves a fish but the reply is lost, so it still waits on the phone. The angler deletes that catch in the logbook, then the phone sends it again and it is logged again. Seen on every try: 4 of 4 on one phone with every reply dropped, 2 of 2 when the delete is made on a second device. With normal signal on the same phone it does not happen, because opening the logbook settles the fish first (4 of 4). `delete_confirm` does not cause it: the server knows a UUID only while its catch exists. No test covers it. It needs an idea or a place in S2F-202 before the flag goes past admins.
2. Round 2's finding 1 (storage refused and the reply lost can log a fish twice) is still open; the code has not changed.

Checks:
- 38 of 38 journeys: 32 bite mode, 6 "asks first".
- 477 Ruby examples in 11 files, green at the normal clock and under utc-midnight, month-end, year-end and leap-day. 121 Vitest green.
- `bin/verify --fast`: exit 0 (3196 examples, 0 failures, 63 pending; 236 Vitest). It runs the mapped specs, so `bin/spec-for` was not run separately. `bin/risk-score`: `auto_merge`, medium, 35 points, changed lines 11 of 11. `bin/app-map --check` green.
- No test-file line starts with `pending`; the flag's variable name is not in the diff.
- **`CI gate` is red on 3dadace3; do not merge yet.** It stopped after 600 s with "iOS UI: MISSING" and CI and Storage (Azurite) unfinished. Since then RSpec, Playwright and Vitest passed. "Storage production mode (Azurite)" was cancelled during "Install ImageMagick with HEIC support", before its specs. XCUITest was running when last read (about 06:35 UTC). Storage must be re-run, XCUITest must pass, then the gate must be re-run.

Screenshots and logs: `/home/user/wt/S2F-201/tmp/qa/S2F-201-round3/`.
Not tested: a real iPhone, Safari, a phone going to sleep, XCUITest. Not repeated from round 2, the code being the same: the random runs, the breaks on purpose, the iOS variant's screenshots.

### Round 2, as written then
Round 2, 2026-12-23, on dc880898. No commits added. No fish was lost. A fish was logged twice in one case only: storage refused and the reply lost (finding 1, not blocking).
History: round 1 (cc4998c2 plus b4a0a51b): pass. Its finding 1 (count too low after a quick reload) is fixed. Its finding 2 (an old tally after Back) was left alone by the developer.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Offline taps wait, then send at their own time | pass | Journey "taps wait on the phone and each fish is logged once"; Vitest "sends oldest first and keeps the tap time"; screenshot `journeys-mobile-web-2-waiting.png` |
| 2 | Logged once; only a confirmed UUID leaves the phone | pass | Journeys "a lost reply and two tabs...", "bad answers, reloads and a second tab..."; the random runs below |
| 3 | A double tap is one fish, two species are two | pass | Journey "a double tap is one fish"; Vitest "ignores the same species within three seconds" |
| 4 | Undo takes the newest, waiting or saved | pass | Journeys "undo takes back a waiting fish, then a saved one", "a fish another tab sent...", "undo while the fish is being sent..."; 271 undos in the random runs. Two quick presses on Undo take back one fish, before and after a reload |
| 5 | Buttons never move, hint before any tap | pass | Journeys "the species buttons never move", "nothing covers a species button...", "the counts are never cut off..." |
| 6 | Flag off: today's page, waiting fish still sent | pass | Request specs "flag off renders today's bite page", "signed-in pages carry the angler id whatever the flag"; Vitest "sends waiting items on a page without the bite controller". App run with the flag off: Mark Spot is back, a tap stores nothing on the phone, two planted waiting fish were sent from the feed page, once each |

**Random runs (temporary script, not committed).** 96 runs on desktop and mobile: 1,511 taps, 271 undos of waiting fish and 433 reloads, with the signal going on and off and answers that were good, lost after saving, 503 before or after saving, or never sent. A second tab sent at the end. The session tally had the expected number of each species every time. The logbook matched in 92; in the other 4 it ran to a second page my script did not read. The script then read both pages, and all 36 runs after that matched.

What changed since round 1:
- **A redraw per tap:** two taps 1.3 s apart with no answer said "1 waiting" about 2.2 s after the first, and "2 waiting" about 2.1 s after the second. Leaving with Done while three were being sent: no page error, all three logged once.
- **Count after a reload:** right after a 503 (journey), and it clears with good signal. A tap followed at once by a reload is logged once.
- **Sender checks the angler:** another angler signed in under a page whose reply was still on its way. Their bite page stayed at "No fish yet this session", Undo disabled, logbook empty.
- **Shared box, no Mark Spot:** right at 360 px on the web page and the iOS variant (its user agent in Chromium). Mark Spot is back on the logbook after Done.

Findings, not blocking:
1. **A phone that refuses storage can log a fish twice.** Storage full or refused, the server saves the fish, the reply is lost: the page says "Not saved. Try again when you have signal.", the angler taps again, and the logbook has two. 6 of 6 tries. The page follows the card's design line for refused storage, and today's page has no UUID to prevent this either. Likely fix: keep that fish's UUID in memory and reuse it when the same species is tapped again. Fix before the flag goes past admins; it could go into S2F-202.

Checks:
- All 16 bite-mode journeys three times on both viewports: 96 of 96 (Chromium 1243 in place of 1259).
- Flag off: the three older bite-mode journeys pass on both viewports, one of them with the line this card changed put back to its original.
- 109 Ruby examples green at the normal clock and under utc-midnight, month-end, year-end and leap-day. 121 Vitest green.
- Broken on purpose in a copy, each caught by a named Vitest example: no redraw on open, no angler check, redraw too early, undo during the send ignored, another UUID accepted, a 2-second double tap.
- `bin/verify --fast` and `bin/spec-for --no-system` green (3139 examples, 0 failures; 236 Vitest). `bin/risk-score`: `auto_merge`, medium, 35 points, changed lines 11 of 11.
- No test-file line starts with `pending`; the flag's variable name is not in the diff.
- CI on dc880898: every check that ran passed, Playwright, RSpec, Vitest and "Tests accompany code" included. XCUITest was cancelled, so `CI gate` is red.

Screenshots: `/home/user/wt/S2F-201/tmp/qa/S2F-201-round2/`.
Not tested: a real iPhone, Safari, a phone going to sleep, XCUITest on this code. Not re-tested because already filed: I-156, I-157, I-160.

## Conflicts
Verdict: resolved

2026-12-24, merge of origin/main d770072b (rdoc 8.2.0, the blog post on agents and GitHub checks, S2F-188's runtime smoke fix) into the branch. No conflicts and no hand edits. New head 058b6252, pushed.
History: first catch-up merged main c956b125, head cc4998c2, not clean (both sides changed `e2e/journeys.spec.ts`); 1f294148, head c5df657c, clean; the ones between are in `## Dev`.

Files both sides changed: none. rdoc 8.2.0 installed with `bundle install`.

Quick checks on 058b6252: `bin/verify --fast` (3192 examples, 0 failures; 236 Vitest), `bin/lint`, the card's Ruby specs with S2F-188's (102 examples) and its unit tests (95) green. `bin/e2e` not run here; Playwright ran in CI.

`CI gate` on 058b6252: green (run 51484409607). XCUITest passed: the first attempt got no macOS runner (cancelled, 0 steps), the repository's automatic second one did (iOS UI run 51484409496, job 159113549240). It is the first XCUITest pass since cc4998c2, so it covers the round 3 to 5 code.
One test failed once and passed on the suite's own retry: `SpotCreationUITests/testCreateSpotWithNativeMapPicker()`. The cause was not looked into; the job log does not show the first failure.

origin/main moved to 42f21c5e (PR 454, LinkedIn draft and voice-check scripts) after this merge was made; not merged in. It shares no file with this card and a trial merge has no conflicts.

Catch-up: clean
- old base 1f29414801daff4918e65105bd12b9573c4181cd, old head c5df657c1bbbd50e808188e0a2b678c86ad6f96e, new main d770072bc00bd579a06f0a4b8ab42c1a7b24cfb9, new head 058b6252a3e89da176b3fddc0bbe30cfbbb2300d

## Visual
Verdict: pass

Round 4, 2026-12-24, branch 3dadace3 against main 43a3cb5b. No breakage. Both earlier failures stay fixed.

Covered, desktop and Pixel 7:
- The default page list plus bite mode, `/menu`, `/catches/new`, `/catches/1/edit`, `/spots/6` and `/spots/6/edit`: 32 shots, compared twice with `offline_catch_queue` off and twice with it on.
- Bite mode, 660 states: main, flag off and flag on at 360x640, 360x740, 360x780, 390x664, 393x727, 412x839 and 1280x800. Light and dark, web and the iOS variant (its user agent in Chromium), one-line and two-line spot names. Dark was checked on web with the one-line name only.
- Flag-on states (264): on load, after a tap, undo refused offline, two waiting, three species, one of them twice, eight species, eight with one waiting.

**Species buttons (round 1 failure): fixed.** With a one-line spot name every button is 100% tappable in every flag-on state, 360x640 included, and none moves between states. With a two-line name at 360x640 on the web, the bottom bar covers the lower edge of the third button (75% tappable), as accepted in round 3. For comparison, main at 360x640 after three species: 100/75/0.

**Session counts (round 2 failure): fixed.** No count, "Logged ..." or waiting line is cut off or runs under "Undo last" in any flag-on state. Long lists are shortened openly: "9 fish: 2 Greater Amberjack, 1 Flathead Catfish, +6 more". Texts at the length limit, with the longest species names, also fit at 360 px. Both measurements reported a fault when one was planted.

| Difference from main | Class |
| --- | --- |
| Flag on, bite mode, both viewports, both runs: hint and waiting line, "Undo last" always there (disabled before a catch), smaller title, reserved space, no Mark Spot | intended (criterion 5: "the species buttons stay in the same place from page load through the first tap, a waiting tap and the send") |
| `/profiles`, Pixel 7, flag off, second run only: same anglers in another order | noise: `AnglerRanker` reorders per sign-in; the other three mobile runs passed |

Flag off: all 198 bite mode screenshots are byte-identical to main. No other page differed by more than the 1% of pixels the comparison allows, `/admin` with the new signup panel and the pages with delete buttons included.

Not checked: the real iOS app or a real phone; the delete question itself (a browser dialog, not in screenshots, and `delete_confirm` was off); map tiles and the video (no network, and masked). Enlarged text was not measured again: the round 3 finding below still stands, as the card's own lines have not changed.

Shots, in `tmp/visual/S2F-201/round4/`: `360x640-flag-on.png`, `360x640-counts-and-main.png` (last two panels are main), `other-phones-dark-app-twoline.png`, `desktop.png`, every state in `states/`, page diffs in `on-results-2/` and `off-results-2/`.

---

Round 3, 2026-12-23, branch 0af16564 against main 85343cba. The round 2 breakage is fixed. No breakage at normal text size. One non-blocking finding with enlarged text, flag on only.
History: round 1 (cc4998c2): fail, "Mark Spot" covered the third (and sometimes second) species button. Round 2 (cac15140): fail, the counts were cut off with three species at 360 to 393 px.

Covered: the default page list plus bite mode (two spots), `/menu` and `/catches/new`, desktop and Pixel 7, flag off, compared twice. Bite mode with 0, 1, 2, 3 and 8 species at 360x640, 360x740, 360x780, 390x664, 393x727, 412x839 and 1280x800, light and dark: on load, after a tap, undo refused offline, two waiting, sent (the last three with 3 and 8 species). The iOS variant (its user agent in Chromium, not the real app) at the six phone sizes. A two-line spot name with 0 and 3 species, web only. 474 flag-on states in all.

**Round 2 breakage: fixed.** No count, "Logged ..." or waiting line is cut, and none runs under "Undo last", in any of the 474 states.

| Logged | Shown at every width |
| --- | --- |
| 1 species | 1 Lingcod this session |
| 2 species | 1 Greater Amberjack, 1 Smallmouth Bass this session |
| 3 species, one twice | 2 Lingcod, 1 Greater Amberjack, 1 Smallmouth Bass this session |
| 8 species | 8 fish: 1 Greater Amberjack, 1 Largemouth Bass, +6 more |

- 3,000 random tallies of the seeded species, a third with the two-line "First catch at a spot from your list!", put into the page with a copy of the shortening rule: none cut at 360, 390, 393 or 412 px.
- Desktop shortens eight species too, though there is room for more. Fine.

**Buttons, one-line spot name:** 100/100/100 tappable at all six phone sizes and on desktop, in every state, theme and variant. They did not move between states. With a two-line name the same, except 360x640: 100/100/75, where the bottom bar covers the third button's lower edge, as in round 2 (main before a catch was the same then).

**Intended:** the hint, waiting line, disabled "Undo last" and reserved space (criterion 5), the counts beside and below the button, and no Mark Spot on this page. Readable in light and dark. No sideways scroll.

**Flag off matches main:** all 276 bite mode screenshots (web and iOS variant) are byte-identical to main, and both page-list comparisons passed 28 of 28. No noise.

**Text enlarged to about 130%, flag on (non-blocking).** Emulated in Chromium, light, not tried on a phone. The buttons still do not move, but the fixed heights hide text and nothing shows that the boxes scroll:

| How enlarged | Hint before the first tap | "Logged ..." | Counts |
| --- | --- | --- | --- |
| Browser font size 21 px instead of 16; 360, 393, 412 px | cut; at 360 px it ends "your taps are saved on this" | hidden with 3 species; with 8, shown at 412 px only | whole |
| Page zoom 130% (a 360 or 393 px phone) | cut | hidden with 3 and 8 species | whole |
| Text only (`text-size-adjust: 130%`, forced over the app's CSS); 360, 393, 412 px | cut | hidden with 3 and 8 species | "this session" cut with 3 species at 360 px, and in some states at 393 px |

- So "You need signal to open it" goes unseen, and at 360 px the refused-undo text is cut as well. `## Dev` expected the "Logged ..." line to go first and the counts to stay; the text-only case is the exception.
- Why it does not fail the card: criterion 5 is met at normal size, the hidden text can be scrolled to, and the flag-off page is worse at the same font size: with three species logged at 360x640 none of the species buttons can be tapped without scrolling, against the first one with the flag on.
- Worth fixing before the flag goes past admins: let the two boxes grow (`min-height`) when the text is enlarged, or show that they scroll.
- Desktop at 21 px: nothing cut. The page scrolls sideways by 77 px there, flag on and off alike, so it is not this card.

Shots, in `tmp/visual/S2F-201/round3/`: `web-360.png` (0, 1, 2, 3 and 8 species), `other-sizes.png`, `desktop.png`, `refused-and-first-catch.png`, `enlarged-text.png` (last panel is flag off), `font-360-hint.png`, `adjust-360-three.png`, `zoom130-360-three.png`.
Waiting state, new shots of this head: `/mnt/project-files/feature-loop-2026-12-23/S2F-201-bite-mode-waiting-phone.png` and `S2F-201-bite-mode-waiting-desktop.png`.

## Privacy
- 2026-12-24 privacy-auditor on 43a3cb5b..3dadace3: 0 high, 0 medium, 3 low. LOW 1 (storage after sign-out and account deletion) stays with S2F-202, LOW 3 is I-159. New LOW 2, app/services/client_catch.rb:31: a catch that was saved, whose reply was lost, and that the angler then deleted is logged again on the next send. QA reproduced it. Filed as I-162; flag stays off.
- 2026-12-23 privacy-auditor on the delta b4a0a51b..dc880898: no new findings; LOW 3 fixed (sender.js:151). LOW 1 stays with S2F-202, LOW 2 is I-159. The later merge of main to c5df657c is a clean catch-up, so this carries over.
- 2026-12-23 privacy-auditor on c956b125..cc4998c2: 0 high, 0 medium, 3 low. Stored fields match the card's list; no coordinates or spot names; one angler's queue is never shown to or sent as another.
- LOW 1 app/javascript/offline_queue/queue.js:46: waiting fish stay in localStorage after sign-out and account deletion, and refused items never expire. S2F-202 covers sign-out; it must also cover account deletion and old refused items. Flag stays off until then.
- LOW 2 config/initializers/sentry.rb:62, 87-96 (not in this range): Sentry breadcrumbs keep controller params (angler id, uuid, spot id, bait). Filed as I-159.
- LOW 3 app/javascript/controllers/offline_bite_controller.js:54-64: `confirmed()` renders tally_html without checking whose request it was. Fix: in sender.js call `page.confirmed` only when `currentQueue()?.angler === queue.angler`.

## Risk
Verdict: auto_merge

Head 2638d7b5c0242499dd504c1b4d336715c25b1ec0, origin/main 1ff45dca9b6d050452b9a5566343c58056ef0077, 2026-12-24.

- **Script** (`bin/risk-score --base origin/main --head HEAD`): `auto_merge`, exit 0. Tier **medium**, 35 structural points: `ios_contract` +10 (`app/views/layouts/application.html+app.erb`), `size` +25 (26 files, 2856 lines).
- **Changed-line coverage:** Ruby 11/11 (100%), tier needs 90%. `bin/changed-lines-coverage`: Ruby 11/11 lines and 6/6 branch arms, JS 249/249 lines and 166/166 branch arms.
- **CI:** `CI gate` `success` on this head (check run 159273982166, 07:53Z). XCUITest, Playwright, RSpec and Vitest passed; the only other conclusions are `skipped` "Already passed on its pull request?" jobs.
- **Local runs on this head:** full `bin/rspec`, system specs included: 6852 examples, 0 failures, 63 pending; 98.30% of lines. `yarn test:coverage`: 413 tests passed. `bin/e2e` not run by me.
- **I-162 (a deleted catch is logged again on a resend): no raise.** The defect is real and no test covers it. `ClientCatch.find` (`app/services/client_catch.rb:31`, not changed by this PR) knows a UUID only while its catch exists; this PR adds the sender that can resend it. With `offline_catch_queue` off from release, the bite page keeps nothing on the phone, so there is nothing to resend. It is not a gap QA can close with a test: a correct test would fail until the code changes.
- **What the verdict does not cover:** turning the flag on, admins included, makes I-162 reachable, and turning it off again still sends what is already waiting. Neither the flag entry nor card S2F-202 names I-162; the flag entry's conditions (S2F-202 to S2F-204) could all be met with it unfixed.
- **Sanity check:** no other reason to raise. No new public page, and `## Privacy` covers the same diff (3dadace3): 0 high, 0 medium, 3 low.
- **Gaps:** none.
- **Hard stops:** none.

History: round 1 (c5df657c): red, `CI gate` failed (XCUITest got no runner); round 2 (2638d7b5): auto_merge, medium, 35 points, 0 gaps.

## Release
- 2026-12-24 08:18Z releaser: NOT merged. The pre-merge checks held on 2638d7b5, but the Claude Code auto mode classifier denied the merge command for PR 446 ([Destructive or Unwanted Actions]). Not retried. Production: Heroku v297, commit 1ff45dca9b6d050452b9a5566343c58056ef0077 (the rollback target if it is merged while that is still live).
