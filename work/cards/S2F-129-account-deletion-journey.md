---
id: S2F-129
title: An end-to-end journey proves an angler can delete their own account from Account settings
status: released
idea: I-092
branch: card/S2F-129-account-deletion-journey
depends_on: [S2F-136]
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-130, S2F-131]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, run-app]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 370
---

## Why
In-app account deletion is what the App Store (guideline 5.1.1(v)) and the privacy
policy promise. Today it is proven only by request specs that send
`DELETE /users` straight to the endpoint (`spec/requests/account_deletion_spec.rb`).
No browser test clicks the Delete Account button on `/users/edit`
(`app/views/devise/registrations/edit.html.erb`, a `button_to` behind a `turbo_confirm`),
so a broken confirm dialog, a hidden button or a Turbo redirect problem would break
deletion with every check still green (`grep -i "delete.*account" e2e/` finds nothing).
Idea I-092, part (1). This card only adds tests: it pins current behaviour.

## Acceptance criteria
1. An angler who signs in, goes to Edit Profile and follows "Account settings", sees a
   "Delete Account" button; clicking it opens a confirm dialog whose message starts with
   "Permanently delete your account?"; dismissing the dialog leaves them on `/users/edit`,
   still signed in, and they can still open `/feed`.
   Verify: e2e: `e2e/journeys.spec.ts` "account deletion: an angler deletes their account from Account settings, is signed out, and cannot sign back in; a dismissed confirm deletes nothing" (dismiss step)
2. Clicking Delete Account again and accepting the dialog deletes the account: the
   browser lands on the signed-out home page and shows the flash
   "Bye! Your account has been successfully cancelled.", and opening `/feed` afterwards
   sends them to `/users/sign_in`.
   Verify: e2e: same journey (accept step) · integration: `spec/requests/account_deletion_spec.rb` "answers the web deletion with a 303 See Other to the root page and ends the session"
3. Signing in again with the deleted account's email and password is refused with
   "Invalid Email or password." and stays on the sign-in page.
   Verify: e2e: same journey (sign back in step) · integration: `spec/requests/account_deletion_spec.rb` "refuses a sign-in with the deleted account's email and password"
4. A request to `DELETE /users` from a signed-out visitor deletes no user and is sent to sign in.
   Verify: integration: `spec/requests/account_deletion_spec.rb` "refuses a signed-out DELETE /users without deleting anyone"

## Design decisions
- One new test in `e2e/journeys.spec.ts`, inside the existing `test.describe('angler journeys')`,
  with the title given in criterion 1. It runs in both journey projects (desktop and mobile)
  like the others; nothing in `playwright.config.ts` changes.
- The journey uses its own angler from `seedAnglers(runId(testInfo), [{ key: 'leaver' }])`,
  never a seeded QA user or a user another test reads. It does not sign up through the
  form: sign-up is already covered by the new-angler journey, and a seeded angler keeps
  this test fast and independent.
- Reach the page as a person does: sign in (`signedInPage`), open Edit Profile (`/me/edit`,
  `edit_my_profile_path`; `goto` it), then click its "Account settings" link and assert the URL is `/users/edit`.
- Dialogs: register `page.once('dialog', ...)` immediately before each click (dismiss first,
  then accept), and assert `dialog.message()` matches `/^Permanently delete your account\?/`
  in both. Do not rely on Playwright's default auto-dismiss.
- After the dismiss, prove nothing was deleted through the browser (still on `/users/edit`,
  `/feed` loads signed in). Do not add a backdoor command for this.
- The sign-back-in step uses `submitSignIn` and `expectFlash(page, 'Invalid Email or password.')`.
- Request specs are added to the existing `spec/requests/account_deletion_spec.rb`; criterion 2's
  example asserts `have_http_status(:see_other)`, `redirect_to(root_path)` and that a following
  `get feed_path` redirects to `new_user_session_path`. Criterion 4's example runs without the
  file's `sign_in user` (`sign_out user` at its start, or a separate `context`).
- Destructive: this journey runs only in the journey projects (`E2E_JOURNEYS=1`, the e2e
  database CI boots). It must not be added to `e2e/pages.spec.ts`, `e2e/smoke.spec.ts` or any
  read-safe spec that runs against production.
- If any criterion fails against current code, do not change app code and do not skip,
  `test.fixme` or weaken the step: record the failure (step, expected, actual) under `## Dev`
  as a finding, set the card to `blocked`, and the refiner turns it into a separate fix card.
  Never delete or skip an existing test.
