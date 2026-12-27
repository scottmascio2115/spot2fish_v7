---
id: S2F-127
title: Unit specs for LocationRefresh, PngChunkChecksums, SmokeAccount and UsStates
status: released 
idea: I-091
branch: card/S2F-127-location-png-smoke-states-specs
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-123, S2F-126, S2F-128, S2F-132, S2F-135]   # judge 2026-12-21: docs/app_map.yml (all), spec/coverage/floor.rb (S2F-126)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: auto_merge/low
pr: 377
---

## Why
I-091 lists modules that no spec names and that are reached only indirectly:
- `LocationRefresh`, which decides when a spot calls Nominatim. `spec/models/spot_spec.rb` covers part of it.
- `PngChunkChecksums`, which repairs PNGs after GPS scrubbing. It is called only from `PhotoLocationScrubber`.
- `SmokeAccount`. `spec/models/user_smoke_test_spec.rb` covers its scopes and purge, but not the `smoke_signups`
  scope or the reserved-address validation as rules.
- `UsStates`. Only one `spot_spec` example goes through it.

A broken rule in these modules would hit Nominatim's usage limits, upload photos that decoders reject, let a real
person register a reserved smoke address, or split the spot directory by state. None of that would fail a named
test. This card adds tests only and pins how the modules behave today.

## Acceptance criteria
These are modules with no UI, so only the unit level applies. The request and e2e paths through them already
exist: `spec/requests/photo_uploads_spec.rb`, `spec/requests/smoke_signup_spec.rb`, `spec/requests/spots_spec.rb`.

1. LocationRefresh geocodes a spot only when it needs it:
   - On create: a spot that has lat/long and no city enqueues `GeocodeSpotJob` with `refresh: false`. One that has a
     city enqueues nothing. One without lat or long enqueues nothing.
   - On update: moving a spot that has a city enqueues once, with `refresh: true`. Moving a spot whose city is blank
     enqueues with `refresh: false`. A move saved together with a new city, state or country (any one of the three)
     enqueues nothing. A save that does not change lat or long enqueues nothing, and neither does clearing the
     coordinates.
   - Rollback: a spot save that is rolled back (inside a transaction that raises) enqueues nothing. The hook is
     `after_commit`.
   Verify: unit: `spec/models/concerns/location_refresh_spec.rb` "on create, geocodes only a spot with coordinates and no city" · "on update, geocodes only a move whose location was not written in the same save" · "does not enqueue when the save is rolled back"
2. PngChunkChecksums repairs PNG chunk CRCs and nothing else:
   - Data that does not start with the PNG signature comes back byte for byte unchanged, including an empty string
     and a string shorter than the signature. A PNG whose chunk data was changed in place comes back with every
     chunk's CRC equal to `Zlib.crc32(type + data)`, and every other byte unchanged. A PNG that already has correct
     CRCs comes back identical.
   - Truncated input: when the last chunk is cut short (its stated length runs past the end of the data), the chunks
     before it are repaired, the partial chunk's bytes are left as they are, and no error is raised.
   - Round trip: `spec/fixtures/files/gps.png`, run through `PhotoLocationScrubber`, still decodes as a PNG of the
     same width and height (read with the image library the app already uses), and has no GPS text left.
   Verify: unit: `spec/services/png_chunk_checksums_spec.rb` "returns non-PNG data unchanged" · "rewrites each chunk CRC after an in-place edit" · "leaves a valid PNG identical" · "repairs whole chunks and leaves a truncated tail untouched" · "a scrubbed fixture PNG still decodes at its original size"
3. SmokeAccount reserves the smoke sign-up address, finds smoke sign-ups exactly, and purges only its own content:
   - Reserved addresses: a new user whose email matches `SmokeGate::SIGNUP_EMAIL` is invalid (`email` error "is
     reserved") unless `smoke_test` is true. The match ignores case and surrounding whitespace, as
     `SmokeGate.signup_email?` does. An address that is close to the pattern but does not match (15 hex digits,
     uppercase hex, another domain) is valid. The rule only applies on create: updating an existing account is not
     checked.
   - `User.smoke_signups` returns only flagged accounts whose address matches the exact pattern. It leaves out a
     flagged account on another address (the dedicated smoke account), an unflagged user, and a flagged address that
     matches the LIKE prefix but not the regex.
   - Purge: `purge_smoke_content!` returns a count for each of `posts`, `catches`, `comments`, `likes`,
     `spot_reports` and `spots`. Running it a second time returns all zeros. It destroys the account's spots (and so
     their `user_spots` rows), and leaves a spot owned by another user alone.
   Verify: unit: `spec/models/concerns/smoke_account_spec.rb` "reserves the smoke sign-up address pattern for flagged accounts on create" · "smoke_signups is flagged AND exact-pattern only" · "purge returns per-type counts, is idempotent, and only destroys the account's own spots"
