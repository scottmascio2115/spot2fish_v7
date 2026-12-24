---
id: S2F-182
title: Deleting an account takes the same number of queries however many Skipper messages, likes and follows the angler has
status: in_checks
idea: I-134
branch: card/S2F-182-account-deletion-bulk-deletes
depends_on: []
touches_schema: false   # no migration: every FK switched here already has an index (db/schema.rb)
ios: false
flag: none              # same rows deleted, only faster; nothing an angler sees changes
hard_stop: [user_data_deletion]  # changes the account-deletion cascade; Scott approved 2026-12-22T14:34Z
overlaps: []            # app/models/concerns/blocking.rb is a mutation subject: this PR triggers the mutation check
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 419
---

## Why
Account deletion (App Store guideline 5.1.1(v)) runs every `dependent: :destroy` cascade one row at
a time inside a single transaction in the web request. A scratch probe on main (I-134) counted 882
statements for a modest history with 100 Skipper messages and 1382 with 600: each message is its own
DELETE. A year of daily Skipper use is up to 7,300 message rows. The most engaged anglers are the
ones who could hit the 30-second router timeout, which rolls the whole deletion back.
`spec/requests/account_deletion_spec.rb` opts out of the N+1 guard to live with it.

Evidence: work/ideas.md I-134; `app/models/chat.rb:5`, `app/models/user.rb:10-30`,
`app/models/concerns/follow_graph.rb:11-14`, `app/models/concerns/blocking.rb:10-13`. Scott approved
2026-12-22T14:34Z ("Speed up account deletion").

## Acceptance criteria
1. Deleting an account with a full history removes exactly the rows it removes today, table by table.
   The history: a chat with messages, posts (one liked, commented on, recast and reported by others),
   catches, a solely-owned and a co-owned spot, a spot shared with the angler, bite reports, likes,
   recasts, comments and reports the angler made on other people's content, follows and blocks in
   both directions, a device token, a trip membership and an avatar. The spec snapshots
   `COUNT(*)` of every table in `ActiveRecord::Base.connection.tables` before and after
   `DELETE /users` and compares the per-table difference to a literal expected hash. It is committed
   and green on the current code before any model change.
   Verify: integration: `spec/requests/account_deletion_spec.rb` "removes the same rows from every table as before"
2. Afterwards no row in any table points at the deleted user: every column that has a foreign key to
   `users` (from `connection.foreign_keys`) holds no row with the deleted id.
   Verify: integration: `spec/requests/account_deletion_spec.rb` "leaves no row in any table pointing at the deleted angler"
3. The number of SQL statements `DELETE /users` sends does not grow with Skipper messages: an angler
   with one chat of 10 messages and one with 40 are deleted in the same number of statements
   (`count_queries` from `spec/support/query_counter.rb`). The example carries no `:allow_n_plus_one`.
   Verify: integration: `spec/requests/account_deletion_spec.rb` "deletes a Skipper history in the same number of statements however many messages it holds"
4. The statement count also stays flat when the angler has 3 versus 6 of each of: likes, recasts,
   follows given and received, blocks given and received, device tokens, spots shared with them and
   co-owned spot memberships. No `:allow_n_plus_one`.
   Verify: integration: `spec/requests/account_deletion_spec.rb` "deletes likes, recasts, follows, blocks, device tokens, shares and memberships in the same number of statements however many there are"
5. Destroying a chat deletes its messages in a single DELETE statement.
   Verify: unit: `spec/models/chat_spec.rb` "deletes its messages in one statement"
6. Every association that cascades with `delete_all` (on `User` and on `Chat`) points at a model that
   has nothing to run on destroy: no destroy or commit callbacks, no Active Storage attachments, not
   `Reportable`, and no `dependent:` associations of its own. Adding a callback to one of them later
   fails this spec.
   Verify: unit: `spec/models/user_spec.rb` "cascades with delete_all only to models with nothing to run on destroy"
