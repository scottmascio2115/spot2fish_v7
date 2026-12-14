---
id: S2F-005
title: The sign-up smoke check sends its second submission reliably, so the S2F-004 release can pass its post-deploy gate
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-013             # the work/ideas.md entry this came from
branch: card/S2F-005-signup-smoke-rerendered-form-race
depends_on: []          # card ids that must be merged first
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: lapsed_anglers_admin # the original card's flag (S2F-004); this card adds no flag of its own and changes no app behaviour
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-014]     # S2F-014 (in_review) also edits e2e/journeys.spec.ts
fixes_release: S2F-004  # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 1      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check, frontend]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 2 }
risk: auto_merge/low    # last bin/risk-score verdict/tier, set by the risk scorer
pr: 271
---

## Why
Heroku v136 (b0ac961, PR 262, S2F-004) was rolled back because the post-deploy gate (run 49080014542, job
150972651676) failed one test, `e2e/smoke.spec.ts:147` "signing up > a new angler signs up, confirms, signs in to
the feed, and is removed again": after the second sign-up submission, `#flash` "confirmation link has been sent"
was never visible (`e2e/support/journey.ts:154`, called from `smoke.spec.ts:180`). It failed the same way on the
first try and on retry 1. The four gates before it (runs 49051964107, 49057760547, 49066602373, 49074751731)
passed this test.

**The cause is outside the S2F-004 diff.** The refiner checked `git diff 9533772 b0ac961`:
- App code: only two admin views. `admin/dashboard/_winback` renders only when `lapsed_anglers_admin` is on, and that
  flag was never on in production. The engagement change is a heading on an admin-only page. Neither is on the
  sign-up request (`Users::RegistrationsController#create` -> redirect to `/` -> `home/index`).
- e2e: `chooseOption` was added to `e2e/support/journey.ts` and used only in `e2e/journeys.spec.ts`. The smoke spec
  does not call it, and the only other change in `journey.ts` is a type-only import of `Locator`.
- Also changed: `docs/`, `spec/requests/admin_spec.rb`. No migration, no JS/CSS, no config.

Ruled out as causes:
- **Rack::Attack `registrations/ip` (5 per hour).** It counts in fixed windows that start on the hour. In both
  tries, the first `POST /users` (terms not ticked) was answered: the "agreed to terms must be accepted" check
  passed before line 180. Only the second POST failed. Once a counter has throttled the second request it would
  also throttle the retry's first one, so the retry would have failed earlier, at line ~170, and it didn't. Also,
  three gates (01:07, 01:23 and 01:36 UTC) ran in the same hour window with two `POST /users` each and all passed,
  so runners do not share one counter. A throttled response is a plain-text 429 page, not the form.
- **Turnstile.** With the smoke token on the reserved address, `turnstile_verified?` returns true on the server
  (`SmokeGate.signup?`). In the browser, the widget (`turnstile_controller.js`) does not hold back form submission.
- **Mail.** `AccountChangeNotices#send_devise_notification` returns early for `smoke_test?` accounts, so a
  confirmation is never sent.

**Most likely cause (not yet confirmed in production):** a race in the test itself, on the re-rendered form.
`docs/test_reliability.md` already lists an open flake with the same symptom: `e2e/journeys.spec.ts` "new angler:
sign up, confirm, accept terms, tour, profile and avatar", added 2026-12-12, before PR 262. It fails with the same
`#flash ... confirmation link has been sent` assertion. Its failure screenshot showed the re-rendered form with
the **password field empty and the confirmation field filled**, so the browser's own required-field check stopped
the second submission. Both tests do the same thing:
1. submit with terms unticked (a full-page POST, because the form is `data-turbo: false`);
2. wait only for the error text to be visible, which happens as soon as the HTML is parsed;
3. type straight into `md-outlined-text-field` hosts with `typeInto`.

