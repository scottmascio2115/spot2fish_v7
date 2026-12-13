---
id: S2F-011
title: Anglers can switch off spot-and-catch reminder emails from Edit profile
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-007             # the work/ideas.md entry this came from
branch: card/S2F-011-email-preferences-setting
depends_on: [S2F-010]   # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: winback_email     # feature flag for user-visible changes (FeatureFlag.enabled?(:name)); none for invisible health work
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-010]     # card ids touching the same hot files (orchestrator serializes them)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
The strategy requires an opt-out in settings for every new email type before it sends. S2F-010 adds the
per-type opt-out column and the one-click link; this card gives anglers the switch in the app (and the way back
in after a one-click opt-out), so the win-back email (S2F-012) has its settings opt-out.

## Acceptance criteria

1. With `winback_email` enabled for the signed-in member, `/me/edit` shows an "Emails" section with one switch,
   "Reminders about my saved spots and catches", checked when `winback` is not in their `email_opt_outs`.
   Verify: `spec/system/profile_edit_spec.rb` "shows the reminder email switch reflecting the current preference"
2. Unchecking the switch and saving the profile adds `winback` to `email_opt_outs` and changes nothing else about
   their email settings (`email_enrolled` unchanged); checking it again and saving removes it.
   Verify: `spec/requests/profile_edit_spec.rb` "PATCH /me toggles the winback email preference both ways"
3. A forged preference key in the submit (for example `email_preferences[admin]` or an unknown type) is ignored:
   no error, and `email_opt_outs` only ever contains values from `EmailPreferences::TYPES`.
   Verify: `spec/requests/profile_edit_spec.rb` "ignores unknown email preference keys"
4. A profile save that does not include the Emails section (flag off, or an old form) leaves `email_opt_outs`
   unchanged.
   Verify: `spec/requests/profile_edit_spec.rb` "PATCH /me without email preferences leaves opt-outs alone"
5. With `winback_email` off for the member, the Emails section is not rendered.
   Verify: `spec/system/profile_edit_spec.rb` "hides the Emails section when winback_email is off"
6. The unsubscribe confirmation page from S2F-010 shows a text link "Manage email settings" to `/me/edit`
   (which asks a signed-out member to sign in first, as today).
   Verify: `spec/requests/one_click_unsubscribe_spec.rb` "links to the email settings"

## Design decisions

- Location: a fieldset "Emails" in the existing `/me/edit` form (`app/views/profiles/edit.html.erb`), after
  "Preferred fishing styles", using `f.md_checkbox`-style markup and the existing Material classes. No new page,
  no new route.
- Param shape: `user[email_preferences][winback]` = `"1"` / `"0"`, preceded by a hidden `"0"` so unchecking
  submits. `ProfilesController#profile_params` permits `email_preferences: EmailPreferences::TYPES` keys only.
- `User#email_preferences=(hash)` (in the `EmailPreferences` concern from S2F-010) applies each known type:
  `"0"` adds it to `email_opt_outs`, `"1"` removes it; unknown keys are dropped silently. It writes through the
  normal `update` in `ProfilesController#update`, so a failed validation re-renders the form with the switch in
  the submitted state.
- Flag: `winback_email` (the same flag as the email, S2F-012), so the switch appears exactly to the members who
  can receive it. It ships `admins`.
- Copy: legend "Emails"; switch label "Reminders about my saved spots and catches"; supporting text "At most one
  every 90 days, only when you haven't logged anything for a month."
- Judge: `depends_on: [S2F-010]` means the half of S2F-010 that holds `EmailPreferences` and the `/unsubscribe?token=` page (S2F-010 kept the id after its split; the token moved to the query string).
- Judge: the switch is hidden in production until Scott sets `FEATURE_WINBACK_EMAIL` (unset = off, `lib/feature_flag.rb`); that is the intended rollout, not a gap.

## Out of scope
- A global "all Spot2Fish emails" switch (`email_enrolled`) in settings: follow-up idea.
- Switches for future email types (I-010, I-011 add their own when they add their type).
- iOS native settings (the iOS shell renders `/me/edit` as a web modal; no Swift change).

## Notes for the developer
- Files: `app/views/profiles/edit.html.erb`, `app/controllers/profiles_controller.rb`,
  `app/models/concerns/email_preferences.rb`, `app/views/unsubscribes/*` (link only), specs above.
- `profile_params.except(:default_avatar)` is what `update` receives today; keep `default_avatar` handling as is.
- `/me/edit` presents as a modal in the iOS shell (`refresh_or_redirect_to`); nothing changes there.
- Test env counts unset flags as on: stub `FeatureFlag.enabled?(:winback_email, ...)` to false for criterion 5.

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: approve
- 2026-12-12 judge: approval stands; Judge note updated for S2F-010's query-string token (typo-level fix).