4. UsStates: `expand` turns every one of the 51 codes in `NAMES_BY_CODE` (50 states plus DC) into its full name,
   ignoring case and surrounding whitespace ("fl", " FL "). Full names, non-US codes such as "ON" and "BC", `nil`
   and `""` come back unchanged (the same object). The table has exactly 51 entries and its values are unique.
   Verify: unit: `spec/lib/us_states_spec.rb` "expands every US code case-insensitively and passes anything else through"

## Design decisions
- Tests only. Do not change any file under `app/` or `lib/`. If an example shows a bug, do not assert the wrong
  behaviour and do not fix it. Record it under `## Dev` in this card as a finding.
- New files: `spec/models/concerns/location_refresh_spec.rb`, `spec/services/png_chunk_checksums_spec.rb`,
  `spec/models/concerns/smoke_account_spec.rb`, `spec/lib/us_states_spec.rb`. Do not move or edit the existing
  examples in `spec/models/spot_spec.rb` or `spec/models/user_smoke_test_spec.rb`. Some overlap with them is fine.
- LocationRefresh: test it through `Spot`, the only model that includes it. Use the `:test` adapter matchers
  (`have_been_enqueued` / `have_enqueued_job`) as `spot_spec.rb` does. Make no network call; the job is only
  enqueued, never performed.
- PngChunkChecksums: build small PNGs in the spec from bytes (signature, IHDR, IDAT, IEND, with `Zlib.crc32` and
  `pack('N')`), so each example shows its input. Use the fixture only for the round-trip example of criterion 2. To decode, use whichever
  image library `PhotoLocationScrubber` or its spec already uses; do not add a gem.
- `repair` mutates its argument and returns it. Pass `.dup` of a binary string, and pin that it returns the same
  object.
- UsStates: loop over `UsStates::NAMES_BY_CODE` for the expansion, and also hard-code 3 known pairs ("FL" =>
  "Florida", "DC" => "District of Columbia", "WY" => "Wyoming") so that an edit to the table itself is caught.
- Add each new spec file to its feature's `specs:` list in `docs/app_map.yml`: location_refresh to `spots`,
  png_chunk_checksums to `moderation`, smoke_account to `platform`, and us_states to the feature whose `code:`
  lists `lib/us_states.rb` (run `bin/app-map for lib/us_states.rb`).
- Floor deliverable (moved here from the criteria by the judge; checked by the aggregate `RSpec` check's job summary,
  critical-files table, on this PR): `app/models/concerns/location_refresh.rb` and `app/services/png_chunk_checksums.rb`
  are added to `CRITICAL_FILES` in `spec/coverage/floor.rb` (under "Spot location privacy"), each with the line and
  branch numbers this PR's merged CI result gives for it, rounded down to a whole percent, and the aggregate `RSpec`
  check passes. Push the specs, read the merged numbers from the job summary, then add the two entries in the same
  PR. Change no other number in that file.
- Judge: adding `app/models/concerns/location_refresh.rb` and `app/services/png_chunk_checksums.rb` to CRITICAL_FILES is not a `gate_integrity` stop (raise-only, not a risk_score.rb gate path, precedent S2F-089/S2F-090). Condition: the floor.rb diff is exactly those two added entries, numbers from this PR's merged CI result rounded down; touching any existing number, entry or OVERALL is a gate_integrity stop.
- Judge: `purge_smoke_content!` in a spec is not `user_data_deletion`: that category is migrations, rake tasks, seeds and production data, and this calls existing code on factory rows in the test DB.

## Out of scope
- Any change to LocationRefresh, GeocodeSpotJob, PhotoLocationScrubber, SmokeAccount, SmokeGate or UsStates.
- Canadian province expansion (UsStates passes it through on purpose).
- `config/mutation.yml`, `.github/`, `bin/verify`, gate scripts, `.claude/`.