7. Everything account deletion did before still holds: solely-owned spots are destroyed and co-owned
   ones unlinked, trip memberships go while the trip stays, bite reports and the reports on them go,
   blocks go in both directions, the web answer is a 303 to the root page and the native one lands on
   sign-in; and an angler can still delete their account from Account settings in a browser.
   Verify: integration: the existing examples in `spec/requests/account_deletion_spec.rb` unchanged · e2e: `e2e/journeys.spec.ts` "account deletion: an angler deletes their account from Account settings, is signed out, and cannot sign back in; a dismissed confirm deletes nothing"

## Design decisions
- Switch to `dependent: :delete_all`, and only these:
  - `Chat has_many :messages`;
  - on `User`: `user_spots`, `likes`, `recasts`, `device_tokens`, `spot_shares`;
  - in `FollowGraph`: `active_follows`, `passive_follows`;
  - in `Blocking`: `active_blocks`, `passive_blocks`.
  Each has no destroy-time callback (Follow and Block have `after_create` only), no attachment, no
  `Reportable`, and no children (checked 2026-12-22 on main ffd1bca8). Add a one-line comment on each
  saying why `delete_all` is safe, like the existing `trip_users` comment.
- Keep `dependent: :destroy` for `chats` (its messages must go first; the FK restricts), `posts`,
  `catches`, `comments` (Reportable, likes), `reports` (`after_destroy :notify_reportable`),
  `spot_reports` (Reportable) and the avatar. `trip_users` stays `delete_all`.
- `before_destroy :destroy_solely_owned_spots, prepend: true` stays first; switching `user_spots`
  to `delete_all` must not change its order (criterion 7's spots example proves it).
- Tests first, in this order of commits: criteria 1 and 2 (green on the current code: they pin what
  is deleted today); then criteria 3-6 (red); then the model change.
- The tagged example "deletes an account with a full history, including Skipper chats" is replaced:
  its Skipper part becomes criterion 3's untagged query-budget example, and the rest is renamed
  "deletes an account with a full post, catch and comment history", keeping `:allow_n_plus_one` with
  its comment rewritten to name what is still deleted row by row and why (Reportable, attachments,
  callbacks). Try it without the tag after the change; drop the tag if prosopite stays quiet and say
  so in `## Dev`. The number of `:allow_n_plus_one` examples in the file must not rise.
- Query-budget examples compare two separate anglers (sign in as each in turn), since an account can
  be deleted only once. Count with `count_queries(cached: true)`; the two counts must be equal.
- Row-count snapshot excludes nothing except `schema_migrations` and `ar_internal_metadata`; jobs use
  the `:test` adapter, so Solid Queue tables do not move. If Active Storage rows change only through
  `purge_later`, the expected hash records what the current code does.

## Out of scope
- Moving deletion to a background job, or any change to what is deleted.
- The cascades below `User`'s direct children other than `Chat#messages` (post likes, comment likes,
  spot cascades): their own card if a later probe shows they matter.
- Any migration, index or constraint change (ON DELETE CASCADE in the database).
- Admin or smoke-account deletion paths: they call the same `User#destroy` and get the change for free.

## Notes for the developer
- Files: `app/models/chat.rb`, `app/models/user.rb`, `app/models/concerns/follow_graph.rb`,
  `app/models/concerns/blocking.rb`, `spec/requests/account_deletion_spec.rb`,
  `spec/models/chat_spec.rb`, `spec/models/user_spec.rb`. All mapped (`accounts`, `skipper`,
  `social_graph` features); run `bin/app-map --check`.
- `app/models/concerns/blocking.rb` is a `config/mutation.yml` subject ("Blocking (user side)"), so
  the PR runs the mutation check; keep `spec/models/block_spec.rb` and `spec/requests/blocks_spec.rb`
  green.
- `QueryCounter` is included for request specs; for the chat unit spec include it explicitly or
  subscribe to `sql.active_record` the same way.
- `Rails/HasManyOrHasOneDependent` and `Rails/InverseOf` must stay clean.
- Invariants: N+1 guard (prosopite) is the point of the card; `ensure_eula!` and Devise's
  registrations flow are unchanged; no spot privacy, feed or Skipper-cap change.
