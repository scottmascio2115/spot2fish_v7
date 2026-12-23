---
id: S2F-144
title: Specs prove every GPS byte is wiped from photos, and the scrubber is held to a coverage floor
status: ready_to_release
idea: I-102             # the work/ideas.md entry this came from
branch: card/S2F-144-gps-scrubber-mutant-killing-specs
depends_on: [S2F-127]   # S2F-127 (PR 377) adds spec/services/png_chunk_checksums_spec.rb and the png_chunk_checksums.rb floor entry
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # specs only, nothing user-visible
hard_stop: []           # config/mutation.yml is NOT touched here (that is a separate hard_stop [gate_integrity] card for Scott)
overlaps: [S2F-127, S2F-142, S2F-145]  # spec/coverage/floor.rb (both); S2F-145 also edits the moderation feature in docs/app_map.yml and the scrubber's neighbours
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [test, spot-privacy]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low    # last bin/risk-score verdict/tier, set by the risk scorer
pr: 402
---

## Why
`PhotoLocationScrubber` (`app/services/photo_location_scrubber.rb`) is how "photos don't reveal
where you fished" is kept: it zeroes the EXIF GPS directory and its out-of-line values, and blanks
XMP GPS text, on every upload (`UploadedImage`) and in `rake photos:scrub_locations`
(`StoredPhotoLocationScrub`). A scratch mutation run (idea I-102) killed 103 of its 173 mutants, so
70 survived. The survivors that matter for privacy:

- `TYPE_SIZES` RATIONAL 8 -> 7 (line 31). No spec checks that *every* byte of a 24-byte coordinate
  is blanked. The existing container example only checks that the old 24-byte run is gone.
- the `blank_entry` rule `size > 4 && size <= MAX_VALUE_BYTES` (line 125).
- the `#zero` bounds guard (line 139: branch never taken), the `directory_entries` bounds (line 116:
  MAX_IFD_ENTRIES and the `count * 12` end check), the non-binary input branch (line 57), the
  empty-XMP-value branch (line 133), and `.scrub_file!`'s `> MAX_BYTES` (line 44).

SimpleCov puts the file at 100% lines but 91.2% branches (31/34). Neither the scrubber nor
`png_chunk_checksums.rb` has a CRITICAL_FILES entry in `spec/coverage/floor.rb`. S2F-127 (PR 377,
ready_to_release) adds `spec/services/png_chunk_checksums_spec.rb` and the png floor entry. This
card covers the scrubber, plus any PNG survivor that remains once S2F-127 is in.

Evidence: work/ideas.md I-102, work/decisions.md 2026-12-22 (judge I-102 pick and the mutation.yml
ruling), app/services/photo_location_scrubber.rb, spec/services/photo_location_scrubber_spec.rb.

## Acceptance criteria
"Killed" means the named mutant fails at least one example when the developer runs a scratch
config (Design decisions). Each criterion is also a set of plain examples that pass on main's
unchanged scrubber.

1. A GPS latitude and longitude stored as three RATIONALs (24 bytes each, out of line) have every
   one of their 48 bytes set to zero after the scrub, in a little-endian and in a big-endian EXIF
   block. The GPS entry count is zero and every byte of every GPS entry is zero. Bytes outside the
   GPS directory and its values are unchanged, and the length is the same.
   Verify: unit: spec/services/photo_location_scrubber_spec.rb "zeroes every byte of each RATIONAL coordinate (little/big-endian)" · mutation: the `TYPE_SIZES` RATIONAL (index 5) mutants are killed
2. The out-of-line rule is pinned:
   - a GPS value of exactly 4 bytes is inline, so the bytes at the offset its value field would
     point to are left unchanged (only the entry is zeroed);
   - a value of 5 bytes is zeroed where it is stored;
   - a value of exactly 65,536 bytes (MAX_VALUE_BYTES) is zeroed;
   - a value of 65,537 bytes is left alone, but its entry is still zeroed.
   Verify: unit: spec/services/photo_location_scrubber_spec.rb "treats a 4-byte value as inline", "zeroes a 5-byte value", "zeroes a value of exactly MAX_VALUE_BYTES and leaves a larger one" · mutation: every `#blank_entry` comparison and `&&` side-dropping mutant is killed
