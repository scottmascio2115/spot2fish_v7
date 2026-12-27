---
id: S2F-176
title: Remove the killed share re-check note
status: needs_scott        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-173
branch: card/S2F-176-remove-share-recheck-note
depends_on: []
touches_schema: false   # the column stays; the model ignores it
ios: false
flag: none              # removes share_recheck_note (off since 2026-12-24)
hard_stop: [gate_integrity]   # removes a flag entry and deletes test files, so Scott merges
overlaps: [S2F-175]     # docs/app_map.yml and e2e/journeys.spec.ts, different blocks of each; can be built in parallel
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [migration, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: https://github.com/scottmascio2115/spot2fish_v7/pull/479
---

## Why
Scott decided against the re-check note on 2026-12-24 (I-173, original card S2F-172), and its flag
went off that day. The code, its list page and its tests are now dead weight.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. The feed and the logbook work as before, without the note. `GET /shared_catches`, `PATCH /shared_catches/:id` and `DELETE /shared_catches/note` answer 404, and the PATCH changes no catch.
   Verify: e2e: the existing `e2e/journeys.spec.ts` "logbook: a private catch stays private, a public one reaches the feed and Trophy Case, photos are moderated" stays green · integration: `spec/requests/catches_spec.rb` "the old shared catches addresses are gone" (fails before the change)
2. Unticking "Share this catch with your crew" still makes a catch private (S2F-166).
   Verify: e2e: `e2e/journeys.spec.ts` "logbook: unticking share makes a shared catch private" · integration: `spec/requests/catches_spec.rb` "turns a shared catch private when the box is unticked on the edit form" and the "who sees a catch after a save" group (all existing, unedited)
3. The app no longer reads or writes `users.share_recheck_done_at`, and the column and its values stay in the database.
   Verify: unit: `spec/models/user_spec.rb` "ignores share_recheck_done_at, which is still in the table" (fails before the change); `spec/migrations/add_share_recheck_done_at_to_users_spec.rb` and `spec/upgrade_path/verify_data_spec.rb` (existing, unedited)
4. No flag, route, map or test list still names the removed code.
   Verify: unit: `spec/agent_loop/flag_registry_spec.rb` (existing) · `bin/app-map --check` · QA: the search in the notes finds only the files listed there

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Add `self.ignored_columns += %w[share_recheck_done_at]` to `User`, with a comment naming this card and saying a later card drops the column.
- No migration, and no change to `db/schema.rb`, the applied migration, its spec, `script/upgrade_path/verify_data.rb` or its spec. The migrations still add the column, so those checks stay right.
- Rolling back is safe: the schema does not change, so the previous release finds the column it reads and writes. The flag is off there too, so no note shows. Leave `FEATURE_SHARE_RECHECK_NOTE` at `off` in production until this release has stayed.
- No redirect from the old addresses. Only admins ever had the flag on.
- Judge: the unticking fix (S2F-166) is not touched: `app/views/catches/_form.html.erb` (the hidden "0" before the share box), `app/controllers/catches_controller.rb` and `app/models/catch.rb` are not in the diff, and criterion 2's tests are not edited, moved or renamed.
- Judge: nothing about the bug or the removal goes to anglers (Scott, 2026-12-24): no flash, notice, release note or email.
- Remove the whole `share_recheck_note` entry from `docs/feature_flags.yml` and touch no other entry.
- Keep the `dismissible` controller, the `m3-next-step` styles and `Catch.shared_publicly`: other code uses them.

## Out of scope
- DEFERRED: dropping `users.share_recheck_done_at`, in its own later card (`hard_stop: [user_data_deletion]`), after this one is released.
- DEFERRED: removing the `FEATURE_SHARE_RECHECK_NOTE` config var (production, by hand).
- The Share button and `/c/` pages (S2F-175).

## Notes for the developer
Delete:
- `app/controllers/shared_catches_controller.rb`, `app/services/share_recheck.rb`, `app/helpers/share_recheck_helper.rb`
- `app/views/shared/_share_recheck_note.html.erb`, `app/views/shared_catches/` (`index`, `_row`, `update.turbo_stream`)
- `spec/requests/share_recheck_note_spec.rb`, `spec/requests/shared_catches_spec.rb`, `spec/services/share_recheck_spec.rb`, `spec/helpers/share_recheck_helper_spec.rb`
- `e2e/support/backdoor/old_shared_catch.rb`

Edit:
- `app/models/user.rb`: the ignored column
- `app/views/feed/index.html.erb`, `app/views/catches/index.html.erb`: the render line
- `config/routes.rb`: the `shared_catches` block and its comment
- `docs/feature_flags.yml`: the entry
- `docs/app_map.yml`, `catches` feature only: summary, routes, code, specs and the "Share re-check" notes. Keep the lines for the migration and its spec.
- `e2e/journeys.spec.ts`: the "shared catch check: ..." journey and its comment
- `e2e/gates/accessibility.spec.ts`: the S2F-172 block, and imports nothing else uses
- `e2e/support/gates.ts`: the "shared catches" page
- `e2e/support/backdoor.rb` (the require), `e2e/support/backdoor/commands.rb` (`old_shared_catch`)
- `e2e/route_coverage.yml`: `shared_catches#index`
- `spec/routing/native_variant_sweep_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb`: `shared_catches#index`
- `spec/routing/ownership_sweep_spec.rb`: `shared_catches#update`
- `spec/requests/catches_spec.rb`, `spec/models/user_spec.rb`: the new examples

Careful: `shared_catch` (no "old") is S2F-160's backdoor command and stays.

Search: `grep -rnEi "share[_-]?recheck|shared_?catches|old_shared_catch" app config db docs e2e lib script spec`. What may remain: the migration, `db/schema.rb`, `verify_data.rb`, the migration and `verify_data` specs, the two app map lines for the migration, the ignored column in `user.rb`, and the two new examples.

Invariants: feed output otherwise unchanged; N+1 (no new query).

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/479 (head 991a3920, ready for review). `CI gate`: green on that head.

Quick checks, 2026-12-27, all passed: `bin/verify --fast` (4185 examples, 0 failures, 64 pending), `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check`, `bin/changed-lines-coverage --only ruby`. The two new examples also pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.

Red first (commit ff75bbe7, before any app change):
- `bin/rspec spec/requests/catches_spec.rb -e 'addresses are gone'`: "expected the response to have a not_found status code (404) but it was 200" (the first check, GET; the example stopped there)
- `bin/rspec spec/models/user_spec.rb -e 'ignores share_recheck'`: `expected [... "share_recheck_done_at"] not to include "share_recheck_done_at"`

e2e (no new ones; existing, run locally on desktop and mobile, 10 passed): the two logbook journeys of criteria 1 and 2, "shared catch: turning the catch private kills the link", and the axe gate for the angler pages in both themes. The rest ran in CI.

Files: the card's delete and edit lists, nothing more. 29 files, +26 -1051.

For the reviewer:
- The search finds only what the notes allow.
- `_form.html.erb`, `catches_controller.rb`, `catch.rb`, `db/` and criterion 2's tests are not in the diff.
- `docs/feature_flags.yml` loses only the `share_recheck_note` entry (`gate_integrity`: Scott merges).

## Review
Verdict: approve

Round 1, 2026-12-27. Read `git diff f2fc6adc 991a3920` in full (29 files). `CI gate` is green on 991a3920.

No blocking findings. What was checked:
- Unticking fix (S2F-166): `_form.html.erb`, `catches_controller.rb`, `catch.rb` and criterion 2's tests are not in the diff. `spec/requests/catches_spec.rb` only gains one example.
- Leftovers: the card's search, widened to the whole repo except `work/`, finds only what the notes allow. `dismissible`, `m3-next-step` and `Catch.shared_publicly` still have other users.
- Ignored column: nullable, no default, so inserts without it are fine. Nothing in `app/`, `lib/` or `script/` reads it, and no code serialises a whole user. Raw SQL that inserts users does not name it. `Admin::DashboardController#top_users` selects `users.*`, which only carries the value along unused. Account deletion does not touch it. There is no user export.
- Previous release: `db/` is unchanged, so it still finds the column. "Old release on the new schema" and "Deployed schema migrates to this commit" are green.
- Sweeps: the three routing sweeps and `e2e/route_coverage.yml` lose only `shared_catches` entries.
- Deleted tests: all test the note, its list, its button or its dismissal. The shared behaviour they touched has its own tests: the share page and photo closing (`catch_shares_spec.rb:229`, `catch_share_photos_spec.rb:308`), the trophy moving on or going (`trophy_awarder_spec.rb:45`, `:55`), hiding from others ("who sees a catch after a save").
- Tests first: ff75bbe7 holds only the two new examples, before the removal in 991a3920.
- Run here: user, catches, migration, `verify_data`, routing and flag registry specs, 1477 examples, 0 failures; `bin/app-map --check` OK. Playwright was not run here; it is green in CI.

`gate_integrity` stands: Scott merges.

Review-only principles: 1 ok, 2 n/a, 3 n/a, 4 n/a, 5 n/a, 6 ok, 7 n/a, 8 n/a, 9 ok, 10 ok, 11 n/a, 12 ok

## QA
2026-12-27, head 991a3920, no commits added. Everything ran with `FEATURE_SHARE_RECHECK_NOTE` unset and again with `on`; results were the same. (The local app runs in the test environment, where an unset flag counts as on, so "unset" here is not production's "off"; no code reads the flag any more.)

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Feed and logbook without the note; old addresses 404 | pass | Named journey and "the old shared catches addresses are gone" green. Walk, phone and desktop, as an angler the note was for (old account, public catch dated 2026-11-15, column empty): no note on `/feed` (All, Catches, Spots, Posts) or `/catches`, no sideways scroll, no JS error or 5xx. GET `/shared_catches` is the same 404 page as any unknown address (owner, follower; 404 signed out and in the iOS app variant too). PATCH (owner and follower) and DELETE note: 404, catch still public |
| 2. Unticking share makes a catch private | pass | Named journey and request examples green, unedited. Walk: logged and shared, follower saw it; unticked, `public` false in the database, gone for the follower from the feed, Trophy Case, Discover, profile and its own page |
| 3. Column ignored, still in the database | pass | `user_spec`, migration and `verify_data` specs green. Walk: page views left the column empty; a stored value survived a new sign-in and a profile save. An account with a stored value deleted from Account settings: user and catch rows gone, sign-in refused |
| 4. Nothing names the removed code | pass | `flag_registry_spec` and `bin/app-map --check` green; the notes' search finds only the files they allow |

Also run: the five named spec files (240 examples, 0 failures, each mode); `catches_spec` and `user_spec` under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day (196 each, 0 failures); `bin/e2e` (12 passed, each mode); `bin/verify --fast` (4185 examples, 0 failures, 64 pending; Vitest 385 passed). `bin/spec-for` was only listed: `verify --fast` runs its non-browser specs. `CI gate`, `Tests accompany code` and `RSpec` are green on this head; no mutation subject is in the diff. Merges into main e120b3e6 without conflicts.

Not checked: that my walk shows the note on the old code (the developer's red run covers the addresses).
Screenshots: `/tmp/qa176/unset`, `/tmp/qa176/on` (temporary). The walk script was temporary and is not in the branch.

Verdict: pass

## Visual
2026-12-27, head 991a3920 against main e120b3e6, `FEATURE_SHARE_RECHECK_NOTE=off` on both sides, same seeded database, dev login.

Covered, desktop (1280 px) and phone (Pixel 7, 412 px), light theme: feed All (two seeds), feed Catches, logbook, a public and a private own catch, another angler's catch, Edit catch, landing, plus Discover, Spots, Trophy Case, Trips, Anglers, Edit profile and `/admin`. 32 captures per run.

Result: two comparison runs, 32 of 32 passed each time (1% limit). The limit can hide small changes, so a third branch capture was also compared pixel by pixel with two main captures. Compiled JS and CSS are byte-identical to main.

| Page | Difference | Class |
| --- | --- | --- |
| Logbook, Edit catch, landing, feed Catches (both sizes) | none, 0 pixels | - |
| Feed All, recent seed | 285 px or fewer in one line: "1 minute ago" against "2 minutes ago" on a post | noise: clock; main differs from itself in the same line |
| Catch pages, phone | 4 px, one colour step, at the card's top edge | noise: rendering; main differs from itself the same way on `/catches/1` |
| Anglers | order of the cards | noise: the order is seeded per sign-in; main also reorders between runs; not touched by the card |
| Trips, desktop | 1 px, against one of the two main captures only | noise: rendering |

No gap where the note was rendered, and no overlap, clipping or lost styling that main does not have.

Already on main, not from this card: on Edit catch the Trophy Case hint breaks into three narrow columns around its link, worst on the phone.

Not checked: map tiles and embedded videos (masked, and blocked here), dark theme, the iOS app.
Screenshots (temporary): `/tmp/visual176/a/baseline` and `a2/baseline` (main), `/tmp/visual176/b/baseline` (branch).

Verdict: pass

## Risk
Verdict: hard_stop

2026-12-27, head 991a3920 against main e120b3e6 (not moved; merge base f2fc6adc, main's one newer commit changes only `work/`).

- Tier high, 60 structural points: auth 20 (`app/models/user.rb`), feed 10 (`app/views/feed/index.html.erb`), routes 5 (`config/routes.rb`), size 25 (1077 lines, 29 files).
- Changed-line coverage 100% (1/1); tier needs 95%. The script lists no gaps, and I add none.
- `CI gate`: success on 991a3920 (completed 04:45 UTC).
- Local: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`, 7249 examples, 0 failures, 64 pending. System specs cannot start Chrome here; CI's "RSpec (system)" is green on this head.

Hard stops: one category, `gate_integrity` (Scott merges). The script names five files:
1. `docs/feature_flags.yml`: removes only the `share_recheck_note` entry; no other line changes.
2. `spec/helpers/share_recheck_helper_spec.rb`: deleted.
3. `spec/requests/share_recheck_note_spec.rb`: deleted.
4. `spec/requests/shared_catches_spec.rb`: deleted.
5. `spec/services/share_recheck_spec.rb`: deleted.

Test removals the script does not list, same category, all for the removed note or list and all named in the card's notes: the "shared catch check" journey (`e2e/journeys.spec.ts`), the note's axe tests in both themes (`e2e/gates/accessibility.spec.ts`), the `shared_catches#update` ownership rule (`spec/routing/ownership_sweep_spec.rb`), the `shared_catches` entries in the location privacy and native variant sweeps, `e2e/support/gates.ts` and `e2e/route_coverage.yml`, and the `old_shared_catch` backdoor. No skipped or focused test is added. Nothing under `.github/`, `.claude/`, `bin/`, `script/`, `db/`, `lib/` or lint and security config is in the diff.

Other pre-merge checks (`docs/agent_workflow.md` step 6):
- Visual: required, the diff touches `app/views` (the render line in the feed and logbook, and the deleted note and list views). `## Visual` records `pass` on 991a3920.
- Privacy: no spots, maps, public or SEO pages or `api/` change. The trigger also names params, and the deleted code read `params[:id]` and `params[:page]`; the rule does not say whether removals count, so by its wording run it. The card has no `## Privacy` section yet.
- Migrations: not required (`touches_schema: false`, nothing under `db/`).

## Log
- 2026-12-27 refiner: created
- 2026-12-27 judge: approve (gate 1). Read against f2fc6adc: every file to delete belongs to the note or its list, and the unticking fix and its tests stay as they are. Search widened to catch `share-recheck`. `gate_integrity` stands: Scott merges
- 2026-12-27 developer: PR 479 opened, head 991a3920, CI gate green
- 2026-12-27 reviewer: approve, 0 findings (head 991a3920)
- 2026-12-27 qa: pass, all 4 criteria, head 991a3920, flag unset and on, phone and desktop; no commits
- 2026-12-27 visual-reviewer: pass, no visible difference from main with the flag off, head 991a3920, phone and desktop
- 2026-12-27 risk-scorer: hard_stop (gate_integrity only), tier high, changed lines 100%, 0 gaps, CI gate green, head 991a3920; visual pass recorded, privacy check still to run (by the wording of step 6)
- 2026-12-27 orchestrator: every check passed on `991a3920`; waits for Scott to merge PR 479 (gate_integrity)

## Privacy
Verdict: pass, 0 findings (privacy-auditor, 2026-12-27, `f2fc6adc..991a3920`, by reading the code).
- No shared guard went away; unticking Share still makes a catch private; the ignored column reaches no payload.
- Note: the removed list could hide an old catch that fails a newer validation; the edit form asks to fix that field first. Not checked whether any such catch exists. Only admins ever saw the list.