- Hard stop note: user_data_deletion, Scott approved 2026-12-22T14:34Z.

## Log
- 2026-12-22 refiner: created from I-134 (Scott approved 2026-12-22T14:34Z); cascade audit done on origin/main ffd1bca8. Status approved per orchestrator.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/419 (branch `card/S2F-182-account-deletion-bulk-deletes`, head 5a81a456), assigned to scottmascio2115.
- Quick checks (2026-12-22, worktree /home/user/wt/S2F-182): `bin/verify --fast` passed; `bin/lint` passed; `bin/tests-accompany-code --base origin/main` ok; `bin/app-map --check` OK; `bin/mutation-test --subject app/models/concerns/blocking.rb`: 13/13 killed, score 100%. The touched specs pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (57 examples, 0 failures each). `yarn test` not needed because `app/javascript/` was not touched.
- CI gate on 5a81a456: green (completed success 2026-12-22 15:39 UTC; RSpec, Playwright e2e including the account-deletion journey, and every other workflow succeeded or was not applicable).
- Commits in order: a19bc2a6 safety net for criteria 1-2, green on the old code as the card asks; b978ca70 failing specs for criteria 3-6; 80ddc50f a fix to two test helpers (see below); 5a81a456 the model change plus the app map note.
- Safety net (criteria 1-2), green before any model change at a19bc2a6:
  - `bin/rspec spec/requests/account_deletion_spec.rb -e 'with a full history'`: both examples passed. The expected hash is the per-table delta the old code produced.
- Red first (b978ca70, before the model change):
  - `bin/rspec spec/requests/account_deletion_spec.rb:170` "deletes a Skipper history in the same number of statements however many messages it holds": `expected: 32 got: 63`
  - `bin/rspec spec/requests/account_deletion_spec.rb:208` "deletes likes, recasts, follows, blocks, device tokens, shares and memberships in the same number of statements however many there are": `expected: 47 got: 75`
  - `bin/rspec spec/models/chat_spec.rb:29` "deletes its messages in one statement": `expected: 1 got: 5`
  - `bin/rspec spec/models/user_spec.rb:200` "cascades with delete_all only to models with nothing to run on destroy": `actual collection contained: [["User", "trip_users"]]` (all ten new delete_all associations listed as missing)
- Test fixes in 80ddc50f, found when the code went in: (a) the file-wide `before { sign_in user }` queued a second Devise trackable UPDATE onto the first deletion in each budget example, an off-by-one unrelated to the cascade. The budget group now calls `Warden.test_reset!` first. (b) `model < Reportable` returns nil, not false, for an unrelated module, so the check now uses `model.include?(Reportable)`.
- bin/e2e: could not run here. The installed Playwright 1.65.2 needs chromium-headless-shell-1255; only -1243 is in /opt/pw-browsers, and the session proxy refuses cdn.playwright.dev. No e2e spec was added or changed. Criterion 7's journey ("account deletion: ...") runs in CI's e2e job.
- Files changed: app/models/chat.rb, app/models/user.rb, app/models/concerns/follow_graph.rb, app/models/concerns/blocking.rb, spec/requests/account_deletion_spec.rb, spec/models/chat_spec.rb, spec/models/user_spec.rb, docs/app_map.yml (accounts notes).
- For the reviewer:
  1. The `:allow_n_plus_one` count goes from 2 to 4, against the design decision that it must not rise. The criteria 1-2 examples need a full history, and that history runs the row-by-row cascades the card keeps on purpose. Prosopite then fires on reports, likes, comments, recasts and attachments per post, catch and comment, plus a per-spot loop when there are several solely-owned spots. I cut the history down to one solely-owned spot, but posts, catches, comments and the avatar together still fire it. The tag sits once on the `describe 'with a full history'` group, with a comment. Criteria 3-4, the budget examples, carry no tag.
  2. The renamed "deletes an account with a full post, catch and comment history" was tried without its tag after the change. Prosopite still fires (reports, likes and active_storage_attachments per record), so the tag stays and its comment now names those cascades.
  3. The criterion 1 hash records `active_storage_attachments => 1` and no change in `active_storage_blobs`: the avatar blob is purged later by a job, which does not run under the `:test` adapter.
  4. Criterion 6 also pins the exact set of delete_all associations, so a new delete_all has to be added to the list and pass the same checks.

