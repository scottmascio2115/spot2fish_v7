---
id: S2F-061
title: "Log a catch here" opens the catch form with your spot already chosen
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-018
branch: card/S2F-061-catch-form-spot-preselect
depends_on: [S2F-060]   # the spot_patterns registry entry (listing catches_controller.rb) and the panel's link
touches_schema: false
ios: false
flag: spot_patterns
hard_stop: []
overlaps: [S2F-060]     # same flag; app/controllers/catches_controller.rb is also where I-040/I-025 will read spot_id later
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
S2F-060's empty state ("Log 3 catches here to see your patterns") links to
`/catches/new?spot_id=<id>`, but `CatchesController#new` ignores `spot_id` today (judge note,
work/decisions.md 2026-12-16 I-018), so the angler lands on the form and has to pick the spot
they were just looking at. This card makes the form honour that parameter for the angler's
own spots only.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. From the "What works here" empty state on an own spot, "Log a catch here" opens the catch form with that spot already selected in "Where did you catch it?"; saving the catch without touching the spot logs it at that spot, and the spot page then reads "You've logged 1 here".
   Verify: e2e: `e2e/journeys.spec.ts` "spot patterns: log a catch here preselects the spot" · integration: `spec/requests/catches_spec.rb` "new preselects an own spot from spot_id"
2. A `spot_id` that is not one of the viewer's own spots (another angler's public, shared or private spot, a missing id, or junk text) opens the same plain form with no spot selected, the same status (200) and no hint whether that id exists; the existing `catch_params` refusal of unowned spots on create is unchanged.
   Verify: integration: `spec/requests/catches_spec.rb` "new ignores a spot_id the viewer does not own (public, shared, private, missing, junk)" and the existing "logs the catch spot-less rather than at a spot the user does not own" example still green
3. With the `spot_patterns` flag off for the viewer, `/catches/new?spot_id=<own spot>` opens the form with no spot selected, exactly as before; `/catches/new` without the parameter is unchanged either way, and the page keeps `authenticate_user!` and `ensure_eula!`.
   Verify: integration: `spec/requests/catches_spec.rb` "new ignores spot_id when spot_patterns is off", "new without spot_id leaves the spot blank", the existing "redirects a guest to sign in" example, and a new "new sends a user without terms to the EULA page"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Only `CatchesController#new` changes: build the catch as today, then set `spot: current_user.spots.find_by(id: params[:spot_id])` when `params[:spot_id].present? && FeatureFlag.enabled?(:spot_patterns, current_user)`. `find_by` (not `find`), so an unowned or bad id falls back silently to no spot; never `Spot.find`.
- `catch_params`, `create`, the form partial, and the bite-mode files are untouched. The form already renders `@catch.spot_id` as the selected option of the `md_select`.
- No new route, no hidden "from" field, no `logged_via` value: counting catches from this link is the deferred admin card (S2F-060 open question 2).
- Do not edit `docs/feature_flags.yml`: S2F-060's `spot_patterns` entry already lists `app/controllers/catches_controller.rb`. Editing an existing entry would make this a `gate_integrity` stop.
- Judge: "same form as no id" is checked on what the angler can see (no option selected, same status, no error or flash, same options list), not on raw bytes: the CSRF token differs per request.
- `docs/app_map.yml`: add one line to the `catches` feature's notes ("new preselects an own spot from ?spot_id= behind spot_patterns").

## Out of scope
- Preselecting a bait, species or time from the spot (I-025, which waits for I-027's stale-bait fix).
- Using `spot_id` from any other page (spots list, I-040) or the Mark Spot flow.
- Native iOS work.

## Notes for the developer
- Files: `app/controllers/catches_controller.rb`, `spec/requests/catches_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml`.
- Invariants: spot privacy (own spots only, `current_user.spots`, same rule as `catch_params`; an unowned id must render byte-for-byte the same form as no id, so ids can't be probed); `ensure_eula!` stays on; N+1 not affected (one `find_by`).
- The journey can extend S2F-060's: on the empty state click "Log a catch here", assert the select's chosen option is the spot name, pick a species, save, go back to the spot page.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off case.

## Log
- 2026-12-16 refiner: created
- 2026-12-16 judge: approve (after S2F-060; flag held at admins until the I-018 metric card ships)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
