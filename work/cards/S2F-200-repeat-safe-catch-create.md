---
id: S2F-200
title: Sending the same catch twice logs one fish
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-036             # the work/ideas.md entry this came from
branch: card/S2F-200-repeat-safe-catch-create
depends_on: []
touches_schema: true    # catches.client_uuid, catches.sent_late and one unique index, all additive
ios: false
flag: none              # nothing a person sees changes until S2F-201 sends these parameters; S2F-201 adds the flag
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-167, S2F-184]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 1, conflicts: 0, refine: 0 }
risk: auto_merge/high
pr: 444
---

## Why
An angler on weak signal needs a save that can be tried again without logging the fish twice (I-036, strategy theme 2). A save whose reply is lost looks exactly like one that never arrived, so the phone must name each fish and the server must recognise the name. This card is the server half and ships first, with nothing new on screen. S2F-201 (bite mode) and S2F-203 (catch form) use it.

## Acceptance criteria
There is no e2e test here because no page changes; the browser proof is in S2F-201 and S2F-203.

1. When the same angler sends a catch twice with the same `client_uuid`, in bite mode or the catch form, one catch exists. The second answer names the UUID and says `already_saved`. This holds for two requests at the same moment and for a catch the angler has been suspended since saving. Another angler using the same UUID gets their own catch and learns nothing about the first.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "a repeated uuid logs one catch and answers already_saved (bite mode, form JSON, form HTML)", "two simultaneous requests with one uuid log one catch", "a repeat is confirmed after the poster is suspended", "another angler's uuid is independent"
2. When two different UUIDs for the same species at the same spot arrive within 3 seconds, both fish are logged: private, `logged_via` `bite_mode`, each with its own `caught_at`. A bite-mode request without a UUID still treats that as a double tap and logs one.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "two uuids for one species in the same second log two private catches", "a request without a uuid keeps the three-second double-tap rule"
3. A bite-mode catch with a UUID keeps the `caught_at` it was sent with. A time in the future becomes the server's current time. A time more than 7 days old is refused as `too_old` and nothing is logged. A form catch gets these time rules only when sent with `late=1`; `late=1` also sets `sent_late` and leaves `logged_via` as it would have been.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "keeps the tap time", "a future time becomes now", "exactly 7 days is kept, older is refused as too_old", "a form catch from last year still saves when it is not late", "late=1 marks sent_late and keeps logged_via" · unit: spec/services/client_catch_spec.rb "time rules"
4. Every refused JSON save logs nothing and says why with the status and `error` code in the table below: signed out, stale token, another angler signed in, suspended, spot not owned, unknown species, invalid fields. An angler who has not agreed to the terms is redirected as today, never told the catch was saved.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "refusals" (one example per code, plus "terms not agreed is a redirect with no uuid in it")
5. An angler can take back a bite-mode catch by its UUID: their own catch is deleted and the answer says `removed`. Asking again, or for a UUID that was never saved, also says `removed`. Another angler's catch is never touched.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "undo by uuid removes that catch, not the newest", "undo by uuid can be repeated", "undo by uuid never touches another angler's catch"
6. The migration adds both columns and the index without changing any existing row, can be reversed and can be run twice. Requests without a UUID are answered exactly as before on the web and in the iOS app.
   Verify: unit: spec/migrations/add_client_uuid_and_sent_late_to_catches_spec.rb "adds the columns and unique index, reverses, reruns" · integration: spec/requests/bite_mode_spec.rb, spec/requests/catches_spec.rb (existing examples stay green unedited), spec/upgrade_path/verify_data_spec.rb

