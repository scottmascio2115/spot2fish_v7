---
id: S2F-090
title: '"How was it?" on a spot page: post a bite report (with optional ice thickness) and see your own'
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-053
branch: card/S2F-090-bite-report-form-and-own-list
depends_on: [S2F-089]   # table, model, rules
touches_schema: false
ios: false
flag: spot_bite_reports
hard_stop: [gate_integrity]  # only the new docs/feature_flags.yml entry: class privacy is outside the NewFlagEntries exemption (script/agent_loop/new_flag_entries.rb LOOP_CLASSES), so Scott approves the entry at merge
overlaps: [S2F-091, S2F-081, S2F-083]     # judge: S2F-081 edits config/routes.rb, S2F-083 edits spots/show.html.erb; app/views/spots/show.html.erb, config/routes.rb (also check any I-050..I-052 card touching config/routes.rb or spots/show)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, flag-rollout, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: null
---

## Why
I-053: walking off the water, an angler wants one tap to record how the spot fished, including a
skunked day, so their own record stays honest and their crew gets fresh word (S2F-091 shows it to
the crew). Scott (2026-12-17 22:23Z) allowed an optional, angler-reported ice thickness that is
never presented as safe or verified, with a "check with your state agency" line. This card is the
form and the reporter's own list on the spot page, behind `spot_bite_reports`.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. An angler who can open a spot (an owner, a member it was shared with, or anyone on a public spot) sees a "How was it?" card on the spot page with four choices (Skunked (no bites), Slow, Good, Hot), an optional note (140 characters), an optional "Ice thickness (inches)" field and the line "Seen for 7 days by this spot's owners and anglers who follow you." Choosing one and pressing "Post report" saves it, returns to the spot page with "Bite report posted." and shows it at the top of "Your bite reports here".
   Verify: e2e: `e2e/journeys.spec.ts` "bite reports: post a skunked day and an ice report on a public spot, see them in your own list, delete one" (desktop and Pixel 7) · integration: `spec/requests/spot_reports_spec.rb` "an owner, a share recipient and a member on a public spot can post"
2. Refusals: a signed-out visitor is sent to sign in and a member without accepted terms to the terms page; a spot the member cannot view, or one whose owner has blocked them or they blocked, answers the same 404 as a missing id; a member whose posting is suspended gets the usual "Your account is under review..." message and nothing is saved; an invalid report (no bite, a 141-character note, ice 0 or 61) re-renders the spot page with 422 and the field's error; a repeat within 6 hours or a 21st in a day is refused with the model's message.
   Verify: integration: `spec/requests/spot_reports_spec.rb` "redirects a signed-out visitor", "sends a member without terms to the EULA page", "another angler's private spot answers 404", "blocked either way answers 404", "a suspended poster cannot post", "an invalid report re-renders with 422", "a repeat within 6 hours is refused" · `spec/routing/ownership_sweep_spec.rb` rules for `spot_reports#create` and `spot_reports#destroy`
3. "Your bite reports here" lists the viewer's own reports at this spot, all ages, newest first, up to 10: bite label, the date ("Today", "Yesterday", else "Dec 14"), the note, an "Under review" chip on one that was reported, and a Delete button; Delete removes it after a confirm. Deleting someone else's report answers 404 and deletes nothing. With no reports of their own the section is not rendered.
   Verify: e2e: same journey · integration: `spec/requests/spot_reports_spec.rb` "lists only the viewer's own reports, newest first, at most 10", "shows Under review on a reported one", "the author can delete", "deleting another angler's report answers 404"
4. Wherever an ice thickness is shown it reads "Ice: 6.5 in (angler-reported, Dec 17)" followed by the line "Not a safety guarantee. Check ice conditions with your state agency before going out." No text near it calls the ice safe, verified or confirmed; a report without ice shows no ice line and no disclaimer.
   Verify: unit: `spec/helpers/spot_reports_helper_spec.rb` "formats the ice line with the report date", "always adds the state-agency line", "never says safe, verified or confirmed", "renders nothing without ice thickness" · e2e: same journey (ice line and disclaimer visible)
