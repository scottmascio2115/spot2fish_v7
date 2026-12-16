---
id: S2F-044
title: The photo specs upload a PNG that really decodes, and the broken one is tested on purpose
status: in_review
idea: I-033
branch: card/S2F-044-real-sample-png-fixture
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: []            # specs/fixtures only; see Notes for the specs other in-flight cards may touch
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 313
---

## Why
`spec/fixtures/files/sample.png` (70 bytes) is the "normal photo" in 13 spec files (photo uploads, Azure storage flow, GPS scrub, trophies/catches/posts request specs, the feed, catches and profile-edit system specs, the Azurite legacy-adapter seed and the production round trip). Its PNG signature and IHDR are valid, so content sniffing accepts it, but the IDAT chunk has a bad CRC and a truncated zlib stream and the IEND chunk is malformed. ImageMagick refuses it (`IDAT: CRC error ... no images defined`, re-checked by the refiner on 2026-12-16). Every spec that uploads "a normal PNG" is uploading a file nobody can decode. If real PNG handling broke (the moderation JPEG pipeline from S2F-030, the GPS scrub, variants), CI could stay green. Evidence: work/ideas.md I-033; decisions 2026-12-16 (judge re-checked the bytes, health pick 2 of 2).

No angler-visible change. This card is specs and fixtures only.

## Acceptance criteria
No Playwright test applies: nothing a person sees or does changes, and no e2e test uses `sample.png`.

1. `spec/fixtures/files/sample.png` is a real image. ImageMagick reads it as a 16x16 PNG and converts it to a JPEG without error. Its chunks are exactly IHDR, IDAT, IEND, in that order, each with a correct CRC32, and it has no metadata chunks (no eXIf, tEXt, zTXt, iTXt, tIME). Its size is between 51 and 1024 bytes.
   Verify: unit: `spec/services/photo_fixtures_spec.rb` "sample.png decodes to a 16x16 image and converts to JPEG", "sample.png holds only IHDR, IDAT and IEND, each with a valid CRC", "sample.png is over the 50-byte limit the size spec stubs and under 1 KB"
2. The moderation pipeline really runs on it. `ContentModerationService#analyze_image` given `sample.png` posts a JPEG to the (stubbed) Azure endpoint and returns a verdict. A post uploaded with `sample.png` and moderated by `ModeratePhotoJob` gets a `safe` PhotoScreening (not `failed`), and nothing is sent to Sentry.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "transcodes the sample.png fixture to the JPEG it sends" · unit: `spec/jobs/moderate_photo_job_spec.rb` "records a safe verdict for a decodable PNG upload (sample.png)"
3. The old broken bytes are kept as `spec/fixtures/files/corrupt.png` and used on purpose. `ContentModerationService#analyze_image(corrupt.png)` raises `PermanentError` with azure_code `unreadable_image` and never calls Azure. `ModeratePhotoJob` on a post whose photo is `corrupt.png` records one `failed` PhotoScreening (attempts 1), reports to Sentry once, and does not mark the photo safe.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "raises PermanentError without calling Azure for a PNG whose header is valid but whose image data is broken (corrupt.png)" · unit: `spec/jobs/moderate_photo_job_spec.rb` "records a PNG with a valid header but broken image data (corrupt.png) as one failure without calling Azure" · unit: `spec/services/photo_fixtures_spec.rb` "corrupt.png has a PNG signature but ImageMagick cannot read it"
4. The GPS scrub leaves a real PNG with no position untouched, and it still decodes afterwards. `PhotoLocationScrubber.scrub(sample.png)` returns the same object. `StoredPhotoLocationScrub` rewrites nothing for a stored `sample.png`, its download is byte-identical to the fixture, and that download decodes to 16x16.
   Verify: unit: `spec/services/photo_location_scrubber_spec.rb` "returns the very same data for a picture with no position in it" (extended with the decode check) · unit: `spec/services/stored_photo_location_scrub_spec.rb` "rewrites nothing on a second run, or for a photo that never had a position" (extended with the decode check)
