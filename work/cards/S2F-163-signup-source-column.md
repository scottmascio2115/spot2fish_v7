---
id: S2F-163
title: Remember that a new angler came from a shared catch link
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-163-signup-source-column
depends_on: []
touches_schema: true    # one nullable column on users
ios: false
flag: none
hard_stop: []
overlaps: [S2F-074]   # both change db/schema.rb; one schema card in flight at a time
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: null
---

## Why
Nothing records how a new angler found Spot2Fish, so I-021 could not be judged. This is the
smallest shared piece: one column and one way to set it. I-075 (signup sources on /admin, also
picked by Scott) builds on the same column and helper.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A visitor who opens `/?ref=catch_share` or `/users/sign_up?ref=catch_share` and signs up in the same browser session gets an account with `signup_source` = `catch_share`, including after browsing other pages first or after a first attempt that was refused with errors.
   Verify: e2e: `e2e/journeys.spec.ts` "new angler: ..." (existing sign-up journey stays green) · integration: `spec/requests/signup_source_spec.rb` "records catch_share from the landing page", "from the sign-up page", "survives a refused first attempt and other pages"
2. Every other sign-up stores nothing (`NULL`): no ref, an unknown ref, or an array, hash or overlong ref. None of them causes an error, and the unknown text is not kept in the session, the database or a log line. A known ref also stores nothing, in the session or on the account, when the request that carries it has `DNT: 1` or `Sec-GPC: 1`.
   Verify: integration: `spec/requests/signup_source_spec.rb` "stores nothing for a missing, unknown or malformed ref", "stores nothing when the browser sends Do Not Track or Global Privacy Control" (one request per header)
3. The source cannot be set or changed by a form: `user[signup_source]` is ignored on sign-up, account edit and profile edit. It is used once, so a second sign-up in the same session without a new ref stores nothing.
   Verify: integration: `spec/requests/signup_source_spec.rb` "ignores signup_source in params", "is used once"
4. Only a known source word is valid on `User`; `nil` is valid, so existing accounts still save.
   Verify: unit: `spec/models/user_spec.rb` "accepts nil or a known signup source and refuses others"
5. The migration adds one nullable `users.signup_source` with no default or backfill, rolls back cleanly, and the release production runs still works against the new schema.
   Verify: unit: `spec/migrations/add_signup_source_to_users_spec.rb` "adds a nullable column and rolls back", `spec/migrations/rollback_roundtrip_spec.rb` (existing) · CI: `Rollback safety` and `Upgrade path` under `CI gate`

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- `users.signup_source`: string, `limit: 30`, null allowed, no index. Use `with_lock_retries`, `disable_ddl_transaction!` and `if_not_exists`, as in `AddWantToTryToSpots`. `NULL` means "not recorded"; never write "unknown" or "direct" (I-075 decides those).
- `User::SIGNUP_SOURCES = %w[catch_share].freeze` with an inclusion validation, `allow_nil: true`. I-075 adds its words here.
- Concern `app/controllers/concerns/signup_ref.rb`: `remember_signup_ref(value)` puts an allowed String in `session[:signup_ref]` (last one wins) and ignores the rest; `take_signup_ref` reads and deletes it. Used by `HomeController#index` and `Users::RegistrationsController#new` with `params[:ref]`, and by S2F-160's page directly.
- Do Not Track and Global Privacy Control: `remember_signup_ref` returns without storing when `request.headers['DNT'] == '1'` or `request.headers['Sec-GPC'] == '1'`, the same test as `BlogController#countable_view?`. The check lives in the helper, so S2F-160's page and I-075 get it too. The privacy policy promises this.
- `RegistrationsController#create` assigns the source on the built resource and clears the session key only once the account is saved. Never through strong parameters.
- Judge: so read the session word without deleting it when building the resource, and call `take_signup_ref` only after the save; otherwise a refused first attempt loses the source (criterion 1).
- Store the word only: no referrer, path, UTM value, address, or link to the catch or angler that brought the visitor.
- Not flagged: invisible, and nothing sends `ref` until S2F-160.

## Out of scope
- Landing path, UTM, SEO, iOS-app and direct sources, and signups by source (all I-075). The admin count is S2F-164.
- Backfilling existing accounts.

## Notes for the developer
- Files: the migration, `db/schema.rb`, `app/models/user.rb`, `app/controllers/concerns/signup_ref.rb`, `app/controllers/home_controller.rb`, `app/controllers/users/registrations_controller.rb`, `docs/app_map.yml` (`accounts`).
- The refused attempt re-renders `home/index` from `RegistrationsController`; the session carries the ref, so the form needs no hidden field.
- Leave the age gate, honeypot, Turnstile, smoke sign-up path and CSRF carve-out as they are.
- S2F-074 (drops `trip_emails`, approved) also changes `db/schema.rb`: regenerate the file after a rebase, never hand-merge it.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: revise (gate 1 round 1). Fixes:
  1. Honour Do Not Track and Global Privacy Control: `remember_signup_ref` stores nothing when the request has `DNT: 1` or `Sec-GPC: 1`. The privacy policy says we honour DNT and do not track, and `BlogController#countable_view?` already does this. Add it to criterion 2 with a request example and to Design decisions.
- 2026-12-21 refiner: gate 1 fix 1 applied (criterion 2 and Design decisions)
- 2026-12-21 judge: approve (gate 1 round 2): fix 1 applied in criterion 2 (one request per header) and in the shared helper; 5 criteria with Verify paths, one nullable column, nothing for Scott. Judge added one design line on when to clear the session word

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
