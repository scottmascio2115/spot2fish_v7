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
