---
id: S2F-034
title: The previous holder's iPhone gets a "Your record was beaten" push that opens the Trophy Case
status: released
idea: I-009             # the work/ideas.md entry this came from
branch: card/S2F-034-trophy-beaten-push
depends_on: [S2F-032, S2F-033]  # S2F-032: the job and cap; S2F-033: the trophy_beaten type and the job's opt-out order
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # Rails side only: PushNotifier already exists and the shell already opens relative push URLs
flag: trophy_beaten_notice  # same flag as S2F-032; unset/off in production sends nothing
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-032, S2F-033]  # app/jobs/trophy_beaten_notice_job.rb
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low      # last bin/risk-score verdict/tier, set by the risk scorer
pr: 281
---

## Why
I-009 asks for email and push. Anglers with the iOS app see a push sooner than an email. `PushNotifier.notify`
already fans out to a member's registered devices and is a no-op for members without one, so this is the job's
second delivery channel, inside the same daily cap.

## Acceptance criteria

1. When `TrophyBeatenNoticeJob` delivers to A (24-inch walleye length record beaten by a 26-inch walleye),
   `PushNotifier.notify` is called once for A with title "Your record was beaten", body
   "A 26-inch walleye now holds your Longest Walleye trophy." and url "/trophies".
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "pushes the previous holder with the record and a Trophy Case link"
2. A member with `trophy_beaten` in `email_opt_outs` gets no push; a member with `email_enrolled: false` and no
   `trophy_beaten` opt-out still gets the push (and no email).
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "the trophy_beaten opt-out stops the push" and "the global email opt-out does not stop the push"
3. Email and push share one daily cap: within 24 hours of a delivered notice, a second beaten record sends neither
   email nor push.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "one cap covers email and push"
4. The push text names no angler and no spot, city, state or coordinates.
   Verify: `spec/jobs/trophy_beaten_notice_job_spec.rb` "push text carries no angler name and no location"

## Design decisions

- Call `PushNotifier.notify(recipient, title:, body:, url: '/trophies')` from the job's `deliver` step after the
  email, unconditionally on device presence (PushNotifier already no-ops without device tokens).
- Opt-out: the push is skipped only when `trophy_beaten` is in `email_opt_outs` (S2F-033 copy says "notices", and
  the switch in S2F-035 covers both). `email_enrolled` is the email-only switch and does not stop pushes, matching
  every other push in the app.
- Copy: title "Your record was beaten"; body `"A #{new_measure} #{species} now holds your #{Longest|Heaviest}
  #{Species} trophy."` using the same measure formatting as S2F-033 (extract one shared helper on the job or
  `TrophyBeatenNotice`, not two copies).
- Url `/trophies` (relative; the iOS shell resolves it against its base URL, `docs/ios_app.md`).
- No change under `ios/`.
- Judge: no Swift change and no new credential: `PushNotifier` already delivers with the APNs keys in the environment and no-ops without them, so `ios: false` and `hard_stop: []` are correct. The push shares S2F-032's one-a-day cap and S2F-035's switch, which meets the strategy rule "No surprise emails or pushes". If S2F-032's revise adds a delay, the push inherits it; no change needed here.

## Out of scope
- A separate per-device or per-push opt-out, or an in-app notification list.
- Any Swift change; push copy localisation.

## Notes for the developer
- Files: `app/jobs/trophy_beaten_notice_job.rb`, `spec/jobs/trophy_beaten_notice_job_spec.rb`, `docs/app_map.yml`
  (trophies notes: "email + push").
- Stub `PushNotifier.notify` with `expect(...).to receive` in the job spec; `spec/requests/push_delivery_chain_spec.rb`
  already covers the chain past it.
- Invariants: signal rule (push args carry no email; `SendPushNotificationJob` args already hold user id, title,
  body, url only); spot privacy (no location in push text).

## Log
- 2026-12-13 refiner: created
- 2026-12-13 judge: approve. 4 criteria in one job spec; shared cap and the trophy_beaten opt-out; no angler name or location in push text; behind trophy_beaten_notice. Develop only after S2F-032 and S2F-033 (both in revise) are approved and merged.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