## Design decisions
- **Migration**, one file: `client_uuid` (`:uuid`, nullable, no default) and `sent_late` (`:boolean, default: false, null: false`), in `with_lock_retries` with `if_not_exists:`. Then `build_unique_index :catches, %i[user_id client_uuid], name: 'index_catches_on_user_id_and_client_uuid'`; its required block has nothing to clean, because every value is NULL. Follow `add_want_to_try_to_spots` and the migration skill (`DbIntegrity::SafeConstraints`, `disable_ddl_transaction!`). No backfill. The `uuid` type makes two spellings of one UUID equal.
- **Answers.** JSON is a new format on the existing routes; add no route. Success: `{ "client_uuid": "...", "result": "saved" | "already_saved" | "removed" }`. Bite-mode answers also carry `tally_html` (the `bite_mode/_tally` partial for the `spot_id` and `since` sent) when that spot is still the angler's. Refusals: `{ "client_uuid": "...", "error": "<code>" }`, plus `messages` for `invalid`.

  | Case | Status | `error` |
  | --- | --- | --- |
  | not signed in | 401 | Devise's own body |
  | stale CSRF token | 422 | `stale_token` |
  | `angler_id` is not the signed-in angler | 409 | `other_angler` |
  | poster suspended | 403 | `suspended` |
  | spot not one of the angler's | 404 | `spot_gone` |
  | species does not exist | 404 | `species_gone` |
  | caught more than 7 days ago | 422 | `too_old` |
  | validation failed, unreadable time, or missing or malformed UUID | 422 | `invalid` |

- **Parameters** are top level: `client_uuid`, `angler_id`, `late`. Bite mode adds `caught_at` (ISO 8601; missing means now) to its existing `spot_id`, `fish_id`, `bait`, `since`. The form keeps its fields in `catch[...]`. Never add `client_uuid`, `sent_late` or `logged_via` to `catch_params`; the controller sets them.
- **`angler_id` is required on every JSON request** and compared with `current_user.id`. Without it, a tab left open by angler A could save A's catch into B's logbook after B signs in; the iOS app accepts requests without a matching CSRF token.
- **Order of checks** for a request with a UUID: signed in, terms, CSRF, `angler_id`, then "is this UUID already saved?" and only then suspension, spot, species and time. So a catch that landed is always confirmed. Also rescue `ActiveRecord::RecordNotUnique` outside the save's transaction and answer `already_saved`.
- **Spot check on the form.** `catch_params` blanks a spot the angler does not own, and a catch without a spot is valid. So JSON must compare the submitted `spot_id` first and refuse with `spot_gone`; otherwise the fish would be saved with no spot. HTML and Turbo requests keep today's behaviour.
- **Form over HTML or Turbo:** a valid `client_uuid` is saved with the catch, and a malformed one is ignored. A repeat goes to the logbook through the usual success response with the notice "This catch was already saved. Open it to make changes."
- **Bite mode reads a UUID on JSON requests only.** With a valid UUID it skips `BiteModeSession#duplicate?` and `require_bite_mode`, so turning `bite_mode` off cannot strand a fish. JSON is answered as JSON in the iOS app too, not with the redirect.
- **Undo by UUID** is the existing `DELETE /catches/bite/last` as JSON with `client_uuid`. It looks only among `current_user`'s `bite_mode` catches and needs no owned spot.
- Put the shared rules (UUID format, lookup, time rules) in `app/services/client_catch.rb`. The controllers stay thin.
- Judge: requiring `angler_id` on every JSON save is right. It is the angler's own id, sent only to our server, and it stops one angler's fish landing in another's logbook.
- Judge: a late catch over 7 days old is refused (`too_old`), never saved with a changed time. S2F-202 keeps its species and time on the phone so it can be logged by hand.
- Judge: a JSON save has the same side effects as today's save. It calls `WantToTry.clear_for_catch!`, and bite mode's `tally_html` carries today's `last_action` line ("Logged Largemouth Bass. First catch at a spot from your list!", "Removed the last catch."). The existing journey "want to try: the first bite-mode fish at a listed spot clears it" needs both once S2F-201 uses JSON. An `already_saved` answer repeats no side effect. Add an example for each to the request spec.
- Judge: Rails checks the CSRF token before `authenticate_user!`, so an expired session reaches `session_expired` first. For JSON, answer 401 there when nobody is signed in and 422 `stale_token` when somebody is. Do not move or skip the CSRF check. Run the "signed out" and "stale token" refusal examples with forgery protection on, and show that a stale token leaves the current session signed in.
- Judge: write the migration as `def up` / `def down`. `bin/risk-score` ignores `remove_column` only inside a `def down`.