5. With `spot_bite_reports` off for the viewer the spot page is exactly as before (no card, no list) and `POST`/`DELETE` to the bite report routes answer 404; the public spot pages (`/fishing-spots/...`), the sitemap, feed and discover never show the form or any report.
   Verify: integration: `spec/requests/spot_reports_spec.rb` "flag off: no card, no list, both routes 404"; `spec/requests/public_spots_spec.rb` "never shows bite reports or the bite report form" · e2e: `e2e/pages.spec.ts` public spot page has no "How was it?" (existing public-page test, one assertion added)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Routes, inside the existing `resources :spots do` block: `resources :bite_reports, only: %i[create destroy], controller: 'spot_reports'` (`POST /spots/:spot_id/bite_reports`, `DELETE /spots/:spot_id/bite_reports/:id`). No GET route (so `e2e/route_coverage.yml` is unchanged); no index page.
- `SpotReportsController < ApplicationController`: `authenticate_user!` and `ensure_eula!` inherited, nothing skipped. `before_action :require_flag` (`raise ActiveRecord::RecordNotFound unless FeatureFlag.enabled?(:spot_bite_reports, current_user)`), `before_action :set_viewable_spot` (same rule as `SpotsController#set_viewable_spot`: `Spot.find`, 404 unless `viewable_by?`, `hide_from_blocked!(@spot.user_ids)` unless owner, and a spot under review for a non-owner non-admin is a 404 here), `before_action :block_suspended_poster, only: :create`.
- `create`: `current_user.spot_reports.new(spot: @spot, **spot_report_params)`; strong params `params.require(:spot_report).permit(:bite, :note, :ice_thickness_in)` (never `spot_id` or `user_id` from params). Success: `redirect_to spot_path(@spot, anchor: 'bite_reports'), notice: 'Bite report posted.'`. Invalid: `render 'spots/show', status: :unprocessable_content` with `@spot_report` holding errors (the form partial uses it when present).
- `destroy`: `current_user.spot_reports.where(spot: @spot).find(params[:id]).destroy` (anything else 404); redirect to the same anchor with `notice: 'Bite report deleted.'`.
- Views: `app/views/spot_reports/_form.html.erb` (card id `bite_reports`, header `m3_icon('phishing')` "How was it?", the four bites as a radio group styled as Material chips, `MaterialFormBuilder` text field for the note with `maxlength: 140`, number field for ice with `step: 0.5`, `min: 0.5`, `max: 60`, `inputmode: decimal`, submit `m3-btn m3-btn--filled` "Post report", the who-sees-it line as helper text) and `_own_list.html.erb` ("Your bite reports here", delete via `button_to ... method: :delete, class: 'm3-btn m3-btn--text', form: { data: { turbo_confirm: 'Delete this bite report?' } }`). Rendered from `spots/show.html.erb` after the `SpotPatterns` block, only when `FeatureFlag.enabled?(:spot_bite_reports, current_user)`; form first, own list under it. New SCSS only if needed, in `components/_bite-reports.scss` (imported).
- Helper `app/helpers/spot_reports_helper.rb`: `bite_label(report)` (from `SpotReport::BITE_LABELS`), `bite_report_date(report)`, `ice_line(report)` returning the line plus `ICE_DISCLAIMER = 'Not a safety guarantee. Check ice conditions with your state agency before going out.'` or nil. S2F-091 reuses all three.
- Own list query: `current_user.spot_reports.where(spot: @spot).order(created_at: :desc).limit(10)`, under-review chip from one `Report.pending.where(reportable_type: 'SpotReport', reportable_id: ids).pluck(:reportable_id)` (no per-row query).
- Nothing in these partials renders coordinates, a map, or any other angler's name. Dates use the app's time zone (UTC), as elsewhere.
- Flag `spot_bite_reports`, off in production; never set `FEATURE_SPOT_BITE_REPORTS` outside tests in this PR. New `docs/feature_flags.yml` entry appended at the end of `flags:`, nothing else in the file touched, only the fields in `NewFlagEntries::FIELDS`:
  ```yaml
    spot_bite_reports:
      added: "<merge date>"
      summary: Bite reports on a spot page (bite, short note, optional angler-reported ice thickness), the reporter's own list, and the crew panel seen by the spot's owners and the reporter's followers for 7 days (S2F-090, S2F-091).
      class: privacy
      code:
        - app/controllers/spot_reports_controller.rb
        - app/models/spot_report.rb
        - app/helpers/spot_reports_helper.rb
        - app/views/spot_reports/**
        - app/views/spots/show.html.erb
      metric: /admin Bite reports section (S2F-092); weekly active anglers include bite reports
  ```
  Class `privacy` because S2F-091 shows one member's dated presence at a spot to others (registry: "shows locations or one member's data to others: Scott only"). That puts the entry outside the loop's exemption, hence `hard_stop: [gate_integrity]` for this one entry; the entry already lists S2F-091's files so S2F-091 does not edit the registry. Advancing the flag is Scott's (privacy class).
