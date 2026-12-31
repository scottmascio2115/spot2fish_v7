---
id: S2F-230
title: The catch form opens in the angler's own time, and catch dates show their own day
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-216             # the work/ideas.md entry this came from
branch: card/S2F-230-catch-times-in-the-anglers-zone
depends_on: []          # Judge 2026-12-28: no longer waits for S2F-074 (PR 488, parked at needs_scott); see "Order with S2F-074"
touches_schema: true    # one nullable column: catches.caught_at_zone
ios: false
flag: catch_local_time
hard_stop: []
overlaps: [S2F-074, S2F-231]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, frontend, spot-privacy, admin, test]
attempts: { review: 1, qa: 1, tests: 1, conflicts: 0, refine: 1 }
risk: red/high
pr: 490
---

## Why
"When?" opens in UTC for every angler (I-216). Checked against the code on 2026-12-28: at 8:14 PM on Dec 26 in Los Angeles the form's value is `2026-12-27T04:14`. Left alone, the catch card says Dec 27. Corrected to 8:14 PM, the stored time is 8 hours too early. The catch must be stored at the right moment and shown on the angler's own day.

## Acceptance criteria
1. On a phone in New York or Los Angeles, "When?" opens at the phone's own date and time. Left alone or changed, the catch is stored at that moment in that zone, and its card shows that day. An 8:30 PM catch never shows the next day.
   Verify: e2e: e2e/journeys.spec.ts "catch time: an evening catch keeps its own day (New York, Los Angeles)" (journeys and journeys-mobile) · integration: spec/requests/catch_local_time_spec.rb "stores an evening catch at the right moment and shows its day" (one example per zone) · unit: spec/javascript/controllers/catch_zone_controller.test.js "opens in the phone's zone", "keeps a time typed before the controller connects", "a page brought back with Back is not converted twice"
2. The phone and the server read a typed time as the same moment:
   - Clock changes, in both zones: a time in the repeated hour (Nov 1 2026, 1:30 AM) is the first of the two; a time in the skipped hour (Mar 8 2026, 2:30 AM) becomes 3:30 AM.
   - With `offline_catch_queue` on as well, a catch saved from the form without signal is stored at the right moment, and the cleared form shows the phone's current time.
   Verify: e2e: e2e/journeys.spec.ts "catch form offline: a simple catch waits and is logged once" (it already runs in Los Angeles; its time checks change) · unit: spec/services/catch_time_spec.rb "reads the repeated hour as the first", "moves a skipped time an hour on" · unit: spec/javascript/controllers/offline_catch_form_controller.test.js "reads both clock changes as the server does", "a local time is queued as its moment", "an empty When? is still not queued", "the cleared form shows the phone's time"
3. Saving again never shifts a time:
   - A refused save comes back with the time the angler sent, and saving again stores that time. If "When?" was sent empty, the form comes back with the current time in the accepted zone, and saving that stores the current moment.
   - The edit form shows the time in the zone the catch was logged in, whatever zone the phone is in now. Saving without touching "When?" leaves the stored time exactly as it was, seconds included. A changed time is read in the catch's own zone.
   Verify: e2e: e2e/journeys.spec.ts "catch time: a refused save keeps the time", "catch time: editing from another time zone changes nothing" · integration: spec/requests/catch_local_time_spec.rb "a refused save shows the time as sent, in its zone", "a refused save with an empty When? shows the current time in the accepted zone", "an edit that leaves When? alone keeps caught_at (zoned, old, the repeated hour)", "a changed time is read in the catch's zone"
4. Without a zone, everything works as today, and a zone already stored keeps working:
   - A catch logged before this card is read and shown in UTC, never rewritten.
   - Without JavaScript, or when the zone is missing or unknown to the server, the catch saves with no zone and its time is read as UTC. A bad zone never causes an error or a refused save.
   - With the flag off, a new form is today's form. Catches that already have a zone keep showing and editing in it, and a form opened before the flag went off still saves the right moment.
   Verify: integration: spec/requests/catch_local_time_spec.rb "a catch without a zone is read and shown as before", "no JavaScript", "an unknown zone is dropped", "flag off: today's form, zoned catches still right", "flag off: a form opened earlier is read in its zone" · unit: spec/models/catch_spec.rb "local_caught_at without a zone is UTC" · unit: spec/services/catch_time_spec.rb "accepts only IANA names", "knows the old names browsers still send"
5. Every other place that shows a catch date uses the catch's own zone: Your species, the personal best notice, What works here (best months, personal best, last catch), the catch picker on the spot form, the shared catch page and its description, and the win-back email.
   Verify: integration: spec/requests/catch_local_time_spec.rb "every place a catch date shows uses its own day" (one example per place) · unit: spec/services/spot_patterns_spec.rb, spec/services/personal_bests_spec.rb, spec/services/personal_bests/announcement_spec.rb, spec/services/catch_share_spec.rb, spec/services/winback_recap_spec.rb "in the catch's own zone" (month end, evening)
6. The zone itself stays private. No other angler, signed-out visitor, JSON answer or log can show it. `/admin` shows counts only, never which zones: for the last 7 days, catches from the form, how many have a time zone, and the share.
   Verify: e2e: e2e/journeys.spec.ts "admin: dashboard, analytics, reports queue; everyone else is refused" (panel visible) · integration: spec/requests/catch_local_time_spec.rb "the zone is on no page others see and in no JSON answer" (feed, discover, profile, catch page, /c/ page, spot page) · integration: spec/sentry/request_reporting_spec.rb "the zone never reaches Sentry" · integration: spec/requests/admin_spec.rb "dashboard shows the catch times panel, counts only" · unit: spec/initializers/filter_parameter_logging_spec.rb "filters caught_at_zone" · unit: spec/services/admin_metrics_spec.rb "catch_time_stats"

## Design decisions
**Storage**
- One migration: `catches.caught_at_zone`, `:string`, nullable, no default, no index, no backfill. Use `with_lock_retries` and `if_not_exists:` as in `20261223100000`. Add `'caught_at_zone' => nil` to `NEW_COLUMNS['catches']` in `script/upgrade_path/verify_data.rb`.
- `caught_at` stays the moment, in UTC. Ordering, the 12-hour windows and the personal best tie-break don't change.

