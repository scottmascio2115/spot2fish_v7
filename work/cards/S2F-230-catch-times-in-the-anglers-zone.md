---
id: S2F-230
title: The catch form opens in the angler's own time, and catch dates show their own day
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: null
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