5. Every spec that used the old bytes passes with the new ones, and none is weakened. No example is deleted, skipped, marked pending or tagged `allow_n_plus_one`. No expectation is loosened: the byte-equality checks (served body == png, download == png, scrub `equal`), content types, status codes and the 50-byte size stub stay as they are. Any example whose result changes is fixed by correcting the spec. If the app is what is wrong, the developer stops and reports it (see Design decisions).
   Verify: integration: `bin/spec-for spec/fixtures/files/sample.png` plus explicitly `spec/requests/photo_uploads_spec.rb`, `spec/requests/trophies_spec.rb`, `spec/requests/catches_spec.rb`, `spec/requests/posts_spec.rb`, `spec/system/profile_edit_spec.rb`, `spec/system/catches_spec.rb`, `spec/system/feed_spec.rb`, `spec/services/photo_location_scrubber_spec.rb`, `spec/services/stored_photo_location_scrub_spec.rb` all green · `bin/test-hygiene` clean · `bin/risk-score` names no `gate_integrity` path
6. The Azurite storage checks pass with the new bytes: `spec/requests/azure_storage_flow_spec.rb` (avatar/post upload, serve, replace, analyse, moderation screening), `spec/storage/azure_legacy_compatibility_spec.rb` (old adapter wrote it, new adapter reads it, and back), and `spec/storage/production_round_trip.rb`. "Is analysed from storage by the background job" now records width 16 and height 16 in the blob metadata.
   Verify: integration: the `storage-azurite` workflow on the PR (listed as passed by `CI gate`) · integration: `spec/requests/azure_storage_flow_spec.rb` "is analysed from storage by the background job (a ranged and a full read)" (extended with the width/height check)

## Design decisions
- **New `sample.png`:** generate it once with ImageMagick and commit the bytes. Do not generate it at test time, because the specs, the legacy seed and the round trip all read it from disk. Make it 16x16, 8-bit RGBA (colour type 6), and not one flat colour: draw at least one pixel that differs, so a broken decoder cannot pass by accident. Strip all metadata. The refiner checked that this command gives a 96-byte file with only IHDR/IDAT/IEND that converts to JPEG: `convert -size 16x16 xc:'rgba(70,130,180,0.8)' -fill red -draw 'point 3,3' -strip -define png:exclude-chunks=date,time -define png:color-type=6 PNG32:spec/fixtures/files/sample.png`. Put that command in the header comment of `spec/services/photo_fixtures_spec.rb` so the file can be rebuilt. Keep the file name `sample.png`, because three specs assert the filename text in the page and the `Content-Disposition`.
- **`corrupt.png`:** this is the current 70-byte file, copied byte for byte (`git mv` the old file, then add the new `sample.png`). Use it only in the criterion-3 examples. Do not switch any other spec to it.
- **Guard spec:** new file `spec/services/photo_fixtures_spec.rb`, with `rails_helper` and plain `MiniMagick` / `Zlib.crc32` (no new helper, no new gem). Add it to the `moderation` feature's `specs` in `docs/app_map.yml` in the same PR. Do not put it under `spec/support/`, because that folder is loaded as support code.
- **No loosening:** a spec that changes result is fixed, never skipped or relaxed. If one shows a real app defect (for example a decodable PNG is now rejected, rewritten by the scrub, or fails moderation), stop, leave that spec failing in a `## Dev` note with the failing example and the app file, and set the card to `blocked`. Do not fix app code in this card.
- **Gate paths are off limits:** no edits to `spec/spec_helper.rb`, `spec/rails_helper.rb`, `spec/support/prosopite.rb`, `.github/`, `bin/`, `.rubocop*` or `playwright.config.ts`. `spec/storage/legacy_adapter/seed.rb` and `spec/storage/production_round_trip.rb` read the file by path, so they need no edits. Leave them alone unless they fail.
- `spec/support/test_images.rb` stays as it is (it generates large and animated images at test time). Do not swap those specs onto the fixture.
- `flag: none`, `hard_stop: []`: invisible test-health work. No app code, no migration.

## Out of scope
- Any change under `app/`, `lib/`, `config/` or `db/`. A real app defect found here becomes its own idea.
- `sample.heic` / `gps.heic`. ImageMagick in the refiner's sandbox could not convert them either, but that may just be missing libheif locally. `script/heroku_image/image_processing_check.rb` proves HEIC on the Heroku image. If the developer finds them truly corrupt, they file a follow-up idea and leave them alone here.
- Factory placeholders such as `StringIO.new('img')` in `spec/factories/catches.rb` (separate clean-up if wanted).
- Changing upload validation so that undecodable images are refused at upload time. That is a product/app change, not this card.

