---
id: S2F-231
title: Bite mode and catches sent later show the angler's own day and time too
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-216             # the work/ideas.md entry this came from
branch: card/S2F-231-bite-mode-and-waiting-catches-keep-the-zone
depends_on: [S2F-230]
touches_schema: false   # uses catches.caught_at_zone from S2F-230
ios: false
flag: catch_local_time
hard_stop: []
overlaps: [S2F-230]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, admin, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: 513
---

## Why
After S2F-230 the form knows the angler's time zone, but a bite mode tap doesn't, and neither does a catch that waited on the phone. An evening fish logged either way still shows the next day on its card (I-216). `offline_catch_queue` can't go past admins until this is fixed.

## Acceptance criteria
1. A fish tapped in bite mode in the evening in New York or Los Angeles shows that day on its card, and its edit form shows the time of the tap. This works with and without the offline queue.
   Verify: e2e: e2e/journeys.spec.ts "bite mode: a fish keeps the phone's time zone" (journeys and journeys-mobile) · integration: spec/requests/catch_local_time_spec.rb "bite mode stores the zone (page form, JSON)", "an evening tap shows its own day" (one example per zone)
2. A catch that waited on the phone, from the form or bite mode, has the same time and day in the logbook as it had while waiting, also on the days the clocks change. A form catch and a tap made in the same minute show the same time in the waiting card.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a simple catch waits and is logged once" (add the day on the card and the time on the edit form), "waiting catches: the form and bite mode show one kind of time" · integration: spec/requests/catch_local_time_spec.rb "a late catch keeps its zone (form, bite mode)" · unit: spec/javascript/offline_queue/sender.test.js "sends the zone with a form catch and with a tap" · unit: spec/javascript/offline_queue/reasons.test.js "shows the time in the catch's own zone", "both clock changes"
3. A missing or unknown zone never costs a fish or breaks the waiting card:
   - Catches already waiting on a phone when this ships are still sent, and read as before: a time without `Z` is UTC, and no zone is stored.
   - A zone the server doesn't know: the catch is saved without a zone.
   - A zone name the browser doesn't know: the waiting card shows that catch's time in the phone's zone, and still lists every other catch.
   Verify: integration: spec/requests/catch_local_time_spec.rb "a late catch without a zone is read as UTC", "a waiting catch with an unknown zone is saved" · unit: spec/javascript/offline_queue/queue.test.js "an entry without a zone is still listed, sorted and sent" · unit: spec/javascript/offline_queue/reasons.test.js "a zone the browser doesn't know falls back to the phone's zone"
4. With the flag off, or without JavaScript, bite mode sends no zone and works as today. A catch already waiting with a zone is still sent with it.
   Verify: integration: spec/requests/catch_local_time_spec.rb "flag off: bite mode carries no zone field", "flag off: a waiting catch keeps its zone" · unit: spec/javascript/controllers/offline_bite_controller.test.js "a tap without a zone field stores no zone"
5. The zone is in no JSON answer, web address, log or tally.
   Verify: integration: spec/requests/catch_local_time_spec.rb "bite mode answers and redirects never carry the zone" · e2e: e2e/journeys.spec.ts "bite mode: a fish keeps the phone's time zone" (after Change bait, the address has no zone)
6. The "Catch times" panel on `/admin` also shows, for the last 7 days, bite mode catches and catches sent late: how many, and how many have a time zone.
   Verify: integration: spec/requests/admin_spec.rb "catch times panel shows form, bite mode and sent late" · unit: spec/services/admin_metrics_spec.rb "catch_time_stats counts each catch once"

