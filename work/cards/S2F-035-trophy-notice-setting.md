---
id: S2F-035
title: Anglers can switch trophy-record notices off and on again from Edit profile
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-035-trophy-notice-setting
depends_on: [S2F-011, S2F-033]  # S2F-011: the Emails fieldset on /me/edit and User#email_preferences=; S2F-033: the trophy_beaten type
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # the switch shows only to members who can get the notices
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-011, S2F-033]  # app/views/profiles/edit.html.erb, profile specs, email_preferences.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
After a one-click unsubscribe (S2F-033) a member has no way to turn trophy notices back on, and a member who
wants them off before the first one arrives has nowhere to do it. S2F-011 adds an "Emails" section to `/me/edit`
with a switch per type; this card adds the trophy switch there.

## Acceptance criteria

1. With `trophy_beaten_notice` enabled for the signed-in member, `/me/edit` shows in the Emails section a switch
   "When another angler beats my trophy record", checked when `trophy_beaten` is not in their `email_opt_outs`.
   Verify: `spec/system/profile_edit_spec.rb` "shows the trophy notice switch reflecting the current preference"
2. Unchecking it and saving adds `trophy_beaten` to `email_opt_outs` (nothing else changes, `winback` and
   `email_enrolled` included); checking it again and saving removes it.
   Verify: `spec/requests/profile_edit_spec.rb` "PATCH /me toggles the trophy_beaten preference both ways"
3. With `trophy_beaten_notice` off for the member, the switch is not rendered, and a save leaves a
   `trophy_beaten` opt-out as it was. If `winback_email` is also off, the Emails section is not rendered at all.
   Verify: `spec/system/profile_edit_spec.rb` "hides the trophy notice switch when trophy_beaten_notice is off" and `spec/requests/profile_edit_spec.rb` "PATCH /me without the trophy switch leaves its opt-out alone"

## Design decisions

- Reuse S2F-011's markup, param shape (`user[email_preferences][trophy_beaten]` with a hidden `"0"`) and
  `User#email_preferences=`; no new route, controller action or concern method.
- The Emails fieldset renders when either `winback_email` or `trophy_beaten_notice` is enabled for the member; each
  switch renders only under its own flag.
- Copy: label "When another angler beats my trophy record"; supporting text "Email and app notification, at most
  one a day." (one switch covers both, see S2F-034).
- Order: after the winback switch.
- Judge: this switch is the settings opt-out the strategy requires for the new email and push type. Scott should turn `trophy_beaten_notice` past `off` only once this card is released (noted in S2F-033's DEFERRED).

## Out of scope
- A global "all email" toggle, push-only switches.
- Any change to the unsubscribe page.

## Notes for the developer
- Files: `app/views/profiles/edit.html.erb`, `spec/system/profile_edit_spec.rb`, `spec/requests/profile_edit_spec.rb`,
  `docs/app_map.yml` (profiles notes).
- Wait for S2F-011 to be on `main`; if its field shape changed in review, follow what merged.
- Invariant: `ensure_eula!` stays on for `/me/edit` (no skip). Use the existing Material switch classes.

## Log
- 2026-12-13 refiner: created
- 2026-12-13 judge: approve. 3 criteria with system and request specs; reuses S2F-011's param shape and `email_preferences=`, no new route; `ensure_eula!` stays; behind trophy_beaten_notice. Waits for S2F-011 (ready_to_release) and S2F-033.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