If the page's script bundle has not yet defined the Material elements, the host can't take focus and the keystrokes
are lost. Once the elements are defined the field stays empty, but later fields (password confirmation) fill
normally. That matches the screenshot exactly. The test never checks that the typed text arrived, and the
production gate keeps no screenshot or trace (smoke.yml uploads no artifacts, on purpose), so v136's failure
can't be read directly. The race depends on timing, so it can fail twice in a row while the runner or the
just-released dynos are slow. This card fixes the race and makes the next failure explain itself.

## Acceptance criteria

1. Reproduction, which fails on `main` and passes with the fix: in the local e2e boot, a visitor submits the
   sign-up form with terms unticked, and the script bundle for the re-rendered page is held back for 2 seconds.
   The visitor then retypes the passwords, ticks terms and submits. The account is created and the flash
   "confirmation link has been sent" appears. Before the fix this fails the same way as the gate did (flash not
   found). The developer records the red run on `main` in `## Dev`.
   Verify: e2e/journeys.spec.ts "sign-up: the second submission after a refused one is sent even when the re-rendered page's scripts are slow"
2. The failing gate check passes: `e2e/smoke.spec.ts:147` "signing up > a new angler signs up, confirms, signs in
   to the feed, and is removed again" passes in the CI `e2e` job. Its assertions, its `guard`
   (`allowWrites: ['POST /users', 'POST /users/sign_in']`, `smokeToken: true`), its timeouts and the retry count
   are unchanged or stricter. No assertion is removed or loosened.
   Verify: e2e/smoke.spec.ts "signing up > a new angler signs up, confirms, signs in to the feed, and is removed again" (CI `e2e` job); the reviewer diffs the spec for removed/loosened assertions
3. Text typed into a Material field by the shared helper is in the field before the test continues. If keystrokes
   are lost, the test fails at that field and names it (for example `user[password]`), not 10 seconds later at a
   missing flash. The same applies to the open journeys flake "new angler: sign up, confirm, accept terms, tour,
   profile and avatar".
   The birthdate field (`type: 'date'`) still passes: the helper checks it against the value the browser stores
   (`1990-01-15`), not the typed keys.
   Verify: e2e/journeys.spec.ts "sign-up: the second submission after a refused one is sent even when the re-rendered page's scripts are slow" plus, against the local boot (`E2E_JOURNEYS=1`), `yarn test:e2e e2e/journeys.spec.ts --repeat-each=10 -g "new angler|second submission after a refused one"` with 0 failures (both tests use `newVisitor`, so each run has its own `X-Forwarded-For` and the real throttles are not hit), and the smoke sign-up test run once: `yarn test:e2e e2e/smoke.spec.ts -g "a new angler signs up"` green. Output of both in `## Dev`. The smoke test is not repeated locally: it uses the default `page`, and `registrations/ip` (5 per hour, 2 POSTs per run) would answer 429 on the third repeat. The throttles are not changed.
4. When an expected flash is missing, the failure message shows what the page did show: the URL path, the visible
   `#flash` text (or "none") and any form error messages. It never includes a password, a token or the account's
   email address.
   Verify: e2e/journeys.spec.ts "expectFlash names what the page showed when the flash is missing"
5. The post-deploy gate and the Sentry watch pass for this card's release. This release also carries S2F-004,
   which is still on `main`. The gate is smoke.yml on the deployment, including `e2e/smoke.spec.ts:147`; the Sentry
   watch is `bin/release-watch watch <sha>`, 30 minutes.
   Verify: smoke.yml run for the release sha green; release-watcher `## Release` entry

## Design decisions

- **Fix, not revert.** The refiner can show the cause is outside the S2F-004 diff, so reverting b0ac961 would not
  touch it. A revert would only pull S2F-004 out of production and leave the sign-up check as flaky as before.