## Design decisions
- **Bite mode page:** with the flag on, each form that logs a fish (the species buttons and "Other species") has a blank hidden top-level `caught_at_zone`. Extend S2F-230's `catch-zone` controller to fill every blank zone field inside its element, and put it on the bite mode container. "Change bait" is a GET form and Undo logs nothing: neither gets the field.
- **Bite mode server:** `BiteModeController` passes `params[:caught_at_zone]` to the catch it builds, in both the page and JSON paths. S2F-230's model rule drops an unknown name. The time is still the server's now, or the phone's ISO time. Accept the zone whatever the flag.
- **On the phone:** one new field in the stored entry, `zone`. `offline_bite_controller` reads it from the tapped form's field, and `offline_catch_form_controller` from the form's hidden field. Without one the entry has no `zone`. Update the pinned list in `queue.test.js`: this adds to S2F-201's "final" list, under the judge's condition (b) for I-216.
- **Sending:** `caught_at_zone` goes in the request body only: inside `catch` for a form catch, top level for a tap, absent when there is none. `CatchesController` accepts it on create already.
- **Late times:** `ClientCatch.caught_at` doesn't change. A time without `Z` is UTC, also when a zone comes with it.
- **Waiting card:** `caughtAt` shows a time with `Z` in the entry's zone, or the phone's zone without one. `toLocaleString` raises a `RangeError` for a zone name the browser doesn't know: catch it and show the phone's zone instead. The entry keeps its zone and is sent with it; the server decides. A time without `Z` is shown as typed, as today. No other text changes.
- **Admin:** add `bite:, bite_zoned:, late:, late_zoned:` to `catch_time_stats`, still one aggregate query. A late catch counts only as late, so the three groups never overlap.
- After this card, `offline_catch_queue` and `catch_local_time` may both go past admins, as far as I-216 is concerned. The flag-rollout skill decides. Do not touch `docs/feature_flags.yml`: S2F-230 adds the final entry for both cards, and changing an existing entry is a `gate_integrity` stop.

## Out of scope
- Rewriting entries already on phones, or catches already logged.
- Any new text or time on the bite mode page.
- Hour-of-day patterns, a time zone setting, looking up a spot's zone (judge).

## Notes for the developer
- **Script budget:** a rough build of both cards measured 167,103 B, 3 B over the 167,100 B limit. Judge: the limit may go up to the measured size rounded up to 100 B, never above 167,300 B for both cards together (S2F-230, Design decisions).
- Files: `app/javascript/offline_queue/{queue,sender,reasons}.js`, `offline_bite_controller.js`, `offline_catch_form_controller.js`, `catch_zone_controller.js`, `bite_mode_controller.rb`, `bite_mode/show.html.erb`, `admin_metrics.rb`, `_catch_times.html.erb`.
- The species buttons must not move: hidden fields only, and run the "species buttons never move" journey.
- `client_uuid` rules, `angler_id`, undo and the order of checks (S2F-200, S2F-205) stay as they are.
- Don't put card files in the PR branch.
- Invariants: spot privacy (no spot name or coordinates on the phone), prosopite. `privacy-auditor` must run: the zone is a new field on the phone.