## Review
History: round 1 (2026-12-22): approve, head 5a81a456, no blocking findings. Round 2 (2026-12-23): diff identity same after clean catch-up (ffd1bca8/2648acf6 -> a290526f/7d2f3c5a), approve kept.

Round 3 (2026-12-24, code-reviewer): catch-up re-review. The catch-up was not clean (old base a290526f, old head 7d2f3c5a, new main 1b987bb3, new head 24463a1a), so this is a full review of `git diff 1b987bb3 24463a1a`.

Verdict: approve

- Diff: the same 8 files as before. Outside `docs/app_map.yml`, `git diff a290526f 7d2f3c5a` and `git diff 1b987bb3 24463a1a` are byte-identical once `index` lines are ignored. In `docs/app_map.yml` the card's own added lines are identical too: the accounts paragraph comes after main's reworded S2F-168 sentence, and main's wording is kept exactly. `bin/catch-up-check` reports "not clean" (exit 1) only because of the merge conflict in the registry.
- Every user row is still removed: criteria 1 and 2 are green on 24463a1a. That covers the literal per-table delta over every table and the FK sweep over every `users` foreign key, together with QA's bystander and counter-cache examples. Main added no table, so the snapshot's table list is unchanged.
- Main's changes since a290526f that could matter here: two migrations. `20261222200000` adds `users.share_recheck_done_at`, a column on the deleted row itself. `20261223100000` adds `catches.client_uuid`/`sent_late` and a unique index on `(user_id, client_uuid)`; catches are still destroyed through `has_many :catches, dependent: :destroy`. Neither adds a table, an FK to `users` or a user-owned association. In `app/models`, main changed `comment.rb` (a `visible_to` scope), `trophy.rb` (`public_spot?`), `embeddable_link.rb` (a Vimeo `dnt=1` flag) and `uploaded_image.rb` (an `after_save` rescrub on image-accepting models). None of these adds an association. None touches a delete_all target either (Message, UserSpot, Like, Recast, DeviceToken, SpotShare, Follow, Block): none of them accepts an image, and criterion 6's guard spec stays green. There are no new personal-best, bite-report or share-link tables or associations on main: bite reports are `spot_reports`, destroyed row by row as before, and `SpotShare` is unchanged.
- Specs run locally on 24463a1a (test DB spot2fish_test_s2f182rv): the card's Verify specs and the mutation-subject neighbours, `spec/requests/account_deletion_spec.rb`, `spec/models/chat_spec.rb`, `spec/models/user_spec.rb`, `spec/models/block_spec.rb` and `spec/requests/blocks_spec.rb`, ran 93 examples with 0 failures.
- `CI gate` on 24463a1a: completed success (26 success, 5 skipped, none failed; RSpec, Playwright e2e and the 4 mutant shards all succeeded).
- Test-first history is unchanged: a19bc2a6 and b978ca70 (tests) come before 5a81a456 (code), and the Red-first lines are in `## Dev`.

Findings: none blocking.

Optional: as before, trim the "spots cascade their own children" wording in the tag comment at spec/requests/account_deletion_spec.rb:20. The `abraham_histories.creator_id` leftover (no FK) that QA noted is pre-existing and out of scope; it deserves its own idea.

Review-only principles: 1 ok · 2 n/a · 3 ok (the `:allow_n_plus_one` reasons are unchanged and still true) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 ok · 11 n/a · 12 ok