- **Fix the race in the shared helper.** Fix it in `typeInto` (`e2e/support/journey.ts`), not with a sleep in each
  spec:
  - before clicking, wait until the field's custom element is defined: read the host's `localName` in the page and,
    **only if it contains a hyphen** (e.g. `md-outlined-text-field`), await `customElements.whenDefined(localName)`.
    For a plain element (`input`, `textarea`, e.g. `#prompt-input`) skip the wait, because `whenDefined` throws on a
    name without a hyphen;
  - new signature: `typeInto(page, selector, text, options?: { expected?: string })`. After `pressSequentially`,
    assert the field's `value` with a matcher or poll that names the field (the selector, or the host's `name`
    attribute) in its failure message:
    - if `expected` is given, `value` must equal `expected` exactly;
    - otherwise `value` must end with `text`.
  - Date fields: the two birthdate calls (`smoke.spec.ts:161`, `journeys.spec.ts:34`, and any others the developer
    finds with `type: 'date'`) pass `{ expected: '1990-01-15' }` for the typed `01151990`. No type sniffing in the
    helper; the caller states what the browser should hold.

  Leave `retype` as it is unless the same check falls out naturally. Do not add `waitForTimeout`. The two existing
  four-second waits are the behaviour under test and stay.
- **Wait after the refused submission: `'domcontentloaded'`, in both specs.** In `smoke.spec.ts` (sign-up test) and
  the journeys "new angler" test, after the refused submission and before retyping, wait for the visible error text
  and then `page.waitForLoadState('domcontentloaded')`. Never `'load'`: in production that would also wait for the
  async Turnstile script from `challenges.cloudflare.com` (`layouts/application.html.erb:15`) and give the gate a
  third-party way to fail. The deferred `application` bundle has run by `domcontentloaded`; the `whenDefined` wait in
  `typeInto` is the real guard. The same choice is used in the journeys test so both specs read alike.
- **`expectFlash` diagnostics.** On failure, `expectFlash` rethrows with a message built from:
  - `new URL(page.url()).pathname`;
  - the trimmed `innerText` of `#flash` (or "none");
  - the text of the form error list: the `#error_explanation .error-message` items that
    `devise/shared/_error_messages` renders.

  It does not read or print any input's value.
- **Reproduction test.**
  - Lives in `e2e/journeys.spec.ts`: local boot only, never production. Production sign-ups stay at one account
    per gate run.
  - Use `newVisitor`, and `context.route` on the app's JS bundle request (the fingerprinted `application-*.js`;
    match it by path pattern). Hold the response back for 2 seconds only after the first `POST /users` has been
    answered.
  - Same email pattern as the other journeys: `j-<run>-...@example.test`.
- **The diagnostics test** triggers `expectFlash` on a page with no such flash and checks the thrown message with
  `expect(...).rejects`. Use a short timeout (e.g. `expect.configure({ timeout: 1_000 })` inside the helper call, or
  a timeout option on `expectFlash`) so it does not wait 10s.
- **Fallback, if criterion 1's reproduction does not fail on `main`.** That means the hypothesis is wrong: the
  developer stops, writes what they tried in `## Dev`, and sets the card `blocked`. The product judge then
  re-refines it as a plain revert of b0ac961 (`git revert b0ac961`, a single-parent squash commit), as step 1f
  requires when the cause cannot be pinned.