## Notes for the developer
- References (31 lines in 13 files): `grep -rn "sample.png" spec`. Request: `photo_uploads_spec.rb`, `azure_storage_flow_spec.rb` (`:azurite`, runs in the `storage-azurite` workflow), `trophies_spec.rb`, `catches_spec.rb`, `posts_spec.rb`. Services: `photo_location_scrubber_spec.rb`, `stored_photo_location_scrub_spec.rb`. System: `profile_edit_spec.rb`, `catches_spec.rb`, `feed_spec.rb`. Storage: `azure_legacy_compatibility_spec.rb`, `legacy_adapter/seed.rb`, `production_round_trip.rb`.
- `photo_uploads_spec.rb` "refuses a photo over 25 MB" stubs `UploadedImage::MAX_BYTES` to 50. The new file must stay over 50 bytes (criterion 1 checks this).
- The PNG scrub path runs `PngChunkChecksums.repair`, but only after it changes bytes. A PNG with no eXIf/tEXt must come back as the very same object (`equal`). If it doesn't, that is an app finding (see Design decisions).
- `ContentModerationService` turns every image into a JPEG of at most 2048 px through `image_processing`/MiniMagick, and raises `PermanentError` (`unreadable_image`) when ImageMagick cannot read it (`UNREADABLE_IMAGE_ERRORS`). Stub Azure the way the existing examples do (`allow(described_class).to receive(:post)`, `posted_image`). WebMock blocks real calls.
- The moderation-job examples follow the existing "records an unreadable image as one failure without calling Azure" (`spec/jobs/moderate_photo_job_spec.rb:273`) and its helpers (`moderate`, `azure_answers`).
- Invariants: none of spot privacy, feed seed/anchor, Skipper caps or `ensure_eula!` apply. Prosopite stays as it is: do not add `allow_n_plus_one`.
- Possible overlap: the I-015 cards (S2F-045 to S2F-047, being refined in parallel) may touch trophy notice specs. This card changes only the fixture, so a conflict in `spec/requests/trophies_spec.rb` is unlikely. The orchestrator should check their `overlaps` when they are carded.
- Run `bin/spec-for --list spec/fixtures/files/sample.png` to see what the test map picks up. Then run the system specs and `bin/rspec spec/requests/azure_storage_flow_spec.rb` locally if Azurite is available (otherwise rely on the `storage-azurite` workflow).