## Out of scope
- Any page, JavaScript or flag change (S2F-201 onward), and the admin count (S2F-204).
- Changing the double-tap rule for requests without a UUID.
- Remembering UUIDs of deleted catches. A catch deleted from the logbook while its phone still holds an unconfirmed copy can come back once; accepted as very rare.

## Notes for the developer
- Files: `bite_mode_controller.rb`, `catches_controller.rb`, `application_controller.rb` (`block_suspended_poster` and `session_expired` need a JSON answer; today they raise an unknown format or send an empty 422), `app/models/catch.rb`, the migration, `db/schema.rb`, `script/upgrade_path/verify_data.rb` (`NEW_COLUMNS`), `docs/app_map.yml`.
- CSRF is off in most specs; see `spec/requests/native_stale_csrf_spec.rb` for how to turn it on.
- PR 440 (S2F-160, 161, 162, 167) edits `CatchesController#create` and moves its success answer to `respond_with_saved_cards`. Whichever merges second rebases; the JSON answer must not go through that method. PRs 422 and 441 (S2F-184) edit `application_controller.rb`.
- No open PR adds a new migration. PR 437 still lists `add_share_recheck_done_at_to_users`, but it is already on `main`.
- Release this before S2F-201. The release before this one saves a JSON bite-mode request and then fails to answer it, so a phone would send the fish again.
- Invariants: own-spot rule, `ensure_eula!`, bite-mode catches private, no coordinates or spot names in any JSON (`tally_html` has neither), prosopite.

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/444, head `ee64f793c7cb0c1076aeeb110b9dc67438995dd8`

Checks (2026-12-23, local): `bin/verify --fast` passed (2887 examples, 0 failures, 63 pending), `bin/lint` passed, `bin/rubocop` clean on all files, `bundle exec brakeman` no warnings, `bin/tests-accompany-code` ok, `bin/migration-guard` pass (1 migration), `bin/changed-lines-coverage --only ruby` 118/118 lines and 50/50 branch arms. The three new spec files pass with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day. No system specs or Playwright were run here.
`CI gate` on that head: green (Playwright and system specs included), 2026-12-23.
`bin/e2e`: not run and no e2e spec added; the card says no page changes.

Red first (run before any app code existed; committed alone as `37490c5`). Command: `bin/rspec spec/requests/catch_client_uuid_spec.rb spec/migrations/add_client_uuid_and_sent_late_to_catches_spec.rb spec/upgrade_path/verify_data_spec.rb` gave 87 examples, 73 failures; `bin/rspec spec/services/client_catch_spec.rb` could not load.
- `client_catch_spec.rb` (all, "time rules" included): `NameError: uninitialized constant ClientCatch`
- "a repeated uuid logs one catch...": bite mode and form JSON: `expected ... :ok (200) but it was :not_acceptable (406)`; form HTML: `undefined method 'client_uuid' for an instance of Catch`; iOS app form: `expected Catch.count not to have changed, but did change from 1 to 2`
- "two simultaneous requests with one uuid log one catch": `uninitialized constant ClientCatch`
- "a repeat is confirmed after the poster is suspended": `expected 200 but it was 401`
- "another angler's uuid is independent": `undefined method 'client_uuid=' for an instance of Catch`
- "two uuids for one species in the same second...": `expected 200 but it was 401`
- "a request without a uuid keeps the three-second double-tap rule": `expected Catch.count to have changed by 1, but was changed by 0`. The rule itself already existed; it failed because the JSON save before it did not work.
- "keeps the tap time", "exactly 7 days...", "a form catch from last year...": `expected 200 but it was 406`
- "a future time becomes now": `expected 2 times, got 1`
- "late=1 marks sent_late...": `PG::UndefinedColumn: column "sent_late" does not exist`
- refusals: signed out `expected 401 but it was 422`; stale token, spot_gone and species_gone `expected "application/json" got "text/html"`; other_angler `expected 409 but it was 406`; suspended `expected 403 but it was 404`; invalid fields `MissingTemplate catches/new`; unreadable time and bad uuid `expected 422 but it was 406`; terms `undefined method 'client_uuid='`
- undo by uuid: "removes that catch, not the newest" `expected 200 but it was 401`; "can be repeated" and "never touches another angler's catch" `undefined method 'client_uuid='`
- migration: `db/migrate/*_add_client_uuid_and_sent_late_to_catches.rb is missing`
- `verify_data_spec.rb`: `catches: unexpected new column(s) client_uuid, sent_late`