- **Fallback, if criterion 5 fails (this card's own release fails the gate on the sign-up test again).** The next
  fix card is release_attempt 2, the last before Scott. Its content is chosen from the new diagnostics in the gate
  log, not by judgement:
  - the failure is the `typeInto` value check naming a field (lost keystrokes in e.g. `user[password]`): attempt 2
    is a test fix for that field;
  - anything else (the `expectFlash` message with no field named, a different page or error, a 429, a timeout
    elsewhere): attempt 2 is `git revert b0ac961` only, keeping this card's helper and diagnostics changes, with
    "the post-deploy gate and Sentry watch pass for its release" as its only release criterion.

  Never a third round of test tweaks: if attempt 2 also fails, the card goes to Scott (`needs_scott`).
- **`docs/test_reliability.md`:**
  - set the open "new angler" journeys row to Fixed, with the cause and the probe result;
  - add a row for the v136 gate failure (`e2e/smoke.spec.ts` sign-up, 2 of 2 tries, 2026-12-13, same symptom),
    pointing to this card.
- **Docs and map.** No app code changes, so `docs/app_map.yml` needs no new files unless the developer adds one
  (they should not).

## Out of scope
- Any change to app code on the sign-up path (`Users::RegistrationsController`, Devise, `invisible_captcha`,
  Turnstile, Rack::Attack throttles). The evidence does not point there.
- Re-shipping or changing S2F-004. It is still on `main` and goes out with this card's release.
- Adding screenshots, traces or artifact uploads to `.github/workflows/smoke.yml` (forbidden there, and
  `gate_integrity`).
- Running more sign-ups against production, or a second production sign-up test.
- DEFERRED (orchestrator / Scott): run the post-rollback gate on v137 (v135 code): `gh workflow run smoke.yml
  --ref main -f expected_revision=9533772`. It was refused with HTTP 403 from the release session. If v137 fails
  the same way, that confirms the cause is environmental or in the test, not in PR 262. It does not block this
  card.

## Notes for the developer
- Files: `e2e/support/journey.ts` (`typeInto`, `expectFlash`), `e2e/smoke.spec.ts` (sign-up test, around lines
  147–200), `e2e/journeys.spec.ts` (the "new angler" test at the top, plus the two new tests), and
  `docs/test_reliability.md`. Run `bin/e2e` / `yarn test:e2e` locally the way CI does (`E2E_JOURNEYS=1` for
  journeys).
- `e2e/smoke.spec.ts` runs against production with the smoke token. Keep the guard exactly as it is: no new
  writes, and the token goes only on `POST /users` and `POST /users/sign_in`. The diagnostics must not print the
  smoke token (it is only in request headers, never in the page) or the password.
- `e2e/journeys.spec.ts` overlaps S2F-014 (in_review), which rewrote the "unsubscribe" journey there. Rebase on
  whichever lands first.
- The `smoke.spec.ts` comment above the test says why the account is on `.invalid` and gets no mail. Leave that
  behaviour alone.
- Invariants: none of the app invariants (spot privacy, feed seed/anchor, Skipper caps, prosopite, `ensure_eula!`)
  are touched, because there is no app code change. The gate rule applies: do not weaken the post-deploy gate
  (criterion 2).
- No production data access is needed or allowed.

## Log
- 2026-12-13 refiner: created from I-013 (Source: release, attempt 1). Checked: gate job log 150972651676 against
  v135 job 150956063720 and the earlier gates (the sign-up test passed in 15–16s on each); `git diff 9533772
  b0ac961`; the Rack::Attack windows; Turnstile/SmokeGate; mail suppression; the open journeys flake in
  docs/test_reliability.md. Verdict: cause outside the diff; likely a test race on the re-rendered form; fix with a
  revert fallback.
- 2026-12-13 judge: revise (round 1): 4 numbered fixes in ## Judge. Fix-not-revert accepted; no assertion, guard, timeout or retry is loosened; hard_stop [] and flag lapsed_anglers_admin accepted.
- 2026-12-13 refiner: round 2, applied judge fixes 1-4: `typeInto` gets an `expected` option (birthdate calls pass `'1990-01-15'`) and runs `whenDefined` only for hyphenated tag names; criterion 3's Verify repeats only the two `newVisitor` journeys tests 10x and runs the smoke sign-up test once; the post-refusal wait is `'domcontentloaded'` in both specs (never `'load'`); added a fallback for this card's own failed release (lost-keystroke field named -> test fix; anything else -> revert b0ac961 keeping helper changes; no third round). Accepted points unchanged.
- 2026-12-13 judge: approve (round 2): all 4 round-1 fixes applied; fixed typo "four birthdate calls" -> "two" (smoke.spec.ts:161, journeys.spec.ts:34 are the only ones).

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Judge
2026-12-13, gate 1, round 1: **revise**.

Accepted as written: fix rather than revert (the S2F-004 diff does not touch the sign-up request); the smoke test's
assertions, `guard`, `test.setTimeout(120_000)`, the expect timeout and `retries` stay the same and only get stricter
(a value check per field, plus a wait). No skipped, focused or deleted test, and no `.github/` change, so
`hard_stop: []` is correct. `flag: lapsed_anglers_admin` is kept on purpose: this release carries S2F-004, and the
release-watcher reads `flag:` to decide on the flag-off lever.

Fixes:
1. **The `typeInto` value check breaks the birthdate field.** `user[birthdate]` is `type: 'date'`
   (`app/views/home/_signup_form.html.erb:12`). The test types `01151990`, but the field's `value` is `1990-01-15`,
   so "value ends with the typed text" fails on every sign-up, in both the smoke and the journeys tests. Specify how
   it is handled: for example an optional `expected` value (the two birthdate calls pass `'1990-01-15'`), or for a
   date field a check that `value` is non-empty. Also say that the `customElements.whenDefined` wait only runs for
   tag names that contain a hyphen. For a plain element, `whenDefined` throws.
2. **Criterion 3's Verify command cannot pass as written.** `--repeat-each=10 -g "signs up|new angler"` also repeats
   the smoke sign-up test against the local boot. That test uses the default `page`, with no per-run
   `X-Forwarded-For`, and Rack::Attack throttles for real there: `registrations/ip` allows 5 per hour, and the test
   makes 2 `POST /users` per run, so it gets a 429 on the third repeat. `logins/ip` allows 10 per 20 minutes. Scope
   the 10x repeat to the journeys tests (the "new angler" journey and the new reproduction, both on `newVisitor`)
   and run the smoke test once. Or name a command that really passes. Do not change the throttles.
3. **Do not make the production gate wait for a third party.** `waitForLoadState('load')` in `e2e/smoke.spec.ts` also
   waits for the async Turnstile script from `challenges.cloudflare.com` (`layouts/application.html.erb:15`). That
   gives the gate a new way to fail that has nothing to do with this app. Use `'domcontentloaded'` (the deferred
   `application` bundle has run by then), or drop the wait, because the `whenDefined` wait in `typeInto` already
   covers the race. The journeys boot refuses third-party hosts, so `'load'` is harmless there; pick one and say
   which.
4. **Make the fallback cover this card's own release too.** The fallback for criterion 1 (blocked, then
   `git revert b0ac961`) is concrete. Add what happens if criterion 5 fails: this card's release fails the gate on
   the sign-up test again (release_attempt 2 is the last before Scott). The attempt-2 card is chosen from the
   new field-naming diagnostics. If they name a lost keystroke in a field, it is a test fix. If they name anything
   else, or the flash is missing with no field named, it is the revert of b0ac961 plus this card's helper changes
   kept, with criterion 5 as its only release criterion. No third round of test changes.