3. The bounds guards hold:
   - a GPS entry whose value pointer runs past the end of the data does not raise; the length is
     the same, the entry is zeroed, and nothing past the end is written;
   - a value that ends exactly at the last byte is zeroed;
   - a GPS directory whose entry table ends exactly at the end of the data is emptied;
   - a directory claiming 512 entries (MAX_IFD_ENTRIES) is processed, and one claiming 513 is
     left as it is.
   Verify: unit: spec/services/photo_location_scrubber_spec.rb "does not write past the end for a value pointer beyond the data", "zeroes a value ending at the last byte", "empties a directory whose table ends at the last byte", "accepts 512 entries and ignores 513" · mutation: the `#zero` (line 139) and `#directory_entries` (line 116) mutants are killed
4. Input forms:
   - a UTF-8-tagged String holding a GPS block comes back scrubbed and tagged BINARY;
   - an empty XMP GPS value (`exif:GPSLatitude=""`) makes no edit, so `.scrub` returns the very
     same object;
   - `.scrub_file!` on a file whose size is exactly MAX_BYTES reads and scrubs it (returns
     `:scrubbed`), while MAX_BYTES + 1 is still skipped (existing example).
   Verify: unit: spec/services/photo_location_scrubber_spec.rb "scrubs a non-binary String", "leaves an empty XMP value alone", "scrubs a file of exactly MAX_BYTES" · mutation: the line 44, 57 and 133 mutants are killed
5. With S2F-127 merged, every `app/services/png_chunk_checksums.rb` mutant is killed by
   spec/services/photo_location_scrubber_spec.rb plus spec/services/png_chunk_checksums_spec.rb. If
   any survive (the idea names lines 14, 27 and 30), an example in png_chunk_checksums_spec.rb kills
   each one, for instance a PNG whose CRCs are already correct and a chunk that ends exactly at the
   last byte.
   Verify: unit: spec/services/png_chunk_checksums_spec.rb (new examples only if needed) · mutation: scratch run of png_chunk_checksums.rb reports 0 survived
6. `spec/coverage/floor.rb` CRITICAL_FILES gains `'app/services/photo_location_scrubber.rb'` under
   "Spot location privacy", at the merged CI line and branch result rounded down (expected
   100/100, since branches 57, 133 and 139 are now taken). No other floor number changes.
   Verify: CI: the aggregate RSpec job (bin/coverage-collate) passes with the new entry · review: the floor.rb diff is one added line

## Design decisions
- **Specs only.** No file under `app/` changes. If a spec reveals a real scrubber bug (bytes left
  unblanked, a raise, a write past the end), stop and record it in `## Dev`. The fix is a new card,
  not part of this one.
- **Do not touch `config/mutation.yml`.** Making the scrubber and PngChunkChecksums mutation
  subjects, with their `equivalent:` entries, is a separate hard_stop [gate_integrity] card for
  Scott (judge ruling 2026-12-22). For the mutation checks in these criteria, write a scratch config
  at `tmp/mutation-s2f-144.yml` (git-ignored, never committed) with two subjects:
  `app/services/photo_location_scrubber.rb` and `app/services/png_chunk_checksums.rb`, each with
  specs `spec/services/photo_location_scrubber_spec.rb` and
  `spec/services/png_chunk_checksums_spec.rb`. Run
  `bin/mutation-test --config tmp/mutation-s2f-144.yml --jobs 4` (one run at a time). Paste the
  killed/survived counts into `## Dev`.
- **Survivors that cannot change behaviour.** Some survivors will remain, for example the
  `TYPE_SIZES` slots for types no GPS tag uses. List each one in `## Dev` with a one-line reason.
  That list is the input for Scott's mutation.yml card. Do not try to kill them with contrived
  specs. Every survivor named in criteria 1-4 must be killed.