## QA
Round 1 (2026-12-22, qa): PR 419, branch head 5a81a456, then 2648acf6 (QA test-only commit). Earlier rounds: none.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Same rows removed, table by table | pass | `account_deletion_spec.rb` "removes the same rows from every table as before". Green on branch and with the four model files reverted to origin/main (that is, on the old code). Reverting `likes` to `:nullify` makes it fail. Hands-on, row level (below). |
| 2 | No row points at the deleted angler | pass | "leaves no row in any table pointing at the deleted angler". Green on old and new code. Hands-on: 17 FK columns to `users`, 0 leftovers. |
| 3 | Skipper history in flat statements, untagged | pass | "deletes a Skipper history in the same number of statements..." (no tag). Fails when `Chat#messages` goes back to `:destroy`. Dev log: one `DELETE FROM "messages" WHERE chat_id` per chat. |
| 4 | Likes/recasts/follows/blocks/tokens/shares/memberships flat, untagged | pass | "deletes likes, recasts, follows, blocks, device tokens, shares and memberships...". I reverted each of the 10 switched associations to `:destroy` one at a time; this example failed every time. |
| 5 | Chat deletes messages in one DELETE | pass | `chat_spec.rb` "deletes its messages in one statement". Fails on revert, and it also checks another chat's message survives. |
| 6 | delete_all only to models with nothing to run on destroy | pass | `user_spec.rb` "cascades with delete_all only to models...". It fails when Like gains `after_destroy`, Recast gains `after_commit on: :destroy`, DeviceToken gains an attachment, SpotShare gains a dependent child, or comments/reports/spot_reports switch to delete_all. Gap noted by review (counter caches and `touch:`) is closed by a new QA example (below). |
| 7 | Old behaviour holds, plus the e2e journey | pass | The only lines removed from the spec are the example the card said to replace. The existing examples are green on old and new code. Dropping `prepend: true` fails "destroys solely-owned spots..." and the C1 example. The e2e journey (`e2e/journeys.spec.ts:1231`) passed in CI `Playwright e2e` on 5a81a456 (not runnable locally: Playwright browser version). Hands-on: web DELETE gave 303 to `/`, then `/feed` redirected to sign-in, and sign-in was refused. |

QA tests added (commit 2648acf6, tests only, pushed):
- `spec/requests/account_deletion_spec.rb` "bulk-deletes only the angler's own rows, never a bystander's". C1 compares counts only, and its history has no follows, blocks, likes or messages between other anglers, so an over-broad bulk delete went unnoticed. Two injected over-broad deletes survived every developer spec: one removed follows made by the people the angler follows, the other removed blocks made by the angler's followers. This example kills both. It also fails if a chat wipes other chats' messages.
- `spec/models/user_spec.rb` "delete_all cascade targets carry no counter caches and touch no parent". This is the reviewer's optional gap: Rails decrements counter caches in `destroy_row`, not in a callback. Proven: adding `counter_cache: true` to `Recast#post` makes it fail.

Hands-on (dev DB `spot2fish_dev_s2f182`, `db:seed`, server on port 3082, sign-in form as QA Angler, then a real `DELETE /users` with CSRF):
- Built a rich history for QA Angler on top of the fixtures: 2 chats with 26 messages, 4 posts liked and recast by 3 others, 5 likes, 5 recasts and 5 comments on others' posts, 6 follows (both ways), 2 blocks (both ways), 3 device tokens, 2 spot shares (one received, plus QA Friend's of the angler's spot), 4 spot memberships (3 solely-owned, 1 co-owned), 2 trip memberships, 2 catches, 1 bite report, 1 filed report.
- Snapshot: md5 of every row of all 46 tables, before and after (1345 rows, then 1250). Every one of the 95 removed rows belongs to the angler or is a child of its own posts or solely-owned spots. The co-owned spot stays, with only the membership removed. The trips stay. Only one row changed: `trips.creator_id` set to NULL on QA Weekend Trip. That is the existing DB `on_delete: :nullify` and is not touched by this PR. The deletion took 57 DELETE statements and 1.95 s.
- QA Friend: signs in, sees `/feed` (200), and keeps their post and QA Weekend Trip. Nothing else of theirs moved.
- Pre-existing, out of scope (not caused by this PR): `abraham_histories` keeps a row with `creator_id` = the deleted id. It has no FK, so criterion 2's FK sweep cannot see it. It deserves its own idea, a small user-data-deletion gap.

