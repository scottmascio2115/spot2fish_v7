---
id: S2F-202
title: See which catches are waiting, why one couldn't send, and get a warning before signing out
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 2, qa: 0, tests: 0, conflicts: 1, refine: 0 }
risk: auto_merge/medium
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
- Judge (2026-12-25, S2F-220 merged first): the 165,700 ceiling above rises by the 238 B S2F-220 measured, to 165,938. The extra is for S2F-220's bytes only, not for new code in this card. With `main` cd18eecd merged in, the judge measured 165,790 B, so set the `application.js` limit to 165,800 (the measured size rounded up to the next 100 B; measure again on the real merge). Correct the comment on that line and give the reason in the commit: this card's bytes and S2F-220's 238. No further trimming is needed. S2F-203's ceiling stays 166,738 for all three cards. Anything over 165,938, or growth in this card's own code that needs a higher limit, comes back to the judge.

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
Round 4, 2026-12-25, one text (QA's wrong message).
- Head 01f1bd96, on fd798d6f (main 13624c0a with S2F-205 merged in). Test commit first, then the fix.
- **Changed:** after a send the logbook card says "Refresh to see your logbook." instead of "Refresh to see them in your logbook." It is true for a catch deleted elsewhere (answered `already_saved`), and "them" can no longer be read as the refused ones. The title still says "1 sent" in that case.
- Test: new controller example "does not promise that a catch the server already had is in the logbook"; the two pinned texts updated. No journey or doc quoted the old line.
- Red first: Vitest, 3 failed: `expected 'Refresh to see them in your logbook.' to be 'Refresh to see your logbook.'`
- Checks on 01f1bd96: Vitest 473, `bin/verify --fast` (3285 examples, 0 failures), "waiting catches" journeys 22 of 22, desktop and mobile. `application.js` 165,590 B of 165,600; `application.css` 20,922 of 21,000.
- `CI gate`: **red**, only for "Brakeman + bundle-audit": the simplecov 1.3.2 advisory GHSA-22cm-mw22-5p4v, being fixed on main under S2F-206. Every other check that applies passed, XCUITest, Playwright and RSpec included. Needs main merged in once S2F-206 lands.

Round 3, 2026-12-25 (its head, CI result and budgets are replaced by the above), answers to `## Review` round 2.
- Head eb667975 (main is still a2e98804). `CI gate`: **green**, XCUITest, Playwright and RSpec included.
- Quick checks on eb667975: `bin/verify --fast` (3236 examples, 0 failures), Vitest (472), `bin/lint`, `bin/tests-accompany-code`, changed JS lines 75 of 75 and arms 98 of 98: green. `bin/e2e -g 'waiting catches|account deletion|signing out'`: 26 passed, desktop and mobile.
- Budgets: `application.js` 165,595 B of 165,600 (limit unchanged; S2F-203 has 905 B left up to 166,500). `application.css` 20,922 of 21,000.
1. **A post could pass for the deletion marker: fixed.** The page that comes back is read as a document, not searched as text. For a deletion it must name no angler and also hold an element with `data-account-deleted`. Text an angler writes is escaped, so it never becomes an element. Sign-out keeps its rule (no angler named), read the same way. App map updated.
   Tests: three more unit cases of "keeps them when nothing was deleted" (the marker's letters as text, the whole notice escaped, a page with the marker that names an angler); journey "a post cannot pass for a deleted account" (stale "Delete Account" lands on the feed with such a post, the fish stays).
2. **`:allow_n_plus_one` removed** from `offline_catch_queue_spec.rb`; 24 of 24 pass without it.
Optional: the "no e2e" line in the round 1 list is corrected.

Red first, round 3 (commit b9235152, before the fix):
- Vitest, the three new cases: `expected [] to have a length of 1 but got +0`
- `bin/e2e` "a post cannot pass for a deleted account", both viewports: `Expected: 1 Received: 0`

Round 2, 2026-12-25 (its head, CI result and budgets are replaced by the above), answers to `## Review` round 1 and `## Privacy` LOW 1 and 4.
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

Round 1 (head bfc0ea3d; its CI result, budgets and point 5 on account deletion are replaced by the above):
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
- Not tried in the iOS app itself; it uses the same `confirm()` as Turbo.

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

**Re-read of bfc0ea3d..eb667975 (2026-12-25): 0 high, 0 medium, 1 low.** The first audit's LOW 1 is closed. New LOW, accepted: after a real deletion, waiting catches can stay on the phone if the tab never gets the deletion notice. No other angler sees or sends them (see I-183). The marker and the page parsing expose nothing.

## Review
Verdict: approve

Round 5, 2026-12-25, head d4ccc24c on main cd18eecd. Findings: none. `CI gate` had not finished when this was written (below); it must be green on the head that merges.

- **The branch's own diff is the approved one apart from the budget line.** `git diff 13624c0a 01f1bd96` and `git diff cd18eecd d4ccc24c`, compared line by line: only line numbers differ (`controllers/index.js`, `docs/app_map.yml`, `e2e/journeys.spec.ts`), plus the `application.js` entry in `script/bundle_budget.mjs`. `bin/catch-up-check` says not clean, for that entry and the two files both sides edit.
- **No hand edits in the merges.** 229bb48e and 3c609656 are exactly what git makes on its own.
- **The budget commit matches the ruling.** It changes one number and its comment, nothing else. Measured again: `application.js` is 165,790 B, so 165,800 is the next 100 and under 165,938. Main went from 164,097 to 164,335 with S2F-220 (238 B) and this card adds 1,455 B on top, as the comment and commit say. This card's code did not grow.
- **S2F-220 does not get in the way.** Its controller only writes the texts of its own card on the spot page. It touches no queue, storage, form or request, and does not set `sender.page`. Both listen for `visibilitychange` independently. The two controllers are registered once each, under different names. Its change to `e2e/support/journey.ts` is an optional time zone that this card's journeys do not set.
- **Run on d4ccc24c** in a separate worktree, since removed: Vitest 483 of 483; the request specs of the queue, client uuid and light times, 116 of 116; the budget script; `bin/app-map --check`. The browser journeys were not run again here: `## Conflicts` reports 50 of 50, and QA is running them on this head.
- **`CI gate`: in progress**, read 10:47 UTC. No check has failed. Playwright, RSpec (system and non-system) and the Heroku buildpacks run are still going; XCUITest is queued. Brakeman + bundle-audit, the only red one in round 4, now passes.

Review-only principles: 1 ok, 2 n/a, 3 ok, 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a, 11 ok (Playwright at phone and desktop width), 12 ok

Earlier rounds:
- Round 4, 2026-12-25, 01f1bd96: approve. The new "Refresh to see your logbook." text is true for every case, and the phone handles every answer S2F-205 introduced, tried on the real server. `CI gate` was red only for the simplecov advisories that S2F-206 has since cleared.
- Round 3, 2026-12-25, eb667975: approve. The page after a deletion is read as a document, so an angler's text cannot pass for the marker; parsing it ran and loaded nothing in Chromium. `application.js` has almost no room left under 165,600, so S2F-203 will have to raise the number.
- Round 2, 2026-12-25, ebfea571: changes, 2 findings (a post holding the marker's letters could pass for a deleted account; `:allow_n_plus_one` with no reason). The server renders the marker only for Devise's `destroyed` notice; another tab taking that notice first leaves the queue on the phone, the safe side (I-183); the marker exposes nothing about the angler.
- Round 1, 2026-12-25, bfc0ea3d: changes, 3 findings (a refused account deletion cleared the queue; no e2e for criterion 4; `CI gate` red because XCUITest got no runner). Sign-out failures, Remove, the edited S2F-201 assertions, the budget and eight deliberate breaks were checked with no finding. An undo dropped at sign-out was left as an idea (I-184).

## Conflicts
Verdict: resolved. Merge 3c609656 (parents 229bb48e and main cd18eecd: PR 466 / S2F-220, and a records PR), then d4ccc24c for the script budget. Pushed, 2026-12-25. No textual conflict, no hand edit in the merge.
- Changed on both sides, git kept both: `docs/app_map.yml` (S2F-220: light and moon under spots; this card: waiting catches under the logbook), `e2e/journeys.spec.ts` (each side's journeys), `app/javascript/controllers/index.js` (`light-times` and `offline-waiting`, each registered once).
- No contradiction: S2F-220 adds a card to the spot page and reads no queue; this card's code is on the logbook, bite mode and sign-out.
- **Budget commit d4ccc24c** (only `script/bundle_budget.mjs`): `application.js` measured 165,790 B on the merge, so the limit goes from 165,600 to 165,800, under the judge's 165,938. main is 164,335 (S2F-220 added 238 to 164,097); this card adds 1,455 on top of that. 229bb48e alone was 165,590 as before. The comment now names both. 10 B are left.
- Checks on d4ccc24c: `bin/verify --fast` 3287 examples, 0 failures (64 pending); offline queue, client uuid and light-times specs 133, 0 failures; Vitest 483; `yarn budget`, `bin/app-map --check` and `bin/lint` pass; `bin/e2e` waiting catches, bite mode offline, light and moon: 50 passed, desktop and mobile. `CI gate` not yet read on this head.

Catch-up: not clean (`bin/catch-up-check` exit 1). Old base 0c253af5, old head 229bb48e, new main cd18eecd, new head d4ccc24c. Its reasons:
  - the new head differs from a plain merge of the old head and main in: script/bundle_budget.mjs
  - main changed app/javascript/controllers/index.js, which the card's diff touches
  - main changed e2e/journeys.spec.ts, which the card's diff touches
  - the card's diff of app/javascript/controllers/index.js differs after the catch-up
  - the card's diff of e2e/journeys.spec.ts differs after the catch-up
  - the card's diff of script/bundle_budget.mjs differs after the catch-up
  - (registry docs/app_map.yml changed on both sides: allowed)

History: 2026-12-25 merge fd798d6f (main 13624c0a, S2F-205), resolved, clean; its wrong "Refresh to see them" text was fixed in Dev round 4. 2026-12-25 merge 229bb48e (main 0c253af5, `work/` only), clean.

## QA
Verdict: pass

Round 2, 2026-12-25, head d4ccc24c on main cd18eecd. Every criterion was run again in Chromium against the real test server, at desktop (1280) and phone (Pixel 7) size. No blocking findings. `CI gate` had not finished on this head when this was written: it was waiting for XCUITest, and every other check that applies had passed.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Logbook lists the waiting catches | pass | Journey "the logbook lists them until they are sent"; unit "renders nothing when empty". Own runs: with `offline_catch_queue` off the card, the sending and the sign-out question still work. |
| 2. Expired session, terms, stale page | pass | Journey "an expired session keeps them..."; reasons unit tests. The withdrawn-terms run is round 1's. |
| 3. Refused catches | pass | Journey "a spot that is gone doesn't block the rest"; reasons unit tests. Own run: one deleted elsewhere, one good and one refused together give "1 couldn't send. 2 sent", and only the good one is added to the log. "Under review" and the other refusals against the real server are round 1's. |
| 4. More than 7 days ago | pass | Journey "one from more than 7 days ago..."; `catch_client_uuid_spec.rb` under all clocks. |
| 5. Sign-out and account deletion | pass | Journeys "signing out warns first...", "deleting the account...", "an account deletion that an expired session refused...", "a post cannot pass...", "signing out from a stale page..."; sign_out unit tests. |
| 6. Second angler on the phone | pass | Journey "a second angler on the phone never sees or sends them"; sender unit test. |

Extra checks for this round (temporary journeys, both viewports, not committed):
- **Deleted elsewhere, then sent again: pass.** The tap reached the server but its reply was lost; the catch was deleted from a second device; the phone sent it again from the logbook, bite mode and the spot page. Each time the server said `already_saved` and the queue emptied. The logbook says "1 sent. Refresh to see your logbook.", which is true. The catch did not come back on either device, also not when the same request was sent once more, nor when its spot had been deleted too.
- **Light card and waiting card in one visit: pass.** Moving between the spot page and the logbook with in-app links, both cards are right. With no signal, Back and Forward show both pages from the browser's memory: today and tomorrow in local time, and "2 catches waiting". A new link with no signal opens the browser's own offline page, the same with nothing waiting; nothing is lost and the two are still waiting afterwards. When the signal returns on the spot page they are sent from there, once each. With `spot_light_times` off there is no light card.
- **Bite mode: as before.** All 13 "bite mode offline" journeys pass at both sizes. With the flag off it is the old page and logs a tap.

Runs on d4ccc24c:
- `bin/e2e`, waiting catches, bite mode offline, light and moon, account deletion, sign-out: 54 of 54.
- Vitest 483 of 483. The request and service specs of this card, S2F-205 and S2F-220: 151 of 151, also with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
- `bin/verify --fast`: green (3287 examples, 0 failures, 64 pending). Browser specs from `bin/spec-for --list`: 47 of 47, including `native_app_variant_spec.rb:53`, which failed on this machine in round 1.
- `bin/tests-accompany-code`, `bin/app-map --check` and `yarn budget`: green.

Minor, not blocking:
1. If the catches are sent while another page is open, pressing Back shows the logbook as the browser remembered it: the card is gone and the sent catch is not in the list yet, with nothing saying to refresh. Opening the logbook again shows it. Nothing is lost.
2. Still open from round 1: an `invalid` catch says "Log it by hand" but has no link (as the card asks), and "Remove" does not look like a button (see `## Visual`). Round 1's "Refresh to see them" text is fixed.

Not checked: the iOS app itself (the card is `ios: false`), Safari, a real phone, a screen reader. The runs used a copy of the worktree at this head. No tests were added to the branch.

Screenshots: `/mnt/project-files/feature-loop-2026-12-23/S2F-202-qa/` (this round's start with `round2-`).

History: round 1, 2026-12-25, eb667975 on a2e98804: pass, three minor notes.

## Risk
Verdict: auto_merge

Round 4, 2026-12-26, head ff24a839 on main 904f3b9d. `bin/risk-score`: exit 0. It holds only once `CI gate` is green on this head.

- **Tier:** medium, 25 structural points (size 25: 21 files, 1254 lines). No other factor.
- **Changed-line coverage:** Ruby 100% as the script reports it (0 of 0 executable lines; the tier needs 90%). JavaScript, which the script does not count, measured in round 3 on the same code: lines 75 of 75, branch arms 98 of 98.
- **Gaps:** none.
- **Hard stops:** none. No raise.
- **Identity with round 3:** `git diff cd18eecd d4ccc24c` and `git diff 904f3b9d ff24a839` are byte-identical. ff24a839 has the same tree as a plain merge of d4ccc24c and 904f3b9d, and differs from d4ccc24c only under `work/`. `bin/catch-up-check`: clean.
- **Local specs:** not run again. The coverage in the worktree was written 2026-12-25 10:43 UTC on d4ccc24c (after S2F-220 came in), and no file outside `work/` has changed since. It is round 3's run: non-system, 6818 examples, 0 failures, 64 pending. System specs rest on CI. Vitest was 483 of 483.
- **CI on ff24a839** (01:43 UTC): `CI gate` **in progress**. No check has failed; most are still running. It was green on d4ccc24c.

History: round 1, 6ab2e3d8 on 69c80252: auto_merge/medium (25 points). Round 2, 229bb48e on 0c253af5: auto_merge/medium (25 points). Round 3, d4ccc24c on cd18eecd: auto_merge/medium (25 points), `CI gate` green.

## Privacy
- 2026-12-25 privacy-auditor on a2e98804..bfc0ea3d: 0 high, 0 medium, 4 low. No second angler sees or sends the first one's catches. LOW 1: "Delete account" that ends in a redirect to sign-in or to the terms clears the queue though nothing was deleted (sign_out.js:22-29), same as review finding 1, being fixed. LOW 2: entries stay on the phone after an expired session, a deletion from another device, or a lost sign-out reply; no age limit (I-183). LOW 3: a logbook tab left open still shows its own angler's card; accepted, criterion 2 needs it. LOW 4: tests for LOW 1 and a real stale-token sign-out.

## Visual
Verdict: pass

Round 1, 2026-12-25, branch eb667975 against main a2e98804. No breakage. One weak spot in the look, for an idea (below).

Covered:
- Default page list plus bite mode, `/menu`, `/users/edit`, `/catches/new` and `/spots/8`, desktop and Pixel 7 (30 shots; `offline_catch_queue`, `bite_mode` and `personal_bests` on). Main compared with itself: 30 of 30. Branch against main, twice: 30 of 30 both times.
- **Logbook with nothing waiting:** pixel for pixel main's at 360x640, 412x839, 768x1024 and 1280x800, light and dark, with catches and empty (16 of 16 files identical).
- **Logbook card:** one, one with advice, one refused, six mixed and 30 catches, at 360x640, 390x664, 412x839, 768x1024 and 1280x800, light and dark, web and the iOS variant (its user agent in Chromium). Also on an empty logbook, after Remove, and with text at 130% and 200% (360x640) and 200% (1280x800). Includes a made-up 44-letter species name, longer than any seeded one.
- **Bite mode:** 13 states of the waiting line at 360x640, 390x664, 412x839 and 1280x800, light and dark, web and iOS variant.
- **Flash messages:** signed out, account deleted, wrong password, main and branch.
- Most states were planted in the phone's storage. Waiting, sent, refused (`spot_gone`) and refreshed were also reached with real taps or the server's own answers at 360x640.

Differences:
- **intended:** the logbook card (criteria 1, 3, 4). Nothing leaves the card, is cut off or makes the page scroll sideways at phone width, enlarged text included. Long names wrap. The card goes away cleanly after the last Remove.
- **intended:** the new bite mode texts (criterion 3). All fit in two lines, none is cut off, and the first species button stays at the same height in all 13 states.
- **noise:** flash shots. The message has the same size, place and look. The page behind it differs in the angler count (25 or 26, from the test accounts deleted between runs), the scroll position on one phone shot, and faint pixels in the logo.

Not breakage, worth an idea:
- **"Remove" and "Log it by hand" do not look like buttons.** They are `m3-btn--tonal`, whose background is exactly the card's (light rgb(178, 223, 219), dark rgb(0, 105, 92)), so only indented bold text shows, in the colour of the species names. They work, are 40 px high and read well (6.8:1 light, 5.7:1 dark). Main already does this in the same card ("Dismiss" in `_share_recheck_note`, on purpose), so it is the app's present style and not a regression. Swapping to `outlined` or `text` is not a fix: their blue has 4.0:1 light and 3.8:1 dark here, under 4.5:1. It needs a small change to `.m3-next-step`, and `application.css` has 78 B left.
- With 30 catches at 360 px the card is about 2,500 px tall and Refresh is at its end, ahead of the logbook. Every row is reachable.
- At 360 px "AM"/"PM" often wraps alone to a second line. One waiting catch still reads "Reload this page to send them" (the card's own text).

Already on main, not from this card: at 768 px the top navigation makes the logbook scroll sideways (1032 px wide on both).

Not checked: the native iOS app and Safari (Chromium only), its own confirm dialog, map tiles (blocked here), a phone's own text-size setting (imitated by scaling every font size). Bite mode with enlarged text was left out (I-160).

Screenshots: `tmp/visual/S2F-202/` in the orchestrator's checkout (not in git): `own/` (branch), `own-main/` (main), `sheet-*.png` (overviews), `sheet-btn.png` (the two buttons, now and with the other styles).

## Release
- Merge: f1b168de7b0fa050fae3fb29ec79cab7ff87c6b9 (PR 462, head ff24a839), about 2026-12-26 02:20Z. Previous release (rollback target): v310 (904f3b9d).
- `CI gate` on main: success at 02:36:10Z (started 02:19:47Z), before Heroku released. XCUITest ran and passed; Playwright, RSpec, Vitest and most other jobs were skipped there as already passed on the PR.
- Heroku: v311, this commit, live 02:38:00Z.
- Post-deploy gate: passed, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51885126407 (26 curl checks, revision matched, /up/ready ok; 76 browser tests; finished 02:40:30Z).
- Sentry watch: healthy from 02:38:00Z to 03:09:23Z, four foreground windows (02:46:57Z healthy, 5 checks; 02:55:07Z healthy, 5; 03:03:17Z healthy, 5; 03:09:23Z healthy, 4). A read at 03:09Z found no issue seen in the last 35 minutes.
- `monitor.yml`: no run since the release (latest 2026-12-25 17:55Z, green).
- Undone: nothing. No rollback, no flag change. `offline_catch_queue` stays off.
- Not checked: JavaScript errors in anglers' browsers (the app sends none to Sentry and the post-deploy specs do not fail on a script error); the "Delete Account" button in production; a sign-out with catches waiting; the iOS app against production.
- Status: released
