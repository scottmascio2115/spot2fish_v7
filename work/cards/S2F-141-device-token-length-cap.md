---
id: S2F-141
title: The push-token endpoint refuses a token longer than 200 characters instead of storing it
status: ready_to_release
idea: I-098
branch: card/S2F-141-device-token-length-cap
depends_on: [S2F-133]   # PR 375: flips its "stores an overlong token as given (no length limit today)" example
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-133]   # same two spec files
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, ios]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 395
---

## Why
`POST /api/v1/device_tokens` stores whatever `token` it is given. `device_tokens.token` is an
unbounded string with a unique index and `DeviceToken` validates only presence and
uniqueness, so a signed-in client can store arbitrarily long strings (S2F-133, PR 375,
pinned a 1,000-character token as stored with 204). The iOS shell sends the APNs token as
hex (`PushTokenManager.swift`): 64 characters today, and Apple says tokens may grow, up to
100 bytes (200 hex characters). Idea I-098, part 2.

## Acceptance criteria
No e2e level: the endpoint is called by the iOS shell's bridge, not by a page.

1. The model refuses a token longer than 200 characters (`'a' * 201`) with a `:too_long`
   error on `token`, and accepts one of exactly 200 characters and a 64-character hex token.
   Verify: unit: `spec/models/device_token_spec.rb` "refuses a token longer than 200 characters" · "accepts a token of up to 200 characters"
