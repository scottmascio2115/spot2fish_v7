---
id: S2F-133
title: The push-token endpoint is proven to refuse missing or blank tokens without saving anything
status: released 
idea: I-093
branch: card/S2F-133-device-token-edge-input-specs
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, ios]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low
pr: 375
---

## Why
`POST /api/v1/device_tokens` is called by the iOS shell's `bridge--push-token` controller to
register an APNs token. `spec/requests/api/v1/device_tokens_spec.rb` has 6 examples and none
sends a missing, blank or unusual `token`. The controller does
`DeviceToken.find_or_initialize_by(token: params.require(:token))` then `update!`, so whether a
bad token gives a 400, a 422/500 from `update!`, or an empty row depends on behaviour nobody
tests. Idea I-093, Scott's request for a complete test suite.

This card adds tests only. It pins current behaviour; anything surprising is recorded, not fixed.

## Acceptance criteria
1. A signed-in member who posts with no `token` param, with `token: ''`, or with a whitespace-only token
   (`token: '   '`) gets 400 Bad Request each time, no `DeviceToken` row is created, and
   `session[:push_device_token_id]` is not set.
   Verify: integration: `spec/requests/api/v1/device_tokens_spec.rb` "refuses a request with no token" · "refuses a blank token" · "refuses a whitespace-only token"
2. A signed-in member who posts an overlong token (1,000 characters) gets the answer the app
   gives today, pinned exactly: expected 204 with the full token stored for that user (no
   length limit on the column or the model). The example asserts the actual status and row.
   Verify: integration: `spec/requests/api/v1/device_tokens_spec.rb` "stores an overlong token as given (no length limit today)"
3. A refused blank token does not disturb a token the member already registered: their
   existing row keeps its user and `last_seen_at`.
   Verify: integration: `spec/requests/api/v1/device_tokens_spec.rb` "leaves existing tokens alone when a blank token is refused"
4. Deleting a token that does not exist for the member (unknown token) answers the
   `RecordNotFound` redirect (302) and deletes nothing.
   Verify: integration: `spec/requests/api/v1/device_tokens_spec.rb` "answers an unknown token on delete with the not-found redirect"
5. The model refuses a blank (`''`) and a whitespace-only token, and a token with no
   platform.
   Verify: unit: `spec/models/device_token_spec.rb` "requires a non-blank token" · "requires a platform"

## Design decisions
- Add examples to the existing `spec/requests/api/v1/device_tokens_spec.rb` and
  `spec/models/device_token_spec.rb`; do not create new files, do not change or remove the
  existing examples.
- 400 comes from `ActionController::ParameterMissing` (`params.require` treats `''` and
  whitespace as missing) rendered by `config.action_dispatch.show_exceptions = :rescuable` in
  the test environment. Assert `have_http_status(:bad_request)`; do not add a `rescue_from`.
- Overlong token length: 1,000 characters (`'a' * 1000`). Criterion 2 pins today's answer.
  If the run shows something other than 204 + stored row, assert what actually happens and
  write the observed behaviour under `## Dev`; do not change app code to make it 204.
- "No row created" is asserted with `change(DeviceToken, :count)` being 0, as the existing
  examples do.
- No coverage-floor change. `app/controllers/api/v1/device_tokens_controller.rb` has no
  branches (no conditionals, no safe-navigation), so there is nothing for a branch floor to
  measure; per `spec/coverage/floor.rb` a file with no branches has no branch minimum. The
  existing line floor (100) stays. (The idea proposed a branch floor; this is why the card
  drops it.)
- No e2e test: no page changes, and the endpoint is called by the iOS shell, not a browser.

## Out of scope
- Adding a length or format validation for APNs tokens, or a `rescue_from` for
  `ParameterMissing` (any such change is an app-code card of its own).
- Array or hash `token` params (`token[]=...`): behaviour is unmeasured; if worth pinning,
  a later card.
- `spec/coverage/floor.rb`, `ios/`, `.github/`, `bin/`, `.claude/`.

## Notes for the developer
- Files: `spec/requests/api/v1/device_tokens_spec.rb`, `spec/models/device_token_spec.rb`.
  Code under test: `app/controllers/api/v1/device_tokens_controller.rb`,
  `app/models/device_token.rb` (`validates :token, presence: true, uniqueness: true`;
  `validates :platform, presence: true`). Schema: `device_tokens.token` is `string, null: false`
  with a unique index and no limit; `platform` defaults to `'ios'`.
- Invariants: `ensure_eula!` applies (factory users have `agreed_to_terms`); the session key
  `push_device_token_id` is read by `Users::SessionsController#forget_push_device`
  (`spec/requests/push_token_sign_out_spec.rb`), so criterion 1 checks it stays unset for all three refused requests.
- Finding to record (not fix): there is no upper bound on token length, so a client can
  store arbitrarily long strings in `device_tokens.token`. Real APNs tokens are 64 hex
  characters.
