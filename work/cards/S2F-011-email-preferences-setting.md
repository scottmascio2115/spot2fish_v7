---
id: S2F-011
title: Anglers can switch off spot-and-catch reminder emails from Edit profile
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
History: round 1 (2026-12-13), this review.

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
- Merge of origin/main f989d76 (#268 S2F-023 WelcomeBack crew counts) into the branch: no conflicts. Git auto-merged docs/app_map.yml: main extended the WelcomeBack `notes` (crew_catch_count / crew_spot_count). This branch's hunks are in the profiles summary/notes and the email/unsubscribe specs + notes, so the hunks don't overlap and both are kept as-is. app/services/welcome_back.rb and its spec are main-only and don't touch email preferences.
- Verify (cloud session, by hand): non-system rspec 4275 examples, 0 failures, 63 pending; bundle exec rubocop 697 files, no offenses; bin/app-map --check OK. System specs, vitest and lint left to `CI gate`.
- Verdict: resolved
- Catch-up: not clean (no conflicts, and the card diff is identical apart from index lines and four app_map.yml hunk offsets (+5 lines), but docs/app_map.yml is both in main's changes since 768f61e and in the card's diff). Old base 768f61e, old head 490990e, new main f989d76, new head 4605aa2.
- CI gate on 4605aa2: success (every check run on the commit succeeded, including "Jobs run inside Puma (single mode)", so the earlier red on 490990e was the flake).
- History: 2026-12-13 merged origin/main aff2044 (S2F-014, #263, #266, #267, S2F-005, S2F-004, S2F-020): app_map.yml conflict, resolved, CI gate green on ba2505e. 2026-12-13 merged origin/main 768f61e (#279 S2F-038): clean merge, not-clean catch-up (app_map.yml overlap), CI gate red on 490990e from the Puma single-mode flake. 2026-12-13 merged origin/main f989d76 (#268 S2F-023): clean merge, not-clean catch-up (app_map.yml overlap), CI gate green on 4605aa2.

## QA
History: round 1 (2026-12-13), this QA.

Tested PR 265 at c4eb8e5, then pushed QA specs: new head 58a6457 (`spec/requests/email_preferences_settings_qa_spec.rb` + its `docs/app_map.yml` entry, tests only). `CI gate` is green on both c4eb8e5 and 58a6457, including RSpec (system), Tests accompany code, the mutation shards and Playwright. Changed-lines coverage (Ruby, vs af72274): 10/10 lines, 5/5 branch arms. No changed file is in `config/mutation.yml`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Emails switch shown, checked unless `winback` opted out | pass | `spec/system/profile_edit_spec.rb` "shows the reminder email switch reflecting the current preference" (green in CI system job); request spec "shows the reminder switch on the edit form…" asserts the unchecked state + hidden "0". Manual: qa-admin under `FEATURE_WINBACK_EMAIL=admins`, switch checked on load (`/tmp/s2f011qa/shots/2-admin-switch-on.png`) |
| 2 | Uncheck + save adds `winback`, `email_enrolled` unchanged; re-check removes | pass | `spec/requests/profile_edit_spec.rb` "PATCH /me toggles the winback email preference both ways". Manual: uncheck -> save -> DB `[["winback"], true]`, reopen unchecked (`3-admin-switch-off.png`); check -> save -> `[[], true]` |
| 3 | Forged keys ignored, opt-outs only from TYPES | pass | "ignores unknown email preference keys" (+ model spec drops unknown types/values). QA: "ignores a scalar or array in place of the preferences hash", "does not let the form write the columns directly" (`email_opt_outs`/`email_enrolled`/`admin` in params ignored) |
| 4 | Save without the Emails section leaves opt-outs | pass | "PATCH /me without email preferences leaves opt-outs alone". QA: "keeps an existing opt-out whether or not the old form sends the switch" (flag off, stale tab submits `winback=1`: ignored) |
| 5 | Flag off: Emails section not rendered | pass | `spec/system/profile_edit_spec.rb` "hides the Emails section when winback_email is off" (CI) + request "does not render the Emails section". QA: real env `admins` hides it from a member and shows it to an admin; unset hides it from an admin. Manual: qa-angler under `admins` sees no section (`1-angler-hidden.png`) |
| 6 | Unsubscribe confirmation links "Manage email settings" to `/me/edit`; signed out asks to sign in | pass | `spec/requests/one_click_unsubscribe_spec.rb` "links to the email settings" (HTML + turbo-stream; flag-off case). QA: "follows the unsubscribe page settings link to sign in, then lands on the Emails switch" (no token in href). Manual: signed-out POST shows the link (`5-unsubscribed-link.png`), click -> `/users/sign_in` |

Unhappy paths: signed out GET/PATCH `/me` -> sign in, nothing written (QA spec); another member's record: n/a (singular `/me` resource); mobile 390px: fieldset fits, no horizontal overflow (`4-admin-mobile.png`); `:app` variant: same `edit.html.erb`, no variant template, not separately exercised. Mental mutations: flipping `exclude?`, swapping `'0'`/`'1'`, dropping `slice(*TYPES)` or the flag check in `profile_params`, and removing the hidden "0" are each caught by a named example.

Notes (not failures): after signing in from the unsubscribe page's link, Devise lands on `/feed`, not back on `/me/edit` (criterion says "as today"; possible follow-up). Local `bin/verify` stops at rspec: 285 failures, all `spec/system/*`, because this sandbox's ChromeDriver doesn't match Chrome (Azurite examples pending). Remaining gates run by hand: rubocop 0 offenses, `bin/lint` ok, brakeman 0 warnings, vitest 292 passed, app map OK. CI ran the system specs green.

Verdict: pass

## Visual
History: round 1 (2026-12-13), this review.

Baseline origin/main af72274 (port 3035), branch head 58a6457 (port 3036), same scratch DB `spot2fish_visual_s2f011` (seeded from main), `FEATURE_WINBACK_EMAIL=on` on both servers. Viewports: desktop (Desktop Chrome 1280) and mobile (Pixel 7). Pages: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`), plus the unsubscribe prompt and result page (`GET`/`POST /unsubscribe?token=…&type=winback` as QA Friend, captured by a one-off script because the result page only renders after a POST). Comparison run twice: the same 2 diffs both times, 18/18 other screenshots identical.

| Page | Viewport | Class | Notes |
|------|----------|-------|-------|
| `/me/edit` | desktop | intended | Criterion 1: an "Emails" fieldset after "Preferred fishing styles", one checked Material checkbox "Reminders about my saved spots and catches", the supporting line under it, and Save/Cancel pushed down. Nothing overlaps and nothing else moves. |
| `/me/edit` | mobile | intended | Same as desktop. The label wraps to two lines and stays next to the checkbox. The card and its actions stay inside the viewport. |
| unsubscribe result | desktop + mobile | intended | Criterion 6: the "Manage email settings" `m3-btn--text` link sits under the confirmation copy and lines up with it. No horizontal scroll (desktop scrollWidth 1265 < 1280; mobile 412 = 412). Its pale pill background is the hover/press state, because the pointer is still where the submit button was clicked. |

Screenshots (removed at cleanup): `/home/user/wt/visual-s2f011/results-run{1,2}/visual-angler-angler-me-edit-{desktop,mobile}/me-edit-{expected,actual,diff}.png` and `/home/user/wt/visual-s2f011/unsub-{main,branch}/{desktop,mobile}-unsubscribe-{show,result}.png`.

Material 3 conventions: the switch uses `f.md_checkbox` (a checkbox, not an `md-switch`, which matches the card's "f.md_checkbox-style markup"), and the fieldset legend matches "Preferred fishing styles". One small inconsistency, not a failure: the supporting line ("At most one every 90 days…") uses `md-typescale-body-small`, a class the app's CSS does not define. It therefore renders at body size (~16px) from the fieldset's left edge, larger than and out of line with the 12px indented `supporting_text` under the text fields above. `spots/_form.html.erb` already uses the same pattern. If you want it to match, route it through the field's supporting-text style.

Noise: none. OSM tiles and YouTube embeds were blocked by the sandbox proxy but are masked (`.leaflet-container`, `iframe`) and identical in both runs.

Verdict: pass

## Risk
History: round 1 (2026-12-13) auto_merge/low; round 2 (2026-12-13) auto_merge/low, this scoring.

Verdict: auto_merge
Head scored: 58a64570e55d4a30c73a1c09d703422e2dc558c4 (PR 265).

- Tier: low. Structural points: 12 (size only; 10 files, 380 lines). No hard stops.
- Changed-line coverage: 100.0% (10/10 lines), tier needs 80%.
- Specs: `bin/rspec` without system specs (Chrome cannot start here): 4168 examples, 0 failures, 62 pending. System specs are covered by CI.
- CI: `CI gate` on 58a6457 completed/success.
- Sanity check: params change is gated by an allowlist (`EmailPreferences::TYPES`) and the `winback_email` flag, both tested; no coordinates, no new public page, no migration. Nothing raised.

Gaps: none.

### Round 2 (2026-12-13), head 4605aa2 (caught up with main f989d76)
Verdict: auto_merge (tier low, 12 structural points: size only; 10 files, 380 lines). No hard stops.
- Changed-line coverage: 100.0% (10/10), tier needs 80%. Earlier 0/14 report came from a worktree with no fresh coverage data; regenerated here.
- Specs: `bin/rspec` without system specs (Chrome cannot start here): 4275 examples, 0 failures, 63 pending (Azurite not reachable). `yarn test:coverage`: lines 100% (647/647).
- CI: `CI gate` on 4605aa2 completed/success (queried).
- Gaps: none.

## Privacy
Privacy-auditor, head 58a6457, 2026-12-13: 0 findings. Pass. Params limited to `EmailPreferences::TYPES` on `current_user` only, behind the flag; the unsubscribe result link is a fixed `/me/edit` with no token; no coordinates, ids from params, or third-party flows. Note: under `admins`, whether the link shows reveals to the token holder whether that member is an admin (the holder already controls that account's email; not counted as a leak).

## Conflicts
- docs/app_map.yml (email/unsubscribe feature `notes`): this branch added "the result links Manage email settings to /me/edit (winback_email flag), where the per-type switch lives"; main (S2F-020 unsubscribe headers) added the ApplicationMailer#unsubscribable / List-Unsubscribe paragraph. Both are additive notes: kept both, main's paragraph first, this branch's sentence after it. No other file conflicted; no migration on this branch (main's 20261213100000 applied via db:prepare, schema.rb untouched here).
- Verify (cloud session, by hand): non-system rspec 4246 examples, 0 failures, 63 pending (Azurite/env); bin/rubocop no offenses; bin/lint pass (erb_lint, ESLint, tsc, migration guard); bin/app-map --check OK. System specs and vitest left to `CI gate` on the new head.
- Verdict: resolved
- Catch-up: not clean (merge conflict; docs/app_map.yml is in both the card's diff and main's changes; card diff differs only in that file's hunk offsets/context). Old base af72274, old head 58a6457, new main aff2044, new head ba2505e.
- CI gate on ba2505e: success.
- History: 2026-12-13 merged origin/main aff2044 (S2F-014, #263, #266, #267, S2F-005, S2F-004, S2F-020).
- 2026-12-13 catch-up 2: merged 768f61e -> 490990e (no conflicts; app_map only overlap; card diff identical apart from index lines). CI gate red only on "Jobs run inside Puma (single mode)" SIGTERM step (timing flake I-014; main passed).
- 2026-12-13 catch-up 3: merged f989d76 -> 4605aa2 (no conflicts; app_map only overlap; card diff identical apart from 4 hunk headers). Re-verify: non-system rspec 4275/0 failures, rubocop clean, app-map OK. CI gate on 4605aa2: success (incl. the Puma single-mode check).
- 2026-12-13 orchestrator: restored ## QA, ## Visual, ## Risk, ## Privacy, ## Conflicts that a round-2 review edit had overwritten (from commit d3d5c8e). QA/Visual/Privacy verdicts carry to 4605aa2: the card diff is unchanged since 58a6457 apart from app_map context.

## Release
- 2026-12-13 releaser: squash-merged PR 265 as 4a3583ac1ae31a9afffc497b29d15fe01a7d098f (head 4605aa2). Previous release (rollback target): v143, f989d76db8c6bc6b7fea3f6ee732179542e3c02a. Flag winback_email (off in production). No schema. Release-watcher next.
- 2026-12-13 release-watcher: Status: released. Heroku v144 (4a3583ac, created 2026-12-13T17:34:21Z, previous v143 f989d76) succeeded. Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49141305945 (success). Sentry watch: healthy (16 checks over 30 min, no regression). monitor.yml: no red run after release. Flag winback_email stays off in production; no undo needed.
