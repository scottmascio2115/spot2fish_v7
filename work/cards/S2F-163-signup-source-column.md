---
id: S2F-163
title: Remember that a new angler came from a shared catch link
status: released                # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 1, conflicts: 0, refine: 1 }
risk: auto_merge/high
pr: 397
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

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/397, head `b23aa166bc4eb44cfae607dd8c9ba2cd729dc2a1`
- `CI gate`: green on that head (2026-12-21). It was red on the first head 83f43995: `Upgrade path` wants every new column declared in `script/upgrade_path/verify_data.rb` (`users: unexpected new column(s) signup_source`). Declared, as earlier column cards did; green since.
- Quick checks, 2026-12-21. On 83f43995: `bin/verify --fast` (2659 examples, 0 failures, 63 pending; the ones seen in the output need Azurite), `bin/lint`, `bin/tests-accompany-code`, `bin/migration-guard`, `bin/changed-lines-coverage --only ruby` (25 of 25 lines, 12 of 12 arms). On the second commit only: RuboCop on the changed files, `bin/app-map --check`, and the upgrade-path, SignupRef and sign-up source specs. `yarn test` not run by hand: no JS touched (CI Vitest green).
- `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day: request, model and migration specs green (51 examples each). The SignupRef spec came later and was not run with them; it creates no dated records.
- `bin/e2e e2e/journeys.spec.ts -g "new angler"`: 2 passed (desktop, mobile), on 83f43995. No e2e added: nothing here is visible in a browser.

Red first (`bin/rspec spec/requests/signup_source_spec.rb spec/models/user_spec.rb spec/migrations/add_signup_source_to_users_spec.rb` before any code, 51 examples, 17 failures; commit "test(S2F-163): failing specs for criteria 1..5"):
- request, "a known ref" (5 examples), "stores nothing for a missing, unknown or malformed ref", "stores nothing when the browser sends Do Not Track or Global Privacy Control", "records the ref when the privacy headers are present but off", "ignores signup_source in params", "is used once": `NoMethodError: undefined method 'signup_source' for an instance of User`
- request, "keeps the source of an account through its own edits": `NoMethodError: undefined method 'signup_source=' for an instance of User`
- request, "signs the angler up without a source when the session holds a word this release does not know": `expected: "retired_word" got: nil`
- model, "accepts nil or a known signup source and refuses others": `NoMethodError: undefined method 'signup_source='`
- model, "fits every known word in the column": `KeyError: key not found: "signup_source"`
- migration, 3 examples: `db/migrate/*_add_signup_source_to_users.rb is missing`
- Not red first: `spec/controllers/concerns/signup_ref_spec.rb` (5 examples) and the line in `spec/upgrade_path/verify_data_spec.rb` were written after the code.
- The missing column alone made the "stores nothing" and "used once" examples red, so I also broke the finished code six ways, one at a time: no DNT/GPC guard, word never cleared, cleared on build, any word kept, `signup_source` permitted on sign-up, unknown session word trusted. Each made at least one request example fail.

Files: `db/migrate/20261221120000_add_signup_source_to_users.rb`, `db/schema.rb`, `app/models/user.rb`, `app/controllers/concerns/signup_ref.rb`, `app/controllers/home_controller.rb`, `app/controllers/users/registrations_controller.rb`, `script/upgrade_path/verify_data.rb`, `docs/app_map.yml`, and the specs above.

For the reviewer:
- Beyond the card: `SignupRef#signup_ref` re-checks the session word against `User::SIGNUP_SOURCES`. Without it, a word left by a rolled-back or retired release would fail the validation and refuse the sign-up.
- The "not in a log line" part of criterion 2 is tested against production's JSON log at info level. Rails' plain log (development, or `LOG_FORMAT=plain`) still prints request parameters, `ref` included, as it does for any parameter.
- The privacy headers are read on the request that carries `ref`, as the card says; the sign-up POST does not check them again.
- `bin/risk-score` was run once mid-work, before the SignupRef spec: tier high (auth, schema, size), and it asks by path for updates to `spec/requests/home_spec.rb` and `spec/requests/users/registrations_spec.rb`. That coverage is in `spec/requests/signup_source_spec.rb`.

## Review
Verdict: approve

Round 1, 2026-12-21. Base `9032507940b9e312ad330e7f39a84c35e84ad758` (`origin/main`), head `b23aa166bc4eb44cfae607dd8c9ba2cd729dc2a1`. `CI gate` on the head: success.

Findings: none.

Checked by running, in a separate export of the head with its own database: the sign-up source, SignupRef, user, registrations, migration and upgrade-path specs (101 examples, 0 failures). Three faults put in one at a time were each caught by a request spec: word cleared when the resource is built, DNT/GPC guard removed, word never cleared. Not re-run here: the specs on the test-only commit (red-first is from the commit order and `## Dev`), e2e, and the full suite (CI).

Judgement calls:
- `signup_ref_spec.rb` was written after the code (disclosed in `## Dev`). Not blocking: the request, model and migration specs for all five criteria were committed first and are unchanged since.
- No new e2e: the card names only the existing sign-up journey, and nothing here is visible in a browser.
- `script/upgrade_path/verify_data.rb` is outside the card's file list, but the Upgrade path check requires every new column to be declared there. It adds one expected column and loosens nothing else.
- The session word is re-checked against the known list at sign-up. This goes slightly past the card, and stops a retired word from refusing a sign-up.

Optional:
- Criterion 2's "not in a log line" holds for the production JSON log. The plain log format still prints request parameters, `ref` included (disclosed in `## Dev`).

Review-only principles: 1 ok (word only, no location) · 2 n/a · 3 n/a (no disabled checks) · 4 n/a · 5 n/a (no turbo-frame form changed) · 6 n/a · 7 n/a · 8 ok (no backfill, no callbacks) · 9 ok · 10 n/a · 11 n/a (no UI) · 12 ok

Round 2, 2026-12-22, catch-up merge and two test-only commits. Verdict stays: approve. Findings: none.

Diff identity: same
- old `9032507940b9e312ad330e7f39a84c35e84ad758`..`15a5191ebb2dd7ce204fe0117fe76aa898c8a556`, new `e59ede238f6a59613e74a6f288757f516c62436a`..`7facec67d3087c073cb64b623c9814a01652b70f`
- `bin/catch-up-check`: clean, exit 0. Compared separately as well: 14 of the 15 files have the same diff; `docs/app_map.yml`, the only file `main` also edited, has the same added and removed lines.
- The new head is a merge of exactly the old head and the new main, and is the branch tip. `CI gate` on it: success.

Commits after the approved head `b23aa166`: `ac511060` (QA examples) and `15a5191e` (risk gaps). They only add lines (112), all in `home_spec.rb`, `registrations_spec.rb` and `signup_source_spec.rb` under `spec/requests/`. No existing example was changed, loosened or skipped, and nothing in the card's code is stubbed. They assert on the stored source, the session word and the account count.
- Some of the added examples are guards that pass without the feature by nature (an unknown ref remembers nothing). `## Tests` says so for its own and names the fault that makes it fail. Not blocking.
- Read, not run here: test results are from CI, `## QA` and `## Tests`.

Review-only principles (round 2): unchanged from round 1; 9 ok and 12 ok re-checked on the added specs (made-up `example.com` addresses only).

Round 3, 2026-12-22, catch-up merge only. Verdict stays: approve. Findings: none.

Diff identity: same
- old `e59ede238f6a59613e74a6f288757f516c62436a`..`7facec67d3087c073cb64b623c9814a01652b70f`, new `4623cd2a06cf14458b5b807decff653e52b8c79f`..`1cf2706a843858ec6bf0d6b27a963d26ae2ee86f`
- `bin/catch-up-check`: clean, exit 0. Compared separately as well: all 15 files, `docs/app_map.yml` included, have the same diff apart from `index` lines.
- The new head is a merge of exactly the old head and the new main, and is the branch tip. `docs/app_map.yml` is the only card file `main` (S2F-151) also edited.
- `CI gate` on the new head was still in progress when this was written: not confirmed here, and it must be green before release. No specs were run for this round.

Review-only principles (round 3): unchanged from round 1 (same diff).

## QA
History: round 1, 2026-12-21, pass (first QA).

Tested code head `b23aa166bc4eb44cfae607dd8c9ba2cd729dc2a1`. QA then pushed one tests-only commit, new head `ac51106029d9fc358c422fd8f6e8b3ddb07ffc25`: risk must be scored on it. `CI gate`: success on both heads.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | `catch_share` recorded, also after other pages or a refused attempt | pass | The three named examples in `spec/requests/signup_source_spec.rb`. QA added: refused for a taken email, by the age gate, and in the native app. Browser: `bin/e2e e2e/journeys.spec.ts -g "new angler"` 2 passed (desktop, mobile). Run again with its first page temporarily changed to `/?ref=catch_share` (not committed): 2 passed, both accounts stored `catch_share`, although the journey's first submit is refused |
| 2 | Everything else stores `NULL`, no error, unknown text not kept; DNT/GPC respected | pass | Both named examples (11 ref values on both pages; each header on both pages; session, account and production-format log checked). Unchanged browser journey: both accounts `NULL` |
| 3 | No form can set it; used once | pass | "ignores signup_source in params", "is used once". QA added: `ref`, `signup_ref` and `signup_source` sent outside `user[...]` or in the POST URL are ignored; a forged value does not replace the remembered word |
| 4 | Only a known word or `nil` is valid | pass | `spec/models/user_spec.rb` "accepts nil or a known signup source and refuses others" |
| 5 | One nullable column, rolls back, old release works | pass | `spec/migrations/add_signup_source_to_users_spec.rb`, `rollback_roundtrip_spec.rb`. By hand on a scratch database: up (varchar 30, nullable, no default), down (gone), up again. CI: "Old release on the new schema" and "Deployed schema migrates to this commit" success |

- Do the tests catch faults: QA broke the code ten ways, one at a time (word cleared too early, never cleared, cleared by the age gate; either page not remembering; DNT or GPC check removed; any word kept; session word not re-checked; model validation removed). Each made at least one named example fail. The age-gate fault was caught only by a QA example.
- `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day: the card's specs, 0 failures; the request spec again with the QA examples, 0 failures.
- Ran on the new head: `bin/verify --fast` passed and `bin/spec-for --no-system` (each 2669 examples, 0 failures, 63 pending); changed-lines coverage 25 of 25 lines, 12 of 12 arms; `bin/test-hygiene` clean. System specs not run here; CI ran them. No changed file is in `config/mutation.yml`, so `bin/mutation-test` does not apply.
- No flag, no iOS change, nothing visible, so no screenshots.

Notes, not findings:
- A ref with invalid bytes (`?ref=%FF`) answers 400. So does any other parameter on those pages (`?other=%FF`): it is not specific to `ref`. Nothing is stored.
- As disclosed in `## Dev`, the plain log format still prints request parameters, `ref` included. Criterion 2 was judged against the production JSON log.

Verdict: pass

## Migrations
History: round 1, 2026-12-21, pass (first check).

Verdict: pass

Head `ac51106029d9fc358c422fd8f6e8b3ddb07ffc25`, base `origin/main` `9032507940b9e312ad330e7f39a84c35e84ad758`. One migration: `db/migrate/20261221120000_add_signup_source_to_users.rb`.

Script (`bin/migration-guard --base origin/main`): exit 0, "pass (1 migration(s))", no findings.

Findings: none.

Read by hand:
- Expand/contract: one nullable `users.signup_source` (string, 30), no default. Code on `main` keeps working against it during the release window and after a code rollback; the column can simply stay.
- Lock: `add_column` and `remove_column` run in `with_lock_retries` with `disable_ddl_transaction!`, `if_not_exists:` and `if_exists:`, as the `migration` skill asks.
- No backfill and no index, so nothing loops over `users` and the concurrent-index rule does not apply.
- `down` drops the column and any sources recorded since. A code rollback does not run it; do not run `db:rollback` in production as part of one.

Round trip (scratch database `spot2fish_guard_s2f_163`, `RAILS_ENV=test`):

| Step | Result |
| --- | --- |
| Create, load `origin/main` schema | pass |
| `db:migrate` | pass |
| Committed `db/schema.rb` matches the migrated one | pass (no diff) |
| `db:rollback STEP=1` | pass |
| Rolled-back schema equals `origin/main` (ignoring the version line) | pass (no diff) |
| `db:migrate` again, schema still matches | pass |
| Drop scratch database, remove worktree | done |

CI on this head (read from GitHub check runs): `CI gate`, "Old release on the new schema" and "Deployed schema migrates to this commit" all success.

## Risk
History: round 1, 2026-12-21, more_tests/high (head `ac511060`, two request-spec gaps). Round 2, 2026-12-22, auto_merge/high (head `7facec67`). Round 3, 2026-12-22, auto_merge/high (below).

Verdict: auto_merge

Scored head `1cf2706a843858ec6bf0d6b27a963d26ae2ee86f` (clean catch-up with main) against `origin/main` `4623cd2a06cf14458b5b807decff653e52b8c79f` (`bin/risk-score` exit 0; JSON in `/home/user/wt/S2F-163/tmp/risk-S2F-163.json`). The added and removed lines against main are identical to those scored in round 2.

- Tier: high. 47 structural points: auth +20 (`signup_ref.rb`, `users/registrations_controller.rb`, `user.rb`), schema +15 (migration, `db/schema.rb`), size +12 (15 files, 600 lines).
- Changed-line coverage: 100% (25 of 25), tier needs 95%. No uncovered lines.
- Local: every spec file outside `spec/system` (349 files), in three parallel groups with separate test databases and merged coverage: 5804 examples, 0 failures, 63 pending. System specs were not run here (no Chrome in a cloud session); `CI gate` covers them.
- CI on the head: `CI gate` success; no failed check ("RSpec (system)", "RSpec (non-system)", "Old release on the new schema" and "Deployed schema migrates to this commit" included).
- Hard stops: none.
- Gaps: none.

Script check: no gap added. The patch is unchanged since round 2, where the diff was read for what the script could miss.

## Privacy
Verdict: pass (privacy-auditor, 2026-12-21, origin/main 90325079...ac511060). HIGH 0 / MEDIUM 0 / LOW 0.
- Stored value is NULL or a word in `User::SIGNUP_SOURCES`; no referrer, path, sharer or catch id. `ref` is allowlisted before it reaches the session; `signup_source` never comes from form params.
- No view, JSON, mailer, AI prompt or Sentry path reads the column. No new route or public surface.
- Notes, not findings: the policy does not name signup source (S2F-165 adds it); the share link must carry only the fixed word in `ref`.

## Tests
History: round 1, 2026-12-21, both risk gaps closed (first round).

Tests-only commit, new head `15a5191ebb2dd7ce204fe0117fe76aa898c8a556` (was `ac511060`). `CI gate`: success on it. Risk must be re-scored on this head.

- Gap 1 closed, `spec/requests/home_spec.rb`, 3 examples under `GET /`: a known ref answers 200 with the usual page and is kept in the session; an unknown ref answers 200 and keeps nothing; a later visit without a ref does not lose the word.
- Gap 2 closed, `spec/requests/registrations_spec.rb`, 3 examples for arriving at `/users/sign_up?ref=catch_share`: a sign-up stores the source, clears the session word, and still queues `ConnectNewAnglerJob` once and sends the confirmation email; an under-13 attempt and an invalid form each create no account and keep the word.

Proven to fail without the change: with `home_controller.rb`, `registrations_controller.rb` and `user.rb` put back to the base, 5 of the 6 fail. The sixth ("renders for an unknown ref and remembers nothing") asserts nothing is stored, so it passes there; it fails when the helper keeps any word. Three more faults, one at a time, were each caught by one of the new examples: word cleared when the resource is built, cleared by the age gate, never cleared.

Runs: both files, 30 examples, 0 failures, also with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. `bin/spec-for --no-system`: 2675 examples, 0 failures, 63 pending. System specs were left to CI. `bin/test-hygiene` clean.

Bugs found: none.

`bin/risk-score`: `Risk: auto_merge  (tier high, 47 structural points, 15 files, 600 lines)`, no gaps, changed-line coverage 100.0% (25/25).

## Conflicts
History: round 1, 2026-12-22, catch-up to `e59ede23`, clean, no conflicts (new head `7facec67`). Round 2, 2026-12-22 (below).

Verdict: resolved

Catch-up: clean
- old base `e59ede238f6a59613e74a6f288757f516c62436a`, old head `7facec67d3087c073cb64b623c9814a01652b70f`
- new main `4623cd2a06cf14458b5b807decff653e52b8c79f`, new head `1cf2706a843858ec6bf0d6b27a963d26ae2ee86f`
- `bin/catch-up-check` exit 0; its only note: "registry docs/app_map.yml changed on both sides: allowed".

Conflicted files: none. `docs/app_map.yml` was the only file changed on both sides; git merged it with both sides' entries. Main brought S2F-151 (PR 403, species list on the logbook), with no migration, so `db/schema.rb` was not regenerated and this card's migration is still the newest.

Quick checks on the merge: the card's `Verify:` specs plus the home, registrations, SignupRef and upgrade-path specs, 131 examples, 0 failures; `bin/app-map --check` OK. Not run here: `bin/verify --fast` (the orchestrator asked for the push straight after the catch-up check and the card's specs) and the card's e2e journey. Both are left to `CI gate`, which had not been read on the new head when this was written.

## Release
- 2026-12-22: merged PR 397 (head 1cf2706a843858ec6bf0d6b27a963d26ae2ee86f) as f5ff5f3b681201018b1ea96ef9b90713f18943f9 (squash), merged 2026-12-22T09:02:38Z. Handed to release-watcher.
- Previous release (rollback target): Heroku v266, commit 4623cd2a06cf14458b5b807decff653e52b8c79f.
- Pre-merge re-check: CI gate success on the head (with "Old release on the new schema" and "Deployed schema migrates to this commit"), risk-score hard_stops empty, PR mergeable and up to date, slot free (4 of 6 code releases today before this one).
- Note: "Rollback safety" boots the release named in db/rollback_safety.yml (954fc19c), not v266. The migration only adds a nullable column.
- 2026-12-22 release-watcher: Heroku v267 (commit f5ff5f3b681201018b1ea96ef9b90713f18943f9) succeeded, live 2026-12-22T09:06:17Z; previous v266 (4623cd2a06cf14458b5b807decff653e52b8c79f).
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51018086342 (started by the deployment status).
- Sentry watch: healthy, four 8-minute foreground windows with `--since 2026-12-22T09:06:17Z` (5 checks each, ending 09:15:13Z, 09:23:20Z, 09:31:27Z, 09:39:34Z); no reasons. `monitor.yml` latest run 2026-12-21T20:26Z (before the release), green.
- Undone: nothing. Fix idea: none.
- Status: released