- Judge: hard_stop [gate_integrity] confirmed, limited to adding the one `spot_bite_reports` entry above (class privacy, outside NewFlagEntries::LOOP_CLASSES); Scott approves it at merge. Any other gate path, or any edit to an existing registry line, sends the card back.
- Judge: follows are one-way with no approval (app/models/follow.rb), so "anglers who follow you" can include people the reporter does not know; the who-sees-it line on the form says exactly that, which is the reporter's per-report opt-in. Privacy-auditor runs on this PR and on S2F-091.
- `docs/app_map.yml`: controller, helper, `app/views/spot_reports/**` and specs to the `spots` feature; routes list gains `POST/DELETE /spots/:spot_id/bite_reports`; one summary sentence.

## Out of scope
- The crew panel (S2F-091) and admin/active-angler counts (S2F-092).
- Editing a report (delete and post again), photos on a report, a GET page or logbook tab listing all of an angler's reports across spots.
- Slice 2 (crew feed item for "hot", bite mode's Done offering a report): DEFERRED.
- Any iOS-native work; the page renders in the Hotwire Native shell as-is.

## Notes for the developer
- Files: `config/routes.rb`, `app/controllers/spot_reports_controller.rb`, `app/helpers/spot_reports_helper.rb`, `app/views/spot_reports/_form.html.erb`, `app/views/spot_reports/_own_list.html.erb`, `app/views/spots/show.html.erb`, `docs/feature_flags.yml`, `docs/app_map.yml`, `spec/requests/spot_reports_spec.rb`, `spec/helpers/spot_reports_helper_spec.rb`, `spec/routing/ownership_sweep_spec.rb`, `spec/requests/public_spots_spec.rb`, `e2e/journeys.spec.ts`, `e2e/pages.spec.ts`.
- Invariants: spot privacy (no coordinates in these partials; `spec/routing/location_privacy_sweep_spec.rb` already covers `spots#show`); never trust ids from params (spot from the route + `viewable_by?`, report from `current_user.spot_reports`); blocks both ways; `ensure_eula!` stays on; N+1 (own list is 2 fixed queries); Turbo prefetch stays off.
- `spec/routing/native_csrf_sweep_spec.rb` and `route_safety_net_spec.rb` will see the new POST/DELETE; make them pass, don't add exemptions.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off case. Under `bin/e2e`, enable it the way the bite-mode journey does.
- Journey: QA angler opens a public spot owned by another QA angler, posts "Skunked (no bites)" with a note, then (after the 6-hour rule: use a second public spot) posts "Slow" with ice 6.5 and sees the ice line and disclaimer, deletes the first.
- Hard stop: the risk scorer will report gate_integrity for `docs/feature_flags.yml`; that is expected for this card only. If it reports any other gate path, stop and send the card back.
- Visual reviewer: spot page with the card, both viewports, flag on.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1), hard_stop [gate_integrity] for the privacy-class registry entry (Scott at merge); judge filled overlaps (S2F-081 routes, S2F-083 spots/show)

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/348 (branch `card/S2F-090-bite-report-form-and-own-list`, head e31b84a, base main f6a877d). Assigned to scottmascio2115.
- Quick checks (2026-12-18, all passed): `bin/verify --fast`, `bin/lint`, `bin/rubocop` on changed files, `bin/app-map --check`, `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby --base origin/main` (45/45 lines, 16/16 arms), `bin/spec-for --no-system` (2623 examples, 0 failures). No JS changed, so no `yarn test` change (Vitest ran in verify --fast: 75 passed).
- CI gate on e31b84a: green (completed success).
- `bin/risk-score --base origin/main`: hard_stop, only `gate_integrity: docs/feature_flags.yml` (the expected one entry; no other gate path).
- SPEC_CLOCK: new/changed spec files pass under utc-midnight, month-end, year-end, leap-day (91 examples each).