## Log
- 2026-12-16 refiner: created from I-033 (judge pick, second tech-debt loop). Refiner re-checked: current `sample.png` fails `convert` (IDAT CRC error); `gps.png` and `gps.jpg` convert fine; the proposed generator gives a 96-byte IHDR/IDAT/IEND PNG that converts to JPEG.
- 2026-12-16 judge: approve (gate 1 round 1). Parallel slot 2 of wave 2 (with S2F-047); no shared code files with S2F-045..047 beyond separate docs/app_map.yml sections.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/313 (branch `card/S2F-044-real-sample-png-fixture`, head d79c2a9)
- Quick checks (2026-12-16, all pass): `bin/verify --fast`, `bin/lint`, `bin/test-hygiene` (clean), `bin/tests-accompany-code --base origin/main` (no behaviour change in app/lib), `bin/app-map --check`, `bin/risk-score --base origin/main` (auto_merge, tier low, no `gate_integrity` path). Specs I added/extended pass under `SPEC_CLOCK=utc-midnight|month-end|year-end|leap-day` (89 examples, 0 failures each). Request specs using sample.png (`photo_uploads`, `trophies`, `catches`, `posts`) plus the five service/job specs: 192 examples, 0 failures.
- CI gate: green on head d79c2a9 (2026-12-16), including `Storage specs (Azurite)`, `Storage production mode (Azurite)`, `RSpec (system)`, `RSpec (non-system)`, `Playwright e2e`. The first head (d03c25b) was red only on `Storage specs (Azurite)`: see the reviewer note below.
- Red first (commit 9e2dd21, run against the old 70-byte sample.png, before corrupt.png existed):
  - `bin/rspec spec/services/photo_fixtures_spec.rb:41` -> `identify-im6.q16: IDAT: CRC error` (MiniMagick::Error)
  - `bin/rspec spec/services/photo_fixtures_spec.rb:52` -> `expected: ["IHDR", "IDAT", "IEND"] got: ["IHDR", "IDAT", "\x00\x00IE (truncated)"]`
  - `bin/rspec spec/services/photo_fixtures_spec.rb:68` -> `the directory 'spec/fixtures/files' does not contain a file named 'corrupt.png'`
  - `bin/rspec spec/services/content_moderation_service_spec.rb:93` -> `ContentModerationService::PermanentError: Content Safety not called: image could not be read (MiniMagick::Error)`
  - `bin/rspec spec/services/content_moderation_service_spec.rb:103` -> `expected ContentModerationService::PermanentError, got #<ArgumentError: ... does not contain a file named 'corrupt.png'>`
  - `bin/rspec spec/jobs/moderate_photo_job_spec.rb:288` -> `(ContentModerationService (class)).post(*(any args)) expected: 1 time ... received: 0 times`
  - `bin/rspec spec/jobs/moderate_photo_job_spec.rb:302` -> `ArgumentError: ... does not contain a file named 'corrupt.png'`
  - `bin/rspec spec/services/photo_location_scrubber_spec.rb:87` -> `identify-im6.q16: IDAT: CRC error` (on the added decode check)
  - `bin/rspec spec/services/stored_photo_location_scrub_spec.rb:56` -> `MiniMagick::Error` IDAT CRC error (on the added decode check)
  - `spec/requests/azure_storage_flow_spec.rb:108` width/height check: no Azurite locally; on CI at d03c25b it failed `expected {"analyzed" => true, "identified" => true} to include {"width" => 16, "height" => 16}` (cause below). With production's processor, a local `bin/rails runner` analysis gives `width 16, height 16` for sample.png and no size for corrupt.png, so the old bytes would fail this check too.
  - "sample.png is over the 50-byte limit ... and under 1 KB" passed on the old 70-byte file too: it is a boundary guard for the size-stub spec, not a red test.
  - The three corrupt.png examples describe behaviour the app already has, so their only possible red was the missing fixture; they went green once the old bytes moved to corrupt.png.
