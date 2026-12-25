---
id: S2F-205
title: A catch you deleted stays deleted when your phone sends it again
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-162             # also covers I-156
branch: card/S2F-205-deleted-catch-stays-deleted
depends_on: [S2F-200]   # released; does not wait for S2F-201 to S2F-203
touches_schema: true    # one new, empty table; no existing table changes
ios: false
flag: none              # no page changes; the phone queue that resends is behind offline_catch_queue (S2F-201)
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-167, S2F-182, S2F-201]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, spot-privacy, test]
attempts: { review: 1, qa: 0, tests: 1, conflicts: 1, refine: 0 }
risk: auto_merge/high
pr: 461
---

## Why
With the offline queue on, a fish can be saved while its answer is lost. If the angler then deletes it, the phone sends it again and the server logs it a second time, because it knows a `client_uuid` only while its catch exists (I-162). QA saw this on S2F-201: 4 of 4 on one phone with every reply dropped, 2 of 2 with the delete made on another device. After S2F-203 a deleted catch marked shared could come back shared. The same gap lets a save that is stuck in the network land after its own undo (I-156).

Deleting is the angler's choice and a resend is automatic, so the delete wins. This replaces the "accepted as very rare" line in S2F-200's Out of scope. It must be released before `offline_catch_queue` goes on for anyone, admins included.

## Acceptance criteria
There is no e2e test because no page changes. The phone side has its journeys in S2F-201 and S2F-203.

