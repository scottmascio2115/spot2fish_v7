---
id: S2F-202
title: See which catches are waiting, why one couldn't send, and get a warning before signing out
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-036             # the work/ideas.md entry this came from
branch: card/S2F-202-waiting-catches-reasons-and-sign-out
depends_on: [S2F-201]
touches_schema: false
ios: false
flag: offline_catch_queue
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-167, S2F-164, S2F-072, S2F-201, S2F-203]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
S2F-201 never drops a waiting catch, but it doesn't say why one is stuck or protect it at sign-out. An angler needs to know what is still on the phone and what to do about it, and someone else using the phone must not see it (I-036). `offline_catch_queue` stays off until this is released.

## Acceptance criteria
1. While catches are waiting, the angler's logbook shows them at the top with a count, and each one's species and time. They disappear as they are sent, and the page offers a "Refresh" link to show them in the log. With nothing waiting, the logbook looks as it does today. This works whatever the flag's stage.
   Verify: e2e: e2e/journeys.spec.ts "waiting catches: the logbook lists them until they are sent" (journeys-mobile) · unit: spec/javascript/controllers/offline_waiting_controller.test.js "renders nothing when empty"
2. If the session has expired, the terms are not agreed or the page is out of date, the catches stay on the phone and the page says what to do: "Sign in again to send them" or "Reload this page to send them". After the same angler signs in, they are sent, once each.
   Verify: e2e: e2e/journeys.spec.ts "waiting catches: an expired session keeps them until the angler signs in again" · unit: spec/javascript/offline_queue/reasons.test.js "a redirect, 401 and stale_token each keep the item with its message"
3. A catch the server refuses is shown as "Couldn't send" with a reason, on the logbook and in bite mode, and the other catches are still sent. The reasons cover a spot that is no longer the angler's, a species that no longer exists, invalid details, and an account under review. "Remove" deletes it from the phone after a confirmation. One held by an account review is tried again on the next page load.
   Verify: e2e: e2e/journeys.spec.ts "waiting catches: a spot that is gone doesn't block the rest" · unit: spec/javascript/offline_queue/reasons.test.js "one message per error code", "suspended is retried on the next load"
4. A catch from more than 7 days ago is not sent. It says "Couldn't send: caught more than 7 days ago. Log it by hand, then remove it here", with its species, date and time and a link to the catch form.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "older is refused as too_old" (from S2F-200) · unit: spec/javascript/offline_queue/reasons.test.js "too_old shows the date and the form link"
5. Signing out with catches waiting asks "2 catches haven't been sent yet. Sign out and lose them?" Cancel keeps the angler signed in with their catches. Accepting signs out and clears that angler's catches from the phone. If sign-out fails for lack of signal, they are kept. Deleting the account also clears them.
   Verify: e2e: e2e/journeys.spec.ts "waiting catches: signing out warns first and then clears them" (cancel, then accept) · unit: spec/javascript/offline_queue/sign_out.test.js "clears only after the sign-out succeeded", "clears after account deletion"
6. When another angler signs in on the same phone, they see none of the first angler's waiting catches and none are sent to their logbook, even from a tab the first angler left open.
   Verify: e2e: e2e/journeys.spec.ts "waiting catches: a second angler on the phone never sees or sends them" · unit: spec/javascript/offline_queue/sender.test.js "sends only the signed-in angler's items"

## Design decisions
- **Messages** live in `app/javascript/offline_queue/reasons.js`, keyed by S2F-200's codes:

  | Answer | Message | Then |
  | --- | --- | --- |
  | 401 or a redirect | Sign in again to send them. | retried on each page load |
  | `stale_token` | Reload this page to send them. | retried on each page load |
  | `other_angler` | Sign in to your own account to send them. | retried on each page load |
  | `suspended` | Your account is under review. We'll try again later. | retried on each page load |
  | `spot_gone` | Couldn't send: that spot isn't yours any more. | Remove |
  | `species_gone` | Couldn't send: that species isn't in the list any more. | Remove |
  | `too_old` | as in criterion 4 | Remove, link to the form |
  | `invalid` | Couldn't send: plus the server's messages | Remove |

