---
id: S2F-200
title: Sending the same catch twice logs one fish
status: in_dev        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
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

## Log
- 2026-12-23 refiner: created
- 2026-12-23 judge: approve (with the Judge: lines above; the developer follows them)