2026-12-13, gate 1, round 2: **approve**. Fix 1: `typeInto` takes `expected` (birthdate calls pass `'1990-01-15'`), `whenDefined` only for hyphenated tags. Fix 2: 10x repeat scoped to the two `newVisitor` journeys tests, smoke sign-up run once, throttles unchanged. Fix 3: `'domcontentloaded'` in both specs, never `'load'`. Fix 4: criterion-5 fallback picks attempt 2 from the new diagnostics (named field -> test fix; else revert b0ac961), no third round. Nothing regressed: 5 criteria, each with a Verify; guard, timeouts, retries unchanged or stricter; no app code, no `.github/` change; hard_stop [] and flag lapsed_anglers_admin stand. Judge fixed one typo: there are two birthdate calls, not four.

## Dev
2026-12-13, round 1. PR: https://github.com/scottmascio2115/spot2fish_v7/pull/271 (branch `claude/s2f-005-signup-smoke-race`, head 217792f, from main b0ac961).

**bin/verify: run by hand, stage by stage (cloud session), 2026-12-13.** These passed (exit 0):
- `bin/app-map --check`
- `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 4165 examples, 0 failures, 62 pending
- `bin/rubocop`: 688 files, no offenses
- `bin/lint`: erb_lint, ESLint, tsc over e2e, migration guard
- `bundle exec brakeman -q --no-pager`: no warnings
- `yarn test`
- `bin/test-hygiene`
- `bin/tests-accompany-code`: no behaviour change in app/ or lib/

Not run locally: system specs (ChromeDriver mismatch). `CI gate` is the proof for them and for the CI `e2e` job. `SPEC_CLOCK` does not apply: no RSpec example was added, and the e2e tests create no dated records.

**Red run on `main` (criterion 1).** I ran the new reproduction test with `main`'s `typeInto`/`expectFlash` (`bin/e2e --no-build e2e/journeys.spec.ts -g "second submission after a refused one"`). Both projects failed, the same way as the gate: `expect(locator('#flash').filter({ hasText: /confirmation link has been sent/i }).first()).toBeVisible()` returned element(s) not found, at `support/journey.ts:154`. The mobile screenshot shows the re-rendered form with "Agreed to terms must be accepted". Password and confirmation were empty with "Please fill out this field", and the terms box was unticked. All input after the refusal was lost. The hypothesis is confirmed, so the revert fallback is not needed.

**Probe of the new value check (criterion 3).** I temporarily disabled the `whenDefined` wait and ran the reproduction (desktop). It failed at the field: `typed text did not arrive in user[password]: its value does not end with the typed text (keystrokes lost?)`, with Expected true / Received false. The value is not printed. The change was reverted afterwards.

**Criterion 3 Verify output (local `bin/e2e`, E2E_JOURNEYS=1):**
- `--repeat-each=10 -g "new angler|second submission after a refused one"`: `40 passed (3.0m)`, 0 failures (both tests, both viewports, 10 times each).
- `e2e/smoke.spec.ts -g "a new angler signs up"`, run once: `✓ [chromium] › e2e/smoke.spec.ts:147:3 › signing up › a new angler signs up, confirms, signs in to the feed, and is removed again (15.4s)`, 3 passed with setup.
- Full `bin/e2e` (every spec CI runs, since every `typeInto` call now checks its value): 161 passed, 1 skipped (`gates-mobile` bundle budget, `test.skip` by design).

**Files changed:**
- `e2e/support/journey.ts`:
  - `typeInto(page, selector, text, { expected? })`: `whenDefined` for hyphenated `localName` only, plus `updateComplete` when present. After typing it polls a boolean value check whose message names the `name` attribute or the selector.
  - `expectFlash(page, text, { timeout? })` rethrows with the path, `#flash` innerText (or "none") and `#error_explanation .error-message` texts, with `cause` attached.