- **Build the inputs as bytes in the spec.** Use small TIFF blocks with
  `PhotoMetadata.tiff_with_gps` (spec/support/photo_metadata.rb), extended with keyword options
  where needed (a second coordinate, a value of a chosen type/count, an entry count, a value offset).
  The helper must still walk the structure from the header and must never call or copy
  `PhotoLocationScrubber`, so the scrubber is not checked against itself. Keep the 65,537-byte and
  513-entry inputs in memory; they are small.
- **Assert byte ranges, not just absence.** For criterion 1, compute each value's offset from the
  block you built and assert `scrubbed.byteslice(offset, 24) == "\x00" * 24`. Also assert the bytes
  outside the GPS directory and values are equal to the input.
- `.scrub_file!` at MAX_BYTES: stub `File.size` for that path to return `MAX_BYTES` (the existing
  oversize example does the same) and let `File.binread` read the real small file.
- Floor entry: use the merged CI number for the file from the PR's aggregate RSpec job summary,
  rounded down (test skill, "The floor is raised, never lowered"). Raise-only; touch nothing else in
  floor.rb.
- If `spec/support/photo_metadata.rb` changes, it is still a support helper: no app_map change is
  needed (it is not mapped per feature). If a new spec file is added, add it to the `moderation`
  feature's `specs:` in docs/app_map.yml.

- Judge: merge order for the spec/coverage/floor.rb editors (S2F-127, S2F-142, S2F-144, S2F-145): S2F-127 (PR 377) merges first; each of the others depends_on [S2F-127] and then merges one at a time in the order it reaches ready_to_release, catching up floor.rb on main before its merge (releaser, bin/catch-up-check). Entries are added lines only; a catch-up that changes any other floor number, or OVERALL, is a stop.
- Judge: config/mutation.yml is gate-only for Scott (hard_stop [gate_integrity], 2026-12-22 ruling); this diff must show no change to it. The scratch config at tmp/mutation-s2f-144.yml must be git-ignored (check before running) and is never committed; the survivor list in ## Dev is the input for Scott's card, not an exemption.

## Out of scope
- `config/mutation.yml` subjects and `equivalent:` entries (hard_stop [gate_integrity], Scott's
  card; the orchestrator files it).
- Any change to `app/services/photo_location_scrubber.rb`, `png_chunk_checksums.rb` or
  `uploaded_image.rb`.
- The fail-open upload path and the re-scrub job: S2F-145 (I-130).
- `OVERALL` in floor.rb (I-109, needs-scott).
- A floor entry for `png_chunk_checksums.rb`: S2F-127 adds it.

## Notes for the developer
- Files: spec/services/photo_location_scrubber_spec.rb, spec/support/photo_metadata.rb,
  spec/services/png_chunk_checksums_spec.rb (only if criterion 5 needs it), spec/coverage/floor.rb.
- Invariant: spot privacy rule 5 in the spot-privacy skill (a photo must not carry the place it was
  taken). These specs are its proof.
- Offsets in a TIFF block are relative to the header start (`base`). In the scrubber, `zero(base +
  value_offset, size)` is what the bounds criteria test.
- `blank_entry` reads the type at entry+2 and the count at entry+4. `size = TYPE_SIZES[type] *
  count`. RATIONAL is type 5, BYTE 1, ASCII 2, UNDEFINED 7.
- An entry of 4 bytes or fewer keeps its value inside the 12-byte entry, and the entry itself is
  zeroed. The trap a mutant opens is treating that value as a pointer and zeroing an unrelated
  part of the image.
- The mutation run takes about 2 minutes at `--jobs 4`. It copies the app under `tmp/mutation/` and
  creates `spot2fish_mutation_<n>` databases, removing both afterwards.
- floor.rb is a hot file: S2F-127 (PR 377) adds two entries near the same lines, and the
  parallel I-103 card (SSRF guard, S2F-142/143 range) adds one. Rebase onto whichever lands first.