**One place for the rules:** new `app/services/catch_time.rb`.
- *Which zones count:* only names `TZInfo::Timezone.get` knows. Rails' own names ("Eastern Time (US & Canada)") don't count. `Catch` applies this with `normalizes :caught_at_zone`, so an unknown name becomes nil for every writer.
- *Old names:* browsers still report 18 old names, among them `America/Indianapolis` and `America/Louisville`. On Ubuntu 24.04 (production's stack is heroku-24) these are in the separate `tzdata-legacy` package, which this machine has and production may not. Map them to their current names in a constant and look there first; store the current name. The list: Africa/Asmera, America/Buenos_Aires, America/Catamarca, America/Cordoba, America/Godthab, America/Indianapolis, America/Jujuy, America/Louisville, America/Mendoza, Asia/Calcutta, Asia/Katmandu, Asia/Rangoon, Asia/Saigon, Atlantic/Faeroe, Europe/Kiev, Pacific/Enderbury, Pacific/Ponape, Pacific/Truk. Add no gem.
- *Reading:* a value in the field's own format (`YYYY-MM-DDTHH:MM`, seconds optional) with a known zone is parsed in that zone. Anything else goes to Rails as today, so an ISO time with `Z` stays that moment.
- *Showing:* `Catch#local_caught_at` is `caught_at` in the catch's zone, or UTC without one. Every place in criterion 5 uses it, for every viewer and whatever the flag. Keep each place's date format.

**The form**
- With the flag on, a fresh form (`new` only) carries a blank hidden `catch[caught_at_zone]` with a new `catch-zone` Stimulus controller. The controller fills in `Intl.DateTimeFormat().resolvedOptions().timeZone` and turns the server's opening time (UTC) into phone time. If the field already has a value or the browser gives no zone, it does nothing.
- It changes the `value` *attribute* of "When?", never the property. A time already typed then stays, and Turbo's copy of the page after Back is right.
- A refused save renders the hidden field with the accepted zone and without the controller. An empty (or unreadable) "When?" leaves `caught_at` nil, and the field then shows `Time.current` in that zone, never in UTC next to a real zone; without an accepted zone it is UTC, as today. A refused edit does the same in the catch's stored zone. The edit form has no zone field: `update` never accepts a zone and uses the stored one.
- On `update`, when the submitted text equals what the form showed for the stored catch, drop `caught_at` from the params. That keeps the seconds and the second 1:30 AM. The rule is on the server, so it works without JavaScript and for old catches.
- The flag is read only when a new form is rendered. `create` accepts a zone whatever the flag, or a form opened before the flag went off would save hours off.
- No label naming the zone, and no new text on the form.

**With the offline queue (only what this card would otherwise break)**
- When the form has a zone, `simpleCatch` turns "When?" into its moment (`toISOString()`, with `Z`) before the age check and stores that. The server and `timeOf` read it correctly already, and the waiting card then shows phone time. Check for an empty "When?" first: `toISOString()` raises on an invalid date.
- When the form has a zone, `lost()` resets "When?" to the phone's time, not UTC. Share the formatting with the `catch-zone` controller.
- The zone is not kept on the phone yet (S2F-231), so until then such a catch is right to the minute, but its card shows the UTC day.

**Accepted**
- Opening the form in the second 1 AM hour in November stores one hour early if left alone: the field cannot say which 1:30 it means.
- If the phone changes time zone while the form is open and the signal is gone, the time is read in the new zone.

**Admin and flag**
- `AdminMetrics#catch_time_stats` returns `{ form:, form_zoned:, form_pct: }` from one aggregate query over `personal_bests_catches`, last 7 days by `created_at`. "From the form" means not `sent_late` and `logged_via` not `bite_mode` (nil counts as form). New partial `_catch_times.html.erb`, section id `catch-times`, after `late_catches`, shown at every flag stage.
- Add this entry to `docs/feature_flags.yml` exactly as written. It is final and covers both cards: S2F-231 must not touch the file, because changing an existing entry is a `gate_integrity` stop. Only `added` may change, to the ship date. Change nothing else in the file.

```yaml
  catch_local_time:
    added: "2026-12-28"
    summary: Catch times follow the angler's own time zone, on the catch form (S2F-230) and in bite mode and catches sent later (S2F-231). Off gives the old UTC form; catches that already have a zone keep it.
    class: ui
    code:
      - app/services/catch_time.rb
      - app/models/catch.rb
      - app/controllers/catches_controller.rb
      - app/controllers/concerns/catch_form_from_phone.rb
      - app/controllers/bite_mode_controller.rb
      - app/javascript/controllers/catch_zone_controller.js
      - app/javascript/controllers/offline_*_controller.js
      - app/javascript/offline_queue/**
      - app/views/catches/**
      - app/views/bite_mode/**
      - app/views/spots/_patterns.html.erb
      - app/views/spots/_form.html.erb
      - app/views/winback_mailer/**
      - app/services/spot_patterns.rb
      - app/services/personal_bests.rb
      - app/services/personal_bests/**
      - app/services/catch_share.rb
      - app/services/admin_metrics.rb
      - app/views/admin/dashboard/_catch_times.html.erb
    metric: /admin Catch times panel, the share of catches with a time zone (the form from S2F-230, bite mode and sent late from S2F-231). Stay at admins until S2F-231 is released.
```

**Order with S2F-074 and script budget (rulings of 2026-12-28)**
- Judge: this card may go before S2F-074. PR 488 stays unmerged at `needs_scott`, so this is the one schema card in flight. If S2F-074 is ready to release first, it goes first and this card catches up. Never release both in one deploy or one watch.
- Judge: name the migration `20261228090000`: newer than main's `20261225100000` and older than S2F-074's `20261228100000`, so S2F-074 can keep its own version.
- Judge: the rollback baseline stays at 954fc19c / 20260705222036. Do not touch `db/rollback_safety.yml`, `script/rollback_safety/`, `script/rollback_safety.rb`, `spec/migrations/rollback_roundtrip_spec.rb` or `DEPLOYED_SHA`. The round trip picks up the new migration by itself, as for S2F-200 and S2F-221. `trip_emails` stays in `db/schema.rb`.
- Judge: only if S2F-074 is merged first: catch up; give this migration a version newer than main's; keep the baseline S2F-074 set; add `catches.caught_at_zone` to the round trip's seed, `droppable_values` and expected rolled-back state. Migrations, review and QA then run again.
- Judge: the `application.js` limit may go up. Trim this feature's own code first, then raise only that number, to the measured size rounded up to the next 100 B, never above 167,300 B for S2F-230 and S2F-231 together. Give the reason in the file's comment, as earlier raises did. More comes back to the judge. No other limit moves.

## Out of scope
- Bite mode's zone, the zone in the offline queue, and the waiting card's text (S2F-231).
- Changing or guessing the zone of old catches.
- Hour-of-day patterns, a time zone setting for the angler, looking up a spot's zone (judge).
- Other dates: trips, posts, bite reports, light times.

## Notes for the developer
- **Script budget:** `application.js` is 166,900 B of 167,100 B. A rough build of this card measured 167,072 B, so 28 B were left. The judge's ruling is in Design decisions.
- Places that show a catch date today: `catches/_catch.html.erb:18`, `catches/_species_summary.html.erb:22`, `spots/_patterns.html.erb` (23, 27), `spots/_form.html.erb:79`, `winback_mailer/recap.html.erb:26`, `CatchShare#caught_on`, `PersonalBests::Announcement#line`, `SpotPatterns#best_months` and `#last_caught_at`.
- Two of them read plucked columns, not records: `PersonalBests#species_summary` (add `ranked.caught_at_zone`) and `SpotPatterns::COLUMNS`. Give their rows a ready local time, so views never hold the zone. "Today" in What works here means today in the last catch's zone.
- "When?" is an `md-outlined-text-field`, not an `<input>`.
- Add an anchored `/\Acaught_at_zone\z/` to `config/initializers/filter_parameter_logging.rb`.
- Vitest time zones: see `offline_catch_form_controller.test.js` (`process.env.TZ`, with a check that the offset isn't 0). Playwright: `signedInPage(browser, angler, { timezoneId })`. For evening cases type yesterday 8:30 PM; the server clock is real.
- Run the request specs under the four `SPEC_CLOCK` values.
- Add new files to `docs/app_map.yml`. Don't put card files in the PR branch.
- Invariants: own-spot rule in `catch_params`, spot privacy, prosopite. Skipper prompts contain no catch data today; keep it that way. The zone hints at where an angler is, so `privacy-auditor` must run on this card. It should also look at others seeing the catch's own day instead of the UTC day: no time or zone is shown.

## Log
- 2026-12-28 refiner: created
- 2026-12-28 judge: revise (gate 1 round 1): 11 criteria against a cap of 6; a refused save with an empty "When?"; the flag entry must be final here. May go before S2F-074; application.js ceiling 167,300 B for both cards (Judge lines added, open question closed)
- 2026-12-28 refiner: revised (gate 1 round 1): 6 criteria, no test dropped; empty "When?" on a refused save; final flag entry for both cards
- 2026-12-28 judge: approve (gate 1 round 2): all three round 1 fixes are in; the flag entry passes the new-entry rule. Branch from main after S2F-232 is merged

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/490, head `a81bf04e`, from origin/main b3502a5. S2F-232 (PR 489) was still not on main at hand-off, so it isn't merged in and `Brakeman + bundle-audit` is expected to be red.
- Review round 1, answers:
  1. The blog filter flake (`e2e/pages.spec.ts:208`) is idea I-261. Nothing about the test was changed here. The push of `a81bf04e` starts a fresh run.
  2. Fixed in `CatchTime`. `read` and `local` now look the zone up the same way (`zone_name`), so a stored zone the server no longer knows is read in UTC, as the form showed it, and nothing raises. The catch keeps its stored name.
- Round 1 checks (2026-12-28, on this code): `bin/verify --fast` passed (4,777 examples, 0 failures, 64 pending, 447 Vitest), `bin/lint`, `bin/app-map --check` and `bin/tests-accompany-code` passed; the time service, request and catch model specs pass under the four clocks (73 examples each). Not run again: `bin/e2e`, `bin/changed-lines-coverage`, `bin/mutation-test`. `CI gate` on `a81bf04e`: not waited for.
- Before review, on `bf14eef1` (2026-12-28): `bin/rubocop`, `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`, `bin/changed-lines-coverage` (Ruby 49/49 lines, 18/18 arms; JS 9/9, 12/12), `yarn test` 574 passed, `bin/mutation-test --subject app/models/catch.rb` 10/10 killed. Mapped specs without browser specs: 7,680 examples, 23 failures, all in `spec/upgrade_path/verify_data_spec.rb` (its fixture lacked the new column); fixed, and that file passes. I did not run that whole set again, nor `bin/verify --fast` as one command.
- `CI gate` on `bf14eef1`: red (bundle-audit, and the flake I-261).
- Clocks: the changed specs pass under `utc-midnight`, `month-end`, `year-end` and `leap-day` (472 examples each).
- `bin/e2e`, desktop and mobile: "catch time" (4 journeys), all "catch form offline", the admin journey and the smart catch form, 36 passed; after the last refactor "catch time", "a simple catch waits", admin and logbook, 26 passed.
- `application.js`: 167,092 B gzipped (166,900 on main, +192). Under the 167,100 limit, so the limit is not raised. 8 B are left, so S2F-231 needs a raise (ceiling 167,300).

Red first (commit `789df04`, before any app code):
- `bin/rspec spec/services/catch_time_spec.rb`: `NameError` (no `CatchTime`)
- `bin/rspec spec/requests/catch_local_time_spec.rb`: `expected: "2026-12-26T20:44" got: "2026-12-27T04:44"` (refused save), and no `caught_at_zone` on `Catch` for the rest
- `bin/rspec spec/models/catch_spec.rb spec/services/{spot_patterns,personal_bests,catch_share,winback_recap}_spec.rb spec/services/personal_bests/announcement_spec.rb`: `undefined method 'caught_at_zone='`, `'local_caught_at'`, `'last_caught_today?'`
- `bin/rspec spec/services/admin_metrics_spec.rb spec/requests/admin_spec.rb`: no `catch_time_stats`, no `#catch-times`
- `bin/rspec spec/initializers/filter_parameter_logging_spec.rb`: `got: "caught_at_zone" => "America/New_York"`
- `bin/rspec spec/migrations/add_caught_at_zone_to_catches_spec.rb`: `db/migrate/*_add_caught_at_zone_to_catches.rb is missing`
- `yarn test catch_zone_controller.test.js`: `Failed to resolve import ".../catch_zone_controller.js"`
- `yarn test offline_catch_form_controller.test.js`: 7 failed, for example `expected [ '2026-06-01T09:41' ] to deeply equal [ '2026-06-01T02:41' ]`
- `bin/e2e e2e/journeys.spec.ts -g "catch time:"`: `"When?" is not the phone's own time`, received 28747308 ms (8 h) and 17947303 ms (5 h)
- `bin/e2e ... -g "a simple catch waits"`: `Expected: < 180000 Received: 28749752`; admin journey: `#catch-times` not found
- Finding 2 (its own commit, before the fix): `bin/rspec spec/services/catch_time_spec.rb spec/requests/catch_local_time_spec.rb`: 2 failures, both `TZInfo::InvalidTimezoneIdentifier: Invalid identifier: Gone/Zone`, from `CatchTime.read` and from the PATCH through `CatchFormFromPhone#read_when`
- Not red first: `spec/sentry/request_reporting_spec.rb` "the zone never reaches Sentry" (nothing sent a zone yet) and the few examples that pin today's behaviour. They guard, they don't prove.

For the reviewer:
- The reading rule is `CatchTime.moment`, not `Time.zone.parse`. Rails takes the "daylight" one of a repeated hour, which is the second in Ireland, and always moves a skipped time by a full hour. This takes the first, and moves by as much as the clocks did, like a browser.
- The time and zone params are in `CatchFormFromPhone` (`new_catch_params`, `changed_catch_params`): `CatchesController` was over the class length limit.
- `spec/requests/admin_spec.rb`: the What works here panel now follows Catch times, so one existing order assertion changed. `e2e` "a simple catch waits" changed its time checks, as the card says.
- The hidden zone field has `autocomplete="off"`, so a browser that restores a form does not bring the zone back next to a UTC time.
- `privacy-auditor` must run (card).

Files: `app/services/catch_time.rb`, `catch_zone_controller.js`, `_catch_times.html.erb`, the migration and `db/schema.rb` (new); `catch.rb`, `catches_controller.rb`, `catch_form_from_phone.rb`, `offline_catch_form_controller.js`, `spot_patterns.rb`, `personal_bests.rb`, `announcement.rb`, `catch_share.rb`, `admin_metrics.rb`, the views of criterion 5, `filter_parameter_logging.rb`, `verify_data.rb`, `docs/app_map.yml`, `docs/feature_flags.yml`; specs as in the PR.

## Review
Verdict: approve

History: round 1 (2026-12-28, head `bf14eef1`): changes, 2 findings (an e2e flake with no idea of its own; a 500 when editing a catch whose stored zone the server lost).

Diff identity: same (third catch-up, 2026-12-28), so the approval stands for head `25e69e2d681fbf69d85860810862bf18c561712e`.
- old base `27c683c8d5f898b22e98346b81553f7cdf4d13cf`, old head `b7a610a50785b43f478f99b971a19e5f14c5b457`, new main `f441ef7a4b07c48846218ee9f9619825e4ff6d56`, new head `25e69e2d681fbf69d85860810862bf18c561712e`.
- `bin/catch-up-check`: exit 0, clean. Compared by hand too: the two diffs are the same in all 44 files (`index` lines ignored). None of the files `main` brought in is one the card changes.
- **CI:** `CI gate` was still running on `25e69e2d` at the last look, waiting for `XCUITest` (queued); every other check that ran is green. Not a pass yet: it must be green before release.

Earlier catch-up: Diff identity: same (second catch-up, 2026-12-28), so the approval stood for head `b7a610a50785b43f478f99b971a19e5f14c5b457`.
- old base `f7aa08000e0b3cc48967b5f1782585abc6eddd25`, old head `8da05fa575b534e789ff0505508ce5704cf7e59b`, new main `27c683c8d5f898b22e98346b81553f7cdf4d13cf`, new head `b7a610a50785b43f478f99b971a19e5f14c5b457`.
- `bin/catch-up-check`: exit 0, clean. Compared by hand too: the same diff for every file (`index` lines ignored), and the same added and removed lines in `docs/app_map.yml`.
- **Test-only commit `8da05fa5`, read in full, no finding:** `spec/requests/catches_spec.rb` +31, the only file changed since `30331125`. Two `PATCH /catches/:id` examples through the real controller, no stubs, nothing removed or loosened: "When?" sent as shown keeps the stored seconds while another field is saved, and a changed one is read in the catch's zone. By reading, both fail without the change. Not run by me; `RSpec (non-system)` is green on the new head.
- **CI:** `CI gate` is green on `b7a610a5`. This replaces the CI notes of the earlier rounds below.

Earlier catch-up: Diff identity: same (catch-up, 2026-12-28), so the round 2 approval below stands for head `303311252cd0fb665552b623b94b67fc2cb2d83b`.
- old base `b3502a5355f4bd916fe5d63020d1e8d6dd029d59`, old head `a81bf04ebfed0ff66cfe6a276cafe03d4ee64e3f`, new main `f7aa08000e0b3cc48967b5f1782585abc6eddd25`, new head `303311252cd0fb665552b623b94b67fc2cb2d83b`. This spans both catch-up merges.
- `bin/catch-up-check`: exit 0, clean. Compared by hand too: every file but `docs/app_map.yml` has the same diff (`index` lines ignored), and that file has the same added and removed lines. The card's app, config and migration changes were read again at the new head.
- CI on the new head: `Brakeman + bundle-audit` is now green; `CI gate` was still running at the last look, so it is not a pass yet. It must be green before release. This replaces the CI paragraph below, which is about `a81bf04e`.

Round 2 (2026-12-28): head `a81bf04ebfed0ff66cfe6a276cafe03d4ee64e3f` on main `b3502a5355f4bd916fe5d63020d1e8d6dd029d59` (also the merge base). Read in full: the delta since `bf14eef1` (3 files, +29/-7) and every use of the stored zone at the new head. The rest of the diff is unchanged since round 1, where it was read in full.

Findings: none open.
1. Round 1 finding 1 (e2e flake): answered. It is idea I-261, and the delta does not touch the test. `Playwright e2e` on this head had not finished when this was written.
2. Round 1 finding 2 (unknown stored zone): fixed. `CatchTime.read` and `CatchTime.local` both look the zone up with `zone_name`, so an unknown stored zone is shown and read in UTC and nothing raises. The specs came first (`66f1a756`): run there, 2 of 43 examples fail with `TZInfo::InvalidTimezoneIdentifier`; on `a81bf04e` they pass. The request example goes through the edit page and the PATCH.

Checked, no finding:
- **Side effect of the fix:** a stored old name (say `America/Louisville`) now also resolves to its current name when read, the same way in both directions. Known zones read as before.
- **Run here:** 492 examples (time service, catch requests and model, and the services of criteria 5 and 6), 0 failures; the time service, request and model specs under the four clocks, 73 each, 0 failures; RuboCop on the 3 files and `bin/app-map --check` clean. Not run here: `bin/e2e`, Vitest, mutation tests (the delta has no JavaScript).
- **Scope and tests:** nothing outside the card, no test removed or loosened, no check disabled.

**CI is not a pass yet.** On `a81bf04e`, `Brakeman + bundle-audit` is red (Brakeman 0 warnings; bundle-audit names only nokogiri, S2F-232), so `CI gate` will be red on this head. Still running or queued at the last look: `Playwright e2e`, `RSpec (non-system)`, the 4 mutation jobs, `XCUITest`. Any red there other than bundle-audit comes back to review. Before release: catch up with main once S2F-232 is in, and `CI gate` green on that head.

Review-only principles (whole diff; round 1 results, rechecked against the delta): 1 ok, 2 ok, 3 n/a (none added), 4 n/a, 5 ok, 6 n/a, 7 ok, 8 n/a (no backfill), 9 ok (the 2 new examples fail without the fix, no stubs), 10 ok, 11 ok (journeys run at phone width; no new system spec), 12 ok

## QA
History: 2026-12-28 round 1, pass.

Head `a81bf04ebfed0ff66cfe6a276cafe03d4ee64e3f`. No tests added and nothing pushed, so the head is unchanged. "Browser" below is a throwaway Playwright script against the running app (Chromium, phone and desktop size), checking the stored rows in the database. It is not committed.

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass | The named journeys pass on phone and desktop, and the request and Vitest examples pass. Browser: "When?" opened on the phone's own day and time in Los Angeles, New York, Asia/Calcutta (stored as Asia/Kolkata) and Kiritimati (UTC+14). Yesterday 8:30 PM was stored at the right moment, and the card showed that day. The iOS app's user agent (New York) also opens in phone time. |
| 2 | pass | The named tests pass. Browser, both clock changes in both zones: the online save and the catch queued offline gave the same moment (first 1:30 AM; 2:30 AM became 3:30 AM), and the cleared form showed the phone's time. A refused save that then lost its signal was also stored at the right moment. |
| 3 | pass | The named tests pass, including the edit from another zone. Browser: the refused save kept 8:30 PM. An emptied "When?" is stopped by the browser; with that check removed, the server's form came back with the current phone time, and saving it stored the current moment. |
| 4 | pass | The named tests pass. No JavaScript, unknown zones and a form opened before the flag went off are proven by request specs only. Browser with `FEATURE_CATCH_LOCAL_TIME=off`: the old UTC form with no zone field; a catch that has a zone showed its own day, an untouched save kept its seconds, and a changed time was read in its zone. |
| 5 | pass | One request example per place, plus the unit examples. Each place was switched back to UTC in a scratch copy, and the specs failed every time. Not looked at in a browser, except the logbook card and the catch page. |
| 6 | pass | The named tests pass, and the admin journey shows the panel. Browser: another angler in London saw the catch's own day, no zone in the page source, and could not open its edit form. All 358 logged `caught_at_zone` params in the test log were `[FILTERED]`. `privacy-auditor` still has to run. |

- **Tests:** the card's 14 Ruby spec files, 517 examples, pass on the real clock and under `utc-midnight`, `month-end`, `year-end` and `leap-day`. The two Vitest files pass (78). `bin/e2e` for "catch time", "catch form offline" and the admin journey: 34 passed.
- **Do the tests notice a fault:** 18 hand-made faults (13 Ruby and views, 5 JavaScript) each failed at least one example. `bin/mutation-test --subject app/models/catch.rb`: 10 of 10 killed.
- **Gates run here:** `bin/verify --fast` passed (4,777 examples, 0 failures, 64 pending; 447 Vitest). `bin/spec-for` was only used to list the mapped specs; its 6 browser spec files, which `--fast` skips, were run directly (65 examples, 0 failures).
- **CI on this head:** `CI gate` is red, and its only failed job is `Brakeman + bundle-audit` (nokogiri advisories, S2F-232). `Tests accompany code`, `Changed JS lines are tested`, RSpec, Playwright and the mutation jobs are green. It must be green before release.
- **Known and accepted in the card:** a catch queued offline has no zone yet, so its card shows the UTC day until S2F-231.
- **Screenshots:** `/mnt/project-files/feature-loop-2026-12-28/S2F-230/` (`phone-` and `desktop-`): `form-*` and `card-*` for Los_Angeles and New_York, `form-flag-off`, `refused-save`.

Verdict: pass

## Privacy
Verdict: pass (no HIGH or MEDIUM; 1 LOW). Audited at bf14eef1; the later delta (catch_time.rb fallback, two specs) adds no output.
- LOW app/views/home/privacy_policy.html.erb:110 (unchanged file): the policy doesn't say a catch keeps the phone's time zone. Filed as I-262 for Scott, before the flag goes past admins.
- No path found by which the zone reaches another person, JSON, a share page, a log, Sentry or a Skipper prompt.

## Visual
Verdict: pass

Head `a81bf04e` against main `b3502a53`, 2026-12-28. Same scratch database and port, `catch_local_time` on, browser in Los Angeles. Desktop (1280 px) and phone (Pixel 7), each in light and dark.

**Pages compared (17 x 4):** `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, `/catches/new`, `/catches/1`, `/catches/1/edit`, `/spots/6`, `/spots/6/edit`, `/spots/new`, and a shared catch page. Compared twice at the usual 1% tolerance, then once at zero tolerance.

**Differences**
- `/admin`, all four, every run: **intended** (criterion 6, "`/admin` shows counts only"). The new Catch times panel sits before What works here and uses the same heading, hint and metric cards as its neighbours. On a phone its three cards wrap two and one. The sections I viewed below it only move down (with a 1 px rounding shift); the rest of the page below was compared by pixel position, not read section by section. `admin-desktop.png`, `admin-phone.png`
- `/catches/new`, all four, zero tolerance only: **intended** (criterion 1, "opens at the phone's own date and time"). Only digits in "When?" change: 09:10 AM on main, 01:16 AM on the branch. `new-form-phone-main-branch-diff.png`
- `/profiles`, one of the two normal runs (phone, dark), and all four at zero tolerance: **noise**. The anglers come in another order, because the ranking is seeded by sign-in time and each test signs in again. The card does not touch this page. `anglers-noise-main-branch-diff.png`
- The other 14 pages are pixel-identical outside the masks (maps, charts, `time` elements).

**Branch only, with a catch at 8:30 PM the evening before (all four):** the refused save and the edit form both show 08:30 PM, and the catch card shows Dec 27, not Dec 28. The spot form's catch picker and the filled What works here panel show Dec 27 too. No sideways scroll on the pages walked, no script errors in that walk, dark text readable. `forms-*.png`, `cards.png`, `spots-phone.png`, `what-works-here.png`

**Already on main, not this card:** the Trophy Case hint on the catch form breaks into three narrow columns; the plus icon in "Log a catch here" is oversized and off-centre. After a refused save the message says "highlighted fields", but the empty species field is not highlighted (seen on the branch only; the card does not change that code).

**Not looked at:** the win-back email, the personal best notice, the shared page for a catch with a zone, the offline form, the iOS app.

Screenshots: `/mnt/project-files/feature-loop-2026-12-28/S2F-230/visual/`

## Conflicts
History: 2026-12-28 catch-up 1 (main `4fefbbdf`, head `aea22332`), catch-up 2 (main `f7aa0800`, head `30331125`) and catch-up 3 (main `27c683c8`, head `b7a610a5`), all resolved, clean; catch-up 4 (main `f441ef7a`), below.

- Merged main `f441ef7a` into the branch. Git reported no conflicts and nothing was edited by hand. New head `25e69e2d681fbf69d85860810862bf18c561712e`, pushed.
- No file changed on both sides. Main brought gem updates (`Gemfile.lock`), the approved table drops in the migration guard with their specs, the `rollback-safety.yml` change, docs and `work/` records.
- Quick check on the new head: `bin/migration-guard --base origin/main` passed (1 migration); `bin/verify --fast` passed (4,824 examples, 0 failures, 64 pending; 447 Vitest). Not run: `bin/e2e`, `bin/lint` (nothing conflicted). `CI gate` on the new head: not waited for.

Verdict: resolved

Catch-up: clean
- old base `27c683c8d5f898b22e98346b81553f7cdf4d13cf`, old head `b7a610a50785b43f478f99b971a19e5f14c5b457`, new main `f441ef7a4b07c48846218ee9f9619825e4ff6d56`, new head `25e69e2d681fbf69d85860810862bf18c561712e`
- `bin/catch-up-check` exit 0, no reasons listed

## Migrations
Verdict: pass

History: 2026-12-28 first run, pass.

Head `303311252cd0fb665552b623b94b67fc2cb2d83b` (main `f7aa0800` is in it). One migration: `db/migrate/20261228090000_add_caught_at_zone_to_catches.rb`.

Script (`bin/migration-guard --base origin/main`): pass, exit 0, 1 migration, no findings.

Own findings: none (0).

Read by hand:
- Expand only: `catches.caught_at_zone`, nullable string, no default, no index, no backfill. `main`'s code never names it, so it works against the new schema before the restart and after a code rollback.
- Lock: `with_lock_retries` with `disable_ddl_transaction!`, `if_not_exists:` / `if_exists:`.
- Version is newer than main's `20261225100000` and older than S2F-074's `20261228100000`. The rollback baseline is not touched.
- Note, not a finding: after a code rollback the column and its values stay; the old code ignores them and shows those catches in UTC.

Round trip (scratch database `spot2fish_guard_s2f_230`, dropped after):

| Step | Result |
| --- | --- |
| load `origin/main` schema | pass |
| `db:migrate` | pass |
| committed `db/schema.rb` matches | pass, no diff |
| `db:rollback STEP=1` | pass |
| rolled-back schema equals main's (version line aside) | pass, no diff |
| `db:migrate` again, `schema.rb` matches | pass, no diff |

Also run: `spec/migrations/add_caught_at_zone_to_catches_spec.rb` and `rollback_roundtrip_spec.rb`, 9 examples, 0 failures. Not run: the `Rollback safety` and `Upgrade path` workflows (CI).

## Risk
Verdict: red

History: round 1 (2026-12-28, head `30331125`): red (`Playwright e2e`; script `more_tests`, 1 gap). Round 2 (head `8da05fa5`): auto_merge, gap closed. Round 3 (head `b7a610a5`, main `27c683c8`): auto_merge. Round 4 (below).

Head `25e69e2d681fbf69d85860810862bf18c561712e`, main `f441ef7a4b07c48846218ee9f9619825e4ff6d56`, 2026-12-28. The delta since round 3 is the catch-up merge of main; `bin/catch-up-check` (run again here) says clean, exit 0.

- **Why red:** `CI gate` on this head completed `failure`. Its one failed job is iOS UI `XCUITest (app + dev server)`, conclusion `cancelled` on both attempts of [run 52371806373](https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52371806373). Attempt 2 is annotated "The job was not acquired by Runner of type hosted even after multiple attempts", so no macOS runner picked it up. No test failed, but XCUITest has not run on this head.
- **What would clear it:** re-run the iOS UI failed job, then re-run `CI gate` (`docs/ci.md`, "No macOS runner"; the automatic requeue acts only on a first attempt and is used up). Then score again. No code or test change is asked for. Not re-run by me.
- **Script:** `auto_merge` (exit 0), tier high, 105 structural points: auth +20 (`catch_form_from_phone.rb`), spot_privacy +20 (spot form and patterns views), schema +15, config +15 (`filter_parameter_logging.rb`), jobs_mail +5, admin +5, size +25. 44 files, 1,463 lines.
- **Coverage:** changed lines 100% (50/50); the tier needs 95%. No uncovered lines.
- **Local run:** `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no system specs here): 7,414 examples, 0 failures, 64 pending. System specs rely on CI, where `RSpec (system)` is green.
- **Other checks on this head:** every other check run is `success` or `skipped` (`Already passed on its pull request?`), including `RSpec`, `Playwright e2e`, the 4 mutation jobs and `Old release on the new schema`.
- **Hard stops:** none.
- **Gaps:** none (0).

## Tests
History: round 1 (2026-12-28), gap 1 closed.

New head `8da05fa575b534e789ff0505508ce5704cf7e59b` (was `30331125`), test-only: one commit, `spec/requests/catches_spec.rb` +31. Risk must be scored again on it.

- **Gap 1, closed.** Two request examples in `spec/requests/catches_spec.rb`, "PATCH /catches/:id on a catch with a time zone": "saves another field and leaves the time to the second when "When?" is sent as shown" and "reads a changed "When?" in the zone of the catch". Clock frozen.
- **Proven to fail without the change:** both, with `catches_controller.rb` and `catch_form_from_phone.rb` put back to `origin/main` (the time was stored 8 hours early, and the untouched one also lost its seconds). Restored after.
- **Run here:** the file and `catch_local_time_spec.rb` under the four clocks, 190 examples each, 0 failures; `bin/verify --fast` passed (4,797 examples, 0 failures, 64 pending; 447 Vitest), which runs the branch's mapped specs without browser specs. `bin/spec-for` was not run separately. Not run: system specs, `bin/e2e`.
- **Bugs found:** none.
- **`bin/risk-score`:** `auto_merge` (exit 0), tier high, 105 structural points, changed lines 100% (50/50), no gaps, no hard stops.
- **Still open:** `CI gate` on the new head, not waited for. The blog flake I-261 was not touched and can turn it red again.

## Release
- 2026-12-28 releaser, before merge: live is Heroku v331, commit 27c683c8d5f898b22e98346b81553f7cdf4d13cf (rollback target). Checks re-run on head b7a610a50785b43f478f99b971a19e5f14c5b457: `CI gate` success (includes the old-release-on-new-schema check), hard stops none, slot free, PR mergeable and contains main. Approval: Scott, 14:56Z decision card "Merge PR 489, then 490".
- 2026-12-28 releaser: not merged. Auto mode denied the merge call (reason given: Destructive or Unwanted Actions). Not retried. PR 490 is still open; production stays on v331 (27c683c8).
- 2026-12-28 releaser, second attempt (about 19:28Z): checks re-run on head b7a610a5 (main 27c683c8, `CI gate` success, `Old release on the new schema` success, hard stops none, slot free, v331 current). Auto mode denied the merge call again (reason given: Destructive or Unwanted Actions). Stopped: no other method, no retry. PR 490 is still open; production stays on v331 (27c683c8).

### QA finding, 2026-12-28 (found on PR 499's stacked head 3ba5b0fa, belongs to this card)
Verdict: fail
1. With `catch_local_time` on, leaving the catch form by a full page load and pressing Back resets a changed "When?" to now, while every other typed field stays. Yesterday 8:30 PM became today 12:33 PM (6 of 6 runs; not with the flag off, and not caused by S2F-233). Likely cause: `catch_zone_controller.js` overwrites the value the browser restored. Fix: never overwrite a value the angler or the browser put there; add a unit test and an e2e journey that fail first.

### Dev answer to the QA finding, 2026-12-28 (PR 490, head `23d9b0ab238cbc9f9fdf1c7e399f7181fa078629`)
1. Fixed in `catch_zone_controller.js`. Cause: Material's text field lets a changed `value` attribute overwrite a value the browser put back (only typing protects it). The controller now puts back what was in the field.
- **Red first** (commit before the fix): `yarn test catch_zone_controller.test.js`: 3 failed, e.g. expected `2026-12-25T20:30`, received `2026-12-26T20:14`. `bin/e2e e2e/journeys.spec.ts -g "catch time: Back"`: failed on desktop and mobile, expected `2026-12-27T20:30`, received `2026-12-28T12:51`.
- **Covered:** Back after a full load, changed (twice in a row, then saved) and untouched: new journey "catch time: Back keeps what the angler left in the form" and unit tests. An untouched form keeps the time it was opened with, as with the flag off. Turbo Back: the existing evening journeys. The browser's page cache: unit test only; Chromium here would not use that cache, so it was not seen in a real browser.
- **Unchanged, for the reviewer:** after a Turbo visit and Back, "When?" shows the time the form opened with and other typed fields are empty too: Turbo's copy never holds typed values.
- **Known limit:** if the time put back has the same digits as the current UTC time, to the minute, it counts as untouched.
- **Size:** `application.js` 167,097 B gzipped, limit still 167,100 B (3 B left), after a trim in `offline_catch_form_controller.js` (no behaviour change).
- **Passed:** `bin/verify --fast` (4,824 examples, 0 failures, 64 pending), `bin/lint`, `bin/tests-accompany-code`, `yarn test`, `bin/changed-lines-coverage --only js` (13/13 lines, 14/14 arms), and `bin/e2e` for "catch time", "catch form offline" and "smart catch" (36 passed). `CI gate`: still running at hand-off.

## Review (answer to the QA finding, 2026-12-28)
Verdict: approve

Head `23d9b0ab238cbc9f9fdf1c7e399f7181fa078629`, main and merge base `f441ef7a4b07c48846218ee9f9619825e4ff6d56`. History: round 1 changes (2 findings), round 2 approve, three clean catch-ups; last approved head `25e69e2d`. Those rounds are in the `## Review` section above.

**Rest of the PR: unchanged.** `25e69e2d` is an ancestor and the merge base is the same. Of the PR's 44 files, 40 have an identical diff. The new part is the other 4 (+112/-6), read in full.

Findings: none open.

Checked:
- **The fix** (`catch_zone_controller.js:15-25`): the cause given is right. Material's text field ignores a changed `value` attribute only after typing (`dirty`), and `formStateRestoreCallback` doesn't set that. The field's value is now read before the attribute changes and put back when it differs from what the server opened with. Material's field is defined before Stimulus connects, so the value is always there to read.
- **Tests first:** `802dfcb1` (tests only) comes before `23d9b0ab` (code only). With the old controller, exactly the 3 "keeps what the browser put back" unit tests fail (run here). The other new unit tests are guards that also pass without the fix. The test's stand-in field behaves as Material's source does, and the e2e journey uses the real one. The journey's red run is the developer's; I did not repeat it.
- **Run here, on a scratch copy of this head:** the two Vitest files, 85 passed; `bin/e2e` "catch time" and "catch form offline", 34 passed (desktop and mobile).
- **Turbo visit and Back:** seen in a browser as the developer says. "When?" shows the time the form opened with, and a typed weight is empty too. Accepted: every field of the form behaves alike, and nothing is converted twice. The QA finding was about "When?" alone being lost.
- **Restored time with the digits of the current UTC time:** seen in a browser; it becomes the phone's current time. Accepted: it needs a match on date, hour and minute at the moment of Back, and in the US that is a time 5 to 8 hours ahead. The field shows the result before saving.
- **The trim** (`offline_catch_form_controller.js:89-90`): no behaviour change. `value` is still read before the attribute is set, and `type` doesn't change in between.
- **Size:** `application.js` is within its unchanged limit (`script/bundle_budget.mjs`, run here).
- **Scope:** only the QA finding and the trim. No test removed or loosened, no check disabled, no new output of the zone. `docs/app_map.yml` is still true.

Optional: "Design decisions" says the controller changes the attribute, "never the property". It now also writes the property, but only to put back the value that was there, which is what that rule was for.

**CI is not a pass yet.** At the last look `CI gate` was still running: `Playwright e2e` and 2 mutation jobs in progress, `XCUITest` queued, every other check green or skipped as already passed. It must be green on this head before release.

Review-only principles (new part; the rest as in round 2): 1 ok, 2 n/a, 3 n/a (none added), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (3 unit tests fail without the fix; the others are named as guards above), 10 n/a, 11 ok (the journey runs at phone width), 12 ok

## Visual (head 23d9b0ab, 2026-12-28)
Verdict: pass

History: the `## Visual` section above passed `a81bf04e`. This is head `23d9b0ab238cbc9f9fdf1c7e399f7181fa078629` against main `f441ef7a`: same scratch database and port, `catch_local_time`, `offline_catch_queue` and the other catch flags on, browser in Los Angeles.

**Compared (21 page captures x 4: desktop 1280 px and Pixel 7, light and dark):** `/`, `/discover`, `/feed` (the suite's fixed anchor, and a current one that is full of cards), `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, `/catches/new`, `/catches/1` and its edit form, `/spots/6` and its edit form, `/spots/new`, `/spots/510`, `/blog`, `/blog?tag=releases`, one post. Twice at 1% tolerance, once at zero.

**Differences**
- `/admin`, all four, every run: **intended** (criterion 6, "`/admin` shows counts only"). The new Catch times panel matches its neighbours, light and dark; on a phone its three cards wrap two and one. I looked at the panel and the two sections after it; the rest of the page moves down and was not read section by section. `admin-desktop.png`, `admin-phone-main-branch-dark.png`
- `/catches/new`, zero tolerance only: **intended** (criterion 1). Only digits in "When?" change: 09:17 PM on main, 01:27 PM here. `new-form-phone-main-branch-diff.png`
- `/profiles` (order of anglers) and the full feed ("2 minutes ago", "12 minutes ago"), zero tolerance only: **noise**. Main differs from itself in the same way.
- Every other page is pixel-identical outside the masks (maps, charts, `time` elements).

**Walk as QA Angler (desktop light, phone light, phone dark), the same steps on main and here**
- The new part: a time changed to 8:30 PM, then a full page load away and Back. "When?" still shows 8:30 PM. The refused save and the edit form show it too.
- The logbook card, the catch page and the spot form's catch picker say Dec 27, not Dec 28. After a save without signal the cleared form shows the phone's time and the saved message.
- Against main, only the "When?" digits on the fresh and the cleared form differ, and "Last catch" in What works here on the phone (1 day ago on main, about 17 hours ago here): **intended**, 8:30 PM is now read in Los Angeles. `last-catch-main-branch.png`
- No sideways scroll. The one script error, "Failed to fetch" from saving without signal, is on main too. `forms-phone.png`, `cards.png`

**Already on main, not this card:** the Trophy Case hint breaks into three narrow columns; the plus icon in "Log a catch here" is oversized and off-centre; a refused save says "highlighted fields" but the empty species field is not highlighted; just after a save the "Log a Catch" page shows its heading, an empty body and the message.

**Not looked at:** the win-back email, the shared page for a catch with a zone, the flag-off form, the iOS app. Map tiles are blocked in this session.

Screenshots: `/mnt/project-files/feature-loop-2026-12-28/S2F-230/visual/head-23d9b0ab/`

## QA (round 2, 2026-12-28, head `23d9b0ab`)
Verdict: pass

Head `23d9b0ab238cbc9f9fdf1c7e399f7181fa078629`. History: round 1 `a81bf04e` pass; then the QA finding of 2026-12-28, found on PR 499's head `3ba5b0fa`. No tests added, nothing pushed.

**The finding is fixed.** Same steps in Chromium, desktop and Pixel 7: change "When?" to yesterday 8:30 PM, type a weight, load another page in full, go Back. Both values stay and the saved catch has the right time, with the flag on and off, in Los Angeles, New York, Kolkata, Berlin and UTC. With the old controller put back, the same script shows "now" in all five zones and saves the wrong time.

**Neighbours, flag on and off, desktop and phone** (Los Angeles; also Kolkata where marked *):

| Case | Result |
| --- | --- |
| Validation error page (new form), time left alone or changed there, leave, Back * | time kept, saved right |
| Edit form, untouched or changed, leave, Back; phone in the catch's zone or in Berlin * | time kept; a changed time is read in the catch's zone |
| Refused edit (422), leave, Back | time kept, saved right |
| Forward after Back, twice; Back, Forward, Back; changed again after Back * | time and weight kept, saved right |
| Reload * | the whole form starts afresh, "When?" is now; same with the flag off |
| The browser's own page cache (really used: `persisted: true`) | time and zone kept |
| Untouched; emptied; typed on the keyboard; left by a full-load link | kept as left |
| Back, then saved without signal | sent with the right time; the cleared form shows now |
| iOS app's user agent (New York; Chromium, not the app) | time kept, saved right |
| Turbo visit, Back | "When?" shows the opening time, so a change is lost; same with the flag off, accepted in review |

**Not blocking: the known limit is wider than the review says.** If the time put back has the same digits as the current UTC time, it becomes now. In the US that is a time hours ahead, so it hardly matters. East of UTC it is a past time: in Berlin in winter, a catch set to exactly one hour ago became now (seen, desktop and phone). It needs a match to the minute at the moment of Back. Worth an idea before the flag goes to everyone, if anglers east of UTC matter.

| # | Result | Evidence on this head |
| --- | --- | --- |
| 1 | pass | "an evening catch keeps its own day" (both zones), desktop and phone; request and Vitest examples |
| 2 | pass | "a simple catch waits and is logged once", desktop and phone; `catch_time_spec.rb`, `offline_catch_form_controller.test.js` |
| 3 | pass | "a refused save keeps the time", "editing from another time zone changes nothing", "Back keeps what the angler left in the form", desktop and phone; request examples |
| 4 | pass | `catch_local_time_spec.rb`, `catch_spec.rb`, `catch_time_spec.rb`; browser with the flag off as above |
| 5 | pass | `catch_local_time_spec.rb` (one example per place) and the service specs; not looked at again in a browser |
| 6 | pass | admin journey, desktop and phone; request, Sentry, filter and admin specs |

- **Run here:** `bin/e2e` "catch time", "catch form offline" and the admin journey: 36 passed. The card's 14 Ruby spec files: 642 examples, 0 failures, on the real clock and under each of `utc-midnight`, `month-end`, `year-end`, `leap-day`. The two Vitest files: 85 passed. `bin/verify --fast`: passed (4,824 examples, 0 failures, 64 pending; 454 Vitest). `yarn budget`: `application.js` within its limit. `bin/spec-for` was not run separately.
- **CI:** `CI gate` is red on this head. The one check that did not pass is `XCUITest (app + dev server)`, `cancelled`; I did not look into why. Everything else that ran is green. It must be green before release.
- **Not covered:** Safari and the real iOS app.
- **Screenshots:** `/mnt/project-files/feature-loop-2026-12-28/S2F-230/qa-23d9b0ab/` (the form after Back, flag on and off, desktop and phone).

## Risk (head 23d9b0ab, 2026-12-28)
Verdict: red

History: round 1 (`30331125`): red (`Playwright e2e`; 1 gap). Round 2 (`8da05fa5`): auto_merge. Round 3 (`b7a610a5`): auto_merge. Round 4 (`25e69e2d`): red (no macOS runner). Round 5 below.

Head `23d9b0ab238cbc9f9fdf1c7e399f7181fa078629`, main `f441ef7a4b07c48846218ee9f9619825e4ff6d56`.

- **Why red:** `CI gate` on this head completed `failure`. The one check that did not pass is `XCUITest (app + dev server)`, `cancelled` on both attempts of [run 52385226598](https://github.com/scottmascio2115/spot2fish_v7/actions/runs/52385226598): "The job was not acquired by Runner of type hosted even after multiple attempts". No step ran, so no test passed or failed on this head.
- **It ships through PR 499:** head `255e9de3` contains this head and its `CI gate` is green, XCUITest included. That verdict is `auto_merge` (S2F-233's card). It does not make this head's gate green, and PR 490 is not to be merged on its own.
- **Script:** `auto_merge` (exit 0), tier high, 105 structural points (auth +20, spot_privacy +20, schema +15, config +15, jobs_mail +5, admin +5, size +25), 44 files, 1,571 lines.
- **Coverage:** changed lines 100% (50/50); the tier needs 95%. Taken from the full run at `255e9de3` (7,414 examples, 0 failures, 64 pending); no `.rb` file differs between the two heads.
- **Hard stops:** none. **Gaps:** none (0).
- **Migrations pass (`30331125`): still holds.** The migration and `db/schema.rb` are byte-identical at `23d9b0ab` (blobs `d9fab939`, `0a262940`), as are `script/upgrade_path` and `spec/migrations`. `bin/migration-guard` run again at `255e9de3`: pass.
- **Privacy pass (`bf14eef1`): its files are not all byte-identical.** `app/services/catch_time.rb`, `catch_zone_controller.js` and `offline_catch_form_controller.js` changed since. I read that delta: an unknown stored zone is read as UTC, and a time the browser restored in "When?" is kept. No new output, log or request field carries the zone, so the pass stands on that reading, not on identity. The migration is identical. LOW I-262 (privacy policy) still stands before the flag goes past admins.
- **Rollback:** see S2F-233's card, `## Risk (head 255e9de3)`.

## Review (catch-up through PR 499, 2026-12-30)
Head `ee54cc44836c650bf7f3fdee0016f5e8da43709f` (PR 499), which contains this card at `23d9b0ab`, on main `2df9dcddd50dfb9f1826ed62d15e21f1643e519d`. Last approved: `255e9de3` on `f441ef7a`.

Verdict: changes

This card's code is fine and needs no edit. The one finding comes from main, but it makes the head's `CI gate` fail.

Findings:
1. **Mutation testing cannot run on this head: jobs 2, 3 and 4 of 4 failed.** `script/agent_loop/mutation_runner.rb:19` leaves `work/` out of its copy of the app, and since PRs 502 and 503 `/admin` reads files in `work/announcements/` (`app/services/blog_grade_measures.rb:14`). It runs here because this card changes `app/models/catch.rb`. Plain main fails the same way. Done: the runner keeps that folder, in a separate PR to main that Scott merges (`gate_integrity`); then PR 499 catches up and `CI gate` is green. Details: S2F-233's card, `## Review (round 4, catch-up, 2026-12-30)`.

- **Merge:** the same as git's own, with nothing lost. This card's added and removed lines are unchanged.
- **Catch times panel with main's new Blog post grades panel:** each is where its card or PR put it (`catch-times` right after `late-catches`, `blog-grades` right after `blog-views`). The panel adds one query (47 against 46 on main), the same with more catches, and never shows a zone. No duplicate ids or titles, no skipped heading level.
- **Migration:** still the newest version; main added none.
- **Run on this head:** this card's Ruby specs with main's blog grade and admin specs, 796 examples; "catch time", "catch form offline" and the admin journey on desktop and phone. All pass.

Review-only principles: 1 ok (the zone is on no page others see), 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 n/a, 7 ok, 8 n/a (no backfill), 9 ok (tests unchanged), 10 n/a, 11 ok, 12 ok

History: earlier rounds are in the Review sections above; the last one approved `23d9b0ab`.

## Visual (head ee54cc44, 2026-12-30)
Verdict: pass

History: `a81bf04e` pass, `23d9b0ab` pass. This is PR 499's head `ee54cc44836c650bf7f3fdee0016f5e8da43709f` (this card with S2F-233) against main `2df9dcdd`: same scratch database and port, `catch_local_time` and the other catch flags on, browser in Los Angeles.

**Compared (26 page captures x 4: desktop 1280 px and Pixel 7, light and dark):** the suite's default pages, a full feed, `/catches/new`, `/catches/1` and its edit form, `/spots/new`, `/spots/510`, `/blog`, `/blog?tag=releases`, all six published posts, one learning path, `/agentic-flow`. Twice at 1% tolerance, once at zero. Main was also compared with itself at zero tolerance, to know its noise.

**Differences**
- `/admin`, all four, every run: **intended** (criterion 6, "`/admin` shows counts only"). Catch times sits between Catches sent late and What works here, and the new Blog post grades panel is still in its place before the charts. The page is 227 px taller on desktop and 364 px on the phone. With that shift taken out, only some lines of text below differ; the ones I opened (11 of about 50) are the same text, drawn up to 1 px off. The grades table itself is identical to main. `admin-*.png`, `admin-diff-*.png`
- Both panels looked at in light and dark, on desktop, Pixel 7 and a 360 px phone, the grades panel also with two of its sections open: readable, cards wrap two and one, no sideways page scroll. `catch-times-phone.png`, `catch-times-desktop-dark.png`, `blog-grades-phone.png`, `blog-grades-desktop-light.png`
- `/catches/new`, zero tolerance only: **intended** (criterion 1). Only "When?" changes: 02:00 AM on Dec 30 on main, 06:09 PM on Dec 29 here. `catch-form-phone-main-then-branch.png`
- `/agentic-flow`, zero tolerance only: **intended**, a side effect. Its "Test files" number goes from 507 to 512.
- `/profiles` (order of anglers; also in one 1% run, phone light), minutes in the full feed, a few pixels one colour step off on `/trips` and `/catches/1`: **noise**. Main differs from itself in the same way.
- Every other page is pixel-identical outside the masks (maps, charts, `time` elements).

**Catch form, once in each size and theme:** opens at the phone's time; 8:30 PM the evening before survives a refused save and shows again on the edit form; the logbook card says Dec 28, not Dec 29. No script errors.

**Already on main, not this card:** at 1280 px the grades table is 1,033 px wide in a 971 px space, so its last column (Easy to read) is cut off until you scroll the table sideways, although its stylesheet says it fits a laptop. The faults listed for `23d9b0ab` (Trophy Case hint in three columns, "highlighted fields" with nothing highlighted) are still there.

**Not looked at:** the win-back email, the shared page for a catch with a zone, the flag-off form, the offline save, the iOS app. Map tiles are blocked in this session.

Screenshots: `/mnt/project-files/feature-loop-2026-12-28/S2F-230/visual/head-ee54cc44/`

## QA (round 3, 2026-12-30, PR 499's head `ee54cc44`)
Verdict: pass (all six criteria). **`CI gate` is red on this head, so it cannot merge yet; the cause is on main, not in this card.** Details are in S2F-233's card, QA round 4.

Head `ee54cc44836c650bf7f3fdee0016f5e8da43709f`: this card (`23d9b0ab`) and S2F-233, with main `2df9dcdd` (blog grades) merged in. History: round 1 `a81bf04e` pass; round 2 `23d9b0ab` pass. No tests added, nothing pushed.

| # | Result | Evidence on this head |
| --- | --- | --- |
| 1 | pass | "an evening catch keeps its own day" (both zones), desktop and phone; request and Vitest examples |
| 2 | pass | "a simple catch waits and is logged once", desktop and phone; `catch_time_spec.rb`, `offline_catch_form_controller.test.js` |
| 3 | pass | "a refused save keeps the time", "editing from another time zone changes nothing", "Back keeps what the angler left in the form", desktop and phone; request examples |
| 4 | pass | `catch_local_time_spec.rb` (flag off included), `catch_spec.rb`, `catch_time_spec.rb` |
| 5 | pass | `catch_local_time_spec.rb` (one example per place) and the service specs |
| 6 | pass | admin journey, desktop and phone; request, Sentry, filter and admin specs; the panel checks below |

**`/admin` with both panels** (Chromium, desktop and Pixel 7; no script errors, page itself never scrolls sideways):

| Catches in 7 days | Blog grades | Catch times shows | Blog grades shows |
| --- | --- | --- | --- |
| none | as in the repository | 0, 0, 0% | 7 posts graded, 1 "Not graded yet" |
| none | none | 0, 0, 0% | 8 "Not graded yet" |
| some | as in the repository | 3, 1, 33% | 7 posts graded, 1 "Not graded yet" |
| some | none | 3, 1, 33% | 8 "Not graded yet" |

- The zoned catch was logged through the real form in Los Angeles. Planted beside it: two without a zone (counted), and one sent late, one from bite mode and one 8 days old (all left out). No zone name is anywhere in the page.
- A member who opens `/admin` is sent away and sees neither panel.
- Not from this card: at 1,280 px the grades table's last column is cut off until you scroll the table sideways.

**Run here:** `bin/e2e` "catch time", "catch form offline" and the admin journey: 36 passed. The PR's Ruby specs plus main's blog grade and admin dashboard specs: 717 examples, 0 failures, on the real clock and under each of `utc-midnight`, `month-end`, `year-end`, `leap-day`. `bin/verify --fast` passed (4,829 examples, 0 failures, 64 pending). `bin/mutation-test --subject app/models/catch.rb`: 10 of 10 killed.
**Not covered:** Safari and the real iOS app; the five zones by hand and the flag switched off in a browser were not repeated (round 2).
**Screenshots:** `/mnt/project-files/feature-loop-2026-12-28/S2F-233/qa-ee54cc44/` (both panels in the four states, desktop and phone).

## Dev (season page and catch-up through PR 499, 2026-12-30)
PR 499, head `15e9ecf4110bf4187f8e0135794423225a84cdda`. PR 490's branch is unchanged (`23d9b0ab`) and is contained in it.

**Merge:** main `ad1505a4` (v334, S2F-240's season page) with a merge commit. Three conflicts, each two additions in the same place (`docs/app_map.yml`, `docs/feature_flags.yml`, `e2e/journeys.spec.ts`); both sides kept. `PersonalBests#species_summary` merged by itself and has both `within:` and the zone.

**Changed beyond the merge (criterion 5):**
- `app/services/season_review.rb`: `caught_at_zone` in `COLUMNS`; `#day_of` asks `CatchTime.local`. The year, the month and the logbook link's January rule follow from it.
- `docs/app_map.yml` notes, and `season_review.rb` in the `catch_local_time` file list in `docs/feature_flags.yml`.
- The body of PR 499 says it changes the season page.

**Checked, no change needed:**
- The SQL range is already a day wider than the year on each side, which covers UTC+14 and UTC-12. New examples hold it there.
- The best's date on the page comes from `species_summary`, so it has the zone.
- The only new `caught_at` readers from main since `f441ef7a` are `SeasonReview` and its view.

**Red first:** `bin/rspec` on the four spec files below, before the code: 133 examples, 8 failures.
- season_review_spec "8 pm on New Year's Eve in Chicago ...": expected December 1, got all zeros
- season_review_spec "8 am on New Year's Day in Auckland ...": expected January 1, got all zeros
- season_review_spec "finds the first and last second of the year in the zones furthest from UTC": expected January 1 and December 1, got all zeros
- season_review_spec "a month end falls in the month of the catch's own zone ...": expected [1, 0], got [0, 1]
- season_review_spec "links last year by the catch's own day": expected 2027, got 2026
- season_reviews_spec "agrees with the date on the logbook card at New Year in the catch's own zone ...": expected Dec 3, got Dec 4
- season_reviews_spec "in January a catch of New Year's Eve in the angler's zone links last year": expected /logbook/2025, got /logbook/2026
- catch_local_time_spec "the season page: the month and the date of the best": expected 3 in May, got 3 in June
- `bin/e2e e2e/journeys.spec.ts -g "New Year's Eve in Los Angeles"`: the old year's page said "No catches logged in 2025." (desktop and phone)
- Not red first: personal_bests_spec "within some catches gives the best's day in the catch's own zone" passed at once, because the merge already kept both sides. It fails when the zone is taken out.

**Run here (2026-12-30):**
- The four spec files: 133 examples, 0 failures, on the real clock and under `utc-midnight`, `month-end`, `year-end`, `leap-day`.
- `bin/e2e` "season review", "catch time", "catch form offline": 40 passed.
- `bin/verify --fast`: passed, 4,896 examples, 0 failures, 64 pending; Vitest 459 passed.
- `yarn budget`, `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code --base origin/main`: passed.
- `CI gate`: not waited for. The mutation jobs are expected to be red (the runner leaves `work/` out of its copy); no gate file was touched, and `bin/mutation-test` was not run on this head.

**For the reviewer:**
- PR 490 alone on main would leave the season page on the UTC day while the cards show the angler's day. Only PR 499 has the fix.
- Which years have a page still goes by the UTC year (S2F-240's rule, unchanged). An angler ahead of UTC who logs a catch on the morning of January 1 finds it on the new year's page only once it is January 1 in UTC.

## Review (season page and catch-up through PR 499, 2026-12-30)
Head `15e9ecf4110bf4187f8e0135794423225a84cdda` (PR 499), which contains this card at `23d9b0ab`, on main `ad1505a4c116ba3b7b593e4e4484c089c82f1c41`. This card's code was last approved up to `ee54cc44`.

Verdict: approve

Findings: none blocking. **This does not make the head mergeable: `CI gate` is red** (last bullet).

- **Merge `b482200b`:** nothing lost. Against git's own merge of the two parents, only the three conflicts differ, and each keeps both sides. The cards' added and removed lines are the same as at `ee54cc44`; only the logbook text in `docs/app_map.yml` is wrapped differently. `PersonalBests#species_summary` has both `within:` and the zone.
- **Year and month edges:** right in all 598 zones the server knows, and without a zone, for 2025 and 2026: the first and last second of each year fall in the year and month of the catch's own day. No zone is more than 14 hours from UTC, so the day of margin in `app/services/season_review.rb:91` is enough.
- **Zone missing, blank, unknown or an old name (planted in the database), with `catch_local_time` off:** no error. The first three count by UTC and the old name by its current zone, each as its logbook card does. The flag does not change how a stored zone is read, as criterion 4 says.
- **Queries:** still at most three. A year of 5,000 catches took 2 queries (no spots in it) and about 0.3 s.
- **Privacy:** no zone name in either year's page, nor in the test log of those requests.
- **Tests:** committed before the code (`a72a036c`, then `15e9ecf4`). Going back to the UTC day fails 8 examples; taking away the day before the year or the day after it fails 3 and 5.
- **Other places:** I found no other catch date shown from `caught_at` in UTC.
- **`docs/feature_flags.yml`:** `season_review.rb` is added to the `catch_local_time` entry, which the card calls final. The entry is not on main yet, so no existing entry changes, and the line is true.

The gap the developer left (which years have a page goes by the UTC year): **acceptable, no change asked.**
- Tried with 8 AM on January 1 in Auckland: the card says Jan 1, 2026, the logbook links to 2025, that page says "No catches logged in 2025.", and `/logbook/2026` is a 404. One second after midnight UTC, the 2026 page shows the catch.
- It lasts at most 14 hours a year, only for anglers ahead of UTC. Nothing is lost, and no link leads to the 404. It is S2F-240's own rule, and that flag is off.
- West of UTC, the page of two years ago closes some hours before the angler's own New Year. Harmless.

Run on this head, in my own copy: 1,326 examples (season, personal bests, catch time, spot patterns and routing specs), 0 failures, on the real clock and under each of the four `SPEC_CLOCK` values; `bin/e2e` "season review" and "catch time", 16 of 16 on desktop and phone; `bin/app-map --check`, RuboCop on the services and `bin/tests-accompany-code`: clean. Not run: `bin/verify --fast`, the blog journeys.

- **`CI gate`: red.** The failed jobs it lists are mutation 2, 3 and 4 of 4, with `Errno::ENOENT` in the admin specs: the known gap (the runner leaves out `work/`), which waits for Scott. So these jobs prove nothing about `app/models/catch.rb` on this head. `XCUITest` was still running at the last look. The gate must be green before release.

Optional:
- `app/services/season_review.rb:98`: each row's zone is looked up twice, once for the year and once for the month. Keeping the day on the row would halve that; it only matters for very large logbooks.

Review-only principles: 1 ok (the zone is not shown), 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok, 10 n/a (own catches only), 11 ok (journeys run at phone width), 12 ok

History: earlier rounds are in the Review sections above; the last one, on `ee54cc44`, was `changes` for the mutation runner only, with this card's code approved.

## Visual (head 15e9ecf4, 2026-12-30)
Verdict: pass

History: `a81bf04e`, `23d9b0ab` and `ee54cc44` pass. This is PR 499's head `15e9ecf4110bf4187f8e0135794423225a84cdda` against main `ad1505a4`: same scratch database and port, `season_review`, `catch_local_time` and the other catch flags on, browser in Los Angeles.

**Compared (25 pages x 4: desktop 1280 px and Pixel 7, light and dark):** the suite's default pages, `/logbook/2025`, `/logbook/2026`, `/catches/new`, `/catches/1`, `/spots/new`, `/spots/510`, `/blog`, `/blog?tag=releases`, all six published posts, `/agentic-flow`. Twice at 1% tolerance, once at zero. Main was also compared with itself at zero.

**Season page and logbook, with catches near New Year in Chicago, Los Angeles and Auckland (zones set in the database) and one without a zone**
- `/logbook/2025` (every run) and `/logbook/2026` (zero tolerance only): **intended** (criterion 5). 8:00 PM in Chicago and 8:30 PM in Los Angeles on Dec 31 move from January 2026 to December 2025; 8 AM on Jan 1 in Auckland moves from December 2025 to January 2026; a May 31 evening moves from June to May. The catch without a zone stays. Totals, species, month bars, top spot and baits follow. The 2025 page is 49 px shorter only because it lists two baits, not three. `season-desktop-2026-main-branch-2025-main-branch.png`, `season-phone-main-branch.png`
- `/catches`, zero tolerance only: **intended**. Only the card dates change, and those I read match the season page. `logbook-phone-main-branch-dark.png`
- Server clock set to 2 January 2027, an angler whose one catch is from 8 PM on Dec 31: main links "Your 2027 season" and says "No catches logged in 2026."; here the link is "Your 2026 season", the page says 1 catch, and the card says Dec 31, 2026. **Intended**. `january-2-phone-main-then-branch.png`
- Logbook to season to the other year, walked on desktop, Pixel 7 and a 360 px phone, light and dark, on both clocks: no sideways scroll, no script errors. I opened a sample of these screenshots, light and dark: cards, bars and buttons are in order and dark text is readable. At 360 px the two links at the foot stack. `season-dark-phone-desktop.png`

**Other differences**
- `/admin`, every run: **intended** (criterion 6). The Catch times panel matches its neighbours, light and dark. The page is 227 px taller on desktop, 364 px on the phone. With that shift taken out, the lines that still differ clearly (18 on desktop light, 9 on phone dark, all opened) are the same text, drawn slightly off. `admin-catch-times.png`, `admin-lines-main-above-branch.png`
- `/catches/new`, zero tolerance only: **intended** (criterion 1), only the "When?" digits. 8:30 PM on Dec 31 survives a refused save in all four. `catch-form.png`
- `/agentic-flow`, zero tolerance only: **intended**, a side effect. "Test files" goes from 510 to 515.
- `/profiles` (order of anglers; also in one 1% run, phone dark) and a one-step colour difference on `/trips`: **noise**. Main differs from itself in the same way.
- Every other page is pixel-identical outside the masks (maps, charts, `time` elements).

**Already on main, not this card:** the floating "Mark Spot" button covers a few month names, or part of the "Catches by month" heading on desktop, until you scroll. The Trophy Case hint in three columns and "highlighted fields" with nothing highlighted are still there.

**Not looked at:** a New Year catch saved through the form (QA's), the win-back email, the shared page for a catch with a zone, flags off, the offline save, the iOS app. The suite's feed uses its fixed anchor only. Map tiles are blocked in this session.

Screenshots: `/mnt/project-files/feature-loop-2026-12-28/S2F-230/visual/head-15e9ecf4/`

## QA (round 4, 2026-12-30, PR 499's head `15e9ecf4`)
Verdict: pass (all six criteria). `CI gate` is red on this head, only from the known mutation problem (below).

Head `15e9ecf4110bf4187f8e0135794423225a84cdda` on main `ad1505a4`. History: rounds 1 to 3 (`a81bf04e`, `23d9b0ab`, `ee54cc44`) pass. No tests added, nothing pushed.

| # | Result | Evidence on this head |
| --- | --- | --- |
| 1 | pass | "catch time: an evening catch keeps its own day", New York and Los Angeles, desktop and phone; request and Vitest examples |
| 2 | pass | "a simple catch waits and is logged once", desktop and phone; `catch_time_spec.rb`, `offline_catch_form_controller.test.js` |
| 3 | pass | "a refused save keeps the time", "editing from another time zone changes nothing", "Back keeps what the angler left in the form", desktop and phone; request examples |
| 4 | pass | `catch_local_time_spec.rb`, `catch_spec.rb`, `catch_time_spec.rb`; in the browser, the form with the flag off and catches with and without a zone |
| 5 | pass | `catch_local_time_spec.rb` (one example per place, the season page now among them), the service specs, and the season page checks below |
| 6 | pass | admin journey, desktop and phone; request, Sentry, filter and admin specs; no zone name in the season page's source |

**Season page in a browser** (Chromium, desktop and Pixel 7, throwaway script, 8 of 8 passed). Catches were logged and edited through the real forms. After each step the days on the logbook cards were compared with the expected days, then with both years' pages (total, months, each species' count and best date) and the logbook link.

| Case | Result |
| --- | --- |
| Los Angeles: Dec 31 2025 8:30 PM; Jan 31 9:00 PM, May 31 8:30 PM, Nov 30 11:59 PM 2026 | Each counts in its own month and year |
| Ahead of UTC: Auckland Jan 1 8:00 AM, Jul 1 6:00 AM, Dec 31 11:59 PM; Kiritimati (UTC+14) both sides of midnight at New Year | Same |
| No zone (logged with `catch_local_time` off): Dec 31 11:30 PM, Jan 1 4:30 AM | Counts on its UTC day, as its card shows |
| Edited into another year: from a phone in Tokyo and in Kiritimati, with a zone and without | Leaves the old year's page and joins the new one |
| Both flags on; only `season_review`; only `catch_local_time`; both off | Card days are the same in all four. Page and link are there only with `season_review` on; otherwise no link and a 404 |
| Server clock at the 2027 New Year, both flags on, Los Angeles, Dec 31 8:45 PM, form left alone | Card Dec 31, 2026; link opens 2026, which has the catch; 2027 is empty. In March the link opens 2027 |

- Another angler's page shows none of it, signed out goes to sign-in, the iOS app's user agent gets the same page, axe finds nothing, no sideways scroll.
- **The checks can fail:** with `season_review.rb` from before the fix, the Los Angeles and ahead-of-UTC runs both failed (2025 said "No catches logged").

**Known limit, seen in the browser, not blocking:** at 8:30 AM on January 1, 2027 in Auckland it is still 2026 in UTC. The card says Jan 1, 2027, the link opens 2026, that page says "No catches logged in 2026.", and `/logbook/2027` is a 404. Once it is 2027 in UTC, page, card and link agree. This is S2F-240's rule that years open by UTC; it lasts at most 14 hours a year, and only for zones ahead of UTC.

**Run here:** `bin/verify --fast` passed (4,896 examples, 0 failures, 64 pending; 459 Vitest). Both cards' changed Ruby specs plus the two season review specs: 726 examples, 0 failures, on the real clock and under each of `utc-midnight`, `month-end`, `year-end`, `leap-day`. `bin/e2e` for the season, catch time, offline and admin journeys and the Turbo test: 45 passed. `yarn test` 586 passed. `bin/spec-for` was not run separately.
**CI:** 3 of 4 mutation jobs stop at `app/controllers/admin/base_controller.rb`, "failed without any mutation" (`Errno::ENOENT`), before testing their mutants. The fourth killed all of its own. So most mutants are untested on this head; `bin/mutation-test` was not run here. Every other check is green.
**Not covered:** Safari and the real iOS app; the New Year clock runs with a flag off; the clock was moved in the app and the browser, not in Postgres.
**Screenshots:** `/mnt/project-files/feature-loop-2026-12-28/S2F-230/qa-15e9ecf4/`

Review, 2026-12-30: PR 499 head `a3c321f2295bfb0806538dca430f7627ea498822` on main `c0485d97`: approve. This card's code is the same as approved at `15e9ecf4`; the new mutation runner change is judged in S2F-233, "Review (round 6)". `CI gate` was still running.

## QA (round 5, 2026-12-30, PR 499's head `a3c321f2`)
Verdict: pass (all six criteria). `CI gate` was still running at 14:36Z, waiting for XCUITest; every other check that applies is green, all 4 mutation jobs among them (red in round 4).

Head `a3c321f2295bfb0806538dca430f7627ea498822` on main `c0485d97`. History: rounds 1 to 4 (`a81bf04e`, `23d9b0ab`, `ee54cc44`, `15e9ecf4`) pass. No file in `app/`, `config/`, `lib/`, `db/` or `e2e/` changed since `15e9ecf4`, so the round 4 results carry over. The journeys below ran again once, on desktop and phone. No tests added, nothing pushed.

| # | Result | Run again on this head | Carried over from `15e9ecf4` |
| --- | --- | --- | --- |
| 1 | pass | "an evening catch keeps its own day", New York and Los Angeles | request examples under the four clocks |
| 2 | pass | all "catch form offline" journeys | `catch_time_spec.rb` under the four clocks |
| 3 | pass | "a refused save keeps the time", "editing from another time zone changes nothing", "Back keeps what the angler left in the form" | request examples under the four clocks |
| 4 | pass | nothing in a browser | flag off, and catches with and without a zone, in the browser; request, model and service specs |
| 5 | pass | the three season review journeys | one request example per place; the season page checks in a browser |
| 6 | pass | nothing in a browser | admin journey; request, Sentry, filter and admin specs |

**Run here:** those journeys, 40 of 40 passed (2 workers). `bin/verify --fast` passed (4,897 examples, 0 failures, 64 pending; 459 Vitest). The four `SPEC_CLOCK` runs were not repeated.
**Known limit** from round 4 (New Year's morning ahead of UTC) is unchanged and not blocking.
**Not covered:** Safari and the real iOS app.
The mutation check change is tested in S2F-233's section for this head.

Risk, 2026-12-30: PR 499 head `a3c321f2295bfb0806538dca430f7627ea498822` (ships this card): hard_stop/high (gate_integrity, mutation runner only; Scott merges), changed Ruby lines 100% (52/52), 0 gaps, `CI gate` still running at 14:54Z. Details: S2F-233 card.

Review, 2026-12-31: PR 499 head `939ff40f78f27f6471d3e2ec68bab913a35840d6` (ships this card; catch-up with main `61b2d645`): approve, 0 findings. This card's catch times admin tests are byte-identical after the conflict in `spec/requests/admin_spec.rb`; `CI gate` still running at 20:56Z. Details: S2F-233 card, round 7.

## QA (round 6, 2026-12-31, PR 499's head `939ff40f`)
Verdict: pass (all six criteria).

Head `939ff40f78f27f6471d3e2ec68bab913a35840d6` on main `61b2d645`. History: rounds 1 to 5 (`a81bf04e`, `23d9b0ab`, `ee54cc44`, `15e9ecf4`, `a3c321f2`) pass. Since `a3c321f2` only PR 509 came in from main: the Total row in `_blog_views.html.erb`, its request example and an app map line. No tests added, nothing pushed.

| # | Result | Run again on this head | Carried over from `15e9ecf4` and `a3c321f2` |
| --- | --- | --- | --- |
| 1 | pass | "an evening catch keeps its own day", New York and Los Angeles; request and Vitest examples | nothing |
| 2 | pass | all "catch form offline" journeys; `catch_time_spec.rb`, Vitest | nothing |
| 3 | pass | "a refused save keeps the time", "editing from another time zone changes nothing", "Back keeps what the angler left in the form"; request examples | nothing |
| 4 | pass | request, model and service specs | the flag-off form, and catches with and without a zone, in a browser |
| 5 | pass | the three season review journeys; request and service specs | the season page's wider browser checks (Auckland, Kiritimati, edits across years) |
| 6 | pass | admin journey; request, Sentry, filter and admin specs; the panel check below | nothing |

**`/admin` in a browser** (throwaway script, 1280 px and Pixel 7, 2 of 2 passed): Catch times, blog views and blog grades show together.
- Catch times: 4 catches from the form, 3 with a zone, 75%. A bite mode catch and one sent late were left out. No zone name in the panel.
- Blog views: Total 1,376 all time and 1,340 for 7 days, equal to the sum of the 9 rows and to the views put in (plus the estimated 20). A view 6 days old counts in the 7 days; one 7 days old does not. The cells line up with the header.
- Blog grades: 8 posts, all graded; the details open.
- No script errors, axe finds nothing in the three panels, and the phone page does not scroll sideways at 360, 390 or 412 px.

**Dates:** no test found that depends on today's date.
- The real run was on Dec 31, about 21:00 UTC.
- This PR's changed Ruby specs (all but `mutation_spec.rb`): 727 examples, 0 failures, at each of `year-end`, Jan 1 2027 08:30 UTC and `leap-day`.
- With app, browser and test clocks moved to Jan 1 2027 00:20 and 09:00 UTC (scratch copy, desktop only), the admin, season review, catch time and simple offline catch journeys passed, 10 of 10 each time.

**Run here:** journeys 42 of 42, desktop and phone (2 workers, no retries). `bin/verify --fast` passed (4,898 examples, 0 failures, 64 pending; 459 Vitest).
**Known limit** from round 4, not blocking, and live tonight: on New Year's morning ahead of UTC, the season link opens the old year until midnight UTC.
**Not covered:** Safari and the real iOS app; the full suite and system specs were left to CI.
**Screenshots:** `/mnt/project-files/feature-loop-2026-12-28/S2F-230/qa-939ff40f/`
**CI:** `CI gate` green on this head (21:11Z), XCUITest and Playwright included.

Risk, 2026-12-31: PR 499 head `939ff40f78f27f6471d3e2ec68bab913a35840d6` (ships this card): hard_stop/high, only for `gate_integrity` on the mutation runner; changed Ruby lines 100% (52/52), 0 gaps, `CI gate` success; migration and `db/schema.rb` byte-identical to the audited `30331125`. Details: S2F-233 card, Risk for that head.