- Judge: `hard_stop: []` confirmed. `user_data_deletion` covers deleting stored user data through migrations, rake tasks, seeds or production (script/agent_loop/risk_score.rb scope db/migrate|lib/tasks|db/seeds). This journey deletes one seeded throwaway angler in the CI e2e database through the existing button, changes no deletion code, and e2e/journeys.spec.ts is not even collected without E2E_JOURNEYS=1 (playwright.config.ts lines 40-44), so the production smoke run never walks it. If the diff touches app/, config/, Devise, the destroy cascade, or puts the test in a spec the smoke run collects, the card stops and comes back to the judge.

## Out of scope
- Any change to `app/`, `config/`, Devise configuration or the deletion cascade.
- Account deletion from the iOS shell (native confirm bridge); S2F-131 only checks the button
  is reachable under the app user agent.
- `e2e/route_coverage.yml` and `spec/routing/e2e_route_coverage_spec.rb` (they track GET routes;
  no rule change here).
- `.github/`, `bin/verify`, gate scripts and `.claude/`.

## Notes for the developer
- Files: `e2e/journeys.spec.ts`, `spec/requests/account_deletion_spec.rb`. Helpers already in
  `e2e/support/journey.ts`: `seedAnglers`, `signedInPage`, `submitSignIn`, `expectFlash`, `navigate`.
- Facts pinned from the code: Devise `paranoid = true`, `responder.redirect_status = :see_other`,
  `sign_out_via = :delete`; flash text from `config/locales/devise.en.yml`
  (`registrations.destroyed`, `failure.invalid`). Web deletion redirects to `root_path`; native
  to `new_user_session_path` (already specced).
- The destroy cascade loads each owned record (`:allow_n_plus_one` is already used in this spec
  file with a reason); a seeded angler with no content keeps the journey's request small.
- `ensure_eula!`: the seeded angler has `agreed_to_terms: true`, so no terms page interrupts.
- hard_stop is empty on purpose: the card deletes only a throwaway angler in the CI e2e database
  and changes no deletion behaviour; production user data is never touched.
- Invariants: none of spot privacy, feed seed/anchor or Skipper caps are touched.

## Log
- 2026-12-21 refiner: created from I-092 (1)
- 2026-12-21 judge: approve (gate 1 round 1): 4 observable criteria with real Verifies (one new journey in e2e/journeys.spec.ts, three new examples in spec/requests/account_deletion_spec.rb); own seeded angler, dialogs handled explicitly, journey projects only; flag none (test-only), no migration, hard_stop [] (see Judge decision: no user_data_deletion); invariants named (ensure_eula! via agreed seed, existing allow_n_plus_one in that spec file). First of the journeys chain S2F-129 -> S2F-130 -> S2F-131 (e2e/journeys.spec.ts).

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/370, head 695516a6 (merge of origin/main c112038e, which includes S2F-136). Branch `card/S2F-129-account-deletion-journey`, worktree `/home/user/wt/S2F-129`. The branch was merged with main, not rebased, and pushed without force.
- **Unblocked.** The earlier finding (no farewell flash after the 303 to `/`, because Turbo reloaded the page when the tracked assets differed) was fixed by S2F-136. The flash assertion is unchanged: `expectFlash(page, 'Bye! Your account has been successfully cancelled.')` (e2e/journeys.spec.ts:1212).
- bin/e2e (2026-12-21, after the merge): `bin/e2e e2e/journeys.spec.ts -g "account deletion"` gave 2 passed (journeys-desktop and journeys-mobile, 7.5s each). Criteria 1, 2 (including the flash) and 3 are green.
- Request spec: `bin/rspec spec/requests/account_deletion_spec.rb` gave 10 examples, 0 failures (criteria 2, 3 and 4). The earlier run was 10/10 under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day, and the spec has not changed since.
- Quick checks (2026-12-21, after the merge): `bin/verify --fast` passed, `bin/lint` passed, `bin/tests-accompany-code --base origin/main` reported no behaviour change in app/ or lib/. `yarn test` was not needed because nothing in app/javascript/ changed.
- CI gate: **green** on 695516a6 (2026-12-21), Playwright e2e included. While the PR was a draft every workflow skipped, which is by design (ci-gate.yml line 51). After the local journey and request spec passed, I marked the PR ready for review (`POST .../pulls/370/ccr/ready_for_review`), and that started the full run.
- Red first: this card only pins existing behaviour, so the request examples passed on their first run. The one red was the e2e flash step before S2F-136: `bin/e2e e2e/journeys.spec.ts -g "account deletion"` printed `Error: expected flash Bye! Your account has been successfully cancelled. is not on the page ... path /; #flash: none`. It is now green with no change to the test.
- Criterion 3 note (unchanged from before): a failed sign-in redirects to `/?auth=login` (`LandingFailureApp`), not `/users/sign_in`. The journey asserts that URL and `#login_user_email`. Devise's text is "Invalid email or password." with a lower-case e, so it is matched case-insensitively.
- Files changed (vs origin/main): `e2e/journeys.spec.ts` (+51), `spec/requests/account_deletion_spec.rb` (+37). No app/, config/ or Devise changes.
- For the reviewer: the merge commit 695516a6 has Git's default merge message, without the co-author trailer. It was already pushed, and it was not amended so that no force push was needed.

