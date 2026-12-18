---
id: S2F-090
title: '"How was it?" on a spot page: post a bite report (with optional ice thickness) and see your own'
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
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