Red first (commit dffe96a, before any app code):
- `bin/rspec spec/requests/spot_reports_spec.rb` -> 26 examples failing with `NoMethodError: undefined method 'spot_bite_reports_path'` / `'spot_bite_report_path'` (no route), and "shows the four choices..." / "never renders coordinates..." with `expected nil.present? to be truthy` (no card).
- `bin/rspec spec/helpers/spot_reports_helper_spec.rb` -> `NameError: uninitialized constant SpotReportsHelper`.
- `bin/rspec spec/routing/ownership_sweep_spec.rb` -> rules for spot_reports#create/#destroy: `NoMethodError ... spot_bite_reports_path`; "has a rule for every signed-in route": `expected ["spot_reports#create", "spot_reports#destroy"].empty? to be truthy`.
- `bin/rspec spec/models/user_smoke_test_spec.rb:33` -> `expected {catches: 0, comments: 0, likes: 0, posts: 0, spots: 0} to include {spot_reports: 1}`.
- `spec/requests/public_spots_spec.rb` "never shows bite reports or the bite report form" passed before the code (a guard: the public page never had it) and still passes.
- `bin/e2e --no-build e2e/journeys.spec.ts -g "bite reports" --project journeys-desktop` -> `expect(locator).toBeVisible() failed ... element(s) not found` at `card.getByText('How was it?')`.
- `bin/e2e --no-build e2e/features.spec.ts -g "How was it"` -> `Error: the flag is on in the CI e2e job: no How was it? card is a failure there`.

bin/e2e after the code: journey "bite reports: ..." passed on journeys-desktop and journeys-mobile; features "a public spot page offers How was it? when bite reports are on" passed; pages "a state hub, a city hub and a spot page render from the directory links" (assertion added) passed.

Files changed:
- New: `app/controllers/spot_reports_controller.rb`, `app/helpers/spot_reports_helper.rb`, `app/views/spot_reports/_form.html.erb`, `app/views/spot_reports/_own_list.html.erb`, `app/assets/stylesheets/components/_bite-reports.scss`, `spec/requests/spot_reports_spec.rb`, `spec/helpers/spot_reports_helper_spec.rb`.
- Changed: `config/routes.rb`, `app/views/spots/show.html.erb`, `app/assets/stylesheets/application.scss`, `app/models/concerns/smoke_account.rb` (S2F-089 follow-up: `spot_reports` purged for smoke accounts), `docs/feature_flags.yml` (one appended entry), `docs/app_map.yml` (spots feature: code, specs, routes, summary, notes), `spec/coverage/floor.rb` (controller added to CRITICAL_FILES at 100/100), `spec/routing/ownership_sweep_spec.rb`, `spec/requests/public_spots_spec.rb`, `spec/models/user_smoke_test_spec.rb`, `e2e/journeys.spec.ts`, `e2e/pages.spec.ts`, `e2e/features.spec.ts`.

For the reviewer:
- `docs/feature_flags.yml` entry `added: "2026-12-18"`: the card says "<merge date>"; change it if the merge lands on another day.
- `Spot.find(params[:spot_id])` carries an inline `rubocop:disable Spot2fish/UnscopedParamsFinder` with its reason (viewable_by? on the next line refuses it), the same pattern as `CommentsController`.
- After a Turbo form submit the browser URL loses the `#bite_reports` fragment (Turbo follows the redirect by fetch); the redirect itself carries the anchor (request spec), and the journey accepts either URL.
- `destroy` runs `set_viewable_spot` too (per the design), so an author whose spot became invisible to them (unshared, blocked) cannot delete their old report there.
- Ice field uses `step: 0.5` per the design, so the browser refuses e.g. 4.3 client-side even though the model allows one decimal.
- Not done: no `config/mutation.yml` subject for the controller (it is a gate path, and touching it would add a second gate_integrity stop); worth a follow-up idea if wanted.
- Extra e2e: `e2e/features.spec.ts` read-safe check (S2F-089 follow-up "add an e2e test once members can create bite reports"), using `present || !bootedLocally`, no `test.skip`.
- Local env only (not in the repo): Playwright 1.65.2 wants chromium_headless_shell-1255, the image has 1243 and cdn.playwright.dev is blocked, so I symlinked `/opt/pw-browsers/chromium_headless_shell-1255` -> `-1243` to run `bin/e2e`.

