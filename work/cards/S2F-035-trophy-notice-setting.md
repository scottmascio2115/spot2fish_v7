---
id: S2F-035
title: Anglers can switch trophy-record notices off and on again from Edit profile
status: released                 # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/low        # last bin/risk-score verdict/tier, set by the risk scorer
pr: 282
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/282 (branch `claude/s2f-035-trophy-notice-setting`, head 85ddf07). Stacked on #280 (S2F-033, bf4e7e7) with #265 (S2F-011, ba2505e) merged in; catch up by merging `origin/main` once they land. Note: the front matter's `branch:` says `card/S2F-035-trophy-notice-setting`; the orchestrator named the branch `claude/s2f-035-trophy-notice-setting`.
- bin/verify: cloud session, no Chrome, so I ran each stage by hand on 2026-12-13. All of these were green: `bin/app-map --check`; `bin/rspec` without `spec/system` (4321 examples, 0 failures, 63 pending); `bin/rubocop` (704 files, no offenses); `bin/lint` (ERB lint, ESLint, tsc, migration guard); `bundle exec brakeman` (no warnings); `yarn test` (292 passed). `bin/changed-lines-coverage --only ruby` showed 5/5 lines and 2/2 branch arms, and `bin/tests-accompany-code` was ok. I ran the changed request specs under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day, all green. The system specs in `spec/system/profile_edit_spec.rb` were NOT run (no Chrome here). `CI gate` is the proof for them and for Playwright.
- Merge conflict: one, in `docs/app_map.yml` (unsubscribe notes). I kept both sides: S2F-033's "Types:" paragraph and S2F-011's "Manage email settings" line.
- Files (this card's commits c692f4b and 85ddf07): `app/controllers/profiles_controller.rb`, `app/views/profiles/edit.html.erb`, `spec/requests/profile_edit_spec.rb`, `spec/system/profile_edit_spec.rb`, `spec/requests/email_preferences_settings_qa_spec.rb`, `docs/app_map.yml` (profiles summary/notes).
- For the reviewer:
  - `ProfilesController::EMAIL_SWITCH_FLAGS` (type -> flag) and the `email_switches` helper drive both the view and `profile_params`, so a switch is permitted only while it is rendered. This is a change to an existing private method and helper, not a new route, action or concern method. A request example asserts the map's keys equal `EmailPreferences::TYPES`, so a future type cannot reach the form without a flag.
  - S2F-011's own examples that assert "no Emails section" with only winback off now also stub `trophy_beaten_notice` off. This follows from the design decision (the fieldset renders if either flag is on). In the QA spec's env-based rollout examples, `FEATURE_TROPHY_BEATEN_NOTICE` is left unset ('' = production default). Their assertions are unchanged, and a new example covers winback off with trophy on (only the trophy switch shows).
  - The unsubscribe page's "Manage email settings" link is still gated by `winback_email` only (S2F-011). That is out of scope here, but with `winback_email` off and `trophy_beaten_notice` on, a trophy unsubscribe would not show the link.

## Review
Range reviewed: e680941..85ddf07 (S2F-035's own commits c692f4b, 85ddf07 on top of the S2F-033 + S2F-011 merge). History: round 1 (this one).

Verdict: changes

1. CI: `CI gate` on 85ddf079962a414a7422e1db483ffb5a9484cfcc is red. Its only failing input is "Heroku buildpacks build, release and web" (run 49129960031, job 151130489295): `FAILED: before the request no job has ever been stored` (`script/runtime_smoke/heroku_image_stage.rb:342`). The check ran at 15:50:00.27 UTC, which is exactly when the `operations_check` recurring task (`*/10 * * * *`, `config/recurring.yml`) is due. That points to a timing race in the smoke stage, not to this diff: the diff enqueues no jobs, both parents (bf4e7e7, ba2505e) and main 768f61e pass this check, and every other check on 85ddf07 is green, RSpec (system) and Playwright included. Still, a red gate is never a pass. Done looks like: re-run the failed job, or push a new head, and get a green `CI gate` on the head sha. No code change is needed for this card.

No code findings. Checked:
- AC1: `email_switches` drives the view. The trophy switch renders after winback, with the card's label and supporting text, and is checked when `trophy_beaten` is not opted out. Covered by the request spec and the system spec "shows the trophy notice switch reflecting the current preference".
- AC2: "PATCH /me toggles the trophy_beaten preference both ways" asserts `email_enrolled` and `winback` are unchanged. Without the `profile_params` change it fails, because `trophy_beaten` was permitted only with the winback flag on. The new key shape is still a strict whitelist (`email_switches` is a subset of TYPES).
- AC3: with the flag off, the switch is hidden and a submitted `trophy_beaten` is dropped by strong params, so an existing opt-out is left alone. With both flags off the fieldset is not rendered. Both cases are covered in request and system specs.
- Gating matches the job: the view and the params both use `FeatureFlag.enabled?(flag, current_user)` per member, the same check as `TrophyBeatenNoticeJob`. The `admins` rollout example covers it.
- S2F-011 spec edits only pin `trophy_beaten_notice` off (stub, or the production-default `''` env) in the examples whose premise is "no Emails section". Their assertions are unchanged, so this is not a loosening, and a new example covers winback off with trophy on.
- `ensure_eula!`, `authenticate_user!` and CSRF are untouched. There is no new route or action. Material `md_checkbox` / m3 classes are used. The app_map profiles summary and notes are updated truthfully.

Optional:
- As Dev noted, the unsubscribe page's "Manage email settings" link is still gated on `winback_email` alone. Consider a follow-up card to gate it on `email_switches`-equivalent logic before `trophy_beaten_notice` goes on while `winback_email` is off.
- The smoke stage race (`heroku_image_stage.rb:342` against the 10-minute recurring task) deserves its own health idea. It is out of scope here and touches `script/` CI code (gate_integrity).

Review-only principles: 1 ok; 2 n/a; 3 ok (none added); 4 n/a; 5 n/a (failure paths unchanged, not a turbo-frame form change); 6 n/a; 7 n/a; 8 n/a; 9 ok (new examples fail without the change; stubs only flip FeatureFlag, not the thing under test); 10 n/a (settings on own account, no new content surface); 11 ok (new system examples inside `across_viewports`); 12 ok.

## Conflicts
History: round 1 (2026-12-13), merge of origin/main 3d58a08 into 85ddf07 -> 0c71563.

- Files: `app/controllers/profiles_controller.rb`, `app/views/profiles/edit.html.erb`, `spec/requests/profile_edit_spec.rb`, `spec/system/profile_edit_spec.rb`, `spec/requests/email_preferences_settings_qa_spec.rb` (add/add), `docs/app_map.yml`.
- What each side wanted: main squash-merged S2F-011 (#265): a winback-only Emails switch, `profile_params` permits TYPES while `winback_email` is on. This branch had already merged S2F-011's head ba2505e and adds the trophy_beaten switch on top (`EMAIL_SWITCH_FLAGS` / `email_switches`, each switch under its own flag).
- How combined: main's copy of the five app/spec files is byte-identical to ba2505e, so the branch's version is exactly main plus S2F-035's changes. I took the branch side and checked that `git diff origin/main` for each file equals `git diff ba2505e 85ddf07`. The Edit profile Emails section keeps the winback switch and adds the trophy switch after it. `EmailPreferences::TYPES` is still `%w[winback trophy_beaten]` (from main, untouched). All spec examples from both sides are kept. In `docs/app_map.yml` the profiles summary and notes take the branch text, which describes both switches. In the unsubscribe notes I took main's side: its "Manage email settings" line was already placed before "Types:", and its S2F-012/015 win-back paragraph is kept. No gate files differ from main.
- Checks: `bin/app-map --check` ok; `bin/rubocop --force-exclusion` on the 4 changed Ruby files found no offenses; `bin/spec-for --no-system` over the diff vs main gave 266 examples, 0 failures; spec/config + email_preferences + one_click_unsubscribe gave 56 examples, 0 failures. Full bin/verify was not run (cloud session); system specs were not run locally, so `CI gate` covers them.
- Catch-up: not clean (the merge had conflicts). Old base bf4e7e7, old head 85ddf07, new main 3d58a08, new head 0c71563.
- CI gate on 0c71563: success (23:12 UTC).
- Verdict: resolved

## Review
Range reviewed: 3d58a08..0c71563 (new main..new head after the catch-up merge of 3d58a08 into 85ddf07). History: round 1 changes (red CI gate on 85ddf07, smoke-stage timing flake, no code findings); round 2 (this one).

Diff identity: different, expected. Old range bf4e7e7..85ddf07 contained S2F-011 (ba2505e) changes that main 3d58a08 now carries as the squash of #265, so I did a full re-review of the card's own diff (6 files) against main.

Verdict: approve

No findings. Checked:
- Conflict claim verified after `git fetch`: `git diff ba2505e 3d58a08` is empty for the five add/add files, and `git diff 3d58a08 0c71563 -- <those files>` equals `git diff ba2505e 85ddf07 -- <those files>` (index lines ignored). The branch side is exactly main plus S2F-035.
- Nothing from main dropped: the winback switch markup, copy, hidden "0" and checked state are unchanged, now nested under `email_switches.include?('winback')` (app/views/profiles/edit.html.erb:54-63). No S2F-011 example was removed. The two whose premise is "no Emails section" now also pin `trophy_beaten_notice` off, and their assertions are unchanged (spec/requests/profile_edit_spec.rb:174, spec/system/profile_edit_spec.rb:97, spec/requests/email_preferences_settings_qa_spec.rb:15). In docs/app_map.yml only the profiles summary and notes change (lines 426-428, 449-457). The S2F-012/013/015 winback entries and the unsubscribe "Manage email settings" note are still as on main.
- AC1: the switch is rendered after winback, with the card's label and supporting text, and is checked when `trophy_beaten` is not opted out (edit.html.erb:64-72). The request spec covers the order, the hidden "0" and the checked state. The system spec "shows the trophy notice switch reflecting the current preference" is inside `across_viewports`.
- AC2: "PATCH /me toggles the trophy_beaten preference both ways" asserts that `winback` and `email_enrolled` are unchanged. It would fail on main, where `profile_params` permits types only under `winback_email`. A save changes only the submitted keys (`email_preferences=` slices the submitted hash).
- AC3: with the flag off the switch is not rendered, and strong params drop a submitted `trophy_beaten` (`permitted << { email_preferences: email_switches }`, profiles_controller.rb:146), so an existing opt-out stays. With both flags off the fieldset is not rendered. Both cases have request and system examples.
- The flag check is per member (`FeatureFlag.enabled?(flag, current_user)`), the same check as `TrophyBeatenNotice::FLAG`. The `admins` rollout example covers it. The params whitelist is still a subset of `EmailPreferences::TYPES`, and an example pins `EMAIL_SWITCH_FLAGS.keys == TYPES`.
- `authenticate_user!`, `ensure_eula!` and CSRF are untouched. There is no new route, action or concern method. No `.github/`, `script/ci/` or `bin/ci-*` file changes. No coverage skips, lint disables or mutation.yml edits.
- CI: the `CI gate` check run on 0c71563f0778b528ce641fe1b0d16409978b13f4 completed with success (2026-12-13T23:12:34Z). The PR #282 head is the same sha.

Optional:
- Still open from round 1: the unsubscribe page's "Manage email settings" link is gated on `winback_email` alone. Consider a follow-up before `trophy_beaten_notice` goes on while `winback_email` is off.

Review-only principles: 1 ok; 2 n/a; 3 ok (none added); 4 n/a; 5 n/a (form failure paths unchanged); 6 n/a; 7 n/a; 8 n/a; 9 ok (new examples fail on main; stubs only flip FeatureFlag/ENV, not the thing under test); 10 n/a (own-account settings, no content surface); 11 ok (system examples inside `across_viewports`); 12 ok.

## QA
History: round 1 (2026-12-13) on head 0c71563, PR 282.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Flag on: Emails section shows "When another angler beats my trophy record", checked unless opted out | pass | `spec/requests/profile_edit_spec.rb` "shows the trophy switch after the reminder switch, reflecting the current preference" (order, label, supporting text, hidden "0", checked both ways). `spec/system/profile_edit_spec.rb` "shows the trophy notice switch reflecting the current preference" is green in CI `RSpec (system)` on 0c71563 (run 49176293478, job 151278478607). It was not run locally (no ChromeDriver). Live app (`FEATURE_TROPHY_BEATEN_NOTICE=on`, qa-angler): the switch comes after the winback switch and is checked. Screenshots `/tmp/qa_s2f035/desktop-before.png` and `/tmp/qa_s2f035/mobile-before.png` (390 px). |
| 2 | Uncheck and save adds `trophy_beaten` only (`winback` and `email_enrolled` unchanged); check and save removes it | pass | Request "PATCH /me toggles the trophy_beaten preference both ways". Live: unchecked and saved, the DB went from `[]` to `["trophy_beaten"]` with `email_enrolled` still true, and the switch is unchecked on reload (`/tmp/qa_s2f035/desktop-unchecked.png`). QA probe (temporary, not committed): a signed one-click unsubscribe with `type=trophy_beaten`, then sign in, the switch is unchecked, check and save gives `email_opt_outs == []`, and every other user column is unchanged. |
| 3 | Flag off: no switch, and a save leaves the opt-out as it was. Both flags off: no Emails section | pass | Request "PATCH /me without the trophy switch leaves its opt-out alone", "ignores a submitted trophy switch for a member without an opt-out" and "does not render the Emails section when trophy_beaten_notice is off too". System "hides the trophy notice switch when trophy_beaten_notice is off" is green in CI on 0c71563. Live, trophy off: no switch, and a forged hidden `trophy_beaten=1` submit left `["trophy_beaten"]` in place. Live, both off: no Emails legend. Live, `=admins`: qa-angler gets no switch, qa-admin gets it. |

- Mutations by hand (each reverted): permitting all TYPES in `profile_params` gave 3 failures; inverting the checked state, 1; gating trophy on `:winback_email`, 5; removing the hidden "0", 1. No touched file is in `config/mutation.yml`.
- Clock: `profile_edit_spec.rb` and `email_preferences_settings_qa_spec.rb` (35 examples) are green under default, utc-midnight, month-end, year-end and leap-day.
- Unhappy paths: signed out (existing QA spec), unknown type and garbage value ignored, `Turbo Native` UA renders the switch, mobile width checked live.
- CI on 0c71563: every check is green, including `CI gate`, RSpec (system), Playwright e2e, Tests accompany code and Mutants. I did not run `bin/verify` here (cloud session, no app-code change from QA; the dev ran the stages by hand). No commits or pushes from QA.
- Non-blocking, out of scope by the card: the unsubscribe page's "Manage email settings" link is still gated on `winback_email` only. A follow-up card is needed before `trophy_beaten_notice` goes on while `winback_email` is off.

Verdict: pass

## Risk
Verdict: auto_merge
Tier: low (6 structural points: size only; 6 files, 255 lines). Head 0c71563 vs main 3d58a08.
Coverage: changed-line 100.0% (5/5), tier needs 80%. Non-system rspec 4491 examples, 0 failures (63 pending), line 97.49%; yarn test:coverage 100% lines. System specs not run (cloud, no Chrome): rely on `CI gate`, which is green on 0c71563.
Hard stops: none. Gaps: 0.
History: round 1 (this one).

## Privacy
Clean: `profile_params` permits `email_preferences` keys only for the member's own flag-enabled switches, the view renders only the member's own `email_opt_outs`, and the diff adds no logging or data output.

## Visual
History: round 1 (2026-12-14), head 0c71563 vs main 3d58a08, port 3157, scratch DB `spot2fish_visual_s2f035` (dropped).
- The screenshot paths below were in the `-visual` worktrees, which were removed at cleanup (as the playbook requires), so the files no longer exist.

- Pages: the default list (`/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`), desktop (Desktop Chrome) and mobile (Pixel 7). The card renders only `/me/edit`, so no extra paths were needed.
- Flags off (dev default), branch vs main, two runs: 19/20 identical in both. One difference:
  - `/profiles` mobile, about 2% of pixels: the same angler cards in a different order. **noise**. The card does not change `profiles#index`, and main compared with its own baseline gives the same kind of diff (22855 px). The order comes from `AnglerRanker` jitter seeded by `RankingSeed`, which changes on every dev login. Files: `/home/user/wt/S2F-035-visual/tmp/visual/S2F-035-run1/results/visual-angler-angler-profiles-mobile/profiles-{expected,actual,diff}.png`.
  - `/me/edit`, desktop and mobile: no difference from main, as expected.
- Flags on (`FEATURE_WINBACK_EMAIL=on FEATURE_TROPHY_BEATEN_NOTICE=on`, local only). Main with the same env was the baseline, so it shows the winback switch only:
  - `/me/edit` desktop and mobile: **intended** (AC1: "shows in the Emails section a switch 'When another angler beats my trophy record'", and the design decision "Order: after the winback switch"). The new switch and its supporting text "Email and app notification, at most one a day." come right after the winback switch's supporting text. The checkbox, label typography, indent, supporting-text style and spacing are the same as winback. The mobile page is 80 px taller and everything below the switch moves down by that amount. The winback switch is pixel-identical. At 412 px the label wraps onto 2 lines cleanly, with no overlap or horizontal scroll. Save/Cancel and "Account settings" keep their Material styling. Files: `/home/user/wt/S2F-035-visual/tmp/visual/S2F-035-flagson/results/visual-angler-angler-me-edit-{desktop,mobile}/me-edit-{expected,actual,diff}.png`.
- Material 3 check of the branch `/me/edit` (flags on): it matches the rest of the form and the S2F-011 winback switch. Both "switches" are `md_checkbox` checkboxes, the control S2F-011 already uses on main, so this card does not introduce it.
Verdict: pass

## Release
- 2026-12-14 releaser: PR 282 merged as merge commit c40c38e732bb6f44badd97bfb00eeb61534b273d (head 0c71563 pinned; mergeable clean; catch-up over 58a407d touched only work/ files, none in this card's diff). Local `bin/risk-score` hard_stops: none (its local coverage reading was 0% for lack of coverage data; the card's Risk section holds 100% changed-line coverage and `CI gate` was success on 0c71563). Previous release: Heroku v151 (58a407d3c6959c663e7c3fb6acf09940149c4e5b). Migrations: none. No FEATURE_ flag changes. Status: deploying; release-watcher next.

- 2026-12-14 release-watcher: Heroku v152 (c40c38e732bb6f44badd97bfb00eeb61534b273d) released 2026-12-14T00:37:43Z, previous v151 (58a407d3c6959c663e7c3fb6acf09940149c4e5b). Gate run 49186302380 (Post-deploy gate c40c38e) success. Sentry watch healthy (chunks of 10, 9 and 7 minutes, ending 00:50:17Z, 01:01:07Z, 01:09:31Z; no regression reasons). monitor.yml: no run after release (latest 2026-12-13T09:17Z, success). No flag changes, no rollback. Status: released.
