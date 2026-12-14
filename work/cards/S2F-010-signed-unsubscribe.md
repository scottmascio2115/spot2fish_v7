---
id: S2F-010
title: A signed one-click unsubscribe page and per-type email opt-outs exist (no email links to them yet)
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-007             # the work/ideas.md entry this came from
branch: card/S2F-010-signed-unsubscribe
depends_on: []          # card ids that must be merged first
touches_schema: true    # adds users.email_opt_outs and users.winback_email_sent_at (additive)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # the page is reachable only through a signed token; emails start linking to it behind signed_unsubscribe in S2F-014
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-011, S2F-014, S2F-003, S2F-020]     # S2F-011: email_preferences.rb + unsubscribes views; S2F-014: application_mailer/footer build URLs from this card's route
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [migration, test, check, frontend]
attempts: { review: 1, qa: 1, tests: 1, conflicts: 2, refine: 1 }
risk: auto_merge/high         # set by risk-scorer
pr: 258
---

## Why
I-007 (win-back email) may only ship once unsubscribing is safe and per-type, as the strategy requires for any
new email type ("No surprise emails or pushes"). Today every email footer
(`app/views/layouts/_email_footer.html.erb`) links to `/email_enroll`, a form where anyone can type any address
and `HomeController#email` opts that address out of everything. There is no per-member signed link and no way to
opt out of one email type. This card adds the storage and the page: a per-type opt-out column, the
`EmailPreferences` concern, a signed token and the `/unsubscribe` confirmation page with its one-click POST.
S2F-014 then points the existing emails' footers and `List-Unsubscribe` headers at it, and the win-back email
(S2F-012) and the later lapsed-angler emails (I-010, I-011) reuse it.

## Acceptance criteria

1. The migration adds `users.email_opt_outs` (string array, default `[]`, not null) and
   `users.winback_email_sent_at` (datetime, nullable) and nothing else; existing rows get `[]` / `NULL`, and it
   rolls back cleanly.
   Verify: `spec/migrations/add_email_preferences_to_users_spec.rb` "adds both columns with their defaults and reverses"; `bin/migration-guard` passes
2. `User#email_type_enabled?(:winback)` is false when the member opted out of that type or has
   `email_enrolled: false`, and true otherwise; an unknown type raises `ArgumentError`.
   Verify: `spec/models/email_preferences_spec.rb` "email_type_enabled? honours the type opt-out and the global opt-out" and "rejects unknown types"
3. Opening `GET /unsubscribe?token=<valid token>&type=winback` while signed out shows a page naming what will stop
   ("reminders about your saved spots and catches"; with no type: "all Spot2Fish emails") with one filled button,
   and changes nothing in the database.
   Verify: `spec/requests/one_click_unsubscribe_spec.rb` "GET shows the confirmation and does not change preferences"