- Run with `bin/rspec spec/requests/api/v1/device_tokens_spec.rb spec/models/device_token_spec.rb`.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: revise (gate 1 round 1): (1) 7 criteria, cap is 6: merge 1+2+3 (missing, blank and whitespace-only token each get 400, no row, no session key), keeping all three example names as Verifies. Everything else stands: existing files only, overlong token pinned as observed, no rescue_from or validation added, no floor change (controller has no branches); flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): merged 1+2+3 (missing, blank and whitespace-only token each get 400, no row, no session key), all three example names kept as Verifies. Now 5 criteria.
- 2026-12-21 judge: approve (gate 1 round 2): 5 observable criteria in the two existing spec files; 400 via ParameterMissing, overlong token pinned as observed, unknown-token delete pinned at today's HTML not-found redirect (ApplicationController#record_not_found -> spots_path), no rescue_from or validation added. Device-token length limit stays a finding for the orchestrator. flag none, hard_stop [].

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/375 (head 81751b4c), branch `card/S2F-133-device-token-edge-input-specs`, worktree `/home/user/wt/S2F-133`.
- Quick checks passed 2026-12-21: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` (no behaviour change in app/lib), `bin/test-hygiene`, `bin/rubocop` on both spec files. Not run locally: `bin/secret-scan`, because gitleaks is not installed here. The new specs contain no hostnames or secrets.
- Clock: the 18 examples in both files pass with SPEC_CLOCK unset and with `utc-midnight`, `month-end`, `year-end` and `leap-day`. The only example that creates a dated record (criterion 3) runs inside `freeze_time do ... end`.
- CI gate on head 81751b4c: green (success, 2026-12-21).
- Red first: this card adds tests only and pins current behaviour, so the new examples passed as soon as they were written (18 examples, 0 failures). To prove they can fail, I ran them once against deliberately broken code: `params[:token].to_s` instead of `params.require`, the token presence and platform validations removed, and `find_by(...)&.destroy` instead of `find_by!`. Then I reverted it (`git checkout app/`). Run: `bin/rspec spec/requests/api/v1/device_tokens_spec.rb spec/models/device_token_spec.rb` gave 18 examples, 9 failures. Failure lines:
  - "refuses a request with no token" / "refuses a blank token" / "refuses a whitespace-only token": expected `DeviceToken.count` not to have changed, but did change from 0 to 1
  - "leaves existing tokens alone when a blank token is refused": expected `DeviceToken.count` not to have changed, but did change from 1 to 2
  - "answers an unknown token on delete with the not-found redirect": expected the response to have status code :found (302) but it was :no_content (204)
  - "requires a non-blank token" / "requires a platform": expected #<DeviceToken ...> not to be valid
  - Also failed: the existing examples "requires a token" and "cannot remove another user's token".
  - The overlong example is the only one still green, because no mutant added a length limit. It would fail if someone added one.
- Observed behaviour, criterion 2: matches the card's expectation. A 1,000-character token answers 204, the full token is stored for the user, and `session[:push_device_token_id]` points at the new row.
- Finding (recorded, not fixed): nothing bounds token length, in the column or the model. Real APNs tokens are 64 hex characters. A fix needs its own app-code card.
- bin/e2e: not applicable. This card has no e2e criterion and changes no pages.
- Files changed: `spec/requests/api/v1/device_tokens_spec.rb` (+6 examples; `include ActiveSupport::Testing::TimeHelpers`, because `freeze_time` is not available in request specs by default) and `spec/models/device_token_spec.rb` (+2 examples). Existing examples are unchanged.
- For the reviewer: whitespace-only tokens are refused with 400 because `params.require` treats them as blank (`'   '.blank?`), before the model is reached. The model's presence validation refuses the same input independently (criterion 5).

## Review
Verdict: approve

Reviewed `git diff 0bb0e761 81751b4c` (merge-base = origin/main 0bb0e761, head 81751b4c), 2 spec files, +92 lines, no app code. CI gate on 81751b4c: completed/success.

Checked:
- Criteria 1-5: each one has the named example. Criterion 1 asserts 400, no count change and that the session key is unset, for all three inputs. Criterion 2 asserts 204, the stored 1,000-character token and the session id. Criterion 3 asserts `user` and `last_seen_at` under `freeze_time`, so microseconds are truncated and the equality is stable. Criterion 4 asserts 302 to `spots_path` and that nothing is deleted. Criterion 5 asserts `''`/`'   '` give `:blank` on token, and `nil`/`''` give `:blank` on platform.
- Existing examples are unchanged. No new files. `include ActiveSupport::Testing::TimeHelpers` matches other request specs (readiness_spec, trip_forecast_spec).
- I ran it locally in my own worktree: 18 examples, 0 failures. Mutation check: I swapped `params.require(:token)` for `params[:token].to_s` and dropped the token presence validation. That gave 6 failures (all 4 new POST refusal examples plus the model examples). I then reverted.
- Scope: only the two files the card names. No coverage skips, no change to `mutation.yml`, `app_map` or the floor. Both spec files are already mapped under the iOS feature.
- Test-first: a tests-only card that pins current behaviour, so it has one commit. `## Dev` has a `Red first:` record of a deliberate-break run with its failure lines. No e2e is needed: the card has no user-visible page change.

