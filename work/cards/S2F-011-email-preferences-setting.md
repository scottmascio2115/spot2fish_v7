---
id: S2F-011
title: Anglers can switch off spot-and-catch reminder emails from Edit profile
status: ready_to_release        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/low
pr: 265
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/265 (branch `card/S2F-011-email-preferences-setting`)
- bin/verify: not run as one command (system specs cannot start Chrome in this sandbox). Run by hand 2026-12-13, all green: non-system rspec (4161 examples, 0 failures), bin/rubocop, bin/lint, brakeman (0 warnings), yarn test (292), bin/app-map --check, bin/changed-lines-coverage (10/10 lines, 5/5 arms), bin/tests-accompany-code. System specs (criteria 1 and 5) left to CI.
- Files: `app/models/concerns/email_preferences.rb` (`#email_preferences=`), `app/controllers/profiles_controller.rb` (`profile_params`), `app/views/profiles/edit.html.erb` (Emails fieldset), `app/views/unsubscribes/_result.html.erb` (link), `docs/app_map.yml`, specs: `spec/requests/profile_edit_spec.rb`, `spec/requests/one_click_unsubscribe_spec.rb`, `spec/system/profile_edit_spec.rb`, `spec/models/email_preferences_spec.rb`.
- For the reviewer: (a) `profile_params` permits `email_preferences` only while `winback_email` is on for the member, so with the flag off a submitted preference is ignored (tested), not just hidden. (b) The setter assigns `email_opt_outs` in memory (read-modify-write through `update`), unlike S2F-010's atomic writers; that's the card's design (failed validation re-renders submitted state). It never touches `email_enrolled`. (c) The unsubscribe link sits in `_result` (shown after the POST, both HTML and turbo-stream), not on the GET prompt; the flag is checked against the token's member since the page is usually signed out. Styled `m3-btn m3-btn--text`.

## Review
History: round 1 (2026-12-13) approve, head c4eb8e5, 0 findings; round 2 (2026-12-13) catch-up conflict review, this entry.

Verdict: approve

Reviewed `git diff af72274...c4eb8e5` (PR 265, head c4eb8e5). The `CI gate` check on c4eb8e5 is completed/success.

Criteria: 1 (system spec, plus request spec for markup), 2, 3, 4, 5 (system spec plus request spec, and the params are dropped server-side when the flag is off), 6 (HTML and turbo-stream result, flag-off case covered). Each named spec exists with the card's title. Criteria 1, 2, 3, 5 and 6 would fail without the change. Criterion 4's spec is a guard against a setter that clears opt-outs when the key is missing, which is all a "leaves unchanged" criterion can be. No specs were deleted, skipped or loosened. No coverage skips and no `config/mutation.yml` change.

Findings: none.

Optional:
- `app/models/concerns/email_preferences.rb:54`: `email_preferences=` reads, changes and writes `email_opt_outs` through `update`. A one-click opt-out that lands between the form load and the save can be undone by an older form that still shows the switch checked. The card asks for this design (the switch stays in its submitted state on a failed validation), and the window is small. Worth one line in the concern's comment, or an atomic `array_append`/`array_remove` once the update succeeds, if a later card adds more types.
- `app/views/unsubscribes/_result.html.erb:4`: the link also appears after an "all email" unsubscribe, where `/me/edit` has no global switch yet (out of scope here). The follow-up idea for an `email_enrolled` switch should cover it.

Review-only principles: 1 ok (no coordinates; the unsubscribe link carries no token) · 2 n/a (no new signed-out data source; the result partial reads only the token's member) · 3 n/a (no disabled checks added) · 4 n/a · 5 ok (the /me/edit failure path is unchanged: 422 re-render, tested with the switch kept in its submitted state) · 6 n/a · 7 n/a · 8 n/a (no migration or backfill) · 9 ok (no stub replaces the thing under test; FeatureFlag stubs only pick the flag-off path) · 10 n/a (no new content surface) · 11 ok (new system specs are inside `across_viewports`) · 12 ok (commit message, comments and docs have no personal details)

### Round 2: catch-up conflict review (2026-12-13)

Verdict: approve

Reviewed the conflict resolution `git diff 58a6457 ba2505e -- docs/app_map.yml` and the card's diff against main before and after the merge (old base af72274, old head 58a6457, new main aff2044, new head ba2505e).

- Conflict (`docs/app_map.yml`, `email_broadcasts` notes): both sides' intent survived. Main's `ApplicationMailer#unsubscribable` / List-Unsubscribe paragraph is byte-identical to aff2044, and this branch's "Manage email settings to /me/edit (winback_email flag, checked for the token's member)" sentence follows it. No conflict markers left; the file parses as YAML; `bin/app-map --check` OK.
- Diff vs main: `git diff af72274 58a6457` and `git diff aff2044 ba2505e`, ignoring `index`/`@@` lines, differ only in three context lines of the app_map hunk (the context before the added sentence is now main's new paragraph). The added and removed lines (`^[-+]`) are identical, so the card's change is the same 10 files, 376 insertions, 4 deletions. Not byte-identical, so this is a full check of the changed hunk rather than `Diff identity: same`; nothing in it needs re-review beyond that.
- The rest of the merge (`git diff 58a6457 ba2505e` outside the card's files) is main's content only.
- CI: `CI gate` check run on ba2505e (REST `commits/ba2505e.../check-runs`) is completed/success.
- `bin/risk-score --base origin/main --head ba2505e`: auto_merge (tier low, 12 structural points, size only; changed-line coverage 100.0%, 10/10).

Findings: none.

Optional:
- `## Conflicts
- Merge of origin/main 768f61e (#279 S2F-038 photo re-screen) into the branch: no conflicts. Git auto-merged docs/app_map.yml: main extended the ops/photo-sweep `notes` (MAX_ATTEMPTS / RESCREEN_ABANDONED_BEFORE). This branch's hunks are in the profiles summary/notes and the email/unsubscribe specs + notes, so the hunks don't overlap and both are kept as-is.
- Verify (cloud session, by hand): non-system rspec 4268 examples, 0 failures, 63 pending (a first run in the same shell as db:prepare showed 514 env failures; these passed in isolation, and a clean re-run with no code change was fully green); bin/rubocop 697 files, no offenses; bin/app-map --check OK. System specs, vitest and lint left to `CI gate`.
- Verdict: resolved
- Catch-up: not clean (no conflicts, and the card diff is identical apart from index lines, but docs/app_map.yml is both in main's changes since aff2044 and in the card's diff). Old base aff2044, old head ba2505e, new main 768f61e, new head 490990e.
- CI gate on 490990e: failure, caused only by "Jobs run inside Puma (single mode)" (bin/ci-queue-in-puma: "it is ready to be picked up again: expected 1, got 2" in the SIGTERM step). All other checks are green, including cluster mode and RSpec (system). Neither side touched that script or config/recurring.yml, and main 768f61e passed it, so it looks like a timing flake (a recurring task enqueued just before SIGTERM). The resolver token cannot re-run jobs ("Resource not accessible by integration"), so it needs a re-run of run 49132178611.
- History: 2026-12-13 merged origin/main aff2044 (S2F-014, #263, #266, #267, S2F-005, S2F-004, S2F-020): app_map.yml conflict, resolved, CI gate green on ba2505e. 2026-12-13 merged origin/main 768f61e (#279 S2F-038): clean merge, not-clean catch-up (app_map.yml overlap), CI gate red on 490990e from the Puma single-mode flake.