- The first four stay in the "waiting" count. The last four are counted as "couldn't send" and are not retried.
- **Where:** an empty container on `catches/index` that `offline_waiting_controller.js` fills, below the "next step" area. On the bite page, reasons use the two-line waiting area S2F-201 reserved (for example "1 waiting. 1 couldn't send: see your logbook"), so the species buttons still don't move.
- The signed-out page itself shows nothing about the waiting catches, since it can't know whose phone it is. The message in criterion 2 appears on the page that was already open.
- **Sign-out:** listen for the submit of any form that posts to the sign-out path (`menu/show` and `devise/registrations/edit`) or that deletes the account. Confirm only when something is waiting or couldn't send. Clear on a successful `turbo:submit-end`. Account deletion keeps its existing confirmation and adds no second one. All of this runs whatever the flag's stage.
- An expired session or a terms redirect is not a sign-out by the angler: never clear for it.
- Escape every value with `textContent`. Never show or store the spot's name; "that spot" is enough.
- Judge: `invalid` shows a fixed message, because the server's messages are not among the values S2F-201 stores and would be gone by the time the logbook opens: "Couldn't send: the size, bait or time wasn't accepted. Log it by hand, then remove it here." This replaces the `invalid` row above.
- Judge: `stale_token` says "Reload this page to send them. You may need to sign in again." This replaces that row's message.
- Judge: a 401 is recognised by its status, not by its body. Devise's JSON body has an `error` key holding a sentence, which must not be stored or shown as a code.
- Judge: show a bite-mode catch's time in the phone's own time zone, and a form catch's time exactly as it was typed.
- Judge: `application.js` budget. S2F-201 leaves 1,140 B (163,860 of 165,000). `script/bundle_budget.mjs` is still not a `gate_integrity` path for the `application.js` number: it matches no path in `script/agent_loop/risk_score.rb` and is not named in `docs/agent_workflow.md`'s hard-stop table, and the file's own header lets the change that needs it raise a number with a reason. Trim this card's own code first (share helpers with `offline_queue/`, no repeated strings). If `yarn budget`, run with the latest `main` merged in, is still over, raise only the `application.js` number, to the measured size rounded up to the next 100 B and never above 165,700, with the card id, the bytes added and what was trimmed on its line and in the commit. That leaves S2F-203 its share of the 166,500 allowed for both cards. Do not lazy-load or add a second bundle for this: esbuild runs without code splitting here, so `import()` saves nothing, and a second bundle would carry its own copy of the sender. Do not trim other features' code in this card. Do not touch the other numbers, the measuring code or `e2e/gates/bundle_budget.spec.ts`. If it needs more, stop and return the card to the judge.

## Out of scope
- Editing a waiting catch, or moving it to another spot.
- Emails, pushes, or a badge on other pages.
- Any edit to `docs/feature_flags.yml` (S2F-201's entry already covers these files).

## Notes for the developer
- Files: `app/javascript/offline_queue/`, a new `offline_waiting_controller.js` and `controllers/index.js`, `catches/index.html.erb`, `bite_mode/show.html.erb`, `docs/app_map.yml`.
- PR 437's change to `catches/index.html.erb` is already on `main`. PR 440 also regenerates `controllers/index.js` and adds journeys. PRs 437, 407 and 334 edit `e2e/journeys.spec.ts`.
- `application.css` has no room (`yarn budget`): reuse existing card and button classes.
- The confirmation must also work in the iOS app, which already handles `turbo_confirm`. Change nothing under `ios/`.
- Invariants: spot privacy, `ensure_eula!` unchanged, `block_suspended_poster` unchanged.

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: approve (with the Judge: lines above; the developer follows them)
- 2026-12-23 orchestrator: from S2F-201: code that takes an unsent fish off the phone (Remove, sign-out) must leave its `error` or `undone` set, or an open bite page counts it as saved.
- 2026-12-23 orchestrator, from S2F-201's privacy audit and QA: account deletion must clear the phone's queue like sign-out does, and refused items need an end (Remove, or an age limit), or they stay on the phone for good. Also still open for the flag: Undo and tally after Back (I-157).
- 2026-12-24 orchestrator, from S2F-201 checks: a refused fish whose spot the angler deleted (`spot_gone`) needs its own clear text. I-162 (a deleted catch comes back on a resend) must be fixed before `offline_catch_queue` is turned on for anyone, admins included; judge decides whether it rides here or gets its own card.
- 2026-12-24 judge: I-162 does not ride here; it gets its own card, S2F-205 (server only). This card's scope is unchanged. `offline_catch_queue` stays off for everyone, admins included, until both are released.
- 2026-12-24 orchestrator: after PR 440 and S2F-201, `application.css` is 20,925 of 21,000 B and `application.js` 164,097 of 165,000 B. The ceilings for `application.js` stand; CSS has 75 B left, so reuse existing classes.
