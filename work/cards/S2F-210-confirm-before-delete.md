---
id: S2F-210
title: Deleting a catch, spot or trip asks "are you sure?" first
status: approved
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
pr: null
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
