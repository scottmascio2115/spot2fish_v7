---
id: S2F-084
title: Logging the first catch at a want-to-try spot takes it off the list and says so
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-051
branch: card/S2F-084-want-to-try-first-catch
depends_on: [S2F-083]   # the spots.want_to_try column, WantToTry module and the flag's registry entry (which already lists catches_controller.rb and bite_mode_controller.rb)
touches_schema: false
ios: false
flag: want_to_try_spots
hard_stop: []
overlaps: [S2F-083, S2F-085]   # same flag and app/services/want_to_try.rb; app/controllers/catches_controller.rb and bite_mode_controller.rb are also hot for I-053's bite-report cards (reserved S2F-089..S2F-092)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
---

## Why
I-051: "When the owner logs a catch at the spot, the mark clears and the catch create Turbo
Stream says 'First catch at a spot from your list'." A want-to-try spot that has been fished is
no longer a place to try; leaving it marked would keep a proven spot in the scouting list. The
first catch at a listed spot is also a small moment worth marking. S2F-083 adds the mark; this
card clears it.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With `want_to_try_spots` on, an angler logs a catch on the catch form at one of their own spots marked "Want to try": the catch saves as before, the confirmation reads "Catch was successfully logged. First catch at a spot from your list!", and the spot no longer shows the "Want to try" chip or appears under the My Spots "Want to try" filter. This holds on the web (Turbo Stream), a plain HTML post (redirect notice) and the app variant (redirect notice).
   Verify: e2e: `e2e/journeys.spec.ts` "want to try: the first catch at a listed spot clears it" · integration: `spec/requests/want_to_try_catch_spec.rb` "catch at a marked own spot clears it and says so (turbo stream)", "same over html and the app variant"
2. A catch at an unmarked spot, with no spot, or a catch that fails validation shows the usual "Catch was successfully logged." (or the form errors) and changes no spot. A second catch at the same spot after it was cleared says nothing extra.
   Verify: integration: `spec/requests/want_to_try_catch_spec.rb` "catch at an unmarked spot says nothing extra", "spot-less catch changes no spot", "failed save leaves the mark", "second catch says nothing extra"
3. A `catch[spot_id]` naming another angler's marked spot never clears it (the catch is saved spot-less by the existing `catch_params` rule), and a co-owner's catch at a shared-ownership marked spot does clear it.
   Verify: integration: `spec/requests/want_to_try_catch_spec.rb` "another angler's marked spot is never cleared", "a co-owner's catch clears the mark" · unit: `spec/services/want_to_try_spec.rb` "clear_for_catch! clears only an own marked spot and returns whether it did"
4. In bite mode at a marked own spot, the first logged fish clears the mark and the bite page's last-action line reads "Logged <species>. First catch at a spot from your list!"; Undo removes the catch but does not re-mark the spot.
   Verify: integration: `spec/requests/bite_mode_spec.rb` "the first bite-mode catch at a marked spot clears it and says so", "undo does not re-mark the spot"
5. With the flag off for the angler, logging a catch (form or bite mode) at a marked spot leaves the mark in place and shows only the usual message. Editing a catch onto a marked spot, or pinning catches to it from the spot form, never clears it.
   Verify: integration: `spec/requests/want_to_try_catch_spec.rb` "flag off: the mark stays and no extra message", "catch update onto a marked spot leaves it", "pinning catches from the spot form leaves it" · `spec/requests/bite_mode_spec.rb` "flag off: bite mode leaves the mark"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- One rule, in `app/services/want_to_try.rb`: `WantToTry.clear_for_catch!(catch)` returns false unless `catch.spot_id` is present and `enabled?(catch.user)`; otherwise it runs one conditional update, `Spot.where(id: catch.user.spots.where(id: catch.spot_id).select(:id), want_to_try: true).update_all(want_to_try: false)`, and returns whether a row changed (`== 1`). The ownership subquery is defence in depth on top of `catch_params`. The conditional WHERE makes two simultaneous catches report "first" only once. No `updated_at` bump: the mark is owner-only state, not content, so sitemap lastmod and any recency ordering must not move.
- `CatchesController#create`: after `@catch.save` succeeds, `first = WantToTry.clear_for_catch!(@catch)`; the notice passed to `refresh_or_respond_with_success` is `'Catch was successfully logged. First catch at a spot from your list!'` when `first`, else unchanged. `catches/create.turbo_stream.erb` is unchanged (it already renders the flash). `update`, `new`, `catch_params` and the S2F-061/S2F-062 code are untouched.
- `BiteModeController#create`: after `create!`, if `WantToTry.clear_for_catch!(new_catch)` the notice becomes `"Logged #{fish.name}. First catch at a spot from your list!"`. `undo` is untouched (it never re-marks). No change to `BiteModeSession`.
- `SpotsController#sync_catches` (pinning existing catches from the spot form) does not clear the mark: the angler is editing the spot and can untick the box in the same form.
- No flag registry edit: S2F-083's entry already lists both controllers, and the flag is read only inside `WantToTry`.
- `docs/app_map.yml`: add `spec/requests/want_to_try_catch_spec.rb` to `spots`; one line in the `catches` notes ("create and bite-mode create clear an own spot's want_to_try via WantToTry.clear_for_catch!; update never does").

## Out of scope
- Re-marking on undo or on catch delete.
- A push notification, feed item or email for the first catch.
- The /admin count (S2F-085), "Plan a trip from your list" (I-051 Slice 2, DEFERRED).

## Notes for the developer
- Files: `app/services/want_to_try.rb`, `app/controllers/catches_controller.rb`, `app/controllers/bite_mode_controller.rb`, `spec/services/want_to_try_spec.rb`, `spec/requests/want_to_try_catch_spec.rb` (new), `spec/requests/bite_mode_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml`.
- Invariants: spot privacy (own spots only, `current_user.spots`, the same rule as `catch_params`; the message never names another angler's spot); `ensure_eula!` unchanged; N+1: one UPDATE per create, no loop. Prosopite stays quiet.
- The journey can extend S2F-083's: after marking the spot, open the catch form, pick that spot and a species, save, see the "First catch at a spot from your list!" message, go to My Spots and see the chip gone and the "Want to try" filter empty.
- In test an unset flag counts as on; stub `FeatureFlag.enabled?` for the off cases.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