## Review
Round 1 (2026-12-21, code-reviewer): main c112038e, head 695516a6, merge-base c112038e. Diff: `e2e/journeys.spec.ts` (+51), `spec/requests/account_deletion_spec.rb` (+37). Nothing else changed.

Verdict: approve

Findings: none.

- Criteria 1 to 3 have the e2e journey, which runs in the journey projects only and uses its own seeded `leaver` angler. The dialogs are handled with `page.once` before each click, and both messages are checked against `/^Permanently delete your account\?/`. The dismiss is proven through the browser: still on `/users/edit`, and `/feed` still loads. After the accept the journey lands on `/` with the "Bye!" flash, `/feed` sends to `/users/sign_in`, and signing back in is refused. Criteria 2 to 4 also have request examples: a 303 to root and the session ended, deleted credentials refused, and a signed-out DELETE that deletes nobody (`sign_out user` first; `user` is created before the `expect` block, so a deletion would show in the count). I ran the request spec in a fresh worktree: 10 examples, 0 failures.
- Criterion 3 says "stays on the sign-in page". The app's sign-in page for a failed login is `/?auth=login` (LandingFailureApp). The journey asserts that URL and the visible `#login_user_email`, and the request spec asserts `root_path(auth: 'login')`. This is the truthful reading. Playwright `hasText` matches strings case-insensitively, so Devise's "Invalid email or password." matches the card's text.
- Scope: no changes to `app/`, `config/`, Devise, `.github/` or gate files. No new GET route. No new files, so `docs/app_map.yml` needs no change. No test was removed, skipped or loosened. This is a test-only card, so the branch history has no code before tests. The one red, the flash before S2F-136, is recorded in `## Dev` and in the commit message.
- CI gate: success on 695516a65e9eed3272f33fc181510e8090518f1f.
- Untrusted input: the idea is not from triager, feedback or release, and the diff adds no hosts, env reads, routes or surfaces.

Optional:
- The merge commit 695516a6 has Git's default message with no co-author trailer (noted by the developer, harmless).
- `expect(page).toHaveURL(new URL('/', page.url()).href)` could be `toHaveURL(/\/$/)` to match the style of the other assertions.

Review-only principles: 1 ok · 2 n/a · 3 ok (no new disables) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (the tests pin existing behaviour, a regression in deletion, sign-out or refusal fails them, and there are no stubs) · 10 n/a · 11 ok (the journey runs in journeys-desktop and journeys-mobile; no new UI) · 12 ok

## QA
History: round 1 (2026-12-21) pass on head 3df7282d (695516a6 + QA test commit).

