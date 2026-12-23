---
id: S2F-210
title: Deleting a catch, spot or trip asks "are you sure?" first
status: in_review
idea: I-096
branch: card/S2F-210-confirm-before-delete
depends_on: []
touches_schema: false
ios: false
flag: delete_confirm
hard_stop: []
overlaps: []   # e2e/journeys.spec.ts may also be touched by S2F-185 / PR 446: catch up before release
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 448
---

## Why
One tap on "Delete catch" (app/views/catches/edit.html.erb:13), "Delete" (app/views/spots/edit.html.erb:13) or "Delete trip" (app/views/trips/show.html.erb:46) removes the record with its photos and trophies, with no confirm. Delete account, post delete and block already use `data-turbo-confirm`. Idea I-096, judge 4.1 (2026-12-23).

## Acceptance criteria
1. With delete_confirm on, tapping Delete catch shows a confirm dialog; dismissing it deletes nothing, accepting it deletes the catch as today.
   Verify: e2e: e2e/journeys.spec.ts "delete catch asks first" (dismiss + accept) · integration: existing catches destroy request specs still pass
2. Same for Delete (spot) on the spot edit page.
   Verify: e2e: e2e/journeys.spec.ts "delete spot asks first"
3. Same for Delete trip on the trip page.
   Verify: e2e: e2e/journeys.spec.ts "delete trip asks first"
4. With delete_confirm off, the three buttons render exactly as today (no data-turbo-confirm).
   Verify: integration: request/view spec rendering each page with the flag off and on
5. delete_confirm is listed in docs/feature_flags.yml (class ui, starts off).
   Verify: unit: the feature_flags registry spec / bin/flag status

## Design decisions
- Use the house pattern: `data: { turbo_confirm: "..." }` on the existing button_to, gated by `FeatureFlag.enabled?(:delete_confirm, current_user)`.
- Copy: "Delete this catch? This can't be undone." / "Delete this spot? This can't be undone." / "Delete this trip? This can't be undone."
- No change to controllers, routes or what gets deleted.

## Out of scope
- Other delete buttons (comments, photos). iOS native code (the shell already shows turbo_confirm dialogs).

## Notes for the developer
- Existing S2F-130 journey (catch deletion) accepts a dialog before clicking, so it should keep passing; check it.
- Add any new files to docs/app_map.yml. New flag entry: follow existing entries in docs/feature_flags.yml.

## Log
- 2026-12-23 orchestrator: created from I-096 (judge 4.1).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/448 (branch card/S2F-210-confirm-before-delete, head aeb82c69)
- Quick checks passed (2026-12-23): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check`, `bin/test-hygiene`; new request examples green with SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- CI gate on aeb82c69: green (RSpec system + non-system, Playwright e2e 248 passed, all others success or not applicable).
- Red first:
  - `bin/rspec spec/requests/catches_spec.rb -e "Delete catch link"`: `expected: "Delete this catch? This can't be undone." got: nil`
  - `bin/rspec spec/requests/spots_spec.rb -e "Delete spot link"`: `expected: "Delete this spot? This can't be undone." got: nil`
  - `bin/rspec spec/requests/trips_spec.rb -e "Delete trip link"`: `expected: "Delete this trip? This can't be undone." got: nil`
  - `bin/rspec -r rails_helper spec/agent_loop/flag_registry_spec.rb`: `expected ["delete_confirm"].empty? to be truthy, got false` (entry listed, no code read it yet)
  - The three flag-off request examples were green before the code on purpose: they pin today's markup (attribute set href/class/data-turbo-method, plus data-method/rel on spot and trip) and stayed green after.
  - System specs (accept_confirm/dismiss_confirm) and e2e journeys could not run locally (Chrome 158 vs chromedriver 147, no Playwright browsers); red not observed locally, green in CI.
- bin/e2e: not runnable locally; in CI "delete catch asks first", "delete spot asks first", "delete trip asks first" passed on journeys-desktop and journeys-mobile, and the existing spots, trips and S2F-130 catch journeys passed.
- Files: app/views/catches/edit.html.erb, app/views/spots/edit.html.erb, app/views/trips/show.html.erb, docs/feature_flags.yml, docs/app_map.yml (notes for spots/trips/catches), e2e/journeys.spec.ts, spec/requests/{catches,spots,trips}_spec.rb, spec/system/{catches,spots,trips}_spec.rb.
- For the reviewer: flag off passes `"turbo-confirm": nil`, which Rails omits, so the markup is byte-for-byte the old link (pinned by the attribute-set examples). The existing spots and trips journeys now answer the dialog explicitly through a new `answerDeleteConfirm` helper (Playwright would auto-dismiss it otherwise); the S2F-130 journey only had its comment updated. Overlap: S2F-185 / PR 446 also touches e2e/journeys.spec.ts.
