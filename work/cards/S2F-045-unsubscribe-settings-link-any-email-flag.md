---
id: S2F-045
title: The "You're unsubscribed" page links to email settings whenever the member has an email switch there
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: auto_merge/low
pr: 310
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
- 2026-12-16 judge: approve (gate 1 round 1). Wave 1, in parallel with S2F-046 (no shared files except separate docs/app_map.yml sections).

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/310 (branch `card/S2F-045-unsubscribe-settings-link-any-email-flag`, head 309f035)
- Quick checks (2026-12-16, all passed): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check`. No `app/javascript/` change (no `yarn test`); no file in `config/mutation.yml`.
- New and changed specs green under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day (66 examples, 0 failures each).
- CI gate on 309f035: green (2026-12-16; 22 checks success, 5 skipped as not applicable).
- Red first (commit 32a2d9a, before any code):
  - `bin/rspec spec/requests/one_click_unsubscribe_spec.rb:190` ("shows the settings link when only trophy_beaten_notice is on for the member"): `NoMethodError: undefined method 'text' for nil` (no link rendered)
  - `bin/rspec spec/models/concerns/email_preferences_spec.rb:77` ("SWITCH_FLAGS covers every TYPE"): `NameError: uninitialized constant EmailPreferences::SWITCH_FLAGS`
  - `bin/rspec spec/models/concerns/email_preferences_spec.rb:83` ("email_switch_types lists the types whose flag is on for the member"): `NoMethodError: undefined method 'email_switch_types' for an instance of User`
  - `bin/rspec spec/models/concerns/email_preferences_spec.rb:97` ("asks each flag about this member, not anyone else"): same NoMethodError
  - `bin/rspec spec/models/concerns/email_preferences_spec.rb:106` ("does not depend on the member still getting email"): same NoMethodError
  - `bin/rspec spec/requests/profile_edit_spec.rb:225` (constant reference): `NameError: uninitialized constant EmailPreferences::SWITCH_FLAGS`
  - Criteria 2 and 3 ("links to the email settings", "leaves out the settings link when no email switch flag is on for the member", "checks the flags for the token member") pass before and after: they pin behaviour that must not change.
  - Commit ec4db92 fixes the unit spec's stub helper (the catch-all `and_call_original` was re-declared per call and shadowed the first member's stubs); no assertion changed.
- bin/e2e: no Playwright change (card). `bin/e2e e2e/journeys.spec.ts -g unsubscribe`: 4 passed. Note: `E2E_STUB_PORT=4045` fails with Node fetch "bad port" (4045 is on the Fetch spec's blocked-port list); ran with 4145.
- System specs (`spec/system/profile_edit_spec.rb`) not run locally (no chromedriver in this sandbox); CI runs them.
- Files: `app/models/concerns/email_preferences.rb` (SWITCH_FLAGS, `#email_switch_types`), `app/controllers/profiles_controller.rb` (constant removed, `email_switches` delegates), `app/views/unsubscribes/_result.html.erb` (`@member.email_switch_types.any?`), `spec/models/concerns/email_preferences_spec.rb`, `spec/requests/one_click_unsubscribe_spec.rb`, `spec/requests/profile_edit_spec.rb` (constant reference only), `docs/app_map.yml` (profiles and email notes).
- For the reviewer: `email_switch_types` is not memoized on the model (the controller memoizes; the result page calls it once). Flags are asked with `self`, so the signed-out page uses the token's member.

## Review
History: round 1 (this one).

Verdict: approve

Range: merge base d265ebd2b61318bee975967c9f495d8ec5f56ecf .. head 309f035567c2088aedb2f2be489c30141b2910c6 (origin/main d265ebd). CI gate on 309f035: completed, success.

Findings: none.

