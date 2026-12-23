---
id: S2F-201
title: Bite mode keeps your taps when the signal drops and sends them later
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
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
