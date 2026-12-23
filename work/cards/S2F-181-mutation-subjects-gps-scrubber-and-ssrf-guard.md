---
id: S2F-181
title: The GPS scrubber, its PNG re-signer and the link-preview SSRF guard are mutation-test subjects, so a weakened spec fails CI
status: in_checks
idea: I-102             # with I-103 (and the mutation results of I-104's batch): the config/mutation.yml half that S2F-142 and S2F-144 left out
branch: card/S2F-181-mutation-subjects-gps-scrubber-and-ssrf-guard
depends_on: [S2F-127, S2F-142, S2F-144, S2F-180]  # S2F-127/S2F-142 arrive in batch PR 411, S2F-144 is PR 402 (stacked on 411); S2F-180 changes public_page_fetcher.rb, so its survivors are measured after it
touches_schema: false
ios: false
flag: none              # gate config and specs only
hard_stop: [gate_integrity]  # config/mutation.yml and .github/workflows/mutation.yml paths; Scott approved 2026-12-22T14:34Z
overlaps: [S2F-144, S2F-180, S2F-184]  # spec/services/photo_location_scrubber_spec.rb (S2F-144); public_page_fetcher.rb (S2F-180); config/mutation.yml + .github/workflows/mutation.yml (S2F-184)
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/medium
pr: 433
---