- `e2e/smoke.spec.ts`: birthdate gets `{ expected: '1990-01-15' }`, and `waitForLoadState('domcontentloaded')` follows the refusal. Nothing else changed: guard, timeouts, retries and assertions are untouched.
- `e2e/journeys.spec.ts`:
  - the "new angler" test gets the same two changes;
  - two new tests: the reproduction, and "expectFlash names what the page showed when the flash is missing".
- `docs/test_reliability.md`: the "new angler" row is now Fixed (with cause and probe result), and there is a new row for the v136 gate failure.

**For the reviewer:**
- The reproduction test deliberately does **not** call `waitForLoadState('domcontentloaded')` after the refusal. Since `domcontentloaded` waits for the deferred bundle, that call alone would hide the race. The test therefore proves the `typeInto` guard.
- The bundle hold is a Node `setTimeout` inside the `context.route` handler (a slow network response), not `waitForTimeout`. It arms on the `request` event of the first `POST /users`, not on its response, so that it is set before the re-rendered page asks for the bundle (no ordering race).
- The two new tests each carry the sign-up form's 4.5s bot-trap waits (`sleep-ok`). These are the same trap waits as the existing tests, not new sleeps in the helper.
- `expectFlash`'s message includes the first line of Playwright's own error. Path only, never the query string (it may hold a confirmation token).
- `overlaps: S2F-014`: this PR only inserts tests after the "new angler" test and edits that test. It does not touch the unsubscribe journey.