4. `POST /unsubscribe?token=<valid token>&type=winback` (no CSRF token, no session, body
   `List-Unsubscribe=One-Click`, as a mail provider's one-click request sends it) adds `winback` to that member's
   `email_opt_outs`, leaves `email_enrolled` true, and responds 200 with a "You're unsubscribed" page; posting it
   twice leaves a single `winback` entry. The same POST with no type, or with a type not in
   `EmailPreferences::TYPES`, sets `email_enrolled: false` for that member only.
   Verify: `spec/requests/one_click_unsubscribe_spec.rb` "one-click POST with a type opts out of that type only", "is idempotent" and "one-click POST without a known type opts out of all email"
5. A missing, tampered, truncated or other-purpose token (for example a Devise reset token or a `signed_id` with
   another purpose) gets a 404 "This unsubscribe link isn't valid" page, on both GET and POST, and changes no user.
   Verify: `spec/requests/one_click_unsubscribe_spec.rb` "rejects an invalid token without changing anyone"
6. The token never leaves the app in a signal: the JSON request log line for a GET and a POST to `/unsubscribe`
   does not contain it, and neither does any Sentry error event or transaction (request URL, transaction name,
   span data, breadcrumbs, Referer header) produced by those requests, including when the action raises.
   Verify: `spec/requests/one_click_unsubscribe_spec.rb` "request log line does not carry the token" and, tagged `:sentry_capture` with `sentry_traces: 1.0`, "Sentry error events and transactions from /unsubscribe do not carry the token" (stub `User.find_by_token_for` to raise for the error case; assert on `sent(event).to_json` not including the token)

## Design decisions

- Migration: one additive migration, `AddEmailPreferencesToUsers`, using `DbIntegrity::SafeConstraints`,
  `disable_ddl_transaction!` and `with_lock_retries` with `if_not_exists:` (migration skill). No index (the
  win-back query filters a small table; an index is a later card if needed). No backfill.
- `winback_email_sent_at` is added here (not in S2F-012/S2F-015) so the idea needs only one schema card.
- New concern `app/models/concerns/email_preferences.rb`, included in `User`:
  `EmailPreferences::TYPES = %w[winback].freeze` (I-010/I-011 append to it later, no migration);
  `email_type_enabled?(type)`, `opt_out_of_email!(type)` and `opt_in_to_email!(type)` (both idempotent, written
  with `update_column`-style atomic SQL so an invalid record can still opt out, as `HomeController#unsubscribe`
  does). Unknown type raises `ArgumentError`.
- Token: `generates_token_for :unsubscribe` on `User` (Rails built-in, no expiry, no extra secret, no new env
  var). Resolve with `User.find_by_token_for(:unsubscribe, token)`; nil means invalid (criterion 5).
- Token transport (judge fix 2): the token travels in the query string, never the path:
  `/unsubscribe?token=<t>&type=<type>`. That puts it where existing scrubbing already removes it: Sentry's
  `send_default_pii: false` drops the query from the request URL and controller span, `config/initializers/sentry.rb`
  strips it from the Referer and span `path`, controller breadcrumbs drop `path`, and `StructuredLog` logs only
  the path. `config/initializers/sentry.rb` and `StructuredLog` are not changed by this card; if criterion 6
  fails without changing them, stop and report it on the card rather than adding a new scrubber.
- Pages send `Referrer-Policy: no-referrer` (set in the controller), so the "Manage email settings" link S2F-011
  adds does not carry the token in a Referer.
- New `UnsubscribesController` (`show`, `create`), `skip_before_action :authenticate_user!` and `:ensure_eula!`,
  `skip_forgery_protection only: :create` (RFC 8058 one-click POSTs carry no CSRF token; the signed token is the
  credential), `layout 'home'`. Routes: `get 'unsubscribe'` and `post 'unsubscribe'`, both named `unsubscribe`
  (`unsubscribe_url(token:, type:)`). GET never mutates (mail scanners prefetch links); the page's button POSTs the
  same URL, query included.
- Analytics (review round 1, amends `layout 'home'`): the controller keeps `layout 'home'`, but its three views set
  `content_for :skip_analytics` and `layouts/_analytics.html.erb` renders no GA/Plausible script when it is set,
  because those scripts send `document.location` (token included) whatever the Referrer-Policy.
- The page offers only the one action (type or all). It does not show the member's email address or name.
- No rack-attack rule: the token is unguessable, and `config/initializers/rack_attack.rb` stays untouched.
- If brakeman warns about the skipped forgery protection, do not add an ignore entry (that is gate config):
  stop and report it on the card.
- Flag: none. Nothing links to the page until S2F-014 (behind `signed_unsubscribe`) and S2F-012; a link already
  sent must keep working, so the page itself is never flagged off.
- App map: add the controller, views, concern and migration to the `email_broadcasts` feature, the routes
  `/unsubscribe` and `POST /unsubscribe`, and the new specs to its specs; update its summary to mention the
  signed unsubscribe page and per-type opt-outs.
- Judge: `flag: none` is accepted for the page: it is reachable only with a signed token that nothing generates until S2F-014 (behind `signed_unsubscribe`) and S2F-012, and an unsubscribe link already sent must keep working, so it is never flagged off. Overlaps now also name S2F-003 and S2F-020 (each adds a migration and edits `db/schema.rb`; one schema card in flight at a time).

## Out of scope
- Footer links and `List-Unsubscribe` headers in any email (S2F-014).
- Removing the typed-address form `/email_enroll` / `POST /email` (a later contract card; the privacy policy
  links to it).
- The settings switch (S2F-011) and a global "all email" toggle in settings (follow-up idea).
- Any rename, retype or drop of `email_enrolled`.
- Changing `config/initializers/sentry.rb`, `StructuredLog` or `filter_parameters`.

## Notes for the developer
- Files: `db/migrate/*_add_email_preferences_to_users.rb`, `db/schema.rb`, `app/models/user.rb`,
  `app/models/concerns/email_preferences.rb`, `app/controllers/unsubscribes_controller.rb`,
  `app/views/unsubscribes/**`, `config/routes.rb` (hot file), `docs/app_map.yml`.
- Model `HomeController#email` for writing the flag directly. Use `m3-btn m3-btn--filled` for the button.
- Sentry assertions: `spec/support/sentry_capture.rb` (`:sentry_capture`, `sentry_error_events`,
  `sentry_transactions`, `sent(event)`); see `spec/initializers/sentry_spec.rb` for the pattern.
- `token` is already in `config.filter_parameters`, so `StructuredLog` would also filter it as a path parameter;
  the query-string transport makes that moot.
- Invariants: `ensure_eula!` is skipped on purpose here (signed-out recipients); no email, token or user id in
  logs or Sentry (CLAUDE.md signal rule).

## Log
- 2026-12-12 refiner: created
- 2026-12-12 judge: revise. Fixes:
  1. 10 criteria (cap 6): split. Keep id S2F-010 for the migration, `EmailPreferences`, the token and the `/unsubscribe/:token` GET/POST (criteria 1, 2, 5-8, plus the token-redaction check) so S2F-011's `depends_on` stays valid; move the mailer footer and headers behind `signed_unsubscribe` (criteria 3, 4, 9) to a new card depending on it.
  2. Token in Sentry: `config/initializers/sentry.rb` strips only query strings, so the request URL of an error event or sampled transaction on `/unsubscribe/<token>` carries the token in its path. Add one observable criterion with a spec that neither the JSON log line nor a Sentry event from that path contains the token (fold in current criterion 10), or carry the token where existing scrubbing already removes it; CLAUDE.md signal rule (no tokens).
- 2026-12-12 refiner: revised. Fix 1: split; this card keeps the migration, concern, token and page (6 criteria); mailer footer/headers moved to S2F-014. Fix 2: token moved to the query string (`/unsubscribe?token=`), where the existing Sentry and log scrubbing removes it, plus criterion 6 proving log line and Sentry events/transactions carry no token. Flag set to none (page unreachable without a token; the email links are flagged in S2F-014).
- 2026-12-12 judge: approve (round 2). Split done (6 criteria); token moved to the query string where existing Sentry/log scrubbing removes it (checked config/initializers/sentry.rb, lib/structured_log.rb) and criterion 6 proves it; invariants named (ensure_eula! skipped on purpose, signal rule). Overlaps: added S2F-003, S2F-020 (schema).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/258 (branch `card/S2F-010-signed-unsubscribe`). QA round 1 fix head `49d0d4e` "Unsubscribe button works under Turbo Drive: swap the result in with a turbo-stream (S2F-010)", on top of merge `ba07ebb` (origin/main merged; it brought `e2e/route_coverage.yml` and its spec, which required an entry for `unsubscribes#show`).
- bin/verify: not run as a whole, 2026-12-13: system specs and Playwright can't start Chrome in this environment, so they are left to `CI gate`. The other steps were run by hand on 49d0d4e and are green: `bin/rspec` on every spec dir except `spec/system` (4119 examples, 0 failures), `bin/rubocop` (681 files, no offenses), `bin/lint` (ERB, ESLint, tsc over e2e, migration guard), brakeman 0 warnings, `yarn test` 292 passed, `bin/app-map --check`, `bin/tests-accompany-code --base origin/main` ok.
- CI gate on 49d0d4e: success (every check run on the head succeeded, including the Playwright e2e job that runs the new journey and pages smoke)
- Files (round 3): `app/views/unsubscribes/_result.html.erb` (new), `app/views/unsubscribes/create.turbo_stream.erb` (new), `app/views/unsubscribes/create.html.erb`, `app/views/unsubscribes/show.html.erb`, `spec/requests/one_click_unsubscribe_spec.rb`, `e2e/journeys.spec.ts`, `e2e/pages.spec.ts`, `e2e/route_coverage.yml`, `e2e/support/backdoor/commands.rb`, `docs/app_map.yml` (email_broadcasts notes).
- Files (rounds 1-2): see git log on the PR (migration, schema, `EmailPreferences`, `User`, `UnsubscribesController`, unsubscribe views, routes, `_analytics` guard, upgrade-path NEW_COLUMNS, specs).
- QA findings:
  1. Confirmation button under Turbo Drive. Chose a turbo-stream over `data-turbo=false`: it does not depend on how the iOS Hotwire Native shell treats a non-Turbo form navigation, and the app already answers Turbo forms this way. `show` wraps its content in `#unsubscribe`; `create.turbo_stream.erb` replaces it with the shared `_result` partial ("You're unsubscribed" + what stops). A request without the turbo-stream Accept (the RFC 8058 one-click POST from a mail provider) still gets the 200 HTML page, so criterion 4 is unchanged. Invalid tokens still get the 404 HTML page (Turbo renders 4xx form responses). Tests: QA's `spec/requests/one_click_unsubscribe_qa_spec.rb` "the confirmation button shows the result in a browser running Turbo Drive" now passes (it failed without `create.turbo_stream.erb`); new `spec/requests/one_click_unsubscribe_spec.rb` "the page's button, submitted by Turbo, swaps the result into the page" checks the stream targets `#unsubscribe`, carries the result text and not the token, writes the opt-out, and that a plain one-click POST is still `text/html` (fails without the `#unsubscribe` id). Browser proof: new journey `e2e/journeys.spec.ts` "signed unsubscribe: the page's button opts out of one email type and shows the result, signed out" (signed-out visitor follows a signed link from the backdoor, GET writes nothing, clicks, sees "You're unsubscribed", readback `['winback']`, enrolled true). It runs in CI's e2e job only (no Chrome here).
- Also in this round: `e2e/route_coverage.yml` (new on main) needs every GET route; `unsubscribes#show` is listed with the pages smoke `e2e/pages.spec.ts` "the unsubscribe page refuses a link that is not valid" (made-up token, 404 page, read-only, so it is safe against production) and the journey above. Backdoor commands `unsubscribe_link` and `email_preferences` added for the journey.
- Optional review item: the `third-party analytics` example now checks that the invalid page does not echo the token it was actually sent (`'not-a-token'`), so the assertion can fail.

## Review
History: round 1 (head 87ed722): changes, 2 findings (red CI gate from upgrade-path NEW_COLUMNS; GA/Plausible scripts sent the token via document.location). Round 2 (head 477b40f): approve, 0 findings. Round 3 (head 49d0d4e): approve, 0 findings (one optional: dead `data-turbo` guard in the QA spec). Round 4 (this review, head d7c7b6d).

Verdict: approve

Since 49d0d4e: QA commits dbdd5f8 and b101d24 touch only `spec/requests/one_click_unsubscribe_qa_spec.rb`, and merge d7c7b6d (parents b101d24 and 9ec9b0c = current origin/main) is clean: `git show --remerge-diff` is empty, and every non-QA file changed between 49d0d4e and d7c7b6d (`app/services/admin_metrics.rb`, `app/services/angler_activity.rb`, their two specs, `docs/app_map.yml` admin feature) carries exactly the lines of S2F-002's 9ec9b0c. No application code, view, migration or card-owned app_map entry of S2F-010 changed.

QA spec change: the Turbo Drive example no longer skips through `next if data-turbo == 'false'` (the round-3 optional item, now done). It asserts the form is inside `#unsubscribe` and not opted out of Turbo, a 200 `text/vnd.turbo-stream.html` answer, a `replace` stream targeting `unsubscribe` whose template has the result text, the `winback` opt-out written and enrollment kept. Nothing loosened; no stubs; b101d24 is line-wrapping only.

CI gate on d7c7b6d: completed, success. No `.github/`, `script/ci/` or `bin/ci-*` file in the diff. Idea I-007 is `Source: scott`, so the untrusted-input check does not apply.

No blocking findings.

Review-only principles: 1 ok (no coordinates; token stays out of stream, logs, Sentry, third-party scripts); 2 n/a; 3 ok (no new disables since round 3); 4 n/a; 5 n/a (form not in a turbo-frame; Turbo success is a stream, failure a 404 page Turbo renders); 6 n/a; 7 n/a (merged AdminMetrics code is S2F-002's, already reviewed on main); 8 ok (no backfill; migration unchanged since round 2); 9 ok (QA example now pins the stream and the write, no stub of the thing under test); 10 n/a; 11 ok (unchanged UI; covered by request specs and the Playwright journey); 12 ok (no account details in commits, comments or logs).

## Conflicts
History: round 1 (2026-12-13): origin/main 3c2e393 (#259, #260) merged into the branch at 477b40f. Clean, no conflicts.

- Conflicted files: none. Main's side (#259 "post-deploy page check + public-domain monitor", #260 "monitor: skip the bare domain") changed `.github/workflows/monitor.yml`, `bin/post-deploy-check`, `bin/production-monitor`, `docs/operations.md` and `script/post_deploy_check_test.rb`. None of those files are in this card's diff, and this side's diff (unsubscribe page, opt-outs, migration, schema, routes, app map, upgrade path) touches none of main's. `db/schema.rb` did not change on main, so nothing was regenerated. The migration timestamp 20261212130000 is still the newest (migration guard passes).
- Merge commit: `93c7f24` "Merge origin/main into card/S2F-010-signed-unsubscribe", pushed.
- bin/verify: not run as a whole because system specs can't start Chrome here. Each of its steps was run by hand on 93c7f24 and passed: `bin/app-map --check` OK; `bin/rspec` on every spec dir except `spec/system`: 3814 examples, 0 failures; `bin/rubocop`: 679 files, no offenses; `bin/lint` passes (migration guard included); brakeman: 0 warnings; `yarn test`: 292 passed. Main's `script/post_deploy_check_test.rb` needs precompiled assets with a REVISION file, so it is left to CI (its workflow precompiles them).
- CI gate on 93c7f24: success (every check run on the head succeeded).

Verdict: resolved

Round 2 (2026-12-13): origin/main 9ec9b0c (#257, S2F-002 AdminMetrics win-back counts) merged into the branch at d7c7b6d (pushed by a resolver interrupted by a session restart; this round checked it and finished the job).
- Conflicted files: none (`git merge-tree` of b101d24 and 9ec9b0c is clean). Main's side added `app/services/admin_metrics.rb` win-back counts, `app/services/angler_activity.rb`, their specs and a `docs/app_map.yml` entry. This side's unsubscribe work is untouched. `db/schema.rb` did not change on main. The migration timestamp 20261212130000 is still the newest (migration guard passes).
- The card's diff against main is the same as before the merge, apart from hunk line offsets.
- Branch is level with origin/main and clean (only the untracked `bun.lock`).
- Checks on d7c7b6d: the card's Verify specs plus the QA spec and main's `admin_metrics`/`angler_activity` specs gave 53 examples, 0 failures. `bin/migration-guard` passes and `bin/app-map --check` is OK. bin/verify was not run as a whole here (Chrome can't start in this environment). CI covers it.
- CI gate on d7c7b6d: success (every check run succeeded, including RSpec (system) and Playwright e2e).

Verdict: resolved

## QA
History: round 1 (2026-12-13, head 93c7f24, QA tests 425b57a): fail, the confirmation button showed nothing under Turbo Drive. Round 2 (2026-12-13, head 49d0d4e, QA tests pushed as dbdd5f8 + b101d24): this round.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Migration adds the two columns only, defaults, reverses | pass | `spec/migrations/add_email_preferences_to_users_spec.rb` "adds both columns with their defaults and reverses" green; migration guard green in `bin/lint`; unchanged since round 1 |
| 2 | `email_type_enabled?` honours type and global opt-out; unknown raises | pass | `spec/models/email_preferences_spec.rb` "email_type_enabled? honours..." and "rejects unknown types" green; unchanged since round 1 |
| 3 | Signed-out GET names what stops, one filled button, no DB change | pass | Spec "GET shows the confirmation and does not change preferences" green. Round-1 defect fixed: in Chromium on :3021, signed out, with Turbo loaded (desktop 1280, mobile 390, `:app` Turbo Native UA), clicking the button swaps in "You're unsubscribed", the button disappears, no console errors, no horizontal overflow; readback `["winback"]`, enrolled true. No-type link: "all Spot2Fish emails" -> after click "You will no longer get all Spot2Fish emails.", readback `[]`, enrolled false. Screenshots `/tmp/s2f010_shots/r2-{desktop,mobile,app}-{show,after}.png`, `r2-mobile-all-after.png`. QA spec `spec/requests/one_click_unsubscribe_qa_spec.rb` "the confirmation button shows the result in a browser running Turbo Drive" tightened (dead `data-turbo` guard dropped; now asserts turbo-stream media type, `replace` targeting `#unsubscribe`, result text, the opt-out written); fails with `create.turbo_stream.erb` removed and with the stream target renamed (both tried, reverted). Dev's journey in `e2e/journeys.spec.ts` green in CI's Playwright e2e on 49d0d4e |
| 4 | One-click POST: type-only, idempotent, no/unknown type opts out of all for that member only | pass | Spec "one-click POST with a type opts out of that type only", "is idempotent", "one-click POST without a known type opts out of all email" green; dev's new example also asserts a plain one-click POST is still `text/html` 200 |
| 5 | Invalid token -> 404 on GET and POST, no change | pass | Spec "rejects an invalid token without changing anyone" green; browser: tampered token shows "This unsubscribe link isn't valid" |
| 6 | No token in the log line or Sentry events/transactions | pass | Spec "request log line does not carry the token" and the `:sentry_capture` example green; the turbo-stream does not echo the token (dev's example); token not found in the dev server log or `log/development.log` after the browser runs |

Unhappy paths (QA spec, 7 examples green): another signed-in user acts on the token's owner only; member without EULA not redirected; `:app` variant renders all pages; locked member can opt out; deleted member's token 404; form action carries the type. Blocked users: n/a. Flag: none.

Tests worth the tick: CI gate success on 49d0d4e, including Tests accompany code, Changed JS lines are tested, mutants of the critical files killed (4/4 shards), RSpec (system), Playwright e2e. `bin/tests-accompany-code --base origin/main` ok. No `config/mutation.yml` file in the diff. CI on b101d24 (QA spec only) was still running at write-up.

bin/verify (b101d24): app map OK; rspec 4402 examples, 281 failures, all in `spec/system` (Chrome download blocked here; green in CI); then by hand: rubocop 681 files clean, `bin/lint` pass, brakeman 0 warnings, vitest 292 passed.

Verdict: pass

## Migrations
History: round 1 (head d7c7b6d): pass, 0 findings.

Verdict: pass

Script: `bin/migration-guard --base origin/main` exit 0 ("pass, 1 migration(s)").

Own review of `db/migrate/20261212130000_add_email_preferences_to_users.rb`: 0 findings. Additive only (two new columns, constant default `[]` NOT NULL is safe because it has a default; old code ignores them), `with_lock_retries` + `disable_ddl_transaction!` + `if_not_exists`/`if_exists`, reversible `down`, no backfill, no index.

Round trip (scratch DB spot2fish_guard_s2f_010, dropped after):
- schema load of origin/main + db:migrate: ok
- committed db/schema.rb matches migrate output: ok
- db:rollback STEP=1: ok
- rolled-back schema vs base (minus version): identical
- re-migrate, schema.rb unchanged: ok

## Risk
History: round 1 (head d7c7b6d): more_tests/high, 3 gaps (script file-name heuristics: controller and concern spec paths, request spec not updated). Round 2 (this round, head e9f67d4).

Verdict: auto_merge (script exit 0)
Tier: high, 65 structural points (+20 auth app/models/user.rb, +15 schema migration + db/schema.rb, +5 routes, +25 size: 28 files, 1010 lines).
Changed-line coverage: 100.0% (55/55), tier needs 95%. Whole-suite line coverage 97.34%.
Specs: bin/rspec without spec/system: 4146 examples, 0 failures (62 pending, Azurite not reachable here). System specs cannot start Chrome here; CI covers them.
CI gate on e9f67d4: completed, success (31 check runs, none failed).
Hard stops: none.

Gaps: none. The three round-1 gaps are closed by spec/requests/unsubscribes_spec.rb and spec/models/concerns/email_preferences_spec.rb; e9f67d4 changes only specs and the app_map specs list since d7c7b6d. My sanity check raised nothing. The privacy LOWs (no /unsubscribe throttle, non-expiring token) are deliberate per the card and are follow-up ideas, not gaps.

## Visual
History: round 1 (2026-12-13, head d7c7b6d vs origin/main 9ec9b0c): pass, 0 breakages.

Setup: scratch DB `spot2fish_visual_s2f-010` (seeded on main, migrated on the branch, dropped after); main on :3031, branch on :3032; `playwright.visual.config.ts`, desktop (Desktop Chrome 1280) and mobile (Pixel 7, 412).

Pages compared to main: the default list (`/`, `/discover` as guest; `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit` as angler; `/admin`) plus `/email_enroll` (the sibling `home`-layout page, and every layout renders the touched `layouts/_analytics.html.erb`). 22 screenshots per run; both comparison runs: 22 passed, no diffs. Baseline: `/home/user/wt/visual/S2F-010/baseline/{desktop,mobile}/`.

New pages (no baseline on main; the route doesn't exist there), captured on the branch with a seeded member's real token, desktop and mobile, web UA, Turbo Native `:app` UA and JS disabled (the plain-HTML POST that `create.html.erb` serves): `/unsubscribe?token=…&type=winback` (show, then after the button), `/unsubscribe?token=…` (no type: show, after), and a tampered token (404 page). Screenshots: `/home/user/wt/visual/S2F-010/branch-pages/{desktop,mobile}-{web,app,nojs}-{winback,all}-{show,after}.png`, `{desktop,mobile}-{web,app}-invalid.png`.
- Show page: heading, one sentence naming what stops, one filled `m3-btn m3-btn--filled` pill (Material styling intact). Same layout, margins, type scale and button as `/email_enroll`. Criterion 3 ("a page naming what will stop ... with one filled button"): intended.
- After the button: the Turbo stream swaps in "You're unsubscribed" plus what stops, button gone; the no-JS POST renders the same content as a full page. Criterion 4: intended.
- Invalid token: "This unsubscribe link isn't valid" plus a hint, same layout. Criterion 5: intended.
- No horizontal scroll at any viewport (scrollWidth <= innerWidth: 412/412 on mobile), no overlap or clipping, text wraps cleanly on mobile, contrast is the app's normal dark-on-light. The only console error is the 404 document itself on the invalid page (expected).
- Minor copy note, not a breakage: the no-type result reads "You will no longer get all Spot2Fish emails." ("any" would read more naturally). The wording comes from the card's own `ALL_EMAIL` string.

Noise: none.

Verdict: pass

## Privacy
Privacy-auditor, head d7c7b6d, 2026-12-13: 0 HIGH, 0 MEDIUM, 2 LOW. Pass (no HIGH).
- LOW: `config/initializers/rack_attack.rb:141-149` throttles only `POST /email`; the new `GET/POST /unsubscribe` have no throttle (signed token, so only a valid-vs-404 signal). Follow-up: add `/unsubscribe` to the throttle with a spec.
- LOW: `generates_token_for :unsubscribe` has no expiry or embedded state, so an old link stays valid (opt-out only, reads no data back). Deliberate per the card; possible follow-up: embed `email` so it invalidates on email change.
- Clean: no coordinates, token-only lookup (no ids from params), 404 for bad tokens, CSRF skipped only on create, token kept out of referrer, analytics, canonical, logs and Sentry. Auditor asked to confirm the e2e backdoor (`unsubscribe_link`) loads only in test with E2E_REAL_BACKENDS=1 on 127.0.0.1; the round-3 reviewer confirmed that.

## Tests
History: round 1 (2026-12-13, head d7c7b6d -> e9f67d4): this round.

Commit `e9f67d4` "Add tests for S2F-010 risk gaps" (tests and `docs/app_map.yml` specs list only, no app code).

Gaps closed (3 of 3):
1. `missing_spec` for `app/controllers/unsubscribes_controller.rb`: closed by `spec/requests/unsubscribes_spec.rb` (the script's second candidate path).
2. `missing_spec` for `app/models/concerns/email_preferences.rb`: closed by `spec/models/concerns/email_preferences_spec.rb`. It does not repeat `spec/models/email_preferences_spec.rb` (the opt-out writers). It covers the `generates_token_for :unsubscribe` token: it resolves to its owner only, it survives opt-outs, it does not work as a `signed_id` or `find_signed` credential (either way round), and the email is not readable in it. It also covers `marketing_recipients`, which moved into the concern: enrolled real members and the founder are included; personas, unenrolled, smoke-test and blank-address accounts are left out; opting out of one type keeps you, opting out of all removes you.
3. `request_spec_not_updated` for the controller: closed by the same new request spec. It has 9 examples. GET: signed-out confirmation with no-referrer and no email shown; a mail-scanner prefetch with the one-click body in the query writes nothing; an invalid token gets a 404 with no-referrer and the token is not echoed. POST: a type opt-out touches only the owner; the signed-in owner can use it; `type[]=winback` (array) opts out of all email; an already-unenrolled member still gets 200 plus the type entry; an old link still works after the member changes their email; `token[k]=` (hash) and a `signed_id` with purpose `:unsubscribe` both get a 404 and change no one.

Proven to fail without the change: I moved `unsubscribes_controller.rb` and `email_preferences.rb` aside and checked out `user.rb` and `routes.rb` from origin/main. Result: 14 of the 15 new examples failed. They were then restored. The one that passed is `marketing_recipients` "reaches real, enrolled members ... and nobody else". That scope already existed on main and this PR only moves it, so it is a pure refactor check and is expected to pass.

Bugs found: none. All 15 new examples pass on the branch.

Privacy LOW (no `/unsubscribe` throttle): considered, not a bug. The design decision "No rack-attack rule: the token is unguessable" makes this deliberate. A request without a valid HMAC-signed `generates_token_for` token gets a 404 that tells it nothing. A valid token can only opt its own owner out, so brute force gains nothing to throttle against. This is unlike `POST /email`, which acts on any address typed in. Adding a throttle is at most a hardening follow-up idea, not a defect on this card. Related: the second LOW (old links stay valid after an email change) is now pinned as current, intended behaviour by "keeps an old link working after the member changes their email address". If a later card embeds `email` in the token, that example must change.

Runs: new specs 15/15 green. Full `bin/rspec`: 4427 examples, 281 failures, all in `spec/system` (Chrome cannot start here). Line coverage 97.34%. rubocop is clean, `bin/test-hygiene` is clean, `bin/app-map --check` is OK.
`bin/risk-score`: `Risk: auto_merge  (tier high, 65 structural points, 28 files, 1010 lines)`, changed-line coverage 100.0% (55/55), no gaps.
CI gate on e9f67d4: completed, success.

## Release
- 2026-12-13 merged as af722745d190819cb8c53600839b84ed87b920e2 (PR 258, head e9f67d4); previous release v133 (9ec9b0cc183b2c68c2c4c0591646d4e923ffa367); awaiting release-watcher.
- 2026-12-13 release-watcher: Heroku released v134 (commit af722745d190819cb8c53600839b84ed87b920e2, created 2026-12-13T04:26:06Z, previous v133 / 9ec9b0cc183b2c68c2c4c0591646d4e923ffa367).
- Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/49066602373 (success).
- Sentry watch: healthy, 16 checks over 30 minutes (to 05:03:59Z). monitor.yml: no run after the release went live (last success 2026-12-12T21:29Z, the earlier failure predates it).
- Nothing undone, no fix idea.
Status: released