1. When a catch that has a `client_uuid` was deleted, sending that UUID again logs nothing. This holds for a delete from the logbook, both bite-mode undos (by UUID, and the page's "Undo last") and an admin's removal of a reported catch. Bite mode and form JSON answer `already_saved`, with nothing that says the catch was deleted. They do so even if the angler is now suspended or the spot, species or time sent is no longer valid. A page form that repeats the UUID gets the notice in Design decisions and no catch card, on the web (HTML and Turbo) and in the iOS app.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "a deleted catch stays deleted" (one example per way of deleting, each resent as bite mode and form JSON), "a deleted uuid is confirmed before suspension, spot, species and time", "a page form that repeats a deleted uuid shows the deleted notice and no card" (HTML, Turbo, iOS)
2. When an undo by UUID arrives before its create, the late create logs nothing and answers `already_saved`. At the same moment, on two real connections: an undo and its create leave no catch, whichever goes first; a delete and a resend leave no catch, also when the resend asked "is it saved?" before the first copy was saved and deleted. An undo that names a catch logged with the form still answers `removed`, leaves that catch alone and remembers nothing.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "an undo that arrives first stops the late create", "undo and create at the same moment leave no catch" (both orders), "delete and resend at the same moment leave no catch", "undo of a form catch's uuid remembers nothing"
3. Real fish are still saved: a new UUID with the same species, spot and time as a deleted catch; the same UUID from another angler, also when that other angler undid or deleted theirs. Without a UUID, saving, deleting and undoing work as today and remember nothing.
   Verify: integration: spec/requests/catch_client_uuid_spec.rb "a new uuid for the same fish is saved after a delete", "another angler's deleted uuid is independent", "a catch without a uuid is deleted without a record" · existing examples in spec/requests/bite_mode_spec.rb and spec/requests/catches_spec.rb stay green unedited
4. A deleted UUID is remembered for 8 days (`ClientCatch::MAX_AGE` plus a day) and removed by a daily task after that. A bite-mode fish deleted right after it was caught is still `already_saved` when sent exactly 7 days later with the task run in between. Once its record is gone, it is refused as `too_old`. Nothing is logged either time.
   Verify: unit: spec/models/deleted_catch_uuid_spec.rb "prune! keeps a record exactly 8 days old and deletes one a second older" · integration: spec/config/recurring_tasks_spec.rb "prunes deleted catch uuids every day, keeping the retention window", spec/requests/catch_client_uuid_spec.rb "a deleted uuid never comes back, before or after the prune"
5. Deleting an account that has catches with UUIDs and remembered UUIDs succeeds and leaves no remembered UUID of that angler. No record is written while the account is being deleted. Other anglers' records stay.
   Verify: integration: spec/requests/account_deletion_spec.rb "removes remembered catch uuids and writes none" (also checks that no INSERT into the table was sent) · unit: spec/models/catch_spec.rb "remembers its uuid when destroyed, but not when its angler is"
6. A record holds only the angler's id, the UUID and the time of deletion, once per angler and UUID. The UUID appears in no log line, Sentry event or admin page. The migration creates one empty table, can be reversed and can be run twice.
   Verify: unit: spec/migrations/create_deleted_catch_uuids_spec.rb "creates the table with its keys, reverses, reruns", spec/models/deleted_catch_uuid_spec.rb "holds only the angler, the uuid and the time", "remembering twice keeps one record", spec/initializers/filter_parameter_logging_spec.rb "hides a catch's client_uuid", spec/upgrade_path/verify_data_spec.rb (the new table is allowed and must be empty) · integration: spec/sentry/request_reporting_spec.rb "an error while saving or undoing a named catch carries no client_uuid"

## Design decisions
- **Table** `deleted_catch_uuids`, model `DeletedCatchUuid`: `user_id` (not null, foreign key to `users` with `on_delete: :cascade`), `client_uuid` (`:uuid`, not null), `deleted_at` (not null), and a unique index on `[user_id, client_uuid]`. No `created_at`/`updated_at`, catch id, spot, species or reason. No index on `deleted_at`: the table stays small. Follow `CreateSpotReports`: `def up`/`def down`, `disable_ddl_transaction!`, `with_lock_retries`, `if_not_exists:`/`if_exists:`. `bin/risk-score` ignores `drop_table` only inside `def down`.
- **A soft-deleted catch is not an option** (judge): it would keep what the angler deleted.
- **Writing on delete:** an `after_destroy` callback on `Catch`, in the same transaction, when `client_uuid` is present and `destroyed_by_association` is nil. `User` is the only model that destroys catches through `dependent:` (`Spot` nullifies them), so this skips account deletion and covers every other delete. Add no association to `User`; the foreign key removes the rows.
- **Remembering twice** must not fail a delete: use `find_or_create_by!`. The first time stays.
- **Order of checks** for a create with a UUID: live catch, then deleted record, then suspension, spot, species and time. Always look for the live catch first: a delete commits the missing catch and its record together, so the other order can miss both.
- **Same moment:** saving a catch with a UUID, and the undo by UUID, each run in a transaction that first takes `pg_advisory_xact_lock` for that angler and UUID. Under the lock the create repeats both checks (live, then deleted) before it saves. The undo deletes the bite-mode catch, or remembers the UUID if the angler has no live catch with it. The callback must not take the lock: the undo takes the lock and then the catch row, so a logbook delete taking them the other way round could deadlock. Requests without a UUID take no lock. Keep the `RecordNotUnique` rescue.
- **Nothing in Sentry:** SQL text goes into Sentry spans and breadcrumbs, but bound values do not. So don't use `insert_all`/`upsert`, which write the UUID into the SQL. Give the lock an integer computed in Ruby from a digest of the angler id and UUID, never the UUID itself.
- Add `/\Aclient_uuid\z/` to `config/initializers/filter_parameter_logging.rb`. The app's own log lines carry no parameters, but Sentry's controller breadcrumbs do (I-159), and a resend or undo carries the UUID there.
- **Page form notice:** "This catch was deleted, so it was not logged again. To log it, start a new catch." It goes through the usual success response to the logbook. The Turbo answer must not render `create.turbo_stream.erb` as it is, because that prepends `@catch`; show the notice and close the form. "This catch was already saved. Open it to make changes." stays for a live catch.
- A resend of a deleted catch has no side effects: no "Want to try" clearing, personal best, trophy or photo moderation. Bite mode's `tally_html` has no "Logged ..." line.
- **Prune:** `DeletedCatchUuid.prune!`, like `ThrottleLog.prune!`, with `KEEP_FOR = ClientCatch::MAX_AGE + 1.day`. Call it from `config/recurring.yml` every day, at a minute no other task uses. No rake task.
- Put the shared rules (the lock, both checks, remembering) in `app/services/client_catch.rb`; the controllers stay thin. Add no route, JSON field or error code.
- Do not edit `docs/feature_flags.yml`.
- Judge: the advisory lock is accepted. An undo that finds nothing has no row to lock, and a unique index on either table cannot see the other, so without it an undo and its create can both succeed. Locking the `users` row instead would hold up the angler's other saves. Keep it to creates and undos that carry a UUID, taken first in the transaction, and released before anything is rendered.
- Judge: the two checks under the lock must bypass Rails' query cache (`uncached`). The same request already asked both questions before the lock, and a repeated SELECT is answered from the cache, so the repeat would see the old "no" and save the deleted catch. The "delete and resend at the same moment" example must ask before the first copy is saved and deleted, and fail when `uncached` is taken out. The undo and create examples must fail when the lock is taken out. Record both in `## Dev`.
- Judge: filtering `client_uuid` is accepted, with the anchored pattern only. It is needed for criterion 6 and does not settle I-159, which stays open for the other parameters.
- Judge: the separate notice for a deleted form catch and its wording are accepted as written. "Already saved. Open it" would send the angler to a catch that isn't there. It also fits a catch an admin removed. JSON answers never say it.
- Judge: `flag: none` stands. No page sends a `client_uuid` yet, so nobody can see the notice until S2F-203, which is behind `offline_catch_queue`.
- Judge: the three limits under Out of scope are accepted. Each needs a resend more than 8 days after the delete, plus a request our phone code does not send or a clock more than a day fast. Don't lengthen the 8 days or add checks for them.

## Out of scope
- Anything on the phone or on a page (S2F-202, S2F-203).
- Catches deleted before this release: their UUIDs were never kept, and no backfill is possible. No page sends UUIDs yet.
- A resend more than 8 days after the delete that has no time limit of its own: a form catch sent without `late=1`, or a bite-mode request without `caught_at`. The phone's sender always sends `caught_at`, and S2F-203 sends waiting form catches with `late=1`.
- A phone clock more than a day fast. The server turns a future time into now, so such a fish passes the 7-day limit for longer than 8 days.
- The other parameters in Sentry breadcrumbs (I-159), and turning any flag on.

## Notes for the developer
- Files: `app/services/client_catch.rb`, `app/controllers/concerns/client_catch_answers.rb` (`confirm_saved_catch`; also update its order-of-checks comment), `app/controllers/concerns/catch_form_from_phone.rb` (`create_from_phone`, `answer_already_saved`), `app/controllers/catches_controller.rb` (`create`), `app/controllers/bite_mode_controller.rb` (`create_named_by_phone`, `undo_named_by_phone`), `app/models/catch.rb`, the new model and migration, `db/schema.rb`, `config/recurring.yml`, `config/initializers/filter_parameter_logging.rb`, `docs/app_map.yml`.
- `script/upgrade_path/verify_data.rb` refuses unknown tables: add `deleted_catch_uuids` to `NEW_TABLE`.
- Concurrency specs: copy "at the same moment" in `catch_client_uuid_spec.rb` (`:without_transaction`, two signed-in sessions, a barrier on `ClientCatch.find`). That spec stubs `ClientCatch.find` and expects one `saved` and one `already_saved`, so keep `find` as the live lookup, used under the lock too. Give threads a timeout, so a deadlock fails instead of hanging.
- The page's "Undo last" destroys the newest session catch, which may have a UUID; the callback covers it.
- PR 440 (S2F-160, 161, 162, 167) edits `catches_controller.rb`, `catch_form_from_phone.rb` and `catch_client_uuid_spec.rb`, and changes the page form's success answer. PR 419 (S2F-182) edits `user.rb` and `account_deletion_spec.rb`; this card needs no change to `user.rb`. PR 446 (S2F-201) shares `docs/app_map.yml`. Whichever merges second rebases.
- Invariants: `ensure_eula!` and the `angler_id` check still come first; lookups always go through the signed-in angler; no coordinates or spot names in any answer; prosopite. Privacy audit required (`/privacy-audit`).

## Log
- 2026-12-24 refiner: created from I-162 and I-156, per the judge's ruling of 2026-12-24
- 2026-12-24 judge: approve (with the Judge: lines above; the developer follows them)

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/461 (head `cc6a6a16`, base `f7c7a08f`)

Quick checks, 2026-12-24: `bin/verify --fast` passed (3300 examples, 0 failures), `bin/lint` passed, `bin/tests-accompany-code` passed, `bin/test-hygiene` clean, brakeman 0 warnings, `bin/changed-lines-coverage --only ruby` 56 of 56 lines and 24 of 24 arms. The new and edited spec files (all but the parameter filter and upgrade-path ones) also pass with `SPEC_CLOCK` at `utc-midnight`, `month-end`, `year-end` and `leap-day`; the "same moment" examples passed 6 runs in a row. No JavaScript change, so no `yarn test:coverage`. `bin/e2e`: nothing added, no page changes.
`CI gate`: green on `cc6a6a16`

**Proof of failure (judge)**, `bin/rspec spec/requests/catch_client_uuid_spec.rb -e "same moment"` with `in_turn` edited, then restored (run on `98ea3f29`, which had 7 such examples; there are 8 now):
- `uncached` taken out: 3 of 7 fail. Both "delete and resend ... asked before the first copy was saved and deleted" examples (bite mode: expected `already_saved`, got `saved`; page form: the catch card instead of the deleted notice), and "undo and create ... when the undo goes first" (got `saved`).
- Lock taken out: 2 of 7 fail. "undo and create ... when the undo goes first" (expected `already_saved`, got `saved`) and "... when the create goes first" (expected 0 catches, got 1).

**Answers to review round 1** (commit `cc6a6a16`; tests, plus a rewrapped comment in `client_catch.rb`; no behaviour change). Each rule was broken by hand, `client_catch_spec` and `catch_client_uuid_spec` run (97 examples), then restored; both files pass on the current code.
1. Live catch first: new `client_catch_spec` example ".repeat looks for the live catch first, so a delete between its two looks is not missed". With the lookups swapped it is the only failure: `expected nil to be a kind of ClientCatch::Repeated`.
   Correction: "when the resend arrives before the delete is finished" proves only that a delete writes the record. It fails without the `Catch` callback, and passes without the lock and without `uncached`. It says nothing about the order of the lookups.
2. The callback takes no lock: new "same moment" example "undo and logbook delete at the same moment both succeed and leave no catch". With the lock taken in the callback it is the only failure: `ActiveRecord::Deadlocked: PG::TRDeadlockDetected`.
Optional 1 (comment) done; optional 2 (no rate limit on undo) left as it is. After the change the "same moment" examples passed 6 runs in a row, and both files pass at the four `SPEC_CLOCK` values.

**Red first** (commit `caa30390`, before any app code; `bin/rspec <file>`):
- catch_client_uuid_spec, the four ways of deleting: expected `already_saved`, got `"result" => "saved"`
- "a deleted uuid is confirmed before suspension ...": expected 200, got 403
- "a page form that repeats a deleted uuid ..." (HTML, Turbo, iOS): `Catch.count` changed from 0 to 1
- "has no side effects when it is sent again": expected want_to_try true, got false
- "an undo that arrives first stops the late create": `Catch.count` changed from 0 to 1
- "a deleted uuid never comes back ...", "another angler's deleted uuid ..." (2), "undo of a form catch's uuid ...": `uninitialized constant DeletedCatchUuid`
- "a catch without a uuid ...": `ClientCatch does not implement: in_turn`
- "at the same moment": "undo goes first" got `["removed", nil]`; the other four stopped on `ClientCatch` lacking `repeat` or `remember_deleted`. These stopped on the missing methods, so the proof of failure above is the better evidence for them.
- "a new uuid for the same fish is saved after a delete": passed before the code too. It guards criterion 3 against blocking too much.
- account_deletion_spec, deleted_catch_uuid_spec (whole file), request_reporting_spec, catch_spec: `uninitialized constant DeletedCatchUuid` (one catch_spec example: `ClientCatch does not implement: remember_deleted`)
- client_catch_spec "repeats": `undefined method 'repeat'` / `'once'` / `'undo'` for module ClientCatch
- recurring_tasks_spec: `key not found: "prune_deleted_catch_uuids"`
- filter_parameter_logging_spec: got the UUID, expected `[FILTERED]`
- verify_data_spec: `deleted_catch_uuids: unexpected new table; teach this check about it`
- create_deleted_catch_uuids_spec: `uninitialized constant CreateDeletedCatchUuids`
- client_catch_spec "writes the UUID into no SQL text" was added after the code (see the second point below), so it has no red run.

**Files**: `app/services/client_catch.rb` (`repeat`, `once`, `undo`, `remember_deleted`, `in_turn`), `app/models/deleted_catch_uuid.rb`, `app/models/catch.rb`, both concerns, `catches_controller.rb`, `bite_mode_controller.rb`, migration `20261224100000_create_deleted_catch_uuids.rb`, `db/schema.rb`, `config/recurring.yml` (daily, 4:37am), `filter_parameter_logging.rb`, `script/upgrade_path/verify_data.rb`, `docs/app_map.yml`, specs.

**For the reviewer**
1. The card says Sentry's controller breadcrumbs carry parameters (I-159). With the installed sentry-rails 7.3.0 they carried none in this spec's requests: `params` is dropped. The filter is added as asked, and I-159 may be out of date.
2. That SDK also masks literals in SQL text (a UUID put there on purpose arrived as `'?'`), so `request_reporting_spec` cannot notice a UUID in our SQL. The extra client_catch_spec example checks the SQL itself.
3. `ClientCatch.once` raises `Repeated` when the check under the lock finds the UUID. `rescue_from` answers it after the transaction has ended, so nothing is rendered under the lock.
4. `NEW_TABLE` in `verify_data.rb` is now an `/x` regex, to stay within the line length.
5. "Want to try" is cleared after the save's transaction, as before, not under the lock.

## Review
Verdict: approve

Round 4, 2026-12-24, head `5726f67a7a0a54d9892a410051bbfd23b790f14f`, base (main) `a2e98804c0bee2e1d055304b4944cdc014bd84ba`. Findings: none. `CI gate` is green on this head, mutation checks and Playwright included.

Diff identity: not the same, so the difference was reviewed. `bin/catch-up-check` (old base `1b987bb3`, old head `d71420a5`) says "not clean". Compared line by line, the card's own diff changed only in `answer_already_saved` and the comment above it; everything else is surrounding lines and line numbers.

Both hand resolutions are right:
- `catch_form_from_phone.rb:63`: JSON first, then the deleted notice, then main's `respond_with_saved_cards`. With the deleted line taken out 6 examples fail; with the card's old success line instead of main's, the Share button example fails.
- `docs/app_map.yml`: both notes kept whole, and both are true of the merged code.

Unchanged since `d71420a5`, so those results carry over: the migration and `db/schema.rb`, `DeletedCatchUuid`, `Catch`, `ClientCatch`, the parameter filter and the prune task. Main brought no migration. What is stored and logged for a remembered UUID is the same.

With PR 440 and PR 446 (throwaway request probe, 5 examples, all passed):
- Public catch with a Share button, deleted, form resent: notice only, no card, no Share, and the old link is a 404. A live catch or a deleted one found only under the lock is answered correctly too.
- Requests built as `sender.js` builds them, with the flags on and off: save, delete in the logbook, late resend `already_saved`, undo twice `removed`, resend again `already_saved`; no catch, one record. The sender takes both answers as confirmed, sends the UUID in the body, and gives each new tap a new UUID. Its files are the same as in QA's round 1 with S2F-201 (`594ce813`).
- Agreed with `## Conflicts`: a fish deleted elsewhere still counts as this session's newest on an open bite page, so one "Undo last" can remove nothing. Harmless, not blocking.

Run here on this head: 17 spec files of the card, bite mode, queue and sharing, 565 examples, 0 failures; "same moment" 3 more times; Vitest 423 passed; migration guard, app map, RuboCop on the changed files and `bin/tests-accompany-code` pass. No line of a spec is removed by the card.

Not checked: a browser with both features together (QA's run), a real iPhone, production.

Round 3's `QA delta` and round 1's checks, still true:

QA delta `cc6a6a16..27d7929b`: three new examples, 67 lines added and 0 removed in `bite_mode_spec.rb` and `catches_spec.rb`, so no existing example was edited. On `d71420a5` the two files plus the five card spec files give 342 examples, 0 failures. Each new example fails when its rule is broken: undo no longer remembering (the first), the `Catch` callback off (second and third), a "Logged" line on `already_saved` (first and second), the "already saved" notice instead of the deleted one (third).

History: round 1 (`98ea3f29`) `changes`, 2 findings: no test for "live catch first", none for "the callback takes no lock". Round 2 (`cc6a6a16`) `approve`: both fixed, each new example fails when its rule is broken. Round 3 (`d71420a5`) `changes`: code fine, 1 finding, a red `CI gate` from Docker Hub refusing a pull; settled by the green gate on the new head.

Checked in round 1 on `98ea3f29`, still true (`ClientCatch` and `Catch` have changed since only in a comment; main added no new way to delete a catch):
- Lock: taken first in its own transaction, on creates and undos with a UUID only, and gone before anything is rendered (`Repeated` is answered by `rescue_from`, after the rollback). No caller has a transaction open; if one did, the lock would last until that one ended. A hash collision only makes two saves wait for each other. The checks after it are fresh statements at the default isolation level, so they see what the last holder committed.
- Overlaps of undo and delete (three ways), two undos and two deletes on real connections, by a throwaway probe, three runs: no error, no catch, one record each.
- The developer's proof repeated: without `uncached` 3 examples fail, without the lock 2, without the second look 3 request examples and 1 unit. The "same moment" examples passed 5 more runs in a row.
- Paths that delete a catch: logbook, both undos, admin removal and the smoke-account purge all run callbacks. Nothing uses `delete` or `delete_all` on catches, `Spot` nullifies and `Fish` restricts. Account deletion skips the callback (its test fails if the condition is removed) and the foreign key clears the rows.
- Tests came first: `caa30390` alone gives 56 failures over eight of the changed spec files. Later edits loosen one assertion, the Sentry breadcrumb value; it is disclosed, and the UUID's absence is still asserted.

Optional:
1. An undo now stores a row for any well-formed UUID, and that route has no rate limit. Signed-in only and pruned after 8 days, like unthrottled creates today, so not blocking. Left as it is.

Review-only principles: 1 ok, 2 n/a, 3 ok (one `Security/Eval` disable in `recurring_tasks_spec.rb`, reason true), 4 n/a, 5 ok (the deleted answer is a stream that closes the form), 6 n/a, 7 n/a, 8 ok (no backfill), 9 ok (the new stub only times the delete; the real lookups run), 10 ok (only the angler's own catches), 11 n/a (no new UI), 12 ok

## QA
Verdict: pass

Round 2, 2026-12-24, head `5726f67a` (main `a2e98804` merged in, so with the offline queue's sender and the share link). All six criteria pass. Nothing was committed or pushed.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | A resend of a deleted catch logs nothing | pass | Named examples (all four ways of deleting; HTML, Turbo, iOS). Browser, desktop and phone size: every reply lost, deleted in the logbook on the same phone and on a second device, signal back: the phone gets `already_saved`, stops waiting, no catch, no error. Page form sent again: deleted notice, form closed, no card; iOS user agent: redirect carrying the notice, no catch |
| 2 | Undo first, and the same moment | pass | Named examples. Browser: a save stuck in the network lands after its own undo: `already_saved`, no catch. Live races, 2 viewports, 40 rounds each: undo with create (both orders), delete with two resends, resend with undo and delete: no catch left, no 5xx. With the undo delayed at random the create won 49 of 80, so both orders were really hit |
| 3 | Real fish are still saved | pass | Named examples; `bite_mode_spec` and `catches_spec` green. Browser: the same species tapped again after a delete is logged |
| 4 | Remembered 8 days, pruned daily | pass | Named examples, also at the four `SPEC_CLOCK` values |
| 5 | Account deletion | pass | Named examples (not repeated in a browser this round) |
| 6 | Only angler, UUID and time; UUID nowhere else | pass | Named examples (admin pages and logs not looked at again this round) |

**With the share link** (desktop and phone size)
- A live public catch sent twice: one catch, one card, "already saved" notice, Share button still there, link still 200. In the iOS variant the logbook still shows Share.
- Deleted, then sent again: no catch, no card, no Share, gone from the crew's feed; the old link and its photo stay 404. The same for a bite-mode fish that was made public, shared, deleted and then resent by the queue.

**Do the checks prove it?** The same browser checks on main without this card (`a2e98804`): 14 of 14 fail (server answers `saved`, or the catch is logged again). On the merged code, each of these breaks named examples: no lock (3 fail), no `uncached` (3), undo not remembering (4), undo taking form catches (3), no `Catch` callback (23), no deleted answer on the page form (6), a repeat without the Share cards (2).

**Ordinary use**: 84 of 84 journeys (bite mode with the queue, logbook, delete, share, want to try, personal bests, iOS variant). Queue flag off: 6 of 8; see finding 2.

Findings, none blocking:
1. After a deleted fish is resent by an open bite page, the page says "No fish yet this session" but Undo last is still enabled. The first tap removes nothing and then disables it. If an older fish is there, the tap after it should take that one (by reading, not run). No catch is lost.
2. Test only, already on main: `e2e/journeys.spec.ts:1924` expects Undo last to be disabled, which is true only with `offline_catch_queue` on, so "bite mode: log three fish" fails with the flag off, on main too. With that one line changed in a temporary copy it passes flag off, 2 of 2. CI runs with the flag on.
3. Still there from round 1, cosmetic: with no other catch, the deleted notice leaves an empty white area until the next page load. Nobody can reach it before S2F-203.

Checks: 23 spec files, 623 examples, 0 failures, at the normal clock and at utc-midnight, month-end, year-end and leap-day. `bin/verify --fast` exit 0 (3486 examples, 0 failures, 64 pending; Vitest 137), which runs `bin/spec-for --no-system`. `CI gate`, `Tests accompany code` and the four mutation checks are green on this head; `bin/mutation-test` was not run here.

Not tested: a real iPhone, Safari, the native shell showing the notice, production's logs and Sentry, a real 8-day wait.
Screenshots, logs and the browser checks: `/home/user/wt/S2F-205/tmp/qa/S2F-205-round2/`. The throwaway worktree and its databases are removed.

History: round 1 (`cc6a6a16`) pass; risk gaps closed on `27d7929b` (three request examples in `bite_mode_spec.rb` and `catches_spec.rb`, each seen to fail without its rule).

## Risk
Verdict: auto_merge

Round 2, 2026-12-24, head `5726f67a`, diff against `origin/main` `a2e98804` (the head contains it).

- Tier high, 75 structural points: auth 20 (the two controller concerns), schema 15, config 15 (`filter_parameter_logging.rb`, `recurring.yml`), size 25 (998 lines, 25 files). `bin/risk-score` exit 0.
- Changed-line coverage 100% (56/56), tier needs 95%. Branch arms 24/24. No uncovered lines.
- Local: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, Chrome cannot start): 6776 examples, 0 failures, 64 pending. System specs rest on `CI gate`.
- CI: `CI gate` success on `5726f67a`, no failed check run (`RSpec (system)`, Playwright and `Old release on the new schema` success; skipped runs are "Already passed on its pull request?"). PR 461 is open and mergeable (`clean`).

Gaps: none. Both from round 1 are closed by new examples, with no existing line removed: `spec/requests/bite_mode_spec.rb` (undo before create; create, undo, resend) and `spec/requests/catches_spec.rb` (deleted page form sent again).

Hard stops: none.
- `user_data_deletion`, judged on the diff: no existing table, column or stored row is dropped or newly deleted. `DeletedCatchUuid.prune!` (`app/models/deleted_catch_uuid.rb:15`, run daily by `config/recurring.yml`) does a `delete_all` only on the new table's own records (angler id, UUID, time) older than 8 days. The foreign key's `on_delete: :cascade` removes only those records with their account. `ClientCatch.undo`'s `destroy!` deletes what the old controller line did: the signed-in angler's own bite-mode catch with that UUID. `drop_table` is in the migration's `down` only; do not run it with a code rollback.
- `gate_integrity`: no listed gate file changed, no test skipped or deleted. `script/upgrade_path/verify_data.rb` only adds the new table to the known new tables (it must still be empty).
- `billing`, `secrets`, `app_store`: nothing in the diff.

No raise beyond the script.

Note, not a gap in this card: `db/rollback_safety.yml` still pins `954fc19c`, while Heroku runs `a2e98804` (v303), so the green `Old release on the new schema` check did not boot the live release. `## Migrations` checked `f7c7a08f` by hand, not `a2e98804`. By the diff, older code only ignores the new table.

History: round 1 (`cc6a6a16`) more_tests/high, coverage 100%, 2 gaps (request specs for the two controllers), no hard stops.

## Migrations
Verdict: pass (2026-12-24, head `98ea3f29`, base `f7c7a08f`; first run)

**Script:** `bin/migration-guard --base origin/main`: pass, 1 migration, exit 0.

**Findings** (none blocks; 1 is older than this card)
1. `db/rollback_safety.yml:14` pins `954fc19c`, but production is `f7c7a08f` (Heroku v298, `bin/release-watch current`). The green `Rollback safety` run on this head checked out `954fc19c`, so CI did not boot the live release. `bin/ci-upgrade-path:45` defaults to the same old sha. The live release was checked by hand below. Safe pattern: set `deployed_release`, `deployed_schema_version` and `DEPLOYED_SHA` to the running release after a deploy that stays.

**Read of the migration** (`db/migrate/20261224100000_create_deleted_catch_uuids.rb`): one new, empty table; no backfill, no column change. The FK (ON DELETE CASCADE, validated) is inside the CREATE TABLE; the unique index is a second statement on the new table, so it needs no concurrent build. Adding the FK blocks writes to `users` (sign-in updates them) while it waits for its lock: at most 5s per attempt, 20 attempts, then the release fails.

**Round trip** (scratch database, dropped)
- load `origin/main` schema, then `db:migrate`: ok
- committed `db/schema.rb` matches: ok
- `db:rollback STEP=1`: ok; dumped schema equals base (version line aside): ok
- migrate again, schema matches: ok
- rerun with the version row removed: ok; with the table left without its unique index: ok, index rebuilt
- migrate while another session held a write lock on `users` for 14s: ok on the third attempt

**Production's release (`f7c7a08f` code) on the migrated schema:** 271 examples, 0 failures (its account deletion, catch_client_uuid, bite_mode and catches request specs, plus 4 temporary ones).
- Deleting a catch from the logbook works, with a record for that UUID present; the old code writes no record.
- Deleting an account with remembered UUIDs works: the database removes that angler's rows and keeps other anglers'.

**What a Heroku rollback leaves behind**
- The table, its index, sequence and FK, the rows, and version `20261224100000` in `schema_migrations`. Rows are not pruned while the old code runs; account deletion still removes them.
- The old code ignores the table: a resend of a deleted UUID logs the fish again (confirmed, bite mode), as production does today. Deletes made while rolled back are never recorded. Keep `offline_catch_queue` off while rolled back.
- Do not run `db:rollback` with a code rollback: `down` drops the table and every record.
- Redeploying needs no schema step; the next daily prune removes expired rows.

**Not checked:** production's database itself (its size, locks, long transactions); a booted production-mode `f7c7a08f` server, or old and new side by side; admin removal of a reported catch on the old code; Solid Queue dropping the `prune_deleted_catch_uuids` task on rollback (a prune job already queued at that moment would fail on the old code, which has no `DeletedCatchUuid`).

## Privacy
- 2026-12-24 orchestrator: 98ea3f29..cc6a6a16 changes only a comment under app/ and adds two specs, so this audit and `## Migrations` carry over to cc6a6a16.
- 2026-12-24 privacy-auditor on f7c7a08f..98ea3f29: 0 findings. Only user id, UUID and deletion time are stored; nothing in logs, Sentry or admin; the foreign key clears the records on account deletion. For S2F-203: send `client_uuid` in the request body, never in a query string.

## Conflicts
Verdict: resolved

2026-12-24, new head `5726f67a`, up to date with main `a2e98804`. Two merges: main `dd84b2cd` (PR 440), then `a2e98804` (PR 446), which landed while the first was being checked.

- `app/controllers/concerns/catch_form_from_phone.rb` (PR 440). Main: a public catch sent twice keeps its Share button, through `respond_with_saved_cards`. This card: a deleted catch sent again gets its own notice and no card. Combined: JSON is answered first, then `return answer_deleted unless saved`, then a live catch goes to `respond_with_saved_cards(ALREADY_SAVED)`.
- `docs/app_map.yml` (PR 446). Each side added a note at the same place. Both kept: deleted catches (S2F-205), then the offline queue (S2F-201).
- Merged by git, read and consistent: `catches_controller.rb` (this card's only change is still `if save_catch`), `bite_mode_spec.rb`, `catch_client_uuid_spec.rb`, `catches_spec.rb`.

App diff: changed only in `catch_form_from_phone.rb` (that line and its comment). All other added and removed lines of the card are the same.

PR 446's sender against this card's rule (by reading): they agree. It takes `already_saved` as confirmed, so a deleted fish leaves the phone; an undo by UUID goes out for any fish that may have been sent, and that UUID is then remembered; a new tap gets a new UUID. One harmless effect: a fish deleted elsewhere and then resent by an open bite page still counts there as this session's newest, so the first "Undo last" can remove nothing and the next one works.

Checks on the merged code: card, bite mode, catch and share specs 768 examples, 0 failures; `bin/verify --fast` passed (3678 examples, 0 failures, 64 pending; Vitest 259); `bin/lint` passed; `bin/e2e e2e/journeys.spec.ts -g 'bite mode'` 30 passed. `CI gate` not read yet.

Catch-up: not clean
Old base `1b987bb3cc8cda39734710af5d2a2e19151c9dcf`, old head `d71420a54cc15c69c30551b224f63ebeeada7f72`, new main `a2e98804c0bee2e1d055304b4944cdc014bd84ba`, new head `5726f67a7a0a54d9892a410051bbfd23b790f14f`. Reasons from `bin/catch-up-check`:
- merging the old head with the new main conflicts
- main changed `catches_controller.rb`, `catch_form_from_phone.rb`, `bite_mode_spec.rb`, `catch_client_uuid_spec.rb` and `catches_spec.rb`, which the card's diff touches
- the card's diff of `catches_controller.rb`, `catch_form_from_phone.rb` and `catch_client_uuid_spec.rb` differs after the catch-up (for the first and last only the surrounding lines)
- (registry `docs/app_map.yml` changed on both sides: allowed)

## Release
- 2026-12-24 23:09Z releaser: NOT merged. The pre-merge checks held on 5726f67a (main a2e98804, slot free), but the Claude Code auto mode classifier denied the merge command for PR 461 ([Destructive or Unwanted Actions]). Not retried. Production: Heroku v303, commit a2e98804c0bee2e1d055304b4944cdc014bd84ba (the rollback target if it is merged while that is still live). Code-only rollback: never run db:rollback for this migration; keep `offline_catch_queue` off.

### Release watch, 2026-12-25 (the 23:09Z line above is superseded: Scott merged PR 461)
- Status: released
- Merge: `13624c0a42f3df7bfe2505501fd1fb7da38d391f`, PR 461, merged by Scott at 01:36:41Z.
- Heroku: v304, succeeded and current, live 01:40:21Z. Previous v303 (commit a2e98804, a config release for FEATURE_CATCH_SHARE_LINK).
- Post-deploy gate: success, first attempt, 01:40:45Z to 01:42:42Z (26 curl checks, 76 browser tests). `/up/ready` was 200 with every dependency ok at 01:41:05Z. https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51703456962
- Sentry watch: healthy, no reasons. 4 checks, the last window ending 02:13:17Z; each check read from 01:40:21Z. A separate read at 02:13Z showed 0 unresolved issues first seen in the last 60 minutes, 0 for this commit and 0 seen in the last 60 minutes.
- Flag: `offline_catch_queue` off (its config var is not set). Nothing was changed.
- Undone: nothing. No rollback, no fix idea.
- Not checked: a live `/up/ready` after the gate (this session's network policy does not allow the app host); the daily prune task, which had not come due during the watch; logging or deleting a catch in production (the gate does not write catches). `monitor.yml` last ran before the release (2026-12-24 17:54Z, green).
