---
id: S2F-202
title: See which catches are waiting, why one couldn't send, and get a warning before signing out
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 2, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 462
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/462
Round 2, 2026-12-25, answers to `## Review` round 1 and `## Privacy` LOW 1 and 4.
- Head ebfea571 (main is still a2e98804). `CI gate`: **green**, XCUITest, Playwright and RSpec included.
- Quick checks on ebfea571: `bin/verify --fast` (3236 examples, 0 failures), Vitest (469), `bin/lint`, `bin/tests-accompany-code`, changed JS lines 73 of 73 and arms 97 of 97: green. `bin/e2e -g 'waiting catches|bite mode offline|account deletion|signing out|iOS app variant'`: 54 passed, desktop and mobile.
- Budgets: `application.js` 165,564 B of 165,600 (limit unchanged since round 1; S2F-203 has 936 B left up to 166,500). `application.css` 20,922 of 21,000.
1. **Refused deletion cleared the queue: fixed.** After "Delete Account" the phone clears only when the page carries `data-account-deleted`. `layouts/_flash_messages` adds it to the notice Devise sets when it has deleted an account; it has no value and says nothing about the angler. If that notice is shown in another tab first, the queue stays on the phone: the safe side. Sign-out keeps its check, and the comment and app map now say that a sign-out pressed on an expired session clears because the angler was asked. The app map sentence is corrected.
   Tests: unit "keeps them when nothing was deleted" (expired session, terms, stale page) and "a sign-out on an expired session clears: the angler was asked"; journey "an account deletion that an expired session refused keeps them"; request specs "the page after "Delete Account"" (real deletion on web and iOS carries the marker; signed out, terms refused and sign-out do not).
2. **Criterion 4 journey: added**, "one from more than 7 days ago is not sent, says so, and can be logged by hand and removed", with the server's own refusal.
3. **Stale sign-out against the real server: added**, "signing out from a stale page keeps them". The angler signs in again in another tab, then presses Sign Out in the old one.
4. Red gate (finding 3): green now, see above. Optional: the Cancel step of the sign-out journey now checks the open page before it reloads. I-183 and I-184 left alone.

Red first, round 2 (test commit before the fix):
- Vitest "keeps them when nothing was deleted" (expired session, terms): `expected [] to have a length of 1 but got +0`
- `bin/rspec spec/requests/offline_catch_queue_spec.rb` "says the account is gone...": `expected: [["", "Bye! ..."]] got: []`
- `bin/e2e` "an account deletion that an expired session refused...", both viewports: `Expected: 1 Received: 0`
- The journeys of points 2 and 3 passed at once, since the code was already right. Seen to fail with it broken: without the `angler-id` check `Expected: 1 Received: 0`; without the `too_old` message `Expected: "1 couldn't send: caught more than 7 days ago. See your logbook." Received: "Saved on this phone. 1 waiting for signal."`

Round 1 (head bfc0ea3d; its CI result, budgets, point 5 on account deletion and the "no e2e" note on criterion 4 are replaced by the above):
- Head bfc0ea3d (origin/main a2e98804 is the base; nothing newer on main when pushed).
- Quick checks, 2026-12-24: `bin/verify --fast` (3233 examples, 0 failures), all Vitest (465), `bin/lint`, `bin/tests-accompany-code`, `bin/changed-lines-coverage --only js` (72 of 72 lines, 95 of 95 arms): green. No Ruby code changed, only views. `offline_catch_queue_spec.rb` also green under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
- `bin/e2e`, desktop and mobile: 52 passed, including the 7 "waiting catches" journeys, every "bite mode offline" journey, account deletion, sign-out and logbook journeys.
- `CI gate`: **still running** on bfc0ea3d at hand-off (2026-12-25 00:25 UTC). It waits only for XCUITest, still queued with no macOS runner. Every other check that applies passed, Playwright and RSpec included.
- Budgets: `application.js` 165,543 B (was 164,097; +1,446). Its limit is now 165,600 (card ceiling 165,700), which leaves S2F-203 957 B up to 166,500. `application.css` 20,922 of 21,000, no style added.

Built:
1. **Logbook card** (`catches/_waiting.html.erb`, `offline_waiting_controller.js`): count, species and time, Refresh; hidden with nothing to say. Flag not read.
2. **Messages** in `offline_queue/reasons.js`, with the Judge texts. They are not shown with no signal, when "waiting for signal" is the truth.
3. **Refusals** (`spot_gone`, `species_gone`, `too_old`, `invalid`) are not sent again, not counted as waiting, and stay until Remove, which asks first and leaves `error` set. Bite mode gives the reason when all refused fish share one and nothing else needs saying; otherwise "N couldn't send: see your logbook."
4. **`too_old`** has the "Log it by hand" link; the others do not.
5. **`offline_queue/sign_out.js`** asks before sign-out. It clears (with `error` set) only if the page that comes back names no angler: a sign-out with a stale token is redirected to the feed, still signed in, and Turbo calls that a success. Account deletion uses the same check and adds no question.
6. Only the signed-in angler's queue is ever read.