Checked:
- AC1: `_result.html.erb:5` renders the link when `@member.email_switch_types.any?`; `one_click_unsubscribe_spec.rb` "shows the settings link when only trophy_beaten_notice is on for the member" covers HTML and turbo-stream and failed before the code (commit 32a2d9a, red line in ## Dev).
- AC2: "links to the email settings" now pins `trophy_beaten_notice` off; assertions tightened (classes), none loosened.
- AC3: "leaves out the settings link when no email switch flag is on" replaces the winback-only example as the card says, both responses asserted. Token-member example now pins both flags for both users.
- AC4: `EmailPreferences::SWITCH_FLAGS` + `User#email_switch_types` (asked with `self`), `ProfilesController#email_switches` delegates and stays memoized; no `EMAIL_SWITCH_FLAGS` reference left at head; unit specs cover order, per-member asking, opted-out member, TYPES coverage.
- Tests before code: 32a2d9a (specs) -> ec4db92 (stub fix in spec only, no assertion change) -> 309f035 (code).
- Scope: only the files the card names; no route, flag stage, migration, `.github/`/`script/ci/`/`bin/ci-*`, or `config/mutation.yml` change. `skip_analytics`, Referrer-Policy and the `skip_before_action`s untouched.
- app_map: profiles and unsubscribe notes updated; `spec/models/concerns/email_preferences_spec.rb` listed under the feature.
- No Playwright change, as the card directs (no new user-visible surface beyond the existing link; journey kept green per ## Dev).

Optional:
- `docs/app_map.yml` unsubscribe note reads "when the member has any email switch (any email switch flag, ...)": slightly redundant wording.

Review-only principles: 1 ok · 2 n/a (no spot data; page reads the token's member only) · 3 n/a (no disabled checks) · 4 n/a · 5 ok (result already answers the button with a turbo stream; unchanged) · 6 n/a · 7 n/a · 8 n/a · 9 ok (new examples fail without the change; only FeatureFlag is stubbed, not the code under test) · 10 n/a (no new content surface) · 11 n/a (existing link, unchanged markup/classes) · 12 ok

## QA
History: round 1 (this one), 2026-12-16, branch head 309f035 -> 57d9e7b (QA added test-only commit).

Plan (written before reading the code): AC1/AC2/AC3 prove with request specs on both the one-click HTML POST and the turbo-stream POST, per flag combination, flag asked of the token member; AC4 prove with the unit spec plus a same-member cross-check of `/me/edit` switches against the link; run the app with real env flags; break the view (revert, ask the signed-in user) and expect red.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | trophy on, winback off: link to /me/edit on HTML and turbo-stream result | pass | `one_click_unsubscribe_spec.rb` "shows the settings link when only trophy_beaten_notice is on for the member" (fails with the main view); QA "follows the real trophy_beaten_notice=admins stage for the token member, with winback_email off" (no stub, real `FEATURE_*` stages: admin token member gets the link, non-admin token member does not even when an admin is signed in); manual: `FEATURE_WINBACK_EMAIL=off FEATURE_TROPHY_BEATEN_NOTICE=on bin/rails s -p 3145`, curl one-click POST and turbo POST both render `<a class="m3-btn m3-btn--text" href="/me/edit">Manage email settings</a>`, `Referrer-Policy: no-referrer` kept |
| 2 | winback on, trophy off: link still shows | pass | "links to the email settings" (trophy pinned off); QA consistency example (winback true, trophy false) |
| 3 | both off: no link | pass | "leaves out the settings link when no email switch flag is on for the member"; manual: both flags off -> 0 links; QA "renders the settings link exactly once when both email switch flags are on" |
| 4 | one rule shared by the link and /me/edit; SWITCH_FLAGS covers TYPES | pass | `email_preferences_spec.rb` "email_switch_types lists the types whose flag is on for the member", "SWITCH_FLAGS covers every TYPE"; `profile_edit_spec.rb` green (only the constant reference changed); QA "offers the link exactly when /me/edit has an email switch (winback x, trophy y)" x4, same member, both surfaces |

- Flag: with `trophy_beaten_notice` stubbed off the old behaviour (winback-only) holds (AC2/AC3 examples and the consistency matrix).
- Unhappy paths: signed out GET /me/edit -> 302 to sign-in; bogus token POST -> 404 invalid page (no `_result`); signed-in other user's flags ignored (dev example + QA admins-stage example). Mobile width / `:app`: markup unchanged; `bin/e2e e2e/journeys.spec.ts -g unsubscribe` 4 passed (desktop + mobile). iOS: n/a.
- Tests mean something: new QA examples run with `_result.html.erb` reverted to origin/main -> 3 failures (incl. dev's AC1 example); with the view mutated to ask `current_user || @member` -> 2 failures. Restored, green.
- Clock: card specs (69 examples) and the updated unsubscribe spec (25) green under default, utc-midnight, month-end, year-end, leap-day.
- Gates on 309f035: CI gate, Tests accompany code, RSpec (system + non-system), changed JS lines all success. No file in `config/mutation.yml`.
- Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` over the three app files (278 examples, 0 failures), `bin/test-hygiene` (clean), rubocop on the spec. Not run: full `bin/verify` (CI gate on the new head is the full run).
- Test-only commit pushed: 57d9e7b (`spec/requests/one_click_unsubscribe_spec.rb`, 7 examples). Orchestrator: re-score risk on 57d9e7b and wait for CI gate there.
- Dev DB: user 1 was opted out of trophy_beaten by the manual POST and opted back in afterwards.

Verdict: pass

## Risk
Verdict: auto_merge
- Head 57d9e7b. Tier low, 6 structural points (size only), 7 files, 192 lines. No hard stops, no schema, no flag stage change.
- Changed-line coverage 100% (4/4), tier needs 80%. Gaps: none.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud, no Chrome): 4705 examples, 0 failures. System specs covered by CI gate.
- CI gate: success on head (all workflows green, incl. RSpec system, Playwright, Brakeman, Production boot).
- Sanity check: flag read from @member, not current_user; unsubscribe auth skips, skip_analytics and no-referrer untouched. No raise.
- Branch is 1 commit behind main (6596755); not rebased, no conflict check run here.
- History: first round.

## Visual
History: round 1 (this one), 2026-12-16, branch head 57d9e7b vs origin/main 6596755 (main's extra commit is e2e-only).

Setup: own worktree, scratch DB `spot2fish_visual_s2f-045` (seeded), port 3261, both runs with `FEATURE_WINBACK_EMAIL=off FEATURE_TROPHY_BEATEN_NOTICE=on`. Pages: the default list (`/`, `/discover`, `/feed?seed=1&at=…`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`) plus, through an untracked scratch spec, `/unsubscribe?token=<qa-angler>&type=trophy_beaten`: the confirm page, the Turbo Stream result (page button) and the plain HTML POST result (one-click path), each in light and dark (`colorScheme`). Viewports: desktop (Desktop Chrome 1280) and mobile (Pixel 7). 32 captures; comparison run twice, 32/32 within threshold both times. Because a text button is under the 1% pixel threshold, every branch capture was also captured and compared byte-for-byte with main.

Differences (screenshots kept at `/tmp/pw045/keep/visual/S2F-045/baseline/` = main, `/tmp/pw045/keep/visual/S2F-045-branch/baseline/` = branch, `{desktop,mobile}/<name>.png`; diff masks in `/tmp/pw045/diffs/`):
- `unsubscribe-result-html-{light,dark}`, `unsubscribe-result-turbo-{light,dark}`, desktop and mobile: **intended**. AC1 "With `trophy_beaten_notice` on and `winback_email` off ... shows a 'Manage email settings' link to `/me/edit`." Main shows heading + sentence only; branch adds the `m3-btn--text` link below the sentence, left-aligned with the content (button padding inset as usual), primary-colour label readable in both schemes (blue on light, light blue on dark), no overlap, no horizontal scroll at 412 px. In the Turbo captures the button shows its tonal hover/press state layer because the pointer is still where the Unsubscribe button was clicked: the M3 state layer, correct styling, not a regression.
- `profiles` (desktop and mobile): **noise**. Card order swaps (Captain Joe / Marina Reyes); `AnglerRanker` is seeded per login (`RankingSeed` from `current_sign_in_at`) and each run signs in afresh; the card does not touch the directory.
- Everything else, including `/me/edit` (the controller now delegates `email_switches`) and the unsubscribe confirm page: byte-identical to main.
- New-page judgement: no new page. Pre-existing and not from this card: the "Mark Spot" FAB floats over directory cards on `/profiles` (same on main).

Verdict: pass

## Privacy
privacy-auditor, 2026-12-16, PR 310 57d9e7b vs d265ebd: 0 findings. Signed-out page unchanged in auth; @member from the signed unsubscribe token, never current_user (spec pins it); link carries no token; no-referrer kept. Note: link visibility depends on FeatureFlag.enabled?(flag, member); re-check if a future flag is keyed on something other than the member.

## Conflicts
merge-conflict-resolver, 2026-12-16, PR 310: merged origin/main 0dce2da into the branch (merge commit fc250ca, no rebase, no force-push).
- Conflicted files: none (auto-merge). Overlapping file: `docs/app_map.yml`. Main (S2F-046) added a note to the trophies feature (mailer re-checks Trophy.visible at render); this branch edited the profiles notes (EmailPreferences::SWITCH_FLAGS, User#email_switch_types) and the unsubscribe notes (settings link for any email switch flag). Different hunks, both kept as is.
- Other main changes (S2F-043 e2e journeys + docs/test_reliability.md, S2F-046 TrophyBeatenMailer + specs) touch no file in this card's diff.
- Quick check: card Verify specs + profile_edit + main's trophy_beaten mailer/job specs, 111 examples, 0 failures; `bin/app-map --check` OK; `bin/verify --fast` passed.
- Catch-up: not clean (docs/app_map.yml is changed on both main and the card). Old base d265ebd, old head 57d9e7b, new main 0dce2da, new head fc250ca. Card diff `git diff d265ebd 57d9e7b` vs `git diff 0dce2da fc250ca`: identical except two app_map.yml hunk-header line offsets (+2 lines from main's trophies note) and `index` lines.
CI gate on fc250ca: success (2026-12-16).
Verdict: resolved