2. A signed-in member who posts a 1,000-character token (form params and JSON body) gets
   422 Unprocessable Content, no `DeviceToken` row is created, and
   `session[:push_device_token_id]` is not set (nor changed, if it held an earlier token's id).
   Verify: integration: `spec/requests/api/v1/device_tokens_spec.rb` "refuses an overlong token without saving or remembering it" (replaces S2F-133's "stores an overlong token as given (no length limit today)")
3. A signed-in member who posts a 200-character token gets 204, the row is stored for them
   and the session remembers its id; the existing 64-character registration examples still
   pass unchanged.
   Verify: integration: `spec/requests/api/v1/device_tokens_spec.rb` "stores a token of exactly 200 characters"
4. The refusal is a handled response, not an error: posting an overlong token raises no
   exception and reports nothing to Sentry.
   Verify: integration: `spec/requests/api/v1/device_tokens_spec.rb` "refuses an overlong token without saving or remembering it" (asserts `Sentry` received no `capture_exception`)

## Design decisions
- Limit: 200 characters (`DeviceToken::MAX_TOKEN_LENGTH = 200`), via
  `validates :token, presence: true, uniqueness: true, length: { maximum: MAX_TOKEN_LENGTH }`.
- Controller: `create` keeps `params.require(:token)` and `find_or_initialize_by`, but uses
  `update` instead of `update!`; on false it answers `head :unprocessable_content` and does
  not touch the session. No `rescue_from`, no JSON error body (the bridge ignores the
  response body).
- No migration. The model validation is the cap; a column limit or check constraint would be
  a separate expand/contract card if ever wanted, after checking existing rows.
- Existing rows longer than 200 characters (if any) are left alone: `destroy` (sign-out,
  APNs prune, `DELETE`) does not validate, and `SendPushNotificationJob` only reads them. No
  backfill and no data deletion.
- Examples go in the existing `spec/models/device_token_spec.rb` and
  `spec/requests/api/v1/device_tokens_spec.rb`; do not create new files. S2F-133's other
  examples stay unchanged.

## Out of scope
- Hex-format validation of tokens, a DB column limit or check constraint, cleaning up stored
  overlong rows (that would be `user_data_deletion`).
- The 406 for `DELETE` with `Accept: application/json` on an unknown token (S2F-133 QA
  observation): its own idea.
- `ios/` (no Swift change; the shell already sends 64 hex characters), Turnstile/Maps keys
  (S2F-139), numeric boot env vars (S2F-140).

## Notes for the developer
- Files: `app/models/device_token.rb`, `app/controllers/api/v1/device_tokens_controller.rb`,
  `spec/models/device_token_spec.rb`, `spec/requests/api/v1/device_tokens_spec.rb` (all
  mapped under the `ios` feature in `docs/app_map.yml`; no map change).
- Red first: flip the S2F-133 overlong example and add the model examples, see them fail on
  `main`, then add the validation and the `update` branch.
- The controller gains a branch, so changed-line coverage needs both the 204 and the 422
  path; `spec/coverage/floor.rb` keeps its line floor of 100 for the controller.
- Invariants: `ensure_eula!` applies (factory users have agreed); the session key
  `push_device_token_id` is read by `Users::SessionsController#forget_push_device`
  (`spec/requests/push_token_sign_out_spec.rb` must stay green). Not iOS work: `ios: false`,
  no `bin/ios-test` needed.

## Log
- 2026-12-21 refiner: created from I-098 part 2 (picked by the orchestrator over the judge's skip; work/decisions.md 2026-12-21).

- 2026-12-21 judge: approve (gate 1): 4 observable criteria in the two existing spec files, model validation plus a handled 422, no migration, no backfill or deletion of overlong rows (else user_data_deletion), 200 chars covers Apple's 100-byte maximum in hex so real iOS tokens (64) are unaffected; ensure_eula! and the sign-out session key (push_token_sign_out_spec) named; flag none (API input refusal, no page change), hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/395 (base `main`; **stacked on PR 375 / S2F-133**: branch cut from `origin/card/S2F-133-device-token-edge-input-specs` at `73f52baf`, then `origin/main` merged in; the PR shows 375's two commits until 375 merges). Head `69237d8f`.
- Quick checks passed 2026-12-21 in `/home/user/wt/S2F-141`: `bin/verify --fast` (276 examples, 0 failures; vitest 43 passed), `bin/lint`, `bin/tests-accompany-code --base origin/main` (ok), `bin/changed-lines-coverage --only ruby` (4/4 lines, 2/2 branch arms). Not in `config/mutation.yml`, so no mutation run. New specs green under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- CI gate on `69237d8f`: **red, infrastructure only** (CI run 50872590120). Every job passed (RSpec non-system and system, Vitest, RuboCop, Brakeman, Production boot, Lint, PR gates, Secret scan, Storage, Runtime smoke, Queue in Puma, Heroku build) except `Playwright e2e` (job 157023082141), cancelled by its 15-minute job timeout: `bin/ci-retry npx playwright install-deps chromium` took 8 min (18:49:38 to 18:57:46, apt log "Fetched 22.7 MB in 8min 0s (47.2 kB/s)" from azure.archive.ubuntu.com), leaving ~2 min for 209 tests; every test that ran passed (all journeys-desktop, first journeys-mobile) and none failed. This change touches no page. No open health idea names a slow apt mirror / install-deps timeout, so I did not re-run and did not push an empty commit; suggest a health idea (e.g. cache the apt packages or the Playwright deps image, or move install-deps out of the 15-minute budget). The orchestrator decides on a fresh run.
- Red first (commit `41cecf13`, run on the S2F-133 branch + main, before any app code):
  - `bin/rspec spec/models/device_token_spec.rb:24` "refuses a token longer than 200 characters": `expected #<DeviceToken ... token: [FILTERED] ...> not to be valid`
  - `bin/rspec spec/requests/api/v1/device_tokens_spec.rb` "refuses an overlong token without saving or remembering it (form params)": `expected DeviceToken.count not to have changed, but did change from 0 to 1`
  - same, "(a JSON body)": `did change from 0 to 1`
  - same, "..., keeping an earlier token (form params)" and "(a JSON body)": `did change from 1 to 2`
  - Criterion 4 (handled, not an error): with only the model validation added (controller still `update!`), the four refusal examples failed on `expect(Sentry).not_to have_received(:capture_exception)` ("expected: 0 times with any arguments"), i.e. the 422 came from the raised `RecordInvalid`; green only after the `update` branch.
  - "accepts a token of up to 200 characters" and "stores a token of exactly 200 characters" passed before the code (nothing refused anything then); they are the boundary guards against an off-by-one cap, not red-first tests.
- e2e: none, per the card (bridge endpoint, no page).
- Files: `app/models/device_token.rb` (`MAX_TOKEN_LENGTH = 200`, length validation), `app/controllers/api/v1/device_tokens_controller.rb` (`update` + `head :unprocessable_content`, session untouched on refusal), `spec/models/device_token_spec.rb`, `spec/requests/api/v1/device_tokens_spec.rb` (S2F-133's "stores an overlong token as given (no length limit today)" replaced). No app map change (files already under `ios`), no migration, no row cleanup.
- For the reviewer: the green commit also removes one assertion I had added in the red commit, `expect(request.env['action_dispatch.exception']).to be_nil`; it passed even while `update!` raised, so it proved nothing. The Sentry stub assertion is the one that catches a raise (sentry-rails reports the exception rescued by ShowExceptions). Other S2F-133 examples (missing/blank/whitespace 400s, JSON path, kept session id) unchanged and green; `spec/requests/push_token_sign_out_spec.rb` green.

## Review
History: round 1 (2026-12-21): approve, head 69237d8f (range 76509d72..69237d8f, S2F-133 excluded), no findings.

Round 2 (2026-12-22, code-reviewer): full re-review after the catch-up merge with main 7d1dca60. The catch-up was not clean because PR 375 (S2F-133, the stack base) landed on main. Old range 88bf2926..a297957f, new range 7d1dca60..9d5b9a2f. The merge base of 9d5b9a2f with main is 7d1dca60, and PR 395's head is 9d5b9a2f.

The card's own change is intact. The card-only range `76509d72..a297957f` (S2F-133 merged with main, then the card's and QA's commits) and `git diff 7d1dca60 9d5b9a2f` are byte-identical, ignoring `index` lines. `diff` printed nothing for the four files: `app/models/device_token.rb`, `app/controllers/api/v1/device_tokens_controller.rb`, `spec/models/device_token_spec.rb` and `spec/requests/api/v1/device_tokens_spec.rb`. None of PR 375's lines are left in the diff.

Whole diff against main, re-read in full:
- Criteria 1-4: each is implemented, with its named example. S2F-133's "stores an overlong token as given" (now on main) is replaced by the refusal examples as the card requires, not loosened. The Sentry `not_to have_received(:capture_exception)` assertion still guards criterion 4. Round 1 showed it goes red with `update!`.
- Correctness and authorization: `authenticate_user!`/`ensure_eula!` are inherited and unchanged. `params.require(:token)` is kept. On refusal the answer is `head :unprocessable_content` before the session is written. `destroy` does not validate, so a legacy overlong row is still removable (QA example). No migration, no row deletion.
- At 9d5b9a2f, `spec/models/device_token_spec.rb`, `spec/requests/api/v1/device_tokens_spec.rb` and `spec/requests/push_token_sign_out_spec.rb` gave 40 examples, 0 failures.
- Scope: the four files only. No app map change is needed (all files are already under `ios`), and no `.github/`, `script/ci/` or `bin/ci-*` change.
- Gates: no coverage skip, no `config/mutation.yml` change, no disabled check.
- Test-driven: the history keeps `41cecf13` (failing specs) before `69237d8f` (code), then QA's `a297957f`, then the merge `9d5b9a2f`. `## Dev` has `Red first:` lines. No e2e: this is a bridge endpoint with no page, as the card says. No new route.
- CI gate on 9d5b9a2f: completed, success.

Verdict: approve

Findings: none.

Optional (carried from round 1):
- One `ios` notes line in `docs/app_map.yml` recording the cap (`DeviceToken::MAX_TOKEN_LENGTH`, 422 not a raise) would help the next card.
- Main has since moved to 5fca45fa (PR 416). A trial merge of 9d5b9a2f with it is clean.

Review-only principles: 1 ok (no coordinates involved) · 2 n/a · 3 ok (no disabled checks) · 4 n/a · 5 n/a (JSON/bridge endpoint, no turbo-frame form) · 6 n/a · 7 n/a · 8 n/a · 9 ok (the Sentry stub observes, it does not replace the thing under test) · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1 2026-12-21 (qa): pass, head `a297957f` (test-only commit on top of `69237d8f`).

Worked in `/home/user/wt/S2F-141`. I wrote the proof plan before reading the code. I ran the live app (`bin/rails server -p 3041`, scratch dev DB `spot2fish_qa_s2f141_dev`, seeded), signed in as qa-angler with the sign-in form, and posted JSON with the page's CSRF token, the way `bridge/push_token_controller.js` sends it.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Model: 201 characters refused (`:too_long`); 200 characters and 64 hex accepted | pass | `spec/models/device_token_spec.rb` "refuses a token longer than 200 characters" and "accepts a token of up to 200 characters"; QA added "counts the 200-character cap in characters, not bytes" (`'é'*200` valid, `'é'*201` `:too_long`) |
| 2 | 1,000 characters (form and JSON): 422, no row, session not set or changed | pass | Request spec "refuses an overlong token without saving or remembering it" (4 variants). Live: JSON and form 1,000 characters gave 422, and only the 64- and 200-character rows existed afterwards. Sign-out then removed the 200-character row, which was the last one remembered, so the refused posts had not touched `session[:push_device_token_id]` |
| 3 | 200 characters: 204, row stored, session remembers it; 64-character examples unchanged | pass | Request spec "stores a token of exactly 200 characters". S2F-133 examples unchanged and green. Live: 64 hex gave 204, 200 characters gave 204, 201 characters gave 422 |
| 4 | Handled 422, no exception, no Sentry | pass | Request examples assert that `Sentry` received no `capture_exception`. The reviewer saw them go red with `update!`. Live log: `ROLLBACK` then `Completed 422`, with no `RecordInvalid` or Sentry line |

QA-added examples, pushed in `a297957f` (tests only):
- `spec/requests/api/v1/device_tokens_spec.rb` "refuses a token of 201 characters with a 422" checks the boundary at the endpoint.
- "with an overlong token stored before the cap" has two examples. "refuses to re-register it to someone else and leaves the row as it was" covers a legacy 300-character row owned by another user: the response is 422, the owner and `last_seen_at` are unchanged, and the session is unset. "can still be removed by its owner" checks that DELETE still works.
- Proven against the pre-change app (`git checkout 76509d72 -- app/models/device_token.rb app/controllers/api/v1/device_tokens_controller.rb`): the 201-character, legacy re-register and multibyte examples failed, then I restored the files. "Can still be removed" is a regression guard and passed before as well. The live app showed the same legacy-row behaviour: 422, row still owned by qa-friend.

Unhappy paths: signed out gets 422 from the existing CSRF check (handled `InvalidAuthenticityToken`), and the request spec "requires authentication" covers the redirect. No mobile or UI surface, `flag: none`, `ios: false`.

Clock: all 40 examples in the two spec files plus `spec/requests/push_token_sign_out_spec.rb` pass with the default clock and with SPEC_CLOCK set to utc-midnight, month-end, year-end and leap-day. I reasoned through mutations: a cap of 199 or 201, setting the session before the save, or answering 204 on failure each makes a named example fail. Not in `config/mutation.yml`.

Ran: `bin/verify --fast` (green, vitest 43 passed) and `bin/spec-for --no-system` over the card's files (280 examples, 0 failures). I did not run `spec/system/native_app_variant_spec.rb` here because Chrome can't be downloaded in this sandbox (proxy 403); CI runs it. CI gate on `a297957f`: green (completed success, 2026-12-21 19:22 UTC; Playwright e2e passed this time).

Verdict: pass

## Risk
History: round 1 2026-12-21 (risk-scorer): auto_merge/medium, head `a297957f`.

Verdict: auto_merge
Tier: medium, 26 structural points (+20 spot_privacy for `app/controllers/api/v1/device_tokens_controller.rb`, +6 size), 4 files, 121 lines against base `76509d72` (S2F-133 head merged with main). Against `origin/main` for reference (includes PR 375's commits): same verdict and tier, 241 lines.
Changed-line coverage: 100.0% (4/4); the medium tier needs 90%.
Checks: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` ran in a sandbox without Chrome, so system specs were not run here and CI is relied on for them: 5643 examples, 0 failures, 63 pending. `CI gate` on `a297957f`: green (reported by the orchestrator; Playwright e2e passed on this head).
Gaps: none. Sanity check: no new page, route or coordinate rendering; the `spot_privacy` points come from the path heuristic on a push-token controller, with no spot data involved. The 422 and 204 paths are both covered by request specs.
Hard stops: none.
Note: the PR is stacked on PR 375 (S2F-133, unmerged). Merging 395 before 375 would bring 375's commits in, so the order is a call for the orchestrator.

## Conflicts

- 2026-12-22: merged origin/main (7d1dca60, includes batch PR 411) into card/S2F-141-device-token-length-cap with a normal merge commit. Conflicted files: none (git merged cleanly; 0 hunks resolved by hand). Main side: PR 375 (this branch's stack base) and PR 411 merged; this side: 200-character device-token cap. Card specs: device_token model + api/v1/device_tokens request specs 34 examples, 0 failures. `bin/verify --fast`: pass. Pushed.
- Catch-up: not clean (old base 88bf2926, old head a297957f, new main 7d1dca60, new head 9d5b9a2f). Reasons from bin/catch-up-check: main changed spec/models/device_token_spec.rb and spec/requests/api/v1/device_tokens_spec.rb, which the card's diff touches, and the card's diff of both differs after the catch-up (expected: the stacked PR 375 landed on main).
- Verdict: resolved