## Notes for the developer
- Code: `app/models/concerns/location_refresh.rb`, `app/services/png_chunk_checksums.rb` (called from
  `app/services/photo_location_scrubber.rb`), `app/models/concerns/smoke_account.rb` + `lib/smoke_gate.rb`
  (`SIGNUP_EMAIL`, `SIGNUP_EMAIL_SQL`, `SIGNUP_EMAIL_LIKE`, `signup_email?`), `lib/us_states.rb` (used by
  `Spot` `normalizes :state`).
- Invariants: Nominatim politeness (no geocode on an unrelated save); photo GPS scrubbing (part of spot privacy). A
  scrubbed PNG that fails to decode would push users to re-upload, or into a fallback that keeps the original.
- QA step before handing over (moved here from the criteria by the judge): the four new files pass `bin/spec-for`
  and `bin/flake-detect rspec --runs 5 -- <the four new files>`, with no prosopite allowlist change.
- Purge counts come from `destroy_all.size`. Liking your own post gives one like. Seed so that each count is at
  least 1 on the first run.
- `smoke_signups` combines a SQL `LIKE` and a Postgres `~`. Seed the near-miss rows with `smoke_test: true`
  directly (`update_column`), so the validation does not stop you from creating them.

## Log
- 2026-12-21 refiner: created from I-091 (card 2 of 3)
- 2026-12-21 judge: revise (gate 1 round 1): (1) 12 criteria, cap is 6: one criterion per module: LocationRefresh 1+2+3, PngChunkChecksums 4+5+6, SmokeAccount 7+8+9, UsStates 10; move 11 (floor entries) into Design decisions as a deliverable checked by the aggregate RSpec job and 12 (spec-for/flake-detect) into Notes as a QA step; keep every example name as a Verify. Floor additions ruled acceptable under the Judge decision's conditions. Judge filled overlaps [S2F-123, S2F-126, S2F-128, S2F-132]. Otherwise sound: tests only, no gem, no network, near-miss rows seeded with update_column; flag none, hard_stop [].
- 2026-12-21 refiner: applied judge fixes (round 1): one criterion per module (LocationRefresh 1+2+3, PngChunkChecksums 4+5+6, SmokeAccount 7+8+9, UsStates 10); moved 11 (floor entries) into Design decisions and 12 (spec-for/flake-detect) into Notes as a QA step; added S2F-135 to overlaps (docs/app_map.yml). Now 4 criteria, every example name kept as a Verify.
- 2026-12-21 judge: approve (gate 1 round 2): 4 observable criteria, one per module, four new spec files mapped in docs/app_map.yml; two added CRITICAL_FILES entries only, under the round-1 conditions; purge on factory rows is not user_data_deletion. flag none, hard_stop [].

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/377 (branch `card/S2F-127-location-png-smoke-states-specs`, head `06899eb2`), assigned to scottmascio2115.
- Quick checks (2026-12-21, all passed): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main` ("No behaviour change in app/ or lib/"), `bin/app-map --check`, `bin/rubocop` on the new files. `CI gate` on `06899eb2`: **green**, including the aggregate `RSpec` check that applies the floor.
- QA step from Notes: `bin/flake-detect rspec --runs 5 -- <the four files>`: 12 tests, same result in all 5 runs. No prosopite allowlist change. `SPEC_CLOCK` utc-midnight / month-end / year-end / leap-day: 12 examples, 0 failures each. No dated records are created, so no `travel_to` was needed.
- e2e: none added. The card limits this to unit level, and the request and e2e paths already exist.
- Red first: this is a test-only card, so the code already existed and every spec passed on its first run. To show each spec fails for the rule it pins, I put one fault at a time into the code in my worktree, ran the spec, then reverted with `git checkout` (none of these faults were committed):
  - `after_commit` -> `after_save` in location_refresh.rb: `bin/rspec spec/models/concerns/location_refresh_spec.rb` -> 3 examples, 3 failures (including "does not enqueue when the save is rolled back")
  - `refresh: city.present?` -> `refresh: false`: 1 failure, "on update, geocodes only a move whose location was not written in the same save"
  - create ignores city (`return true if previously_new_record?`): 1 failure, "on create, geocodes only a spot with coordinates and no city"
  - lat/long presence guard deleted: 2 failures (create + update)
  - `city.blank? ||` dropped from the move rule: 1 failure, "on update, ..."
  - png_chunk_checksums.rb truncation guard removed: `bin/rspec spec/services/png_chunk_checksums_spec.rb` -> 1 failure, "repairs whole chunks and leaves a truncated tail untouched"
  - non-PNG data returned as `data.dup`: 1 failure, "returns non-PNG data unchanged"
  - CRC over data only (type left out): 4 failures ("leaves a valid PNG identical", "rewrites each chunk CRC after an in-place edit", truncated tail, scrubbed fixture)
  - smoke_account.rb `on: :create` removed: 1 failure, "reserves the smoke sign-up address pattern for flagged accounts on create"
  - regex `~` dropped from `smoke_signups`: 1 failure, "smoke_signups is flagged AND exact-pattern only"
  - `spots:` dropped from the purge hash: 1 failure, "purge returns per-type counts, ..."
  - us_states.rb `.strip` removed, and separately a 52nd entry added: `bin/rspec spec/lib/us_states_spec.rb` -> fails in both cases
- Floor: `app/models/concerns/location_refresh.rb` and `app/services/png_chunk_checksums.rb` added to `CRITICAL_FILES` (Spot location privacy) at `{ line: 100, branch: 100 }`. I could not download the CI coverage artifact or read the job summary here, so I took the numbers from a local run of only the two new spec files: 15/15 lines + 4/4 branches, and 15/15 lines + 7/7 branches. The merged result can only be at least that, and the aggregate `RSpec` floor check passed on `06899eb2`. The diff adds exactly those two lines, placed after `app/models/spot.rb` so they sit apart from the S2F-126 line after `seo_helper.rb`. No existing entry, number or OVERALL changed.
- Files: `spec/models/concerns/location_refresh_spec.rb`, `spec/services/png_chunk_checksums_spec.rb`, `spec/models/concerns/smoke_account_spec.rb`, `spec/lib/us_states_spec.rb` (new); `docs/app_map.yml` (4 spec lines: spots, moderation, platform, public_seo); `spec/coverage/floor.rb` (2 entries).
- Findings (bugs or card notes; not fixed, not asserted):
  1. **Bug (minor):** `purge_smoke_content!` reports `spots: 1` when called a second time on the **same in-memory user**. `destroy_owned_spots` reads the `spots` association, which is still loaded and still holds the spot that was already destroyed, so it runs `destroy!` on it again and counts it. The database is unaffected (that DELETE hits no rows); only the returned count is wrong. Called on a freshly loaded user, the second run returns all zeros, and that is what the spec pins (`User.find(id).purge_smoke_content!`). Possible fix for a follow-up: `spots.reset` or `spots.reload.to_a` in `destroy_owned_spots`.
  2. **Card inconsistency:** criterion 3 lists "uppercase hex" as a valid near miss, but it also says the match ignores case, as `SmokeGate.signup_email?` does (it downcases, and Devise downcases emails too). The code treats an address with uppercase hex as reserved. The spec pins that, and uses uppercase hex as a near miss only for `smoke_signups`, where Postgres `~` is case-sensitive.
  3. **Note:** `spots.lat` and `spots.long` are NOT NULL and validated, so the concern's "no coordinates" guard cannot be reached through a real save. The spec reaches it by clearing the coordinate in memory inside `Spot.transaction`, after the save and before the commit (that is when `after_commit` reads it). Separate examples show that a save without coordinates is refused, so nothing is enqueued.
- Also for the reviewer: a smoke account that co-owns a spot with another user would have that shared spot destroyed by the purge (`spots` covers every spot it is linked to). The card does not ask for this, so there is no spec for it; flagged only.
- Test DB note: on a fresh worktree, `db:prepare` runs the seeds into the test DB (23 users, 510 spots), and I truncated it before running specs (`RAILS_ENV=test bin/rails db:truncate_all`).

## Review
Round 1 (2026-12-21), main `0bb0e761`, head `06899eb2` (merge-base = main).

Verdict: approve

Findings: none blocking.

Checked:
- Scope: the diff is 4 new spec files, 4 `specs:` lines in `docs/app_map.yml` (spots, moderation, public_seo, platform; `bin/app-map --check` OK) and 2 lines in `spec/coverage/floor.rb`. Nothing under `app/`, `lib/`, `config/`, `.github/`, `script/`, `bin/`, `.claude/` or `config/mutation.yml`.
- Floor (judge's raise-only condition): the `floor.rb` diff only adds `app/models/concerns/location_refresh.rb` and `app/services/png_chunk_checksums.rb` at `{ line: 100, branch: 100 }` under "Spot location privacy". No existing entry, number or OVERALL changed. The numbers came from a local run, but the aggregate `RSpec` job ("Merge coverage and enforce the floor", run 50713280824) passed with them on `06899eb2`, so the merged result is 100/100 for both, which rounded down gives the same value. Not a gate_integrity stop.
- CI: `CI gate` on `06899eb2` succeeded (RSpec, both legs, Playwright, lint, Brakeman, gitleaks all succeeded).
- Criteria 1-4: every Verify example name exists with the stated assertions. Locally (own worktree and test DB, truncated after seeding) the 4 files give 12 examples, 0 failures, and rubocop is clean. I put in my own faults and each one turns its spec red: create ignoring city (location_refresh 1 failure), CRC over data only (png 3 failures), regex dropped from `smoke_signups` (1 failure), `.strip` dropped from `UsStates.expand` (1 failure). Reverted, nothing committed.
- Test-first: this card adds tests only, so there is no code to come after them. Commit 1 is the specs, commit 2 the floor. `## Dev` records a fault-injection `Red first:` per rule. No e2e is needed: the modules have no UI, and the card scopes this to unit tests.
- Untrusted input: I-091 is `Source: maintainer`. No new host, env var, route or surface.
- No stubs of the thing under test. Jobs are only enqueued, with no network. No coverage skips, mutation entries or prosopite changes.