Worktree `/home/user/wt/qa-S2F-129` (detached, at the PR head), test DB `spot2fish_test_qa129`. Flag: none.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Edit Profile -> Account settings -> Delete Account; dismissed confirm keeps you on /users/edit, signed in, /feed opens | pass | `bin/e2e e2e/journeys.spec.ts -g "account deletion"`: 2 passed (journeys-desktop, journeys-mobile). Manual on a scratch dev DB at 1280x800 and 390x844: dialog text "Permanently delete your account? Your profile, spots, catches, posts and Skipper chats will be erased. This can't be undone.", URL stays /users/edit, /feed loads. Screenshots `/tmp/qa129/{desk,mob}-1-account-settings.png` |
| 2 | Accepted confirm deletes the account, lands on / with the "Bye!" flash, /feed -> /users/sign_in | pass | Same journey (accept step). Request spec "answers the web deletion with a 303 See Other to the root page and ends the session". Manual: flash "Bye! Your account has been successfully cancelled. We hope to see you again soon.", `/tmp/qa129/{desk,mob}-2-after-delete.png`. The throwaway users were gone afterwards (count 0) |
| 3 | Signing in again is refused with "Invalid Email or password." | pass | Same journey (sign back in step). Request spec "refuses a sign-in with the deleted account's email and password". Manual: lands on `/?auth=login` (LandingFailureApp; this is the app's sign-in page for a failed login) with "Invalid email or password." (Devise's lower-case e, matched case-insensitively), `/tmp/qa129/{desk,mob}-3-sign-in-refused.png` |
| 4 | Signed-out DELETE /users deletes nobody and goes to sign in | pass | Request spec "refuses a signed-out DELETE /users without deleting anyone". Manual: `curl -X DELETE /users` gave 302 to /users/sign_in |

Added by QA (tests only, commit 3df7282d, pushed without force), in `spec/requests/account_deletion_spec.rb`:
- "deletes only the signed-in angler, whatever id the request carries": an `id` / `user[id]` / `user[email]` smuggled into DELETE /users deletes only current_user. The other angler survives and can still sign in.
- "signs out the deleted account's other sessions": a second device signed in to the account is sent to sign in on its next request after the deletion.

Unhappy paths: signed out (criterion 4); another user's record (the new example); mobile width (journeys-mobile plus manual 390px); `ensure_eula!` cannot block deletion, because a user who has not agreed is signed out before any action; blocked users (the existing "cascades blocks in both directions"). The `:app` variant is out of scope (S2F-131); its native redirect is already specced.

Time: the request spec (12 examples, including the QA ones) gave 0 failures under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. The spec creates no records whose dates matter.

Are the tests worth the green tick? Each check below, if broken, fails a named example:
- No turbo_confirm: the dismiss poll would get '' and fail.
- A dismiss that still deletes: the /feed goto would redirect and fail.
- Missing flash: `expectFlash` fails.
- Session kept after deletion: the /feed -> sign_in assertion fails in both the e2e journey and the request example.
- Soft delete that still authenticates: the sign-back-in examples fail.
- `authenticate_user!` skipped on destroy: the signed-out example fails.

On 695516a6, CI gate, Tests accompany code, Changed JS lines, RSpec (both legs) and Playwright e2e are green. Mutation is not applicable, because no `config/mutation.yml` subject was touched.

Ran: `bin/verify --fast` (passed); `bin/spec-for --no-system` over the card files (2361 examples, 0 failures, 63 pending that need Azurite); `bin/tests-accompany-code --base origin/main` (no behaviour change); `bin/test-hygiene` (clean); `bin/rubocop` on the spec (clean). I did not run the full `bin/verify`; CI gate on the new head is the full proof. The test-only push moved the head to 3df7282d, so risk needs re-scoring on that head.

Verdict: pass

## Risk
History: none (round 1).

Verdict: auto_merge
Tier: low, 0 structural points, 2 files, 120 lines (e2e/journeys.spec.ts, spec/requests/account_deletion_spec.rb). Head 3df7282d.
Coverage: changed lines in app/ and lib/ are 0/0 (test-only diff), so 100% against the 80% the tier needs.
Checks: `bin/rspec spec/requests/account_deletion_spec.rb` 12 examples, 0 failures (mapped spec only, not the full suite; no app code changed). `bin/risk-score` exit 0. `CI gate` completed: success on 3df7282d (Playwright e2e included).
Hard stops: none. No app/, config/, Devise, migration or deletion-code change; the journey only runs with E2E_JOURNEYS=1 on the CI e2e database.
Gaps: none. No raise from the sanity check.

## Release
- 2026-12-21 releaser: merged PR 370, merge commit 42aab0e36ed567e442f048744cc6eac414633d42; previous release v254 (c112038e). Release-watcher next.
- 2026-12-21 release-watcher: merge 42aab0e36ed567e442f048744cc6eac414633d42. Heroku v255 live 07:51:39Z (previous v254, c112038e). Gate run https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50754877195 success. Sentry watch since 07:51:39Z in four 8-minute windows (ended 08:00:30, 08:08:40, 08:16:49, 08:24:59), all healthy, 5 checks each, covering 33 min. monitor.yml latest run (2026-12-20) green, before SINCE. No rollback, no fix idea.
- Status: released