Other checks: SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: 59/59 each. `bin/mutation-test --subject app/models/concerns/blocking.rb`: 13/13 killed. `bin/tests-accompany-code`: ok. CI on 5a81a456: `CI gate` green (RSpec incl. changed-lines, Mutants, Tests accompany code, Playwright e2e). On 2648acf6, all checks green so far, but `CI gate` was still in progress when I wrote this. Ran `bin/verify --fast` (passed) and `bin/spec-for --no-system` (533 examples, 0 failures). The full `bin/verify` was not run (CI covers it). The test-only push moves the head, so risk needs a re-score on 2648acf6.

Verdict: pass

## Risk
Verdict: hard_stop
History: round 1, head 2648acf6, hard_stop/high; round 2, head 7d2f3c5a, hard_stop/high; this is round 3 (head 24463a1a).

- Re-score 2026-12-24: head 24463a1a (PR 419) against origin/main 1b987bb3 (also the merge base), after a not-clean catch-up (docs/app_map.yml) that the full re-review approved: hard_stop/high.
- Tier high, 62 structural points: auth +20 (`app/models/user.rb`), skipper_ai +15 and raw_coordinates +15 (`app/models/chat.rb`; the latter is a false match on the word "long" in a comment), size +12 (8 files, 358 lines). Still high without the false match (47).
- Changed-line coverage 100% (6/6), tier needs 95%.
- Gaps: none. Without the stop the verdict would be auto_merge.
- Hard stop (raised by the scorer; the script printed `auto_merge`, exit 0, because its delete-data patterns only cover `db/` and `lib/tasks`):
  1. user_data_deletion: the account-deletion cascade changes from `destroy` to `delete_all` in `app/models/user.rb`, `app/models/chat.rb`, `app/models/concerns/follow_graph.rb` and `app/models/concerns/blocking.rb`. The card records Scott's approval at 2026-12-22T14:34Z; he merges.
- CI: `CI gate` completed success on 24463a1a; no failed check runs.
- Local specs: full suite not re-run this round (per the orchestrator; `CI gate` is the full run). Coverage comes from the account_deletion, chat, user, block and blocks specs: 93 examples, 0 failures.

## Conflicts
History: round 1 (2026-12-24): docs/app_map.yml, resolved.

- Merged origin/main 1b987bb3 into the branch (71 commits) in /home/user/wt/S2F-182. New head 24463a1a, pushed. No rebase, no force-push.
- `docs/app_map.yml` (accounts feature notes): main (S2F-168, #425) reworded the signup-word sentence (DNT/Sec-GPC stores nothing and forgets a kept word); this branch appended the S2F-182 account-deletion paragraph after that sentence. Kept main's wording exactly and the branch's paragraph after it, unchanged.
- No other file conflicted. Main changed none of the branch's code or spec files (`user.rb`, `chat.rb`, `blocking.rb`, `follow_graph.rb`, the cascaded models, the three spec files). `db/schema.rb` unchanged after `db:prepare` ran main's migrations.
- Quick check: card Verify specs (`spec/requests/account_deletion_spec.rb`, `spec/models/chat_spec.rb`, `spec/models/user_spec.rb`) 59 examples, 0 failures; `bin/app-map --check` OK; `bin/verify --fast` passed (555 examples, 0 failures; vitest 16/16). Full `bin/verify` not run: `CI gate` on 24463a1a is the full run.
- Catch-up: not clean (old base a290526f, old head 7d2f3c5a, new main 1b987bb3, new head 24463a1a). `bin/catch-up-check` exit 1: "merging the old head with the new main conflicts" (registry docs/app_map.yml changed on both sides: allowed).
- user_data_deletion hard stop still applies: Scott merges.

Verdict: resolved