## Log
- 2026-12-28 refiner: created
- 2026-12-28 judge: revise (gate 1 round 1): 8 criteria against a cap of 6; editing an existing entry in docs/feature_flags.yml is a gate_integrity stop; a zone name the browser doesn't know must not break the waiting card
- 2026-12-28 refiner: revised (gate 1 round 1): 6 criteria, no test dropped; no edit to docs/feature_flags.yml; a zone name the browser doesn't know falls back to the phone's zone
- 2026-12-28 judge: approve (gate 1 round 2): all three round 1 fixes are in. Development starts once S2F-230 is merged

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/513, head `2e8846d74bdcae897d51bf9ce160f93d4df661f5`, on main `bd096826`.
- Quick checks, 2026-12-31, all pass: `bin/verify --fast` (3,972 examples, 0 failures, 64 pending), `bin/lint`, `yarn budget`, `yarn test` (601), `bin/app-map --check`, `bin/tests-accompany-code`, `bin/changed-lines-coverage` (Ruby 5 of 5, JS 17 of 17, every branch arm). The changed specs also pass with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. `bin/secret-scan` could not run (gitleaks isn't installed here).
- `CI gate`: still running at hand-off. Don't start gate 2 until it is green.
- `bin/e2e e2e/journeys.spec.ts -g "bite mode|catch time|catch form offline|waiting catches|season review|admin: dashboard"`: 102 passed, desktop and mobile, "the species buttons never move" included.
- Mutation: no file this card changes is a subject. `spec/requests/admin_spec.rb` belongs to the admin gate, so that subject was run: 3 of 3 killed.
- **Script size:** `application.js` is 167,207 B gzipped (main: 167,152). After trimming it was still 7 B over 167,200, so the limit is now 167,300 (measured size rounded up). Only that number changed. `application.css` is unchanged at 20,994 B.

Red first (before any app code):
- `bin/rspec spec/requests/catch_local_time_spec.rb`, 14 failures:
  - "bite mode stores the zone (page form, JSON)" and "a late catch keeps its zone (form, bite mode)" (6 examples): `caught_at_zone: nil`
  - "an evening tap shows its own day" (2): `expected "... Dec 27, 2026 ..." to include "Dec 26, 2026"`
  - "each form that logs a fish, and no other, has a blank zone field ...": `got: []`
  - "the zone field does not need the offline queue": `expected: "catch-zone" got: nil`
  - "the iOS app and a plain form store it too", "flag off: a waiting catch keeps its zone": `got: nil`
  - "the season page counts a tap and a late catch on their own day": `got: []`
- `bin/rspec spec/services/admin_metrics_spec.rb spec/requests/admin_spec.rb`, 4 failures: the `bite` and `late` keys and tiles are missing.
- `npx vitest run`, 12 failures: "stores exactly the agreed fields", "sends the zone with a form catch and with a tap" (`expected undefined to be 'America/Los_Angeles'`), "shows the time in the catch's own zone" (`'Jun 1, 2026, 2:00 AM'`), "both clock changes" (5), "a zone the browser doesn't know ...", "keeps and sends the zone of the form that was tapped", "fills every blank zone field and nothing else", "a local time is queued as its moment".
- `bin/e2e e2e/journeys.spec.ts -g "keeps the phone's time zone|one kind of time|a simple catch waits"`, 10 of 10 failed: zone fields `Array []`; edit form `Expected "2026-12-31T15:25" Received "2026-12-31T23:25"`.
- Green from the start, because they guard behaviour that must not change: "a late catch without a zone is read as UTC", "a late time without Z is UTC ...", "a waiting catch with an unknown zone is saved", "flag off: bite mode carries no zone field", "no JavaScript: ...", "bite mode answers and redirects never carry the zone", "the zone is filtered from the logs", "an entry without a zone is still listed, sorted and sent", "a tap without a zone field stores no zone".

For the reviewer:
- `catch_zone_controller.js` now fills every blank zone field of its form or element. The S2F-230 rule that a "When?" put back after Back is never overwritten is unchanged, and its tests pass untouched.
- Existing expectations changed on purpose: three in `offline_catch_queue_spec.rb` (the bite page's controller list), the pinned list in `queue.test.js`, the catch form test that said no zone is stored, and the admin panel's counts.
- "Without the offline queue" in e2e takes the `offline-bite` controller off the page, because the e2e app runs with all flags on. The real flag-off page is covered by the request specs.
- `privacy-auditor` must run: the zone is a new field on the phone.
- Files: `bite_mode_controller.rb`, `admin_metrics.rb`, `bite_mode/show.html.erb`, `_catch_times.html.erb`, `catch_zone`, `offline_bite` and `offline_catch_form` controllers, `offline_queue/{queue,sender,reasons}.js`, `script/bundle_budget.mjs`, `docs/app_map.yml`, and their specs.

## Privacy
- 2026-12-31 privacy-auditor, PR 513 at head `2e8846d74bdcae897d51bf9ce160f93d4df661f5` (against main `bd096826`): PASS. No findings (0 high, 0 medium, 0 low). Read only; specs not re-run.
- The zone leaves the phone only in POST bodies (`bite_mode/show.html.erb:45,57`, `offline_queue/sender.js:100,106`), never in DELETE, Change bait (GET), a redirect (`bite_mode_controller.rb` `respond_with_tally`), a JSON answer or the tally. Logs and Sentry: filtered parameter (`filter_parameter_logging.rb:33`); Sentry collects no request body or query values here.
- `/admin` shows counts only (`admin_metrics.rb:74-81,411-415`, `_catch_times.html.erb`).
- Other anglers: no zone name and no coordinates; more catches (bite mode, sent late) now show their day in the catch's zone on the views S2F-230 already covers. Date only.
- Sign-out and account deletion: `sign_out.js` and `Queue#clear` unchanged; they remove the whole entry, zone included.
- `spot_id` stays owner-scoped (`current_user.spots`, `ClientCatch.spot!`), `angler_id` is only compared with `current_user.id`.
- Known and open: I-262 (privacy policy sentence, before the flag goes past admins).

## Review
Round 1, 2026-12-31. Head `2e8846d74bdcae897d51bf9ce160f93d4df661f5`, base and merge base `bd096826ba220119f6f39a6777201448964063c9`.

Verdict: changes

1. `script/bundle_budget.mjs:36-40`: the `application.js` limit goes from 167,200 to 167,300 B with no reason in the file's comment. The judge allowed the raise on that condition: "Give the reason in the file's comment, as earlier raises did" (S2F-230, Design decisions, which this card points to). The comment now ends at S2F-233's +100, so it no longer explains the number under it. The reason is only in the commit message and the PR text. Done: one more sentence there, for example "+100 for S2F-231, which adds 55 B (bite mode and waiting catches keep the angler's zone)". The number itself is right: measured 167,207 B, rounded up, at the ceiling. No other change is needed.

Optional:
- `app/javascript/controllers/catch_zone_controller.js:13`: the reflowed comment has one over-long line.

Checked, in a scratch copy with its own database, Redis database and ports:
- Criteria 1 to 6 are implemented and tested. The four changed request/service spec files plus `bite_mode_spec.rb`: 355 examples, 0 failures. Vitest: 601 pass. Playwright: 74 of 74, desktop and mobile (bite mode offline, waiting catches, catch form offline, catch times, season review, "the species buttons never move"). `yarn budget` and `bin/app-map --check` pass.
- Red first: with main's `app/` and `script/` under the new specs, 21 Ruby and 12 Vitest examples fail, for the right reasons. The failing-spec commit `127392e8` comes before the code commit `92067bbc`.
- No fish lost or doubled: UUIDs, storage, removal, undo, the order of checks and `ClientCatch.once` are unchanged; the entry only gains `zone`. The lost-reply, two-tab, expired-session and undo journeys pass.
- "When?" put back after Back: still not overwritten. Three hand mutations of that logic in `catch_zone_controller.js` each fail existing S2F-230 tests, which the diff doesn't touch. The Back journey passes on both viewports.
- Entries from the current release (no `zone`, with or without `Z`) are listed, sorted and sent, with no zone field.
- Unknown zones: the server saves the catch without one, also for a 5,000-character name, a hash or an array. The browser falls back to the phone's zone, still lists the other catches and keeps the entry's zone.
- Expectations changed on purpose are all justified: the bite page's controller list (three examples), the pinned list in `queue.test.js`, the form test that said no zone is stored (replaced by stricter ones), and the admin counts (`eq` became `include` in two examples, with the full set pinned by `eq` in the new ones).
- `docs/feature_flags.yml`, `.github/`, `script/ci/` and migrations are untouched. Nothing is out of scope. No check is disabled.

CI: `CI gate` on this head had not finished when this was written, so it is not a pass. Gate 2 needs it green on the new head. The `privacy-auditor` result is in its own section above.

Review-only principles: 1 ok (the zone is only on the angler's own phone, in the request body and on their own row; no answer or address has it); 2 n/a; 3 n/a (none added); 4 n/a; 5 ok (no new failure path); 6 n/a; 7 ok; 8 n/a; 9 ok (the examples green from the start guard behaviour that must not change, and are listed in Dev); 10 n/a; 11 ok (hidden fields; journeys on both viewports); 12 ok.

## Visual
Round 1, 2027-01-01. Head `2e8846d74bdcae897d51bf9ce160f93d4df661f5` against main `bd096826ba220119f6f39a6777201448964063c9`, same seeded database, all flags on, phone zone America/Los_Angeles. Compared twice, same result both times.

Verdict: pass

Covered:
- Card pages, desktop (1280) and phone (Pixel 7, 412), light and dark, no pixel difference allowed: bite mode (one-line and long spot name; before a tap, two taps waiting, both drawers open), the waiting catches card (a form and a bite mode entry; then six entries with an unknown zone, a time without `Z`, one too old, one with its spot gone), the catch form (closed, details open, saved on the phone), the logbook, a catch's edit form, the Catch times panel. Bite mode also with `catch_local_time` and `offline_catch_queue` off.
- Key pages, desktop and phone, light only, standard 1% tolerance: `/`, `/discover`, feed, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/catches/new`, `/spots/510`, `/admin`.

Bite mode: every button has the same position and size as on main, and none moves between the first view and two taps waiting. The four zone fields are hidden, take no room and are filled in.

Differences:
1. `/admin`, Catch times panel, all four variants: **intended** (criterion 6, "also shows, for the last 7 days, bite mode catches and catches sent late: how many, and how many have a time zone"). Four new tiles and a longer hint. Desktop: five tiles, then two; phone: two per row. The two "with a time zone" labels wrap to two lines; nothing is clipped, no sideways scroll, readable in dark. `/tmp/visual/S2F-231/s231/results-branch2/s231-admin-catch-times-*/`
2. `/admin` below that panel: **intended**, pushed down 156 px (desktop) and 293 px (phone) by the taller panel. The remaining differences there are one-pixel rounding; the sampled rows have the same content. `/tmp/visual/S2F-231/results/visual-admin-admin-admin-{desktop,mobile}/`

No other page differs. Breakages: none.

Limits: map tiles are blocked here, so maps were masked. A catch whose zone differs from the phone's was not captured (the browser tests cover its text).

Already on main, not this card: in the catch form, the Trophy Case hint is split into three narrow columns around its link, worst on a phone.

## QA
Round 1, 2027-01-01. Head `2e8846d74bdcae897d51bf9ce160f93d4df661f5`, against main `bd096826`.

Verdict: pass

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | A bite mode tap shows its own day and time | pass | Own browser runs, phone and desktop: taps just before and after midnight on New Year in 7 zones and around both 2027 clock changes in New York and Los Angeles. Card, edit form and stored zone are right, with and without the offline queue, and in the iOS variant's pages. Journeys "bite mode: a fish keeps the phone's time zone" pass. |
| 2 | A waiting catch keeps its time and day | pass | Same runs: a waiting tap and a waiting form catch show the same time in the waiting card, and that time and day once sent, also in both 1:30 AMs, and when the phone is in Tokyo by then. The two named journeys pass. |
| 3 | A missing or unknown zone costs no fish | pass | Entries stored by main's own pages and scripts, then sent by this code: listed as on main, saved with no zone, same minute. Browser zone `Mars/Olympus`, `Etc/Unknown`, blank, missing and 3,000 characters: all 4 catches listed and saved. The server knows all 423 zone names tried. |
| 4 | Flag off or no JavaScript: as before | pass | All four combinations of `catch_local_time` and `offline_catch_queue`, real servers. An entry already waiting with a zone is sent with it in each. No JavaScript: request spec only. |
| 5 | The zone is in no answer, address, log or tally | pass | Every address and every HTML, stream and JSON answer in the matrix, Undo and Back runs was searched for the zone: none. Change bait and Undo carry none. Server log: always `[FILTERED]`. |
| 6 | Catch times panel on `/admin` | pass | One form catch, two taps (one without a zone) and one late catch raise the tiles by 1/1, 2/1 and 1/1. No names or zones; fits a phone. Anglers and signed-out visitors are refused. |

- Neighbours, all pass on both viewports: two tabs (each fish sent once), sign-out with catches waiting (dismiss keeps them, accept clears them, zone included), Undo of a waiting and a saved fish, Change bait, Back by Turbo and by full page load. The season page counts tapped, form and late catches in the right year and month on both sides of New Year.
- After a Turbo Back the catch form opens with the time now, not the one typed; after a full page load the typed time is kept. This card doesn't change that logic (read in the diff, not run on main).
- Gates: `bin/verify --fast` 3,972 examples, 0 failures, 64 pending; `yarn test` 601 pass; `yarn budget` ok (application.js 167.2 of 167.3 kB); `spec/system/catches_spec.rb` 18 pass. The four changed Ruby spec files: 302 examples, 0 failures, with each of utc-midnight, month-end, year-end and leap-day. Journeys (bite mode, catch time, catch form offline, waiting catches, season review, admin, iOS app variant): 106 passed.
- `bin/spec-for` was not run by itself: `bin/verify --fast` ran the mapped specs, and the one mapped browser spec was run separately.
- `CI gate` is green on this head. No mutation subject is touched; eight faults put in by hand each failed a named example.
- Method: a scratch copy of this head with its own database, Redis database and ports. The server's and the browser's clocks were moved for the date cases. Nothing committed; no tests added to the branch.
- Screenshots: `/tmp/qash/admin-journeys-{desktop,mobile}.png`, `/tmp/qash/bite-*.png`. Scenarios: `/tmp/qash/qa.spec.ts`.
- Left for the developer: only the reviewer's comment line in `script/bundle_budget.mjs`.