## Review
History: round 1 (2026-12-18), this one.

Verdict: approve

Reviewed PR 348 at head e31b84a460f074f21e742012b813915a88c9625f against main f6a877d (merge-base f6a877d), full diff read. `CI gate` on e31b84a: completed success. Ran locally (TEST_DATABASE_NAME=spot2fish_test_s2f090_review): spot_reports request + helper specs, ownership, native CSRF and location-privacy sweeps, public_spots, user_smoke_test: 303 examples, 0 failures.

Findings: none blocking.

Privacy audit (privacy-auditor checklist, run by the reviewer on the diff): 0 findings (0 HIGH / 0 MED / 0 LOW).
- Raw coordinates: `_form` and `_own_list` render no coordinate, map or other angler's name (request spec "never renders coordinates or a map" with a 45.123456/-93.654321 spot). The 422 re-render reuses `spots/show` -> `spots/_spot`, which goes through `display_lat/display_long(current_user)`, so non-owners still get rounded coordinates; the POST URL carries only ids.
- Public surfaces: no GET route, nothing skips `authenticate_user!`/`ensure_eula!`; public spot page, sitemap, feed and discover untouched (`public_spots_spec` guest and signed-in, `e2e/pages.spec.ts` assertion).
- Param trust: spot from the route + `Spot#viewable_by?` + `hide_from_blocked!` both ways + under-review 404; report only from `current_user.spot_reports.where(spot: @spot)`; strong params permit bite/note/ice only (spec posts a foreign `spot_id`/`user_id` and checks they are ignored).
- `SpotReport.crew_recent` is correctly not used here: this card shows only the viewer's own reports, a strict subset of `SpotReport#viewable_by?` (author always). The crew panel and its `crew_recent` use are S2F-091's audit.
- Ice copy: "Ice: 6.5 in (angler-reported, Dec 17)" plus `ICE_DISCLAIMER`; helper spec and journey assert no safe/verified/confirmed; no ice -> no line, no disclaimer.