## Review
2026-12-13, round 1 (reviewer). Range: main b0ac961 .. head 217792f (merge-base b0ac961), PR 271. `CI gate` on 217792f: completed/success (GitHub REST check-runs; every other check on the sha also success, including `Playwright e2e` and `Post-deploy gate (healthy and broken releases)`).

Verdict: approve

Findings: none blocking.

Checked:
- AC1: reproduction journey holds `/assets/application-*.js` 2s after the first `POST /users` request and deliberately skips the `domcontentloaded` wait, so only the `typeInto` guard makes it pass; red run on main recorded in `## Dev`.
- AC2: `e2e/smoke.spec.ts` diff is only the birthdate `{ expected: '1990-01-15' }` (stricter) and `waitForLoadState('domcontentloaded')` (never `'load'`). Guard (`allowWrites`, `smokeToken`), `test.setTimeout`, expect timeout, retries and every assertion untouched. No `.github/`, `script/ci/` or `bin/ci-*` change; no `.only`/new skip.
- AC3: `typeInto` waits `customElements.whenDefined` only for hyphenated `localName` (+ `updateComplete`), then polls a value check whose message names the field's `name` and never prints the value; `expected` used for both birthdate calls. Other callers (`#prompt-input`, `#spot_name`, catch fields...) are plain or append-only, and the full local e2e run plus CI e2e are green.
- AC4: `expectFlash` rethrows with pathname only (no query string), `#flash` innerText or "none", and `#error_explanation .error-message` texts; never reads input values. The diagnostics journey asserts the path, flash, form error, and that neither password nor email appear; it fails without the change (no "the page showed" text, and the `timeout` option would not exist).
- AC5 is a release criterion (release-watcher), not reviewable here.
- Scope: four files, all named by the card; no app code; `docs/test_reliability.md` rows as the card asks; no new files, so `docs/app_map.yml` needs no update.
- Untrusted input (Source: release): no new host, HTTP call, env read, route, or logging of user data.

Optional:
- Card frontmatter `branch:` says `card/S2F-005-signup-smoke-rerendered-form-race`; the PR branch is `claude/s2f-005-signup-smoke-race`.
- The "fails naming the field" message of AC3 is shown only by the manual probe in `## Dev`, not by an automated test. The card's Verify does not ask for one, so this is fine as is.

Review-only principles: 1 ok (no coordinates; diagnostics print path only, not query) · 2 n/a · 3 ok (the new `sleep-ok` markers give true reasons: bot-trap waits and the simulated slow bundle) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (reproduction red on main, diagnostics test fails without the change, no stub of the helper under test) · 10 n/a · 11 n/a (no UI) · 12 ok (no names/emails in code comments, docs or logs; test emails are `@example.test`)