Different from the card, or to look at:
- The container is not an empty element: it is hidden, with its markup in a `<template>`, to save JavaScript. `support.js` holds a copy for Vitest, and a request spec checks the real one has the same parts.
- Refresh shows whenever the card does, not only after a send. It is also the reload the messages ask for.
- Bite mode's line shortens a message to its first sentence when some fish were also refused, so it fits in two lines at 360 px.
- `spot_gone` covers a spot the angler deleted and one no longer shared with them; the server cannot tell them apart, so both get the table's text.
- An undone fish whose undo has not reached the server is cleared at sign-out without a warning. If that fish was saved, it stays in the logbook. Not covered by the card.
- A public Wi-Fi sign-in page that redirects also gives "Sign in again to send them": the phone cannot tell it from an expired session.
- Existing assertions changed in place, none removed: "a fish waits through an expired session..." (two lines now give the new message), "bad answers, reloads..." (one of its answers is a redirect, so either line is accepted), and in `offline_bite_controller.test.js` "sent an older fish..." (the resent refusal is now `suspended`, as `invalid` is no longer resent).
- Criterion 4 has no e2e. Not tried in the iOS app itself; it uses the same `confirm()` as Turbo.

Red first (commit da538974, before the app code; unit runs used empty stubs for the three new files so they failed on behaviour, not on the import):
- `bin/e2e e2e/journeys.spec.ts -g 'waiting catches'`: 14 failed (7 journeys, 2 viewports):
  - "the logbook lists them...": `Expected: "2 catches waiting"`, element(s) not found
  - "an expired session...": `Expected: "1 waiting. Sign in again to send them." Received: "Saved on this phone. 1 waiting for signal."`
  - "a spot that is gone...": first failed on a mistake in the test; corrected and re-run before the commit: `Expected: "1 couldn't send: that spot isn't yours any more. See your logbook." Received: "Saved on this phone. 1 waiting for signal."`
  - "signing out warns first...": `getByRole('button', { name: /sign out/i }) asked nothing before deleting`
  - "deleting the account...": `Expected: 0 Received: 1`
  - "a second angler...": `Expected: "2 waiting. Reload this page to send them. You may need to sign in again." Received: "Saved on this phone. 2 waiting for signal."`
  - "every line of the waiting area fits...": `Expected: "12 waiting. Reload this page..." Received: "Saved on this phone. 12 waiting for signal."`
- `npx vitest run spec/javascript/offline_queue spec/javascript/controllers/offline_*`: 35 failed, 102 passed. Among them:
  - reasons "one message per error code": `expected [ undefined, undefined ] to deeply equal [ [], '' ]`
  - reasons "with no signal, what to do about an old answer...": `expected undefined to be 'Sign in again to send them.'`
  - reasons "a tap's time...": `expected '' to be 'May 31, 2026, 11:00 PM'`
  - reasons "too_old shows the date and the form link": `Cannot read properties of null (reading 'textContent')`
  - sign_out "clears only after the sign-out succeeded": `expected [ {…}, {…} ] to deeply equal []`; "clears after account deletion": `expected [ {…} ] to deeply equal []`
  - waiting controller "lists each waiting catch...": `expected true to be false`; Remove "asks first...": `expected '' to be '2 couldn't send'`
  - bite controller "says why a fish could not be sent...": `expected 'Saved on this phone. 1 waiting for si…' to be '1 couldn't send: that spot isn't yo…'`
- `bin/rspec spec/requests/offline_catch_queue_spec.rb`: 2 failures: `undefined method 'to_html' for nil`; `expected {} to include {"data-action" => "offline-waiting:empty->dismissible#close", ...}`
- Green before the code (guards): "renders nothing when empty", "sends only the signed-in angler's items", "suspended is retried on the next load", "a refused fish that is then undone...", "one taken back on the server is not one sent", "asks nothing with nothing waiting...", "never clears for another form...", "the forms that sign out or delete the account...".