Flag: `spot_bite_reports` entry appended at the end of `flags:`, only `NewFlagEntries::FIELDS` keys, `class: privacy` (correct: S2F-091 shows one member's dated presence to others), no other registry line touched, no `FEATURE_SPOT_BITE_REPORTS` set anywhere in the repo, so it is off in production. Scott approved the entry; `bin/risk-score` reports only this gate_integrity path, as the card expects.

Scope: `app/models/concerns/smoke_account.rb` (+ `spec/models/user_smoke_test_spec.rb`) and the `e2e/features.spec.ts` read-only check are outside the card's file list but are the two hand-overs S2F-089's review/QA addressed to this card; `spec/coverage/floor.rb` only tightens (new controller at 100/100). Accepted.

Test-driven: dffe96a (tests only) precedes e31b84a (code); `## Dev` has Red first lines. Test edits in the code commit checked: the journey URL regex now accepts a missing `#bite_reports` (Turbo drops the fragment; the redirect's anchor is asserted in the request spec), the helper time-zone example was replaced by one that still fails without `in_time_zone`, and the destroy ownership rule dropped `expect(reached)...` because the card's design has the action run and look the report up among the member's own. None loosens a pre-existing test.

Optional:
- `spec/requests/spot_reports_spec.rb` (DELETE block): no request spec for destroy on a spot the author can no longer view (unshared, blocked either way, under review). Today that is a 404 by design (card: `set_viewable_spot` on both actions), so an author who loses access cannot delete their own report, which the spot's owners may still see for 7 days. Suggest a follow-up idea: let an author always delete their own bite report (`current_user.spot_reports.find`), with request specs for those cases.
- Mutation: no `config/mutation.yml` subject for `SpotReportsController` (a gate path; adding it here would widen the hard stop). Worth a follow-up idea: a subject on `#set_viewable_spot`, `#spot_report_params` and `#destroy` with `spot_reports_spec` + `ownership_sweep_spec`, since a wrong line there is an authorization hole. The 100/100 coverage floor covers it meanwhile.
- `docs/feature_flags.yml` `added: "2026-12-18"`: correct it if the merge lands on another day.

Review-only principles: 1 ok · 2 n/a · 3 ok (`rubocop:disable Spot2fish/UnscopedParamsFinder` at spot_reports_controller.rb:40, reason true: `viewable_by?` on the next line) · 4 n/a · 5 ok (form not in a turbo-frame; 422 render, redirects; `block_suspended_poster` already answers turbo_stream) · 6 n/a · 7 n/a · 8 n/a · 9 ok (suspension stub is the input, not the controller under test) · 10 ok (Block both ways enforced; own reports show the "Under review" chip, Reportable unchanged) · 11 ok (journey runs desktop and Pixel 7; no system spec added) · 12 ok

## QA
History: round 1 (2026-12-18), this one.

Tested PR 348 at e31b84a in /home/user/wt/S2F-090 (TEST_DATABASE_NAME=spot2fish_test_s2f090_qa). Pushed tests only: **3b93d9b** "Add QA tests for S2F-090 bite reports" (`spec/requests/spot_reports_spec.rb` describe "QA: boundaries, Turbo submits, escaping and other surfaces", 10 examples; `e2e/journeys.spec.ts` "bite reports: no bite chosen and a repeat are refused on the page, and a dismissed confirm deletes nothing"). Re-score risk on the new head.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | "How was it?" card for owner / share recipient / public-spot member; post -> "Bite report posted." -> top of own list | pass | `spot_reports_spec` "an owner, a share recipient and a member on a public spot can post", "shows the new report at the top..."; journey (desktop + Pixel 7) passed via `bin/e2e`; manual on :3090 as QA Friend (Public Pier, Shared Creek) and QA Admin: `/tmp/s2f090qa_shots/desktop-1-card.png`, `desktop-4-posted.png`, `pixel7-4-posted.png`; Turbo Native UA: card renders (`app-variant-owner.png`) |
| 2 | Refusals: signed out, no terms, not viewable / blocked either way = 404, suspended, invalid 422 with field error, 6 h repeat, 21st/day | pass | developer's named examples + ownership sweep pass; QA added: Turbo submits (422 returns HTML, suspended gets turbo-stream message, hidden/missing spot 404 with "Record not found"), edges accepted (note 140, ice 0.5, ice 60), non-owner 422 page keeps coordinates fuzzed; browser: no bite -> "Choose how the bite was." (`pixel7-2-no-bite-error.png`), repeat -> "You reported this spot in the last 6 hours" (`*-5-repeat.png`), QA Friend on the honey hole -> /spots "Record not found"; ice 61 is refused client-side by `max` (server 422 covered by spec) |
| 3 | Own list: own only, newest first, max 10, Today/Yesterday/"Dec 14", Under review chip, Delete after confirm; others' report 404; no section without reports | pass | developer's named examples; QA: note markup escaped, suspended member can still delete, blocked member's delete 404 (by design); browser: confirm "Delete this bite report?", dismiss keeps the row, accept removes it and the section (new journey + manual, both widths) |
| 4 | Ice line "Ice: 6.5 in (angler-reported, Dec 17)" + state-agency line; never safe/verified/confirmed; no ice -> nothing | pass (with finding F1) | helper spec 4 named examples; journey regex + no `\b(safe|verified|confirmed)\b`; manual: "Ice: 6.5 in (angler-reported, Dec 18)" + disclaimer, word check false on both widths |
| 5 | Flag off: page as before, POST/DELETE 404; public pages, sitemap, feed, discover never show form/report | pass | "flag off: no card, no list, both routes 404"; QA: `FEATURE_SPOT_BITE_REPORTS=admins` -> member gets no card + 404, admin gets both; feed, discover, sitemap.xml, /fishing-spots never contain a report note, the form or "angler-reported"; `public_spots_spec` guard; `e2e/pages.spec.ts` and `features.spec.ts` checks passed via `bin/e2e` |

Findings
- F1 (non-blocking, UI, fix before widening the flag): on Pixel 7 at the bottom of the spot page the fixed "Mark Spot" FAB overlaps the last own-list row, covering the end of the disclaimer ("...agency before going out."); measured disclaimer 683-722px vs FAB 715-763px in an 839px viewport. Screenshot `/tmp/s2f090qa_shots/pixel7-6-bottom-viewport.png`. Repro: phone width, own spot with one ice report, scroll to the bottom. Suggest bottom margin on the bite-reports section (or page) clearing the FAB.
- Note: a signed-out POST without a CSRF token gets 422 (forgery protection) before the sign-in redirect; with a token (spec) it redirects to sign-in. Expected.

Time: card specs + `spec/models/spot_report_spec.rb` (136 examples) pass under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day; all dated records created under `travel_to`.
Test worth: each criterion has an asserting example that fails if the guard/limit/label flips (checked against the controller, helper and partials); no mutation subject is touched (`config/mutation.yml` not in the diff). Tests accompany code and changed-lines coverage reported ok by the developer at e31b84a; CI gate green there.
Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system` (2633 examples, 0 failures), `bin/lint`, `bin/test-hygiene`, `bin/e2e` for the two bite-report journeys (desktop + mobile), the pages and features bite checks. Not run: full `bin/verify` (CI gate on 3b93d9b is the full run).
iOS: card is `ios: false`; Turbo Native UA renders the card in the `:app` layout.

Verdict: pass

## Risk
Verdict: hard_stop
- Head 3b93d9b vs origin/main: tier high, 45 structural points (spot_privacy +20 app/views/spots/show.html.erb, routes +5 config/routes.rb, size +20; 20 files, 1065 lines).
- Changed-line coverage 100.0% (45/45); tier high needs 95%. Full suite (system specs excluded, no Chrome in this session): 5252 examples, 0 failures, 63 pending; line 97.73%, branch 90.50%. System specs and the rest ran in CI.
- CI gate on 3b93d9b: completed, success. No failed check among the check runs.
- Hard stop: gate_integrity, docs/feature_flags.yml. The diff to that file is only the appended entry spot_bite_reports (class privacy, added 2026-12-18, 11 lines, no existing entry changed). Nothing in the diff sets the flag on (no FEATURE_SPOT_BITE_REPORTS anywhere), so it starts off. No other gate path (workflows, loop scripts, lint or security config) is touched; docs/app_map.yml and spec/coverage/floor.rb (adds a 100/100 floor for the new controller) are not hard-stop paths.
- Scott's approval of exactly this entry is recorded in work/decisions.md line 352 (decision card, 2026-12-18 00:45Z, "Yes, build it"). The script cannot read that, and the scorer does not lower a verdict, so the verdict stays hard_stop. The releaser applies the recorded approval (needs_scott, answered) at merge.
- Gaps: 0. Raises: none.
- Note: app/models/concerns/smoke_account.rb adds spot_reports to CONTENT_ASSOCIATIONS (spec in spec/models/user_smoke_test_spec.rb); reviewed, no concern.
- History: first scoring round.

- 2026-12-19 catch-up (orchestrator record): merged main a37e236 (PR 351, Gemfile.lock crass only) -> head c782150, no conflicts, bin/verify --fast passed, bin/catch-up-check clean. Earlier verdicts carry. Flag entry added: "2026-12-18" kept (merge lands 12-19 UTC; one day, cleanup timing unaffected in practice).

## Release
- 2026-12-19: merged PR 348 (squash, head c782150), merge sha 17a63235ada9f57e6337e7d43dcc87e8b87ba5b1. Previous release (rollback target): Heroku v225, commit a37e2362aab4fd30cfd53d26b817525aad0e0499. Hard stop gate_integrity re-checked by the releaser: only the appended spot_bite_reports entry (class privacy, off), applied Scott's recorded approval (decisions.md, 2026-12-18 00:45Z). Watch: release-watcher.

Status: released
- Heroku v226 (commit 17a6323), created 2026-12-19T05:06:53Z (SINCE); previous v225 (a37e236). Release phase succeeded, no schema change.
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50447046171 (Post-deploy gate 17a6323): success.
- Sentry watch (foreground windows 9+9+8 min, same --since, covering 05:06:53 to 05:37:42): healthy, no regression, no new issues. monitor.yml latest run (2026-12-18) predates the release.
- Nothing undone; flag spot_bite_reports stays off.