Some examples were added after the code, to close gaps found by mutation testing: "a suspended poster using a page form...", "asks no page for angler_id...", and the empty `catch` case. They were not seen red.

Files: migration `20261223100000_add_client_uuid_and_sent_late_to_catches.rb`, `db/schema.rb`, `app/services/client_catch.rb`, `app/controllers/concerns/client_catch_answers.rb`, `app/controllers/concerns/catch_form_from_phone.rb`, `bite_mode_controller.rb`, `catches_controller.rb`, `script/upgrade_path/verify_data.rb`, `docs/app_map.yml`, and specs.

For the reviewer:
1. `application_controller.rb` is not changed, although the notes name it. The JSON answers for a stale token (401 or 422 `stale_token`) and a suspended poster override `session_expired` and `block_suspended_poster` in `ClientCatchAnswers`, so they apply only to the two catch controllers. `expired_session_spec.rb` pins an empty 422 for a JSON like, and a global change would have needed that example edited. It also avoids a conflict with PRs 422 and 441.
2. Answers name the UUID in lower case, whatever case was sent, and `null` when it was missing or malformed. S2F-201 should compare lower case (`crypto.randomUUID()` already is).
3. `late=1` is read on JSON only. On a page form it is ignored and the form behaves as today.
4. A JSON form save with `late=1` and no `caught_at` is `invalid`, not "now". Only bite mode treats a missing time as now.
5. A JSON form save does not set the "first catch" next-step flash: a background send has no page to show it on.
6. `lookup_indexes_and_lock_timeouts_spec.rb` returned a pooled connection still pointing at its dropped scratch schema, which broke the new two-connection spec when both ran in one process. Its cleanup is fixed; no assertion changed.
7. I did not add the new files to `config/mutation.yml`: that file and its workflow are the loop's own gates (`gate_integrity`). I ran the mutation runner on them and on `bite_mode_controller.rb` locally with a temporary config, then reverted it. The first run left 9 survivors, and 6 of them were gaps the added examples now close. On the final head 3 of 136 mutants survive: `refusal.code` in the body (the error renders as its code anyway), the memoized `bait`, and `flash.now` in `bite_not_found` (the last two are in code this card did not change). Scott may want these files added as subjects.

## Review
Verdict: approve

Reviewed `git diff 0ff5c11afec389cd91448462351b8692e28a04f9 ee64f793c7cb0c1076aeeb110b9dc67438995dd8` in full on 2026-12-23 (round 1). `CI gate` on `ee64f793` is success.

Findings: none.

What I ran:
- The card's specs plus `bite_mode_spec`, `bite_mode_qa_spec`, `catches_spec`, the CSRF and expired-session specs and `spec/routing`: 1442 examples, 0 failures.
- A throwaway probe of odd times, ids and UUIDs on both JSON routes (see Optional 1 and 2).
- Not run by me: the failing-tests commit `37490c5` on its own. The history does show the specs committed before the code, and later edits to them only tighten or reload.

Cleanup change in `spec/migrations/lookup_indexes_and_lock_timeouts_spec.rb`: weakens nothing. No example, assertion or stub changed; the second connection now gets back the search path it had, not the scratch schema's. Run with `catch_client_uuid_spec.rb` over seeds 1 to 6, the old cleanup fails at seed 3 (`relation "users" does not exist`) and the new one passes all six.