Files: `app/javascript/offline_queue/{queue,sender,reasons,sign_out}.js`, `offline_bite_controller.js`, `offline_waiting_controller.js`, `controllers/index.js`, `application.js`, `catches/{index,_waiting}.html.erb`, `script/bundle_budget.mjs`, `docs/app_map.yml`, and the specs. `bite_mode/show.html.erb` needed no change.
Screenshots: `/mnt/project-files/feature-loop-2026-12-23/S2F-202-*.png` (phone and desktop). The catches in them were planted on the phone's storage.

## Review
Verdict: changes

Round 2, 2026-12-25, head ebfea571 on main a2e98804 (delta bfc0ea3d..ebfea571). Two findings, both small.

1. **Text an angler writes can pass for the deletion marker** (`app/javascript/offline_queue/sign_out.js:33`). The check is `page.includes("data-account-deleted")` over the whole page. A deletion refused for a stale token lands on the feed, still signed in, and the feed shows other anglers' text. Escaping does not change those letters, and this repository is public.
   Confirmed in a temporary journey, both viewports: one fish waiting, `/users/edit` left open, signed in again in another tab, one post whose body is `data-account-deleted` on the feed, "Delete Account" accepted. Landed on `/feed`, account still there, 0 fish left. It needs a stale page and that post at once, so it is unlikely, but another angler's words must not decide whether a fish is erased.
   Done: only the marker as markup counts, for example matched with its closing `>` (which escaped text cannot hold), or the page must also name no angler. A unit example has the same letters as text on a page with `angler-id` and keeps the queue. `application.js` stays within the judge's 165,700 B (165,564 now, own limit 165,600).
2. **A disabled check with no reason, and no need for it** (`spec/requests/offline_catch_queue_spec.rb:242`). `:allow_n_plus_one` covers the whole "the page after "Delete Account"" group and states no reason (review-only principle 3; `spec/support/prosopite.rb:6` asks for one). Without it the file still passes, 24 of 24.
   Done: the tag is gone, or it sits only on the example that needs it with a true reason.

Round 1's findings are fixed: a deletion refused for an expired session or the terms keeps the fish (journey and request specs), criterion 4 has its journey with the server's own refusal, and `CI gate` is green on ebfea571 with XCUITest completed. The Cancel step now checks the open page.

The marker, other points:
- **Without a deletion:** the server renders it only for Devise's `destroyed` notice, set after `resource.destroy`. No callback on `User` or its associations stops that destroy quietly; a database error is a 500, which clears nothing. Expired session, terms and sign-out pages do not carry it.
- **Missed after a real one:** another tab, or another of the iOS app's webviews, can take the notice in the moment between the deletion and the page that follows. The queue then stays on the phone under an account that is gone: nobody is shown it and nothing sends it. That is the safe side, and I-183 covers leftovers. `/` and `/users/sign_in` set no caching of their own, so an old copy should not answer.
- **iOS:** a deletion with the app's user agent, both viewports, landed on `/users/sign_in` with one marker and an empty queue.
- **Privacy:** the attribute has no value and sits on a notice that already says the account was cancelled. It adds no id, name or address, and nothing to the logs. Nothing in this delta widens what the privacy audit read.

Run on ebfea571: the "waiting catches" journeys and the two S2F-201 journeys with edited assertions, both viewports, 24 of 24; Vitest 469 of 469; `yarn budget`; `offline_catch_queue_spec.rb`. Going back to the round 1 check fails 2 unit examples. Red-first order holds: 9327791a (specs only) comes before ebfea571.

Optional:
- `## Dev` still says "Criterion 4 has no e2e" in its round 1 list, though the heading above it says that is replaced.

Review-only principles: 1 ok, 2 n/a, 3 finding 2, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 ok (Playwright at phone and desktop width), 12 ok

Earlier rounds:
- Round 1, 2026-12-25, bfc0ea3d: changes, 3 findings (a refused account deletion cleared the queue; no e2e for criterion 4; `CI gate` red because XCUITest got no runner). Sign-out failures, Remove, the edited S2F-201 assertions, the budget and eight deliberate breaks were checked with no finding. An undo dropped at sign-out was left as an idea.

## Privacy
- 2026-12-25 privacy-auditor on a2e98804..bfc0ea3d: 0 high, 0 medium, 4 low. No second angler sees or sends the first one's catches. LOW 1: "Delete account" that ends in a redirect to sign-in or to the terms clears the queue though nothing was deleted (sign_out.js:22-29), same as review finding 1, being fixed. LOW 2: entries stay on the phone after an expired session, a deletion from another device, or a lost sign-out reply; no age limit (I-183). LOW 3: a logbook tab left open still shows its own angler's card; accepted, criterion 2 needs it. LOW 4: tests for LOW 1 and a real stale-token sign-out.