Findings: none.

Optional:
- In "answers an unknown token on delete…", `have_http_status(:found)` is redundant next to `redirect_to(spots_path)`. It is harmless.
- "leaves existing tokens alone…" could also assert that `session[:push_device_token_id]` is nil. Criterion 1 already covers that.

Review-only principles: 1 ok (no coordinates involved) · 2 n/a · 3 n/a (no disabled checks) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (my own mutation run confirms new examples fail without the behaviour; no stubs) · 10 n/a (no new surface) · 11 n/a (no UI) · 12 ok (commit message and comments carry no personal details)

## QA
History: 2026-12-21 QA round 1: pass (this section).

Worktree `/home/user/wt/qa-S2F-133`, test DB `spot2fish_test_qa133`. I tested on head 81751b4c and then pushed test-only commit **73f52baf**, so the orchestrator should re-score risk on the new head. On 81751b4c, CI gate, RSpec, Tests accompany code and Changed JS lines are all green. On 73f52baf, CI gate was in progress at hand-off. The mutation check does not apply: no file in `config/mutation.yml` is touched.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Missing, empty or whitespace-only token: 400, no row, no session key | pass | "refuses a request with no token" / "refuses a blank token" / "refuses a whitespace-only token" all assert 400, no count change and a nil session key. QA added the same checks on the JSON body the iOS bridge actually sends (`bridge/push_token_controller.js`), for a missing, null, empty and `" \t\n "` token: "refuses a … token in a JSON body without saving or remembering anything" (4 examples). |
| 2 | 1,000-character token: 204, stored in full | pass | "stores an overlong token as given (no length limit today)" asserts 204, the stored token, a length of 1000 and the session id. |
| 3 | A refused blank token leaves the existing row alone | pass | "leaves existing tokens alone when a blank token is refused" checks user and last_seen_at under `freeze_time`. QA added "keeps the remembered token id in the session so sign-out still stops its pushes": a refused token must not clear or overwrite `session[:push_device_token_id]` from an earlier registration. |
| 4 | Unknown token on delete: 302, nothing deleted | pass | "answers an unknown token on delete with the not-found redirect" asserts 302 to `spots_path`, no count change and the member's own token still present. |
| 5 | Model refuses `''`, `'   '` and a missing platform | pass | "requires a non-blank token" and "requires a platform" both assert the `:blank` error kind. |

Unhappy paths: signed out is covered by "requires authentication", and another user's token by "cannot remove another user's token". Mobile width, the `:app` variant and the UI do not apply: this is an API endpoint with no page. A flag does not apply (`flag: none`), and iOS does not apply (`ios: false`).

Clock: the request and model spec files (24 examples) pass with SPEC_CLOCK unset and with `utc-midnight`, `month-end`, `year-end` and `leap-day`. The only dated record is inside `freeze_time`.

Do the tests bite? I broke the code twice and reverted both times with `git checkout -- app/`:
- I swapped `params.require` for `params[:token].to_s` and dropped the token presence validation. 9 of the 18 request examples failed, including every new QA example.
- I added `session.delete(:push_device_token_id)` at the top of `create`. Only the QA session example failed. The developer's examples did not catch this break; the QA example now does.

Observation, not a finding against this card: a DELETE for an unknown token sent with `Accept: application/json` answers **406**, not 302, because `record_not_found` has no JSON format. No client calls DELETE today (the bridge only POSTs), so I recorded this and did not pin it. A later card can pin or change it. The developer's finding stands: token length has no upper bound.

Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` over both spec files (199 examples, 0 failures), `bin/rubocop` on the request spec, `bin/test-hygiene`, `bin/tests-accompany-code --base origin/main`. Not run: full `bin/verify` (CI gate covers it).

Verdict: pass

## Risk
History: none earlier.

Verdict: auto_merge
Tier: low. Structural points: 6 (size, 2 files, 134 lines, specs only). Changed-line coverage: 100.0% (0/0 executable app lines; no app code changed), tier needs 80%.
Head 73f52baf. Ran the mapped specs only (device_tokens request spec, device_token model spec, push_token_sign_out spec): 30 examples, 0 failures. Full suite not run locally, by instruction; `CI gate` on 73f52baf: completed/success (no failed workflow).
Gaps: none. Hard stops: none. Sanity check: no app, schema, flag or privacy surface touched; no raise.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 375), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