Developer's departures, all accepted: the JSON answers for a stale token and a suspended poster sit in `ClientCatchAnswers`, not `ApplicationController` (card behaviour met, and `expired_session_spec.rb` stays unedited); `late=1` is read on JSON only. The three examples added after the code came with no app code and are disclosed.

Optional:
1. `app/controllers/concerns/catch_form_from_phone.rb:49`: a JSON form save without `late=1` keeps Rails' lenient time parsing, as the page form does. Most unreadable times are `invalid`, but "junk" is read as June and saved as 1 June. S2F-203 should always send ISO 8601.
2. A null byte in `bait` or `notes`, a photo that is not a file, or a year like 999999 raises (a 500) on the JSON routes instead of `invalid`. Nothing is logged. S2F-201 and S2F-203 should treat a 5xx as "not confirmed" and must not retry it for ever.

Review-only principles: 1 ok, 2 n/a, 3 n/a (no disabled check added), 4 n/a, 5 ok (page forms keep their stream answers; the new handlers answer JSON or the usual success), 6 n/a, 7 n/a, 8 ok (no backfill; the migration changes no rows), 9 ok (the lookup stub in the race spec only times the two requests, the real lookup runs), 10 ok (only the angler's own catches; bite mode stays private), 11 n/a (no UI), 12 ok

## Migrations
Verdict: pass

Head `ee64f793c7cb0c1076aeeb110b9dc67438995dd8`, checked 2026-12-23 in a detached worktree. One new migration: `db/migrate/20261223100000_add_client_uuid_and_sent_late_to_catches.rb`.

Script: `bin/migration-guard --base origin/main`: exit 0, "Migration guard: pass (1 migration(s))", no findings.

Own findings: none. Additive only (nullable `client_uuid`, `sent_late` with a constant default and NOT NULL, one unique index), so `main`'s code can read and insert against the new schema, also after a code rollback. ALTERs use `with_lock_retries` and `if_not_exists:`; the index is built concurrently and an INVALID leftover is rebuilt; no backfill.

Note, not a finding: prepared statements are on (seen in the test env; `config/database.yml` does not turn them off), so between release phase and restart an old dyno can see "cached plan must not change result type" on `catches`. Rails retries outside a transaction; inside one that request can fail once. This applies to any added column. Not reproduced here.

Round trip on `spot2fish_guard_s2f_200`:
- create, load `main`'s schema: ok
- `db:migrate`: ok
- `schema:dump` against committed `db/schema.rb`: no diff
- `db:rollback STEP=1`: ok
- rolled-back schema against `main`'s: no diff
- re-apply: ok, no diff
- re-run with the version row deleted (everything present; index missing; `sent_late` also missing): ok each time, index valid, no diff
- database dropped, `db/schema.rb` restored, worktree removed
Not run here: the upgrade-path and rollback-safety workflows (`CI gate` on this head is recorded green under Dev and Review).

History: 2026-12-23 pass at ee64f793 (first run).

## QA
Verdict: pass

Round 1, 2026-12-23. Tested `ee64f793`; I then pushed one test-only commit, so the head is now `082e99a4665a72513f05aa47f5d471d10f28e016` (**re-score risk on it**). `CI gate` is green on both.

Unless another file is named, the examples are in `spec/requests/catch_client_uuid_spec.rb`. "Live" is curl against a real Puma on a scratch database, signed in as qa-angler, with CSRF on.

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass | The named examples pass, including the race on two real connections. Live: 6 requests at once with one UUID gave 1 `saved`, 5 `already_saved` and 1 row; the form with the same UUID gave `already_saved`. Added: "a repeat sent after the 7-day limit is still confirmed, not refused as too_old", "a co-owner of the spot logs their own fish there, even with the same uuid" |
| 2 | pass | "two uuids for one species in the same second log two private catches", "a request without a uuid keeps the three-second double-tap rule" |
| 3 | pass | The "times" examples and "time rules" in `spec/services/client_catch_spec.rb`; changing the 7-day comparison from `<` to `<=` fails both files |
| 4 | pass | The "refusals" examples, one or more per code. Live: 401 signed out, 422 `stale_token`, 409 `other_angler`, nothing logged. Added: "a refused save leaves the mark" (Want to try). Two odd inputs are in the notes below |
| 5 | pass | The "undo by uuid" examples. Live: `removed`, row gone, `removed` again |
| 6 | pass | `spec/migrations/add_client_uuid_and_sent_late_to_catches_spec.rb` (up twice, down twice, up; rows unchanged). `bite_mode_spec.rb` and `catches_spec.rb` pass and are not in the diff. `verify_data_spec.rb` passes. CI "Deployed schema migrates to this commit" and "Old release on the new schema" are green |

- **Also added:** "a photo sent as JSON is kept and moderated once". All four new examples cover existing behaviour and passed first time.
- **Would the tests notice a fault?** I broke the app code in 7 ways, one at a time, then restored it: order of checks for an old repeat, 7-day boundary, lookup not limited to the angler, `angler_id` not compared, undo takes the newest, no rescue for the race, Want to try not cleared. Each failed at least one example. Only the new 7-day example caught the first.
- **Clock:** the request spec with my examples passes at `utc-midnight`, `month-end`, `year-end` and `leap-day`; so did the card's other specs, `bite_mode_spec.rb` and `catches_spec.rb` before my commit.
- **Gates:** `bin/verify --fast` passed (2891 examples, 0 failures, 63 pending). `bin/spec-for --no-system` over the five app files passed (529 examples). No changed file is in `config/mutation.yml`, so `bin/mutation-test` does not apply. System specs and Playwright ran in CI only.
- **Not applicable:** flag (none), iOS native pass (`ios: false`; JSON with the iOS user agent is covered), screenshots and mobile width (no page changes).

Notes for S2F-201 and S2F-203, not blocking (I reproduced the first two, which the reviewer also listed):
1. A null byte in `bait` or `notes`, or a `photo` that is not a file, raises (a 500) instead of `invalid`. Nothing is logged. The phone must not retry a 5xx for ever.
2. A JSON form save without `late=1` reads the time "junk" as 1 June and saves it, as the page form's lenient parsing does. Send ISO 8601.
3. Send `Accept: application/json`. A bite-mode request with only a JSON `Content-Type` got a 303 HTML redirect, and on that path the UUID is ignored.

History: round 1 pass (2026-12-23).

## Privacy
- 2026-12-23 privacy-auditor on ee64f793: no findings (0 high, 0 medium, 0 low). Spots only via current_user.spots; uuid lookup and undo scoped to current_user.catches; answers and logs carry no coordinates or spot names. The QA commit 082e99a4 is spec-only, so this carries over.


## Risk
Verdict: auto_merge

Head `c981e4bc20d3d3faa082f1a2ab3b8c52c78cb201` against `origin/main` `0ff5c11afec389cd91448462351b8692e28a04f9`, scored 2026-12-23. `bin/risk-score` exit 0; JSON in `/home/user/wt/S2F-200/tmp/risk-S2F-200.json`.

- Tier: **high**, 55 structural points: +20 auth (`catch_form_from_phone.rb`, `client_catch_answers.rb`), +15 schema (migration, `db/schema.rb`), +20 size (18 files, 1611 lines).
- Changed-line coverage: **100.0% (118/118)**; high needs 95%. No uncovered lines.
- Gaps: none. The four from round 1 are closed; the commit since `082e99a4` changes only specs and the spec list in `docs/app_map.yml`, and only adds lines. `bin/app-map --check` passes.
- Hard stops: none.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` gave 6396 examples, 0 failures, 63 pending (seed 34640). System specs were not run here; they and Playwright are proven by CI.
- CI on the head: `CI gate` success; RSpec (system), Playwright e2e and the other check runs that ran are success (the rest are skipped "Already passed on its pull request?" jobs).

No raise. The round 1 read of the app code still holds, as it is unchanged: JSON bite mode skips the `bite_mode` flag, as the card decides, and still requires sign-in, terms, `angler_id`, an owned spot and the suspension check; UUID lookup and undo are scoped to `current_user.catches`; answers carry no coordinates or spot names. The 500s on odd input noted under Review and QA log nothing.

History: round 1 more_tests/high at 082e99a4 (4 spec-file gaps); round 2 auto_merge/high at c981e4bc.

## Tests
Round 1, 2026-12-23. All four gaps in `## Risk` are closed in one commit, head `c981e4bc20d3d3faa082f1a2ab3b8c52c78cb201`. It changes only files under `spec/` and the spec list in `docs/app_map.yml`; no existing example was edited. No bugs found. `CI gate` on this head was not awaited.

| Gap | Added |
| --- | --- |
| 1 | `spec/controllers/concerns/catch_form_from_phone_spec.rb`, 9 examples: a public or shared spot of someone else, a missing species, no catch fields, a repeat, `late=1`, and an edit that carries a saved UUID |
| 2 | `spec/controllers/concerns/client_catch_answers_spec.rb`, on a small controller of its own: the status of each code, `other_angler`, missing or malformed UUID, suspension, and `RecordNotUnique` confirmed or raised again |
| 3 | `spec/requests/bite_mode_spec.rb`, 2 examples: a page's `client_uuid` is ignored; with `bite_mode` off it still gets a 404 |
| 4 | `spec/requests/catches_spec.rb`, 2 examples: a page form stores the UUID and a repeat changes nothing; two forms without one log two catches |

**Proven to fail without the change** (app files put back to `origin/main`, then restored):
- `client_catch_answers_spec.rb` cannot load (`uninitialized constant ClientCatchAnswers`), so its examples were not seen failing one by one.
- 8 of the 9 in `catch_form_from_phone_spec.rb`, and the UUID example in `catches_spec.rb`, fail.
- The other 4 (the edit, both bite-mode examples, the two forms without a UUID) pass on `main` too: they pin behaviour that must not change.

**Injected faults:** 8 single faults in the new code, one at a time, each failed at least one new example. They include the edit and both bite-mode examples. "Two forms without a UUID" is the only one of those 4 never seen failing.

**Runs:** the four files pass (222 examples), also at `utc-midnight`, `month-end`, `year-end` and `leap-day`. `bin/spec-for --no-system` over the five app files: 559 examples, 0 failures, and 20 Vitest tests. Rubocop on the four files, `bin/test-hygiene` and `bin/app-map --check` are clean. System specs were not run here.

`bin/risk-score` (exit 0): `Risk: auto_merge  (tier high, 55 structural points, 18 files, 1611 lines)`, changed-line coverage 100.0% (118/118).

History: round 1, 4 gaps closed.

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: approve (with the Judge: lines above; the developer follows them)

## Release
- 2026-12-23 before the merge: live is Heroku v283 (a config release), commit `0ff5c11afec389cd91448462351b8692e28a04f9`; this is the rollback target. Releaser re-checked head `c981e4bc`: `CI gate` and `Rollback safety` success, hard stops none, slot free, spec-only commits since `ee64f793`.
- 2026-12-23 releaser: squash-merged PR 444 (head `c981e4bc`, sha pinned) as `a428f581ff10d94a1732c5f203a20c28b4373772`. Heroku release, gate and Sentry watch are with the release-watcher.
- 2026-12-23 release-watcher: merge `a428f581ff10d94a1732c5f203a20c28b4373772` released as Heroku v284 at 09:31:49Z (previous v283, `0ff5c11a`).
- Gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51298774479 success (first attempt, started by the deployment).
- Sentry watch, all with `--since 2026-12-23T09:31:49Z`: healthy, 5 checks, ended 09:41:10Z; second window cut off by the shell time limit with no verdict (ended 09:51Z); healthy, 5 checks, ended 09:59:15Z; healthy, 3 checks, ended 10:03:41Z. No regression reasons. The later windows re-read everything since release and cover past the 30 minutes.
- Latest `monitor.yml` run is from 2026-12-22, before this release (success). No config release from the flag rollout job had appeared by 10:03Z (v284 current).
- Nothing undone; no fix idea.
- Status: released
