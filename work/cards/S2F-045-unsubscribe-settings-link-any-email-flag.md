---
id: S2F-045
title: The "You're unsubscribed" page links to email settings whenever the member has an email switch there
status: proposed        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-015             # the work/ideas.md entry this came from
branch: card/S2F-045-unsubscribe-settings-link-any-email-flag
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: trophy_beaten_notice  # existing flag; the link now also shows under it (winback_email keeps showing it too). No new flag.
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: []            # touches app/controllers/profiles_controller.rb and email_preferences.rb; no other open card does
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null              # last bin/risk-score verdict/tier, set by the risk scorer
pr: null
---

## Why
After unsubscribing, `app/views/unsubscribes/_result.html.erb:4` shows "Manage email settings" only when
`winback_email` is on for the member. Since S2F-035, `/me/edit` also shows the trophy-notice switch under
`trophy_beaten_notice`, so a member who unsubscribes from a trophy notice while only `trophy_beaten_notice` is on
for them gets no way back to the switch that turns it on again. Scott approved real sends of both emails on
2026-12-15, so this now reaches anglers. Raised in the S2F-035 review and QA; idea I-015 item 1.

## Acceptance criteria

1. With `trophy_beaten_notice` on and `winback_email` off for the token's member, the "You're unsubscribed"
   result (both the one-click HTML POST response and the Turbo Stream response of the page's button) shows a
   "Manage email settings" link to `/me/edit`.
   Verify: integration: `spec/requests/one_click_unsubscribe_spec.rb` "shows the settings link when only trophy_beaten_notice is on for the member" (HTML and turbo-stream)
2. With `winback_email` on and `trophy_beaten_notice` off, the link still shows (unchanged behaviour).
   Verify: integration: `spec/requests/one_click_unsubscribe_spec.rb` existing "Manage email settings" examples, with `trophy_beaten_notice` pinned off
3. With both flags off for the member, the link is not rendered.
   Verify: integration: `spec/requests/one_click_unsubscribe_spec.rb` "leaves out the settings link when no email switch flag is on for the member" (replaces "leaves out the settings link when winback_email is off for the member")
4. The rule is one place: the set of email switches a member has is the same for the unsubscribe link and the
   `/me/edit` Emails section, and every type in `EmailPreferences::TYPES` has a flag in it.
   Verify: unit: `spec/models/concerns/email_preferences_spec.rb` "email_switch_types lists the types whose flag is on for the member" and "SWITCH_FLAGS covers every TYPE" · integration: existing `spec/requests/profile_edit_spec.rb` examples stay green unchanged except the constant reference

## Design decisions

- Move the type -> flag map from `ProfilesController::EMAIL_SWITCH_FLAGS` to `EmailPreferences::SWITCH_FLAGS`
  (same contents: `'winback' => :winback_email, 'trophy_beaten' => :trophy_beaten_notice`) and add an instance
  method `User#email_switch_types` (in the `EmailPreferences` concern) returning the types whose flag is
  `FeatureFlag.enabled?(flag, self)`, in `TYPES` order.
- `ProfilesController#email_switches` becomes `current_user.email_switch_types` (memoized as today); `profile_params`
  and the view keep using `email_switches`. Update the spec at `spec/requests/profile_edit_spec.rb:226` to the new
  constant. No other change to `/me/edit`.
- `_result.html.erb` renders the link when `@member.email_switch_types.any?`. Link text, target
  (`edit_my_profile_path`, no token) and classes (`m3-btn m3-btn--text`) are unchanged.
- The flag is checked for the token's member (`@member`), never `current_user`: the page is signed out.
- No new route, controller action, email type or migration. `skip_before_action :authenticate_user!` /
  `:ensure_eula!` on `UnsubscribesController` stay as they are (deliberate: signed-out recipients).

## Out of scope
- Any change to the switches on `/me/edit`, the unsubscribe confirm page (`show`), or the opt-out writes.
- Linking straight to the Emails section with an anchor, or passing the token to `/me/edit`.
- Item 4 of I-015 (`fonts:material_symbols` rake task) stays open.

## Notes for the developer
- Files: `app/views/unsubscribes/_result.html.erb`, `app/models/concerns/email_preferences.rb`,
  `app/controllers/profiles_controller.rb`, `spec/requests/one_click_unsubscribe_spec.rb` (around line 160-182),
  `spec/requests/profile_edit_spec.rb`, `spec/models/concerns/email_preferences_spec.rb` (create if missing; add it
  to the feature's specs in `docs/app_map.yml`), and `docs/app_map.yml` unsubscribe notes (line ~724: "winback_email
  flag" becomes "any email switch flag, EmailPreferences::SWITCH_FLAGS").
- Stub `FeatureFlag.enabled?` with explicit `(flag, user)` arguments for both flags in each example, so an
  example never depends on the other flag's env default.
- No Playwright change: the unsubscribe journey in `e2e/journeys.spec.ts` runs with the test-env flag defaults;
  leave it as is and keep it green.
- Invariants: the unsubscribe page carries the token in its URL, keep `skip_analytics` and `Referrer-Policy:
  no-referrer` untouched. N+1 does not apply (one member).
- Overlap: `trophy_beaten_notice` and `winback_email` are being widened by the flag-rollout skill; this card
  changes no flag stage.

## Log
- 2026-12-16 refiner: created

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