- bin/e2e: not applicable (card: no Playwright test applies).
- Files changed: `spec/fixtures/files/sample.png` (new 96-byte 16x16 RGBA PNG, refiner's command), `spec/fixtures/files/corrupt.png` (old bytes, byte-identical to origin/main's sample.png), `spec/services/photo_fixtures_spec.rb` (new, generator command in header), `spec/services/content_moderation_service_spec.rb`, `spec/jobs/moderate_photo_job_spec.rb`, `spec/services/photo_location_scrubber_spec.rb`, `spec/services/stored_photo_location_scrub_spec.rb`, `spec/requests/azure_storage_flow_spec.rb`, `docs/app_map.yml` (photo_fixtures_spec under moderation specs).
- For the reviewer: (1) The Azurite "is analysed from storage" example now sets `ActiveStorage.variant_processor = :mini_magick` for its duration (restored in `ensure`), the same thing the HEIC block in that file does in an `around` hook. The test environment does not set a processor, so it gets the Rails default `:vips`. ruby-vips is not bundled, so the Vips analyzer records no width/height, and the criterion-6 check could never hold in test. Production sets `:mini_magick` (config/environments/production.rb:35), whose analyzer records them. This is not an app defect and no config was changed. (2) No app finding: every spec that used the old bytes passed unchanged with the new ones. The system specs (`profile_edit`, `catches`, `feed`) could not run locally (this sandbox's chromedriver 147 does not match Chrome 158 and the driver download host is blocked), so CI's system-spec job is their proof. Git shows the fixture as `sample.png` modified + `corrupt.png` added (same content as a `git mv` + new file; git's rename detection pairs it this way). `sample.heic` not touched.

## Review
- History: round 1 (this one).
- Reviewed: main 65967552e4d6e0b5246254fb4db4f87d91618cd5, head d79c2a9fec621d0d074b2d5d2c56b1de3e986530 (merge base = main, so no catch-up merge).

Verdict: approve

Findings: none.

Checked:
- Criterion 1: new `sample.png` is 96 bytes, chunks IHDR(13)/IDAT(39)/IEND(0), all CRCs valid (re-checked independently with zlib); `spec/services/photo_fixtures_spec.rb` asserts decode to 16x16, a non-flat pixel, JPEG conversion, the chunk list and CRCs, IHDR 16x16/8-bit/colour type 6, and size 51..1024. Generator command is in the header as the card asks.
- Criterion 2: `content_moderation_service_spec.rb` "transcodes the sample.png fixture..." asserts JPEG, 16x16 and a safe Result; `moderate_photo_job_spec.rb` "records a safe verdict..." asserts one Azure post, a `safe` PhotoScreening, no Sentry capture.
- Criterion 3: `corrupt.png` is byte-identical to main's `sample.png` (same sha1); used only in the three criterion-3 examples; assertions match the card (PermanentError, `unreadable_image`, no Azure call; one `failed` screening with attempts 1, one Sentry capture, never safe).
- Criterion 4: decode checks added to the scrubber and stored-scrub specs; the `equal` and byte-equality assertions are unchanged.
- Criterion 5: the diff only adds lines to specs; nothing deleted, skipped, pending, loosened or tagged `allow_n_plus_one`. No change under `app/`, `lib/`, `config/`, `db/`, `bin/`, `.github/`, spec helpers or `spec/support/`.
- Criterion 6: `azure_storage_flow_spec.rb:108` asserts width/height 16. It switches `ActiveStorage.variant_processor` to `:mini_magick` for that example and restores it in `ensure`. This matches production (`config/environments/production.rb:35`) and the existing HEIC block in the same file; it is spec-only and does not loosen anything.
- `docs/app_map.yml`: the new spec is listed under `moderation` specs.
- CI: `CI gate` success on d79c2a9, with `Storage specs (Azurite)`, `Storage production mode (Azurite)`, `RSpec (system)` and `RSpec (non-system)` all succeeding. No gate paths are touched, so no `gate_integrity` stop.
- Test-driven: 9e2dd21 (specs only) comes before d03c25b (fixtures); `## Dev` has a `Red first:` line for each example, and explains the two that could not be red: the size boundary guard, and the corrupt.png examples, which describe existing behaviour and could only be red on the missing fixture. No Playwright test is needed (card says so: no user-visible change, no new route).
- Untrusted input: not triager/feedback/release-sourced; no new host, env var, route or surface.

Optional:
- `azure_storage_flow_spec.rb:112` saves and restores only `variant_processor`, while the HEIC block at :149 also saves `variant_transformer`. That is harmless here because analysis does not use the transformer, but an `around` hook like the HEIC one would keep the file consistent.

Review-only principles: 1 n/a · 2 n/a · 3 ok (no disabled checks added) · 4 n/a (no new AzureService path) · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (new examples were red on the old bytes or the missing fixture per `## Dev`; Azure is stubbed only at the HTTP boundary, never the service under test) · 10 n/a · 11 n/a · 12 ok

## QA
- History: round 1 (this one), head d79c2a9fec621d0d074b2d5d2c56b1de3e986530. No tests added, nothing pushed.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | sample.png is a real 16x16 PNG, IHDR/IDAT/IEND with valid CRCs, no metadata, 51..1024 bytes | pass | Independent check (python zlib, not the spec): 96 bytes, IHDR 13 / IDAT 39 / IEND 0, every CRC valid; `convert` gives a 16x16 JPEG; `identify` reports 2 colours. `photo_fixtures_spec.rb` :50, :61, :73 green. With main's bytes put back, :50 and :61 fail (the size example passes on 70 bytes by design, it is a boundary guard). An extra tEXt/eXIf chunk would fail :61's exact chunk list. |
| 2 | Moderation really runs on it (JPEG to Azure, safe screening, no Sentry) | pass | `content_moderation_service_spec.rb:93` and `moderate_photo_job_spec.rb:288` green. Both fail with the old bytes back in sample.png. They assert JPEG magic + 16x16 + safe Result, and one post + `status: 'safe'` + no Sentry. |
| 3 | corrupt.png = old bytes, used on purpose | pass | sha1 of corrupt.png == sha1 of origin/main sample.png (b8538dfc...). `convert` refuses it (IDAT CRC error). Used only in content_moderation_service_spec:103, moderate_photo_job_spec:302, photo_fixtures_spec:77. They assert PermanentError `unreadable_image` with no Azure post, and one `failed` screening with attempts 1, one Sentry capture, never safe. If the service stopped raising or the job marked the photo safe, these examples would fail. |
| 4 | GPS scrub leaves sample.png untouched and decodable | pass | `photo_location_scrubber_spec.rb:87` (`equal` kept, decode added) and `stored_photo_location_scrub_spec.rb:56` (no upload, download == fixture, decodes 16x16) green. Both fail with the old bytes. |
| 5 | Every old user passes, nothing weakened | pass | `git diff origin/main...HEAD -- spec` has no removed lines and no skip/pending/focus/allow_n_plus_one. The 9 listed non-system spec files: 192 examples, 0 failures under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. `bin/test-hygiene` clean. `bin/risk-score --base origin/main`: auto_merge, tier low, no gate_integrity path. System specs (profile_edit/catches/feed) can't run here: `RSpec (system)` succeeded on the head. |
| 6 | Azurite storage checks pass, width/height 16 recorded | pass (CI) | Azurite can't run here. On d79c2a9, `Storage specs (Azurite)` and `Storage production mode (Azurite)` succeeded and `CI gate` succeeded. The processor switch is restored in `ensure` and matches production.rb. |

- Gates on the head (check-runs API): CI gate, RSpec (system/non-system), Playwright e2e, Tests accompany code, Changed JS lines are tested: all success. The diff touches no file in `config/mutation.yml` (specs and fixtures only), so there is no mutation run.
- Unhappy paths (signed out, other user, blocked, mobile, :app): n/a, because there is no app or UI change. Flag: none. iOS: false.
- Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system` over sample.png/corrupt.png/photo_fixtures_spec (229 examples, 0 failures). Full `bin/verify` not run (CI gate is the full proof).

Verdict: pass

## Risk
- History: round 1 (this one), head d79c2a9fec621d0d074b2d5d2c56b1de3e986530.

Verdict: auto_merge

- Tier low, 6 structural points (size only: 9 files, 146 lines, all under `spec/` plus one `docs/app_map.yml` line). Exit code 0.
- Changed-line coverage: 100.0% (0 of 0 executable lines; no app code changed). Tier needs 80%.
- Hard stops: none. No `gate_integrity` path, no app, lib, config or db change.
- Local run: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session: system specs cannot start Chrome): 4701 examples, 0 failures, 63 pending (pre-existing). Line coverage 97.55%.
- CI: `CI gate` completed success on d79c2a9 (covers `RSpec (system)`, both Azurite storage workflows, Playwright). Only non-success check runs are "Already passed on its pull request?" (skipped, by design).
- Gaps: none. Script output sanity-checked; nothing raised.

## Conflicts
- History: round 1 (2026-12-16), merge of origin/main e8d3fac (S2F-046 trophy mailer, S2F-045 email prefs/unsubscribe) into d79c2a9 -> 63c8ea3, resolved without conflicts.
- Files: none conflicted. `git merge origin/main` auto-merged `docs/app_map.yml`, the only file both sides changed. This card adds `spec/services/photo_fixtures_spec.rb` to the `moderation` feature's specs. Main reworded the `trophies`, `profiles` and `unsubscribe` notes. The hunks are far apart and both sides' text is kept as written.
- Quick check: `bin/app-map --check` OK; card Verify specs (`photo_fixtures`, `content_moderation_service`, `moderate_photo_job`, `photo_location_scrubber`, `stored_photo_location_scrub`) plus the `photo_uploads`/`trophies`/`catches`/`posts` request specs: 192 examples, 0 failures; `bin/verify --fast` passed (own test DB `spot2fish_test_s2f_044_cc`).
- CI gate on 63c8ea3: completed success (2026-12-16).
- Catch-up: not clean. The merge had no conflicts, but `docs/app_map.yml` is both in the card's diff and changed on main since the old base. The card's diff is otherwise identical: `git diff <old base> <old head>` vs `git diff <new main> <new head>` differ only in the app_map hunk header (`@@ -572,6 +572,7 @@` -> `@@ -575,6 +575,7 @@`, the same one-line addition shifted by main's 3 extra lines above it).
  - Old base 65967552e4d6e0b5246254fb4db4f87d91618cd5 · old head d79c2a9fec621d0d074b2d5d2c56b1de3e986530 · new main e8d3fac898b9ca2018a823bf3166408424e515c1 · new head 63c8ea3122b5cd1695ffac6fa2dff29bcaa29e8e

Verdict: resolved