## Log
- 2026-12-22 refiner: created from I-102 (judge pick 2026-12-22); ids S2F-144/145 checked free in work/cards, origin/main and all branches
- 2026-12-22 judge: approve (gate 1): 6 observable criteria, Verify in spec/services/photo_location_scrubber_spec.rb, png_chunk_checksums_spec.rb and the CI floor, specs only, depends_on [S2F-127]

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/402 (branch card/S2F-144-gps-scrubber-mutant-killing-specs, head 7c1415cc). **Stacked on PR 411** (claude/test-batch-2026-12-22, which carries S2F-127): e111c0c4 is a normal merge of 411's head 7eb2772a (clean, no conflicts), so 402 must merge after 411; the PR body says so. Against 411's branch the diff is four spec files: photo_location_scrubber_spec.rb, png_chunk_checksums_spec.rb (+17), support/photo_metadata.rb, floor.rb (one added line).
- Round 2 (2026-12-22, criterion 5): after the merge, floor.rb has S2F-127's `png_chunk_checksums.rb` 100/100 and this card's `photo_location_scrubber.rb` 100/100; no other floor number and not OVERALL changed by this card. 7c1415cc adds the two drafted PNG examples. Quick checks on 7c1415cc: card specs 41 examples, 0 failures under SPEC_CLOCK utc-midnight, month-end, year-end, leap-day; `bin/verify --fast` passed; `bin/lint` passed; `bin/app-map --check` OK; `bin/tests-accompany-code --base origin/main`: no behaviour change in app/ or lib/; rubocop clean. Scratch mutation run on the merged tree: photo_location_scrubber.rb 142 killed / 31 survived (unchanged), png_chunk_checksums.rb **28 killed / 2 survived** (was 25/5); the two left are the equivalents listed below.
- CI gate on 7c1415cc: **green** (completed/success, 2026-12-22).
- Quick checks (2026-12-22): `bin/verify --fast` passed, `bin/lint` passed, `bin/tests-accompany-code --base origin/main` passed (no behaviour change in app/ or lib/), `bin/app-map --check` OK, rubocop clean on both files without disables. The specs pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (33 examples, 0 failures; they create no dated records).
- CI gate on 9c8148ff: **green** (completed/success). The aggregate RSpec job passed with the new 100/100 floor entry. The local result was 75/75 lines and 34/34 branches.
- Diff: no change under `app/`, none to `config/mutation.yml`, and the floor.rb diff is one added line. I placed the floor line after `feed_sources.rb`, not next to `spot.rb`, to stay clear of the two lines S2F-127 adds there.

