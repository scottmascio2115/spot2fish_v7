---
id: S2F-205
title: A catch you deleted stays deleted when your phone sends it again
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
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