- 2026-12-13 orchestrator: privacy LOW from S2F-032 audit applies here: spec that the payload has no coordinates or spot name, holder named only by public display name or not at all, and trophy_beaten_notified_at never in profile/JSON output.

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/281 (branch `claude/s2f-034-trophy-beaten-push`, head 2a12880). Stacked on #280 (S2F-033), which is stacked on #274 and #270. The orchestrator named the branch; the card's `branch:` says `card/S2F-034-trophy-beaten-push`.
- bin/verify: cloud session (no Chrome), 2026-12-13. Stages run by hand, all passed: `bin/app-map --check`; `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4297 examples, 0 failures, 63 pending); `bin/rubocop` (703 files, no offenses); `bin/lint` (exit 0); `bundle exec brakeman -q --no-pager` (exit 0); `yarn test` (292 passed). Diff gates: `bin/changed-lines-coverage --only ruby` 25/25 lines covered; `bin/tests-accompany-code` ok. None of the touched files is in `config/mutation.yml`. System specs and Playwright are left to `CI gate`.
- SPEC_CLOCK set to utc-midnight, month-end, year-end and leap-day: the job and mailer specs pass under each (38 examples). The job spec freezes time for every example.
- Files: `app/jobs/trophy_beaten_notice_job.rb` (`deliver_push`, `PUSH_TITLE`, `PUSH_URL`, header comment), `app/services/trophy_beaten_notice.rb` (new `TrophyBeatenNotice::Copy`: species, trophy title, measures), `app/mailers/trophy_beaten_mailer.rb` (uses Copy, so there are no longer two copies of the wording), `spec/jobs/trophy_beaten_notice_job_spec.rb` (new "the push (S2F-034)" block), `docs/app_map.yml` (trophies notes).
- Criteria:
  1. "pushes the previous holder with the record and a Trophy Case link" (also "uses pounds and the Heaviest title for a weight record").
  2. "the trophy_beaten opt-out stops the push" and "the global email opt-out does not stop the push".
  3. "one cap covers email and push". Within 24h neither channel sends; after 24h both do.
  4. "push text carries no angler name and no location". It runs the real PushNotifier with a device token and asserts that the SendPushNotificationJob args are exactly `[user_id, title, body, url]`, with no angler name or email and no spot name, city, state, location, address, or raw, rounded or display coordinates.
  - Flag: "sends no push with the flag off for the previous holder".
- For the reviewer: the push is sent after the email in `deliver`, so if the mailer raises, the push is lost too. ApplicationJob drops and reports the error, and the cap is already claimed. This follows the card's "after the email" decision. The push adds no log line, because PushNotifier gives no result to log. `trophy_beaten_notified_at` not being serialized is already covered by S2F-032's `spec/requests/trophy_beaten_notified_at_privacy_spec.rb`. Nothing under `ios/`, `.github` or `config/mutation.yml` was touched.

## Review
- Round 1 (2026-12-13, reviewer): range bf4e7e7..2a12880 (stacked on PR 280 / S2F-033), head 2a12880. `CI gate` on 2a12880: completed, success.

Verdict: approve

No blocking findings.

Checked:
- Criteria 1-4 each have the named example in `spec/jobs/trophy_beaten_notice_job_spec.rb`; criteria 1, 2 (global email opt-out), 3 (second `notify` after 24h) and 4 (real `PushNotifier` + device token, `SendPushNotificationJob` args exactly `[user_id, title, body, url]`) fail without `deliver_push`. Card's AC wording matches the constants and body exactly.
- Opt-out semantics: `trophy_beaten` opt-out returns before the cap claim (no push, no cap used); `email_enrolled: false` only gates `deliver_email`, push still goes and cap is claimed. Flag check for the previous holder precedes everything (spec "sends no push with the flag off").
- Shared cap: one `cap_claimed?` UPDATE gates `deliver`, which runs both channels.
- Privacy: push text is built only from `TrophyBeatenNotice::Copy` (fish name, category, trophy value, previous catch measurement); no spot, place or angler is read. Job args remain ids. No new log fields.
- Copy refactor: `number_with_precision` -> `ActiveSupport::NumberHelper.number_to_rounded` with the same options gives the same output for numeric values; mailer views and `spec/mailers/trophy_beaten_mailer_spec.rb` are untouched and pass, so email text is unchanged.
- Email before push: a raise in `deliver_email` loses the push with the cap claimed. `deliver_later` only enqueues, so the realistic failure is an enqueue error, which ApplicationJob reports; acceptable under the card's "after the email" decision.
- Scope: only the five listed files; nothing under `ios/`, `.github/`, `script/ci/`, `bin/ci-*`, `config/mutation.yml`. `docs/app_map.yml` trophies notes describe email + push truthfully.

Optional:
- `spec/jobs/trophy_beaten_notice_job_spec.rb` "the trophy_beaten opt-out stops the push" and "sends no push with the flag off" are negative tests that would also pass before this change (no push existed); they guard ordering regressions and are fine as companions to the positive tests.
- `docs/app_map.yml:238` one notes line runs past the wrapping width used around it.
- The job's log line still says `channel: 'email'`; a later card could add a push outcome if operations wants it (PushNotifier returns nothing today).

Review-only principles: 1 ok (push text has no coordinates/place, spec asserts raw, rounded and display coords absent); 2 n/a (no signed-out surface); 3 ok (no disabled checks added); 4 n/a (no AzureService); 5 n/a (no forms); 6 n/a (no feed code); 7 n/a (no admin aggregation); 8 n/a (no backfill/migration); 9 ok (positive tests fail without the change; `PushNotifier` stubbed as the card directs, the privacy example runs it for real; the job itself is not stubbed); 10 ok (Block already checked in `record_stands?`; no new way to see content); 11 n/a (no UI); 12 ok (fixture names are fictional; no account details in commits/comments/logs).

## QA
- History: 2026-12-13 QA round 1 on 2a12880: pass.

Head 2a12880 (`claude/s2f-034-trophy-beaten-push`), worktree /home/user/wt/S2F-034. No test commits pushed. Head checks: `CI gate`, `RSpec` (includes changed-lines coverage), `Tests accompany code` and `Changed JS lines are tested` all succeeded. Mutation testing did not run because no touched file is in `config/mutation.yml`. No UI to exercise: the push goes through `PushNotifier`, and `spec/requests/push_delivery_chain_spec.rb` covers the chain past it (passes).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | One push to A: title, body "A 26-inch walleye now holds your Longest Walleye trophy.", url "/trophies" | pass | `spec/jobs/trophy_beaten_notice_job_spec.rb` "pushes the previous holder with the record and a Trophy Case link" (exact args, `.once`, not to the challenger), plus the weight example. These mutations each fail it: title changed, url `/trophies/`, previous measure in the body, push sent to the challenger, `deliver_push` removed |
| 2 | `trophy_beaten` opt-out stops the push; `email_enrolled: false` still pushes and sends no email | pass | "the trophy_beaten opt-out stops the push" fails when the opt-out guard is removed. "the global email opt-out does not stop the push" fails when the push is gated on `email_type_enabled?` |
| 3 | One daily cap for email and push | pass | "one cap covers email and push": within 24h minus 1s, neither channel sends; at 24h, both send. These mutations each fail it: push before the cap claim, push outside the cap, CAP 23h, `<=` changed to `<` |
| 4 | Push text names no angler, spot, city, state or coordinates | pass | "push text carries no angler name and no location" runs the real PushNotifier with a device token. `SendPushNotificationJob` args == `[user_id, title, body, url]`. Injecting the spot city, spot state, a rounded lat, or the holder's display name into the body each fails it |
| flag | Off for the previous holder sends nothing | pass | "sends no push with the flag off for the previous holder" and the S2F-033 flag examples fail when the flag check is removed or moved after the push |

- Unhappy paths: block between the anglers, deleted trophy or catch, trophy under review, reported catch and record no longer standing all return before `deliver` (existing examples; `deliver` covers both channels). A member with no device is a no-op in `PushNotifier` (push chain spec). Signed-out, mobile and `:app` paths do not apply (no route or view).
- Copy helper: changing `TrophyBeatenNotice::Copy` precision to 0 fails the job and mailer specs (2 failures).
- SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: job, mailer and service specs pass under each (58 examples, 0 failures). The job spec freezes time around every example.
- Gate (run as a cloud session): `bin/verify` ran app-map --check (pass), then rspec: 4578 examples. All 281 failures are system specs, and every one is `BrowserStartup::Failed` (ChromeDriver/Chrome version mismatch in this environment). There are 0 non-system failures. The remaining stages were run by hand: `bin/rubocop` (703 files, no offenses), `bin/lint` (exit 0), `bundle exec brakeman -q --no-pager` (exit 0), `yarn test` (292 passed). System specs were not run locally; `RSpec (system)` is green on the head in CI.

Verdict: pass

## Risk
Verdict: auto_merge
Tier: low (11 structural points: +5 jobs_mail, +6 size; 5 files, 221 lines). Scored with `--base bf4e7e7` (stacked on PR 280, S2F-033), head 2a12880. `bin/risk-score` exit 0.
- Changed-line coverage: 100% (25/25 Ruby lines); tier needs 80%. JS: `yarn test:coverage` 100% lines (no JS changed).
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 4297 examples, 0 failures, 63 pending (Azurite not reachable). System specs rely on `CI gate`.
- CI: `CI gate` completed/success on 2a12880; every other check run success (RSpec, RSpec system, Playwright, mutants 1-4/4, Brakeman, RuboCop, gitleaks).
- Hard stops: none. No secrets, schema, ios/ or billing change.
- Gaps: 0. Sanity check: push text carries species and measure only (no angler, spot or coordinates); opt-out checked before the cap claim; shared cap.
History: round 1 (this one).

## Privacy
- 2026-12-13 privacy-auditor at 2a12880 (diff bf4e7e7..2a12880): PASS, 0 findings (species + measurement only; holder not named; ids-only notice job args).

## Conflicts
History: round 1 (2026-12-13, release batch B).

- Batch B chain (2026-12-13): 270 <- origin/main 15f0144; 274 <- new 270; 275 <- new 274; 280 <- new 275; 281 <- new 280. Merge commits only, no rebase, no force-push. No head changes config/mutation.yml or .github/ relative to main.
- Merge: `git merge` new S2F-033 head 59eb8a3 (main 15f0144 + S2F-031/032/036/033) into claude/s2f-034-trophy-beaten-push. No conflicted files. This branch was cut from S2F-033's bf4e7e7; the new input from S2F-033 is its QA commit bd39e2f (mailer spec "rounds a measurement to one decimal", two trophy_beaten unsubscribe request specs). Those still pass against this card's refactor (mailer copy moved to TrophyBeatenNotice::Copy).
- Local checks on this head (everything in the chain): bin/app-map --check OK; bin/rubocop --force-exclusion over the 24 changed Ruby files 0 offenses; `bin/spec-for --no-system` over all 31 files changed vs origin/main: 2324 examples, 0 failures, 63 pending. Playwright/system specs not run locally (CI gate covers them). No bin/verify (cloud session).
- Catch-up: not clean. Old base aff20441215a2679e06169c9fe2bfca13073288a, old head 2a12880, new main 15f014443593c20a35c70fd41a43b2640842e1d0, new head c1ec2f6c4df5c1fee2acca8c5ccb9b8c78412c8f. No conflicts, but main changed email_preferences.rb, its spec, one_click_unsubscribe_spec.rb and app_map.yml (in the card's diff), and the diff now also carries S2F-036's admin files and S2F-033's QA specs.

Verdict: resolved
- CI gate on c1ec2f6: success.

## Release

2026-12-13: batch B (trophy "record beaten" chain), merged with merge commits; merge sha 7814042; final main 78140427714df646fe4181d55cf434307ed8a8f4. Rollback target Heroku v148 (15f014443593c20a35c70fd41a43b2640842e1d0). Status: deploying.

Release verified (release-watcher): Heroku v149 (7814042) released 2026-12-13T22:11:07Z, previous v148 (15f0144); gate run 49170806122 (Post-deploy gate 7814042) success; Sentry watch healthy (ended 2026-12-13T22:43:56Z); monitor.yml no red run after release. Covers batch B. Status: released.
