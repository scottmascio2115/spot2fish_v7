---
id: S2F-044
title: The photo specs upload a PNG that really decodes, and the broken one is tested on purpose
status: proposed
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
risk: null
pr: null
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