## QA
2026-12-13, round 1 (QA). Worktree /home/user/wt/S2F-005, branch `claude/s2f-005-signup-smoke-race`, head 217792f (no test commits pushed; head unchanged). Cloud session: local `bin/e2e` boot (PORT=3051).

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Reproduction red on main, green with fix | pass | `bin/e2e e2e/journeys.spec.ts -g "second submission after a refused one"`: 2/2 passed on head. With `origin/main:e2e/support/journey.ts` swapped in: 2/2 failed at `support/journey.ts:154`, `#flash` "confirmation link has been sent" element(s) not found (same as the v136 gate). Screenshot: /tmp/qa-s2f005/main-red-desktop.png |
| 2 | Smoke sign-up test passes, nothing loosened | pass | CI `Playwright e2e` and `CI gate` success on 217792f (REST check-runs). Local, run once: `smoke.spec.ts:147` passed. Diff of `smoke.spec.ts` only adds `{ expected: '1990-01-15' }` and `waitForLoadState('domcontentloaded')`. Guard (`allowWrites`, `smokeToken`), `test.setTimeout(120_000)` and retries (`playwright.config.ts` untouched) are unchanged, and no assertion was removed |
| 3 | Typed text checked per field and named; date via `expected` | pass | `--repeat-each=10 -g "new angler\|second submission after a refused one"`: 40 passed, 0 failed. Mutant (removed the `whenDefined` wait): the reproduction fails with "typed text did not arrive in user[password] ... (keystrokes lost?)", and the value is not printed. Both birthdate calls pass `expected` and stay green |
| 4 | `expectFlash` diagnostics, no secrets | pass | "expectFlash names what the page showed when the flash is missing" passed on both projects. Mutant (adding input values to the message): the test fails at `not.toContain(email)` |
| 5 | Post-deploy gate + Sentry watch on release | deferred | Release-time only: release-watcher (smoke.yml on the release sha, `bin/release-watch watch <sha>`) |

Other checks: no app code, so the `lapsed_anglers_admin` flag on/off and the unhappy paths (signed out, other user's record, blocked user) do not apply. Mobile width is covered by `journeys-mobile`. `SPEC_CLOCK`: no RSpec examples or dated records were added, so N/A. No `config/mutation.yml` subject is touched. Gate stages run by hand (exit 0): `bin/app-map --check`, `bin/lint`, `bin/test-hygiene`, `bin/tests-accompany-code --base origin/main`, `bin/rubocop`, `bundle exec brakeman -q --no-pager`, `yarn test`, `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4165 examples, 0 failures, 62 pending). System specs were not run locally: CI `RSpec (system)` succeeded on 217792f.
Minor (non-blocking): the diagnostics test's `/#flash: [^;]+;/` also matches "none", so a mutant that never reads `#flash` would survive. The card does not require more.

Verdict: pass (criterion 5 deferred to the release-watcher)

History: 2026-12-13 QA r1 pass.

## Risk
Verdict: auto_merge
Tier: low (6 structural points: size only; 4 files, 151 lines). Head 217792f.
- Changed files: e2e/journeys.spec.ts, e2e/smoke.spec.ts, e2e/support/journey.ts, docs/test_reliability.md. No app code, no migration, no flag.
- Changed-line coverage: 100% (0/0 Ruby lines changed); tier needs 80%. Only e2e/doc files changed, so there is no Ruby or Vitest-covered line. Local rspec not run (no app code). Playwright specs cannot run in the cloud session.
- CI gate for 217792f: completed / success.
- Hard stops: none. Gaps: 0.
- Sanity check: the change touches the post-deploy smoke spec. It is a reliability fix for the sign-up flow. It does not weaken any assertion that I could see, and no gate script or workflow changed.
- History: round 1, this scoring.

## Release
- 2026-12-13: PR 271 squash-merged as 093292ec8cd9b2e92c348f9f68fc716117818271 (head 217792f). Previous release: v137 (Heroku "Rollback to v135"), commit 95337723049177539dbe7dc087ec60d4f0b25847 (rollback target). Carries S2F-004 (b0ac961) too. Flag lapsed_anglers_admin unset in production. Release-watcher next.

- 2026-12-13 release-watcher: Status: released. Heroku v138 (093292ec, created 08:40:52Z), previous v137. Carries S2F-004 (b0ac961), flag lapsed_anglers_admin off. Post-deploy gate run 49088416208 (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49088416208): success, bin/post-deploy-check 26 checks passed, Playwright 58 passed including e2e/smoke.spec.ts:147 (14.5s, first try). Sentry watch 30 min: healthy, 16 checks. monitor.yml: no run after release time red. No rollback. Release freeze lifts.