Optional:
- Criterion 3 contradicts itself ("ignores case" vs "uppercase hex is valid"). The spec pins the code (uppercase hex is reserved by the validation, and a near miss for the case-sensitive `~` in `smoke_signups`). I think that is the right reading. Next time, have the refiner fix the criterion wording.
- Dev finding 1 (`purge_smoke_content!` on the same in-memory user reports `spots: 1` again from the cached association) and the co-owned-spot purge note are worth an idea for a follow-up card.

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disabled checks) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (fault-injected; no stub of the unit under test) · 10 n/a · 11 n/a (no UI) · 12 ok (commits/PR carry only the repo owner's login in the attribution marker; no emails or account details)

## QA
Round 1 (2026-12-21), branch head `06899eb2` -> `290b0935` (my test-only commit; re-score risk on the new head). Own worktree `/home/user/wt/qa-S2F-127`, test DB `spot2fish_test_qa127` (truncated after seeding).

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | LocationRefresh geocodes only when needed (create / update / rollback) | pass | `spec/models/concerns/location_refresh_spec.rb`: the 3 Verify examples pass. QA added "does not geocode an unnamed spot on a save that does not move it" (blank-city spot: rename, state write, no-op save, touch, same coords as strings enqueue nothing; a move enqueues `refresh: false`). Mutant `city.blank? \|\| (moved? && ...)` survives the dev's 3 examples and fails mine. |
| 2 | PngChunkChecksums repairs CRCs only | pass | `spec/services/png_chunk_checksums_spec.rb`: the 5 Verify examples pass (empty, shorter-than-signature, same object, byte-diff limited to the 4 CRC bytes, truncated tail, MiniMagick decode of scrubbed `gps.png` at the same size). QA added "survives an absurd chunk length and repairs zero-length chunks mid-stream" (length 0xFFFFFFFF: no raise, bytes unchanged); removing the length guard fails it. |
| 3 | SmokeAccount reserved address, exact `smoke_signups`, purge | pass (see findings) | `spec/models/concerns/smoke_account_spec.rb`: the 3 Verify examples pass. QA added "purge leaves every other user's posts, catches, comments, likes and spot reports alone"; a mutant that destroys every row of a type (except posts) passes the dev's purge example and fails mine. |
| 4 | UsStates expand / table | pass | `spec/lib/us_states_spec.rb`: loops all 51 codes, pins FL/DC/WY, `equal` (same object) for pass-throughs, nil, "". |

Other checks: `SPEC_CLOCK` utc-midnight / month-end / year-end / leap-day: 15 examples, 0 failures each (no dated records). `bin/flake-detect rspec --runs 5` over the 4 files: 15 tests, same result every run. No prosopite allowlist change. No app file changed, so no `config/mutation.yml` subject applies. On `06899eb2`: `CI gate`, `RSpec` (floor), `Tests accompany code` all success. Floor entries still valid (my examples only add coverage). Flag: none. iOS: no. No UI, so no app run or screenshots.

Findings (not fixed; for a follow-up idea):
1. Confirmed dev finding 1: a second `purge_smoke_content!` on the same in-memory user returns `spots: 1` (stale `spots` association). Criterion 3 says "a second time returns all zeros"; the spec pins it on a fresh load (`User.find`), as the rake task does. Count only, the DB is not touched.
2. Confirmed: a spot co-owned by a smoke account and another user is destroyed by the purge. Only the seeding tasks create co-owned spots today, so a smoke account cannot reach it in production.
3. New, latent: a spot created and then updated in the same transaction (`Spot.transaction { s = create(:spot, city: nil); s.update!(name: 'x') }`) is never geocoded, because `previously_new_record?` is false by commit time and the last save did not move it. No app code path does this today (`SpotsController#create` saves once, Spot has no attachments or callbacks that re-save).
4. Card wording: criterion 3 lists "uppercase hex" as a valid near miss and also says the match ignores case. The spec follows the code (reserved by the validation; a near miss for the case-sensitive `~` in `smoke_signups`). The refiner should fix the wording on later cards.

Ran: the 4 card spec files, `bin/verify --fast` (passed), `bin/spec-for --no-system` over the card's app, lib and spec files (3034 examples, 0 failures, 63 pending), rubocop on the 4 files (clean). The full `bin/verify` was not run; `CI gate` on `290b0935` is the full run.

Verdict: pass

History: QA r1 2026-12-21 pass (3 QA examples added at 290b0935).

## Risk
Round 1 (2026-12-21), head `290b0935`.

Verdict: auto_merge

- Tier low, 12 structural points (size only: 6 files, 472 lines, all under `spec/` plus 4 lines in `docs/app_map.yml`). Changed-line coverage 100% (0 of 0: no line under `app/` or `lib/` changed), tier needs 80%.
- Hard stops: none. `spec/coverage/floor.rb` diff is exactly two added entries (`location_refresh.rb`, `png_chunk_checksums.rb`, 100/100); no existing number, entry or OVERALL changed, so not gate_integrity (judge-approved).
- Local run (own worktree and test DB): the 4 new spec files 15 examples, 0 failures. System specs not run locally (card has none); `CI gate` decides.
- `CI gate` on `290b0935`: completed, success (RSpec incl. floor, RSpec system, Vitest, RuboCop, Brakeman, runtime smoke, upgrade checks all success).
- Sanity check: no raise. The follow-ups from QA (stale-association purge count, co-owned spot purge, create-then-update in one transaction) are existing behaviour, not gaps in this card.
- Gaps: 0

History: none earlier.

## Release
- 2026-12-22 releaser: shipped in batch PR 411 (this card's PR 377), merge commit 7d1dca60b457f8eb7ab7e8422cab02293bac6ecf at 17:21:21Z (head aca31fe9a7d61a4cdc23f61c10fdad2335a8b40b).
- Previous release (rollback target): Heroku v271, commit 95300df524f95b09df3c9d2c93a631eac96033b9.
- Checked before merge: QA pass; batch re-review approve; batch risk auto_merge/medium on aca31fe9; hard stops re-run by releaser: none; CI gate success; mergeable_state clean; main at 95300df5.
- Daily cap: `bin/release-watch slot` said busy only for the release count (9 of 6); Scott lifted the cap (2026-12-22T12:47:53Z). No newer Heroku release than v271, whose watch had ended healthy.
- Next: release-watcher (one gate and one watch for the batch).
- 2026-12-22 release-watcher: Status: released. Heroku v272 (7d1dca60) live 17:29:23Z (previous v271, 95300df5). Post-deploy gate success, post-deploy-check and Playwright smoke (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51123529011). Sentry watch healthy 17:29:23Z to 18:01:01Z (four foreground windows, checks 5, 5, 5, 4), no reasons. Nothing rolled back.