## Why
`PhotoLocationScrubber` keeps the privacy promise that photos don't reveal where you fished;
`PngChunkChecksums` re-signs a PNG after the scrub; `PublicPageFetcher` is the only thing between a
pasted link and cloud metadata, Redis or Postgres. S2F-144 (PR 402) and S2F-142 (PR 411) wrote the
specs that kill their surviving mutants and added coverage floors, but on purpose left
`config/mutation.yml` alone (gate_integrity, Scott only). Until the files are subjects, only the
scratch runs those cards recorded prove the specs: a later spec edit that lets a mutant live again
passes CI. Scott approved adding them 2026-12-22T14:34Z ("Add the photo-location scrubber and that
guard to the mutation tests").

Evidence: work/ideas.md I-102, I-103; `## Dev` of S2F-144 (scrubber 142 killed / 31 survived,
PNG 28 / 2) and S2F-142 (fetcher 79 / 2).

## Acceptance criteria
Nothing here is seen in a browser and no controller action changes, so there is no Playwright or
request level. The proof is the config spec, the unit specs and the mutation check on the PR.

1. `config/mutation.yml` has three new subjects, each with a short comment saying why a wrong line
   there matters:
   - "GPS scrubbing of uploaded photos": `app/services/photo_location_scrubber.rb`, specs
     `spec/services/photo_location_scrubber_spec.rb`, `spec/services/png_chunk_checksums_spec.rb`;
   - "PNG re-signing after a scrub": `app/services/png_chunk_checksums.rb`, specs
     `spec/services/png_chunk_checksums_spec.rb`, `spec/services/photo_location_scrubber_spec.rb`;
   - "SSRF guard for pasted links": `app/services/public_page_fetcher.rb`, spec
     `spec/services/public_page_fetcher_spec.rb`.
   No `only:` on any of them (every method is in scope).
   Verify: unit: `spec/agent_loop/mutation_spec.rb` "parses the real config, and every subject and spec file in it exists"
2. The three files are in the `paths:` list of `.github/workflows/mutation.yml`, so a pull request
   touching any of them runs the mutation check.
   Verify: unit: `spec/agent_loop/mutation_spec.rb` "runs the workflow on a pull request that touches any subject"
3. Every TIFF field type 1..12 is scrubbed by its true size: for an out-of-line GPS value of each
   type (a count that makes it longer than 4 bytes), every value byte is zero after the scrub, in
   little- and big-endian, and no byte after the value changes.
   Verify: unit: `spec/services/photo_location_scrubber_spec.rb` "zeroes every byte of an out-of-line GPS value of each TIFF type (little-endian)" · "(big-endian)"
4. An entry of an unknown type (0 and 13) with count 5 has its 12-byte entry zeroed and the bytes its
   value field points at left unchanged.
   Verify: unit: `spec/services/photo_location_scrubber_spec.rb` "zeroes an entry of an unknown type but leaves the bytes it points at"
5. A first directory (IFD0) whose GPS-pointer entry ends at the very last byte of the data, with the
   GPS directory earlier in the data, still has its coordinates zeroed.
   Verify: unit: `spec/services/photo_location_scrubber_spec.rb` "scrubs GPS found through a pointer entry that ends at the last byte"
6. The size limit is pinned by literal value: `.scrub_file!` scrubs a file of exactly 26_214_400 bytes
   and returns `:unchanged` for 26_214_401 (sizes via a `File.size` stub, as S2F-144's example does).
   Verify: unit: `spec/services/photo_location_scrubber_spec.rb` "scrubs a file of exactly 25 MiB and leaves one byte more alone"
7. Each subject's `equivalent:` list holds exactly the mutants below, each with its reason, using the
   ids `bin/mutation-test --list` prints:
   - scrubber: line 82 drop `.uniq`; line 105 bytes `4 -> 5` (the first-directory offset read);
     line 109 drop `.positive?`; line 124 `fetch` default `0 -> -1`; `TYPE_SIZES` slot 0 `0 -> -1`;
     line 124 bytes `4 -> 5` (the count read); line 139 keep right operand; line 145 keep right
     operand; line 141 drop `.b` on `"\x00"`;
   - PNG: line 27 `12 -> 11`; line 29 `4 -> 5`;
   - fetcher: line 79 `0 -> -1` and `1 -> 2` (the `min_by` sort keys).
   Line numbers are as on main before this card; use whatever the ids are at the head. Reasons are the
   ones in S2F-144's and S2F-142's `## Dev`, rewritten as one or two plain sentences.
   Verify: unit: `spec/agent_loop/mutation_spec.rb` "lists no equivalent mutant in the real config that the mutator does not produce" · CI: a listed mutant that a spec kills is reported stale and fails the mutation check
8. `bin/mutation-test --subject` for each of the three files reports "ok: every mutant is killed or
   listed as equivalent", and the PR's mutation check passes all four parts inside the 780 s budget
   (no part reported unfinished).
   Verify: CI: check "Mutants of the critical files are killed" (1/4..4/4) green on the PR head; `## Dev` records the per-subject killed/equivalent counts and the slowest part's time
9. Every existing subject is unchanged, as is every coverage floor number.
   Verify: review: `git diff` of `config/mutation.yml` shows only added lines; `spec/coverage/floor.rb` untouched

## Design decisions
- Subjects are added at the end of `config/mutation.yml`, scrubber first, then PNG, then fetcher.
  Paths are added to the workflow's "The subjects in config/mutation.yml." block in the same order.
  No other workflow line changes (no budget, shard, timeout or trigger change).
- The S2F-144 survivors that are not equivalent are killed with specs, not listed:
  - `TYPE_SIZES` +-1 for BYTE, SHORT, LONG, SBYTE, SSHORT, SLONG, SRATIONAL, FLOAT, DOUBLE, and
    `TYPE_SIZES[0] 0 -> 1`: a writer may store GPS in any type, so a wrong size leaves coordinate
    bytes behind (criteria 3, 4);
  - line 124 `fetch` default `0 -> 1` (criterion 4);
  - line 108 bytes `4 -> 5 (#3)`: under that mutant a crafted file keeps its GPS (criterion 5);
  - `MAX_BYTES` 25 -> 24 / 26 (criterion 6).
  Write the type table with a helper built on S2F-144's `gps_block` / `GpsBlockBuilder` in
  `spec/support/photo_metadata.rb`; never call or copy the scrubber to build expectations.
- A survivor that is in neither list gets a killing spec. If the developer judges it equivalent, it
  may be listed only with a reason that says why no input can tell the two apart, and `## Dev` flags
  it for the reviewer (review check 10). Never list a mutant to get green.
- Spec lists stay to the files named in criterion 1 (fast unit specs, no request or system specs).
- No production code change. If a new example exposes a real scrubber bug, stop and record it in
  `## Dev` for an idea.

## Out of scope
- `app/models/concerns/uploaded_image.rb` and its fail-open scrub path (I-102's last paragraph).
- Any change to `spec/coverage/floor.rb`, the runner (`script/agent_loop/mutation*.rb`,
  `bin/mutation-test`) or other workflows.
- The `#sentry_test` entry of the "Controller guards" subject (S2F-184).

## Notes for the developer
- Files: `config/mutation.yml`, `.github/workflows/mutation.yml`,
  `spec/services/photo_location_scrubber_spec.rb`, `spec/support/photo_metadata.rb` (helper only if
  needed). All mapped already; run `bin/app-map --check`.
- Start from main after PR 411, PR 402 and S2F-180 have merged. Then:
  `bin/mutation-test --subject app/services/photo_location_scrubber.rb` (and the other two) with the
  subjects added and no `equivalent:` yet, to get the exact survivor ids; write the specs for
  criteria 3-6 first and show the matching survivors killed; then add the equivalents.
- Load: about 173 + 30 + 81 new mutants. S2F-144 measured 173 in about 2 minutes at `--jobs 4`;
  check the PR run's part times against the 780 s budget and record them (criterion 8).
- Invariants: spot privacy (the scrubber is the photo side of it); no feed, Skipper, N+1 or EULA
  change.
- Hard stop note: gate_integrity, Scott approved 2026-12-22T14:34Z.

## Log
- 2026-12-22 refiner: created from the mutation half of I-102/I-103 (Scott approved 2026-12-22T14:34Z); survivors taken from S2F-144 `## Dev` (PR 402, 7c1415cc) and S2F-142 `## Dev` (PR 401/411, b744d236); added depends_on S2F-180 so the fetcher's survivors are measured on its final code. Status approved per orchestrator.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/433 (branch `card/S2F-181-mutation-subjects-gps-scrubber-and-ssrf-guard`). It is stacked: the branch starts from S2F-180 (#417, 8807a350) and merges in S2F-144 (#402, c52c0856). Merge it after #417, #402 and #422.
- Quick checks (2026-12-22): `bin/verify --fast` ok, `bin/lint` ok, `bin/tests-accompany-code --base origin/main` ok (the fetcher change it lists is S2F-180's), `bin/app-map --check` ok.
- CI gate: green on head f4141f14 (2026-12-22). Mutation check parts 1/4..4/4 all "ok: every mutant is killed or listed as equivalent", none unfinished. Time of the "Run the mutants" step per part: 1/4 416 s, 2/4 501 s, 3/4 462 s, 4/4 615 s. The slowest part, 4/4, is within the 780 s budget with 165 s to spare.
- Deviation from the card's design decision "No other workflow line changes": the first push (419c59e1) failed the mutation check because the runner has no ImageMagick. The baseline (unmutated) run of the scrubber and PNG specs failed on MiniMagick `identify`, status 127, before any mutant ran. I added the same "Install ImageMagick" step as `ci.yml` (Ubuntu sources only, `bin/ci-retry`) to `.github/workflows/mutation.yml`, commit f4141f14. There is no budget, shard, timeout or trigger change. This is a gate_integrity file, so the reviewer should confirm the step is acceptable under Scott's approval.
- Red first:
  - `bin/rspec -r ./spec/rails_helper.rb spec/agent_loop/mutation_spec.rb` with the subjects added but not the workflow paths failed with: `expected ["app/services/photo_location_scrubber.rb", "app/services/png_chunk_checksums.rb", "app/services/public_page_fetcher.rb"].empty? to be truthy, got false` (criterion 2).
  - `bin/mutation-test --subject app/services/photo_location_scrubber.rb` on commit fef5c274 (subjects only, before the new specs): 31 survivors. 22 of them were killed by the new examples: `MAX_BYTES` 25 -> 24 and 25 -> 26; 19 `TYPE_SIZES` +-1 mutants plus `TYPE_SIZES` 0 -> 1; `#blank_entry` 0 -> 1; `#gps_directory_offset` 4 -> 5 (#3). The other 9 are the card's equivalents.
  - PNG: 2 survivors and fetcher: 2 survivors on the same run, exactly the card's equivalents. No specs were needed for them.
  - The new examples pass on the unmutated code, because there is no production change. Their red is each mutant surviving before them and killed after.
- Mutation result (local, `--jobs 4`, all three subjects together, about 1m51s):
  - scrubber: 173 mutants, 164 killed, 9 equivalent;
  - PNG: 30 mutants, 28 killed, 2 equivalent;
  - fetcher: 81 mutants, 79 killed, 2 equivalent.
  - All three: "ok: every mutant is killed or listed as equivalent".
- SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: 123 examples, 0 failures each. No dated records are created.
- e2e: none. There is no browser-visible change.
- Files changed:
  - `config/mutation.yml`: added lines only, at the end;
  - `.github/workflows/mutation.yml`: 3 paths after `app/models/spot_report.rb`, plus the ImageMagick install step;
  - `spec/services/photo_location_scrubber_spec.rb`: 4 new examples;
  - `spec/support/photo_metadata.rb`: a `TIFF_TYPE_BYTES` table written from TIFF 6.0, not from the scrubber.
- For the reviewer:
  - No equivalent was added beyond the card's list.
  - The type-table example builds one block per type, so an overrun into a neighbouring value cannot hide.
  - The 9 / 2 / 2 reasons are rewritten in plain words. Please check them, especially line 105 4 -> 5 (#2) and line 109 `.positive?` (the header's byte-order mark read as a count of 18761 or 19789 is above 512).
  - #422 appends at the same place in both files. Whichever PR merges second gets a textual conflict, and the fix is to keep both blocks.
  - `spec/agent_loop/mutation_spec.rb` errors with `uninitialized constant DatabaseCleaner` when run alone. This is pre-existing and not touched here; it runs with `-r ./spec/rails_helper.rb`.

## Review
Verdict: approve

Round 1 (2026-12-22), head f4141f148149a7a42db88ec0bf273d3c8e14b037. Card's own diff read as `git diff 031fc2da f4141f14`. 031fc2da is the merge of 8807a350 (S2F-180) and c52c0856 (S2F-144), and its tree is identical to `git merge-tree --write-tree 8807a350 c52c0856` (5b6fa5d8), so nothing else came in through the merge. Four files: `config/mutation.yml`, `.github/workflows/mutation.yml`, `spec/services/photo_location_scrubber_spec.rb`, `spec/support/photo_metadata.rb`.

Findings: none.

What I checked:
- Criteria 1, 2, 9: three subjects added at the end of the file, in the order the card gives, each with a comment, no `only:`, and with the specs the card names. The three paths are in the workflow's `paths:`. The diff of `config/mutation.yml` removes 0 lines, and `spec/coverage/floor.rb` is untouched. `spec/agent_loop/mutation_spec.rb` passes, and so do the scrubber, PNG and fetcher specs: 152 examples, 0 failures.
- Criterion 7, the equivalents, checked one by one against the source at head:
  - `TYPE_SIZES` 0 -> -1 and `#blank_entry` 0 -> -1: size <= 0, so the value is never zeroed in either version. Equivalent.
  - Drop `.uniq`: `@edits` is a hash keyed by offset, and the same block gives the same values. Equivalent.
  - Line 105 4 -> 5 (#2), the byte count of the first-directory offset read: the two versions differ only when the data ends exactly at base+8. I went through every `first` from 0 to 7 in II and MM. Each count is either nil, above 512, 0, or needs more than 8 bytes, so the result is nil both ways. Equivalent.
  - Drop `.positive?`: a pointer of 0 reads 'II' (18761) or 'MM' (19789) as the entry count, both above 512. Equivalent.
  - Line 124 4 -> 5 (#2): the count is read at entry+4, and entry+12 <= bytesize is already checked. Equivalent.
  - `#zero` and `#uint` keep the right operand: every caller's offset is a non-negative base plus unsigned reads or constants. Equivalent.
  - Drop `.b`: checked on Ruby 3.4.13. The binary zero slice `==` the UTF-8 zeros, and `[]=` keeps the receiver BINARY. Equivalent.
  - PNG 12 -> 11 and 4 -> 5: equivalent for the reasons given.
  - Fetcher `min_by` keys 0 -> -1 and 1 -> 2: same order and same tie-breaking. Equivalent.
  
  Every id matches `bin/mutation-test --list`. No equivalent was added beyond the card's list.
- Criteria 3-6, the new specs are real:
  - Expectations come from a TIFF 6.0 table written into the support file. The scrubber is not called or copied to build them.
  - Each example checks the zeroed bytes, the bytes left alone after the value, and that nothing outside the directory and value changes.
  - The `File.size` stub only sets the size the scrubber sees, as the card asks. It does not replace what is under test.
  - Red first, spot-checked in a temporary worktree at fef5c274 (subjects only, none of the new examples). `MAX_BYTES` 25 -> 24, `TYPE_SIZES` 8 -> 9 (#3), line 108 4 -> 5 (#3) and `#blank_entry` 0 -> 1 all survive there and are all killed at head.
- Criterion 8: a local run of all three subjects at `--jobs 4` took 2m10s, and every listed equivalent was reported as surviving by design. On GitHub, `CI gate` is success on f4141f14, and so are all four mutation parts.
- The ImageMagick step (gate_integrity) is necessary and harmless:
  - Necessary: `photo_location_scrubber_spec.rb:91` and `png_chunk_checksums_spec.rb:123,133` call MiniMagick, so without `identify` the baseline run fails before any mutant runs.
  - Harmless: it is the same as `ci.yml`'s step. It uses only Ubuntu's own package sources (a host the existing workflows already use) through `bin/ci-retry`. It adds no secret, permission, trigger, budget, shard or timeout change, and it does not change what counts as a failure. `actionlint + zizmor + workflow policy` passes.
  - It goes beyond the card's "no other workflow line changes", but all it does is let the approved subjects run. I count it as covered by Scott's 2026-12-22T14:34Z approval. The card stays a gate_integrity hard stop whatever this verdict says.
- Scope: no production code, no runner, floor or other workflow change. Source: Scott-approved hygiene idea, not triager/feedback/market.

Optional:
- The equivalent reason for line 105 (#2) is right but dense. A reader may need to work it through, as I did, to trust it.

Review-only principles: 1 ok · 2 n/a · 3 ok (each new equivalent entry has a true reason; there is no other disable) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1 (2026-12-22, head f4141f14) pass.

Worktree /home/user/wt/S2F-181 at f4141f14 (= origin branch head), test DB `spot2fish_test_s2f181`. No tests added, nothing pushed (no gap found worth a new test: the mutation run is itself the independent check of the new examples, see criterion 3-6 row).

| # | Criterion | Result | Evidence |
| - | --------- | ------ | -------- |
| 1 | Three subjects with comments, named specs, no `only:` | pass | `git diff 031fc2da f4141f14 -- config/mutation.yml`: three added subjects in card order, each commented, specs as listed, no `only:`. `spec/agent_loop/mutation_spec.rb` "parses the real config, and every subject and spec file in it exists" passes |
| 2 | Paths in workflow `paths:` | pass | three paths added after `app/models/spot_report.rb`; mutation_spec "runs the workflow on a pull request that touches any subject" passes |
| 3 | Types 1..12 zeroed by true size, LE and BE, nothing after changes | pass | "zeroes every byte of an out-of-line GPS value of each TIFF type (little-endian)" / "(big-endian)"; sizes come from a TIFF 6.0 table in `spec/support/photo_metadata.rb` (checked against the spec, not the scrubber); asserts value zeroed, trailing bytes equal, no other offset changed |
| 4 | Unknown types 0 and 13, count 5: entry zeroed, pointee untouched | pass | "zeroes an entry of an unknown type but leaves the bytes it points at" (both orders) |
| 5 | GPS pointer entry ending at last byte, GPS dir earlier | pass | "scrubs GPS found through a pointer entry that ends at the last byte" (layout asserts pointer is last 4 bytes) |
| 6 | 25 MiB boundary by literal value | pass | "scrubs a file of exactly 25 MiB and leaves one byte more alone" (`File.size` stub, 26_214_400 scrubbed / 26_214_401 `:unchanged`, GPS entries checked in the file) |
| 3-6 | New examples kill the mutants | pass | Scrubber spec + support file reverted to 031fc2da (temporarily, restored): `bin/mutation-test --subject app/services/photo_location_scrubber.rb` -> 173 / 142 killed / 22 survived / 9 equivalent, exit 1 (survivors incl. `MAX_BYTES` 25->24, 25->26, `TYPE_SIZES` 0->1, 4->5 (#3)); at head 22 -> 0 |
| 7 | Equivalent lists exactly the card's, with reasons | pass | scrubber 9 (TYPE_SIZES 0->-1, `.uniq`, `#gps_directory_offset` 4->5 (#2), `.positive?`, `#blank_entry` 0->-1 and 4->5 (#2), `#zero`/`#uint` keep right, `.b`), PNG 2, fetcher 2; nothing extra. mutation_spec "lists no equivalent mutant in the real config that the mutator does not produce" passes; local runs report each as surviving by design (none stale) |
| 8 | `--subject` ok for each, CI 1/4..4/4 green in budget | pass | local `--jobs 4`: scrubber 173/164/0/9, PNG 30/28/0/2, fetcher 81/79/0/2, each "ok: every mutant is killed or listed as equivalent", exit 0 (run one at a time). CI on f4141f14: "Mutants of the critical files are killed" 1/4..4/4 success, each log "ok: ...", no unfinished part; slowest job 4/4 22:07:24 -> 22:18:34 (Dev records step time 615 s < 780 s). `CI gate` success, `Tests accompany code` success |
| 9 | Existing subjects and floors unchanged | pass | card diff of `config/mutation.yml` is additions only; `spec/coverage/floor.rb` not in `git diff 031fc2da f4141f14` (its change vs main comes from S2F-142 via PR 411) |

Other checks:
- Card specs (mutation_spec, scrubber, PNG, fetcher): 152 examples, 0 failures with `SPEC_CLOCK` unset, `utc-midnight`, `month-end`, `year-end`, `leap-day` (no dated records).
- `bin/verify --fast`: passed. `bin/spec-for --no-system` over the card's four files: 272 examples, 0 failures. Full `bin/verify` not run (CI gate green on head).
- Flag: none. iOS: false. No UI, controller or request surface, so no app run, signed-out or mobile paths apply.
- The ImageMagick step in `.github/workflows/mutation.yml` is outside the card's "no other workflow line changes"; review accepted it under Scott's approval. Card remains a gate_integrity hard stop.
- Note: `spec/agent_loop/mutation_spec.rb` needs `-r ./spec/rails_helper.rb` when run alone (pre-existing, recorded in `## Dev`).

Verdict: pass

## Risk
History: round 1 (2026-12-22, head f4141f14) hard_stop/medium.

Verdict: hard_stop

- Head f4141f148149a7a42db88ec0bf273d3c8e14b037.
- Tier medium, both readings of the diff (`bin/risk-score`, exit 2):
  - card's own diff (`--base 031fc2da`): 21 points (config +15 `config/mutation.yml`, size +6), 4 files, 140 lines;
  - against origin/main (87f9f6b2; merge base 6410a451, so it includes S2F-144 and the already merged S2F-180): 27 points (config +15, size +12), 10 files, 544 lines.
- Changed-line coverage: 0/0 executable lines (the script reports 100%), tier needs 90%, on both readings.
- Gaps: none. No raise.
- Hard stops:
  1. gate_integrity: `.github/workflows/mutation.yml`
  2. gate_integrity: `config/mutation.yml`
- For Scott, who presses merge:
  - `config/mutation.yml` only adds lines: three subjects with their equivalent-mutant lists.
  - `.github/workflows/mutation.yml` adds three paths and an "Install ImageMagick" step. The step was not in the card's design ("No other workflow line changes"); check that your approval covers it.
  - The PR contains S2F-144's commits (#402, still open). Merging #433 first would bring them into main too. Card order: #402, then #433 (#417 is merged). #422 appends at the same places in both gate files, so whichever merges second needs both blocks kept.
- CI on f4141f14: `CI gate` success; no failed check run (the skipped ones are "Already passed on its pull request?"); mutation parts 1/4..4/4, RSpec (system) and RSpec (non-system) success.
- Local: `rm -rf coverage && bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`: 6091 examples, 0 failures, 63 pending; line coverage 98.19%. System specs were not run locally (no Chrome in a cloud session); `CI gate` covers them.