Red first (this card adds specs only, so its "red" is the scratch mutation run on main's unchanged code). `tmp/mutation-s2f-144.yml` is git-ignored (checked with `git check-ignore`) and was not committed. It has two subjects, each with both spec files. S2F-127's `spec/services/png_chunk_checksums_spec.rb` was placed in the worktree, untracked and unmodified, for the runs, then removed.
- Before: `bin/mutation-test --config tmp/mutation-s2f-144.yml --jobs 4` reported photo_location_scrubber.rb **103 killed / 70 survived** (173), matching I-102, and png_chunk_checksums.rb 25 killed / 5 survived (30). Every survivor named in criteria 1-4 was among the 70. Examples: `TYPE_SIZES: change number: 8 -> 7` survived, `#blank_entry: flip comparison: size > 4: > -> >=` survived, `#zero: remove guard` survived, `#directory_entries: flip comparison: count > MAX_IFD_ENTRIES: > -> >=` survived, `.scrub_file!: flip comparison: > -> >=` survived, `.scrub: drop call: data.b` survived.
- After (same command, run again after the helper refactor with the same result): photo_location_scrubber.rb **142 killed / 31 survived**. (png_chunk_checksums.rb: see Round 2 above, 28 / 2.)

Criteria:
1. "zeroes every byte of each RATIONAL coordinate (little-endian)" and "(big-endian)". Each asserts that both 24-byte value ranges are `"\x00" * 24`, that the GPS count and all 4 entries (50 bytes) are zero, that PhotoMetadata.exif reads 0 GPS entries, that the length is the same, and that no byte outside the directory and the two values changed. Kills TYPE_SIZES[5] 8->7 and 8->9, and `zero(entry, 12)` 12->11 (big-endian, whose pointer byte is non-zero).
2. "treats a 4-byte value as inline" (a GPSVersionID BYTE x4 whose value field, read as a pointer, points at the image data after the block; that data is unchanged), "zeroes a 5-byte value" (ASCII x5, with the bytes after it unchanged), "zeroes a value of exactly MAX_VALUE_BYTES and leaves a larger one" (UNDEFINED x65,536 zeroed; x65,537 left with its entry zeroed). All `#blank_entry` comparison, `&&`-swap and keep-one-side mutants are killed, as are MAX_VALUE_BYTES +-1 and TYPE_SIZES BYTE 1->2, ASCII 1->0 and UNDEFINED 1->0/1->2.
3. "does not write past the end for a value pointer beyond the data", "zeroes a value ending at the last byte", "empties a directory whose table ends at the last byte (little/big-endian)", "leaves a directory whose table runs past the end alone" (added: it kills the line-116 keep-left, 2->1 and 12->11 mutants), "accepts 512 entries and ignores 513". All line-139 and line-116 mutants are killed except the two equivalents listed below, as are MAX_IFD_ENTRIES +-1, `zero(entry, 12)` 12->13 and uint `>`->`>=`.
4. "scrubs a non-binary String", "leaves an empty XMP value alone", ".scrub_file! scrubs a file of exactly MAX_BYTES" (stubs `File.size` to MAX_BYTES for that path and reads the real gps.jpg). Line 44 `>`->`>=` and line 57 drop `.b` are killed; the line 133 branch is now taken.
   I also added two examples outside the named criteria, each pinning a real fault: "finds a prefixed EXIF block whose first directory is not straight after the header" (kills the line-81 `.map` drop and 6->7/6->5; before this, BARE_TIFF hid them) and "returns a block whose GPS directory is already empty as is" (kills line 100 `zero(gps_offset, 2)` 2->3, which overwrote a byte after an empty directory).
5. Done in 7c1415cc (round 2, after merging PR 411). Original note: With S2F-127's spec, 3 of the 5 PNG survivors can be killed: line 14 remove guard, line 14 drop `.start_with?`, and line 30 `12 -> 11 (#2)`. They have to go into `spec/services/png_chunk_checksums_spec.rb`, which exists only on PR 377's branch. Adding the file here would be an add/add conflict, and merging card/S2F-127 into this branch would bring in its two floor lines and app_map edits. The two examples below kill all three (scratch run with them appended to the untracked copy: 28 killed / 2 survived). They are now in png_chunk_checksums_spec.rb as "leaves data that does not start with the signature alone, even when a chunk follows" and "leaves a last chunk alone when one byte of its CRC is missing":
   ```ruby
   it 'leaves data that does not start with the signature alone, even when a chunk follows' do
     input = "\xFF\xD8\xFF\xE1JPEG".b + chunk('tEXt', 'stale', crc: 0)
     original = input.dup

     expect(described_class.repair(input)).to eq(original)
   end

   it 'leaves a last chunk alone when one byte of its CRC is missing' do
     whole = signature + chunk('IHDR', [1, 1, 8, 0, 0, 0, 0].pack('NNCCCCC')) + chunk('tEXt', 'edited', crc: 0)
     short = whole.byteslice(0, whole.bytesize - 1)

     result = described_class.repair(short.dup)

     expect(result.bytesize).to eq(short.bytesize)
     expect(result.byteslice(-3, 3)).to eq("\x00\x00\x00".b)
   end
   ```
6. `spec/coverage/floor.rb` gets one added line under "Spot location privacy": `'app/services/photo_location_scrubber.rb' => { line: 100, branch: 100 }`. The CI aggregate passed with it.

Remaining survivors (input for Scott's mutation.yml card; these are not exemptions):
- photo_location_scrubber.rb (31):
  - MAX_BYTES 25->24 and 25->26: a product limit shared with `UploadedImage::MAX_BYTES` (same constant), so the scrubber reads every file an upload accepts whatever the value. Already pinned by spec/requests/photo_uploads_spec.rb "sets the limit at 25 MB"; adding that spec to the subject would kill both.
  - TYPE_SIZES[0] 0->1 and 0->-1: type 0 is not a TIFF type.
  - TYPE_SIZES[1] BYTE 1->0: every GPS BYTE tag (VersionID x4, AltitudeRef x1) is 4 bytes or fewer, so it is inline whatever the per-value size.
  - TYPE_SIZES[3] SHORT 2->3 and 2->1: the only GPS SHORT tag (GPSDifferential) has count 1 and stays inline either way.
  - TYPE_SIZES[4] LONG, [6] SBYTE, [8] SSHORT, [9] SLONG, [10] SRATIONAL, [11] FLOAT, [12] DOUBLE (+-1 each, 14 mutants): no GPS tag has these types. Behaviour would differ only for a non-standard writer that stores GPS in them.
  - line 82 drop `.uniq`: a block found twice is blanked twice into the same edits hash, so the result is the same (equivalent).
  - line 105 `4 -> 5 (#2)` (bytes read for the first-directory offset): differs only when the data ends within 5 bytes after the header, where no first directory can exist anyway (equivalent).
  - line 108 `4 -> 5 (#3)` (bytes read for the GPS pointer): differs only when IFD0's GPS entry ends exactly at the last byte, with no next-directory offset after it and the GPS directory earlier in the data. That is a malformed IFD0, so it is not killed with a contrived spec.
  - line 109 drop `.positive?`: a relative offset of 0 points at the header, whose 'II'/'MM' read as a count is 0x4949/0x4D4D > 512, so the result is nil either way (equivalent).
  - line 124 fetch default 0->-1: a negative size is never > 4 (equivalent). 0->1: only an entry of an unknown type (>12) with count >= 5 would have its pointer target zeroed. No writer produces that, so it is not killed with a contrived spec.
  - line 124 `4 -> 5 (#2)` (bytes read for the count): `directory_entries` guarantees the whole 12-byte entry is in the data, so 5 bytes are always there (equivalent).
  - line 139 and line 145 keep right operand (drop `offset.negative?`): every offset is `base` plus an unsigned read and is never negative (equivalent).
  - line 141 drop `"\x00".b`: `"\x00" * n` is ASCII-only, so it writes the same bytes into the binary string and compares equal (equivalent).
- png_chunk_checksums.rb (2 left once the examples above land):
  - line 27 12->11: with 11 bytes left, line 30 still rejects the chunk, because the length is >= 0 (equivalent).
  - line 29 4->5: `unpack1('N')` reads the first 4 of 5 bytes, and 5 are always there because offset + 12 <= size (equivalent).

For the reviewer:
- `spec/support/photo_metadata.rb` gains `GpsEntry`, `GpsLayout`, the type constants, `GpsBlockBuilder` and `gps_block`. It lays out the block forwards from the header and returns its byte ranges. It never calls or copies the scrubber. `tiff_with_gps` is unchanged, and the other users of PhotoMetadata (photo_uploads, content_moderation_service and stored_photo_location_scrub specs) still pass. The entry's count member is named `number`, because `count`/`length` would override Struct methods (Lint/StructNewOverride).
- Observation, not a bug fix (out of scope): a GPS directory whose entry table runs past the end of the data is left completely unscrubbed, by design, because it is treated as a header look-alike. Coordinates stored before such a cut-off directory would stay. A well-formed photo cannot have this layout. The new spec pins that the scrubber neither raises nor reads past the end; it does not assert that coordinates stay.
- Files changed: spec/services/photo_location_scrubber_spec.rb, spec/support/photo_metadata.rb, spec/services/png_chunk_checksums_spec.rb, spec/coverage/floor.rb.

## Review
History: round 1 (2026-12-22): approve, head 7c1415cc (range 7eb2772a..7c1415cc), no findings.

Round 2 (2026-12-22, code-reviewer): re-review after the catch-up merge with main 7d1dca60.

Diff identity: same. old base 7eb2772a, old head 7c1415cc, new main 7d1dca60, new head c52c0856. `bin/catch-up-check --old-base 7eb2772a --old-head 7c1415cc --new-main 7d1dca60 --new-head c52c0856` printed `Catch-up: clean`. The merge base of c52c0856 with main is 7d1dca60. I read the card's changed files again (`spec/services/photo_location_scrubber_spec.rb`, `spec/services/png_chunk_checksums_spec.rb`, `spec/support/photo_metadata.rb`, `spec/coverage/floor.rb`). They match round 1. floor.rb is still one added line (`photo_location_scrubber.rb => { line: 100, branch: 100 }`), and no other number or OVERALL changed.

CI gate on c52c0856: completed, success.

Verdict: approve (kept from round 1)

Findings: none.

Merge-order note (not blocking): this head and S2F-145's head 83298090 both add lines at the same spot in `spec/coverage/floor.rb` (after the `feed_sources.rb` entry). A trial merge of the two conflicts. Whichever merges second needs another catch-up, as the judge's floor.rb order already says. A trial merge with current main 5fca45fa (PR 416) is clean.

Review-only principles: 1 ok · 2 n/a · 3 ok · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok (carried from round 1, since the diff is unchanged)

## QA
History: round 1 (2026-12-22) is this QA; no earlier QA rounds.

Tested in /home/user/wt/S2F-144 at head 7c1415cc (card diff `origin/claude/test-batch-2026-12-22...7c1415cc`: 4 spec files, nothing under app/, no config/mutation.yml change). Specs only and nothing user-visible, so there is no UI, flag or iOS pass. No commits pushed by QA. The head is unchanged, so no risk re-score is needed.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Every byte of both RATIONAL coordinates zeroed (LE/BE), entries zeroed, rest unchanged | pass | "zeroes every byte of each RATIONAL coordinate (little/big-endian)" passes. Scratch mutation: TYPE_SIZES[5] 8->7 and 8->9 killed (the surviving `(#2)`/`(#3)` 8->7/8->9 are SRATIONAL [10] and DOUBLE [12], which no GPS tag uses) |
| 2 | Out-of-line rule: 4 inline, 5 zeroed, 65,536 zeroed, 65,537 left with entry zeroed | pass | "treats a 4-byte value as inline", "zeroes a 5-byte value", "zeroes a value of exactly MAX_VALUE_BYTES and leaves a larger one" pass. No line-125 survivor; MAX_VALUE_BYTES +-1 killed |
| 3 | Bounds guards (pointer past end, value/table ending at last byte, 512 vs 513) | pass | "does not write past the end...", "zeroes a value ending at the last byte", "empties a directory whose table ends at the last byte (LE/BE)", "accepts 512 entries and ignores 513" pass. No line-116 survivor; MAX_IFD_ENTRIES +-1 killed. Line 139 has one survivor, keep-right (drop `offset.negative?`). It is equivalent: offsets are always non-negative, as review also found |
| 4 | Non-binary String, empty XMP value, `.scrub_file!` at exactly MAX_BYTES | pass | "scrubs a non-binary String", "leaves an empty XMP value alone", ".scrub_file! scrubs a file of exactly MAX_BYTES" pass. Line 44 `>`->`>=`, line 57 drop `.b`/negate/flip all killed; no line-133 survivor |
| 5 | png_chunk_checksums.rb survivors killed or proven equivalent | pass | Scratch run: 28 killed / 2 survived. The two left are line 27 12->11 and line 29 4->5. I checked both by hand and agree with review that they are equivalent. Line 14 guard/`.start_with?` and line 30 12->11 (#2) are killed |
| 6 | floor.rb gains `photo_location_scrubber.rb` 100/100 under "Spot location privacy", one line | pass | Diff is one added line inside the "Spot location privacy" block. QA coverage run of the two card specs: photo_location_scrubber.rb 75/75 lines, 34/34 branches (png_chunk_checksums.rb 15/15, 7/7). CI on 7c1415cc: `RSpec` aggregate success, `CI gate` success, `Tests accompany code` success |

Mutation (QA scratch): config at /tmp/mutation-s2f-144-qa.yml (outside the repo; config/mutation.yml untouched). It has both subjects, each with both spec files. `bin/mutation-test --config /tmp/mutation-s2f-144-qa.yml --jobs 4` gave photo_location_scrubber.rb **142 killed / 31 survived** and png_chunk_checksums.rb **28 killed / 2 survived**. That matches `## Dev` exactly, and the survivor list is the same as the one in `## Dev`. The rc=1 exit is expected, because no `equivalent:` entries exist in a scratch config.

Clock: card specs (41 examples) give 0 failures under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. The specs create no dated records.

Spec quality: the examples assert exact byte ranges, bytesize and "nothing outside changed", not just that the old bytes are absent. `spec/support/photo_metadata.rb` builds blocks independently and never references the scrubber, except in a comment.

Ran: `bin/verify --fast` passed (4685 examples, 0 failures; vitest 195 passed). `bin/spec-for --no-system` over the 4 card files passed (2577 examples, 0 failures; vitest 9 passed; Playwright not run locally). I did not run the full `bin/verify`. CI gate on 7c1415cc is green.

Housekeeping: trimmed the stale "25 / 5" PNG line in `## Dev` (reviewer's optional note).

Verdict: pass

## Risk
History: round 1 (2026-12-22) is this score; no earlier risk rounds.

Verdict: auto_merge

Head 7c1415cc, own diff against `origin/claude/test-batch-2026-12-22` (PR 411, 7eb2772a): 4 spec files, +300 lines, nothing under app/ or lib/.

- Tier: low, 6 structural points (size +6). No area factor, no raw-coordinate factor.
- Changed-line coverage: 100% (0 of 0 executable app/lib lines); low tier needs 80%.
- Gaps: none.
- Hard stops: none. The `spec/coverage/floor.rb` change is one added line (`photo_location_scrubber.rb` 100/100), raise-only, ruled allowed by the judge; no other floor number or OVERALL changes. `config/mutation.yml` is untouched and no test is disabled or deleted.
- CI: `CI gate` completed/success on 7c1415cc; no failed check (the only skips are the "Already passed on its pull request?" jobs).
- Specs: no new local coverage run by the risk scorer, since the score has no executable changed lines to measure; full suite result is taken from CI (RSpec, RSpec (system), RSpec (non-system) all success).
- Merge order: PR 402's base on GitHub is `main`, so merging it before PR 411 would also merge the whole batch. Merge PR 411 first. This verdict covers only the card's own diff, not PR 411 (against origin/main the script reads the combined diff as auto_merge/medium, 47 files; that is not a score of the batch PR).

## Conflicts

- 2026-12-22: merged origin/main (7d1dca60, includes batch PR 411) into card/S2F-144-gps-scrubber-mutant-killing-specs with a normal merge commit. Conflicted files: none (git merged cleanly; 0 hunks resolved by hand). Main side: PR 411 (test batch), already merged into this branch before; this side: mutant-killing GPS scrubber specs. Card specs: photo_location_scrubber + png_chunk_checksums specs 41 examples, 0 failures. `bin/verify --fast`: pass. Pushed.
- Catch-up: clean (old base 7eb2772a, old head 7c1415cc, new main 7d1dca60, new head c52c0856).
- Verdict: resolved
