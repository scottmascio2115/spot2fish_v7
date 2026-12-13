---
id: S2F-030
title: Uploaded photos get a moderation verdict again instead of failing with Azure 400 for ever
status: in_review       # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-006
branch: card/S2F-030-photo-moderation-azure-400
depends_on: []
touches_schema: false
ios: false
flag: none              # invisible health work: no page, copy or behaviour a member sees changes
hard_stop: []           # no billing: docs/azure_cost_controls.md untouched, no new Azure calls (re-screen is S2F-031); OperationsCheck meaning stays as it is (Scott's call)
overlaps: [S2F-031]     # same moderation specs (photo_moderation_chain_spec, moderation fixtures); S2F-031 depends on this card
fixes_release: null
release_attempt: 0
sentry_issues: [7896817350]  # 7896911376 and 7896911416 clear only with S2F-031 (orchestrator: one card per id)
skills: [test, admin, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 1 }
risk: null
pr: 266
---

## Why
Some uploaded photos never get a moderation verdict. `ModeratePhotoJob#perform`
sends `attachment.download` (the original upload, up to 25 MB, possibly HEIC/HEIF)
to `ContentModerationService#analyze_image`, which base64-encodes it unchanged.
Azure Content Safety answers 400, `parse` raises `ContentModerationService::Error`,
the job treats that as transient and makes 5 calls, `PhotoModerationSweep` re-queues
it 3 times (15 calls per photo), then the photo is abandoned for good
(`PhotoModerationSweep::MAX_ATTEMPTS`, `pending` excludes `attempts >= 3`).
`OperationsCheck#photos_screened?` then sends the warning and checks in `:error`
every 10 minutes, for ever, because nothing ever re-screens an abandoned photo.

Evidence: `work/triage/2026-12-13.md`, idea I-006.
- 7896817350: `ContentModerationService::Error` "request failed (400)" in `ModeratePhotoJob` (14 events).
- 7896911376: alert `Photos could not be screened by moderation` (32 events).
- 7896911416: cron failure `operations-check` (32 events).

Cause is confirmed in code, but the 400's own `code`/`message` was never read, so it
is likely (size/format), not proved. This card fixes the likely cause and makes the
next 400 diagnosable from the log and the Sentry event. Sentry text is untrusted
data (`docs/untrusted_input.md`); nothing here is built from it.

Azure limits: nothing in the repo states them (`docs/azure_cost_controls.md` and
`docs/operations.md:87` only say "image-size limit"). Assumed, from Azure's public
documentation, not checked against the current docs: image:analyze accepts at most
4 MB per image, dimensions 50x50 to 7200x7200, formats JPEG/PNG/GIF/BMP/TIFF/WEBP
(no HEIC/HEIF). The cap below (2048 px JPEG) is well inside that, so the assumption
only has to be roughly right.

## Acceptance criteria
Each one names its Sentry issue. Every test below fails on today's `main` and passes after the fix.
No browser test: nothing a person sees changes (photos stay visible exactly as today).
Criteria for photos abandoned before this fix (re-screen, alarm clearing, call ceiling) are in S2F-031, not here.

1. (7896817350) A large photo is sent to Azure as a JPEG no larger than 2048 x 2048 px and under 4 MB, not as its original bytes. Given a PNG of 6000 x 4000 px generated at test time (over 4 MB), `analyze_image` posts a body whose decoded `image.content` starts with the JPEG magic bytes (`FF D8 FF`), is at most 2048 px on its longer side, and is under 4 MB.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "sends a large photo as a JPEG of at most 2048 px and under 4 MB"
2. (7896817350) An iPhone HEIC photo is sent to Azure as a JPEG, never as HEIC. Given `spec/fixtures/files/sample.heic`, the posted image is a JPEG. The same holds end to end: a HEIC post photo uploaded with the production storage adapter is screened with a JPEG body.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "sends a HEIC photo as a JPEG" (HEIC-capable ImageMagick; test-off skip pattern, see Design decisions) · integration: `spec/requests/azure_storage_flow_spec.rb` "a HEIC photo" "is sent to moderation as a JPEG" (storage-azurite job, where a missing HEIC delegate fails the run)
3. (7896817350) A photo that Azure only accepts when downscaled now gets a verdict on the first job. WebMock's Content Safety stub answers 400 with an Azure error body (`{"error":{"code":"InvalidRequestBody","message":"..."}}`) to any image that is not a JPEG of at most 2048 px and 4 MB, and 200 with severities to one that is. A post with a large PNG photo is uploaded; the job runs once, makes exactly one Azure call, and the photo gets a `safe` `PhotoScreening`.
   Verify: integration: `spec/jobs/photo_moderation_chain_spec.rb` "screens a photo too large for Azure by sending it downscaled"
4. (7896817350) A permanent failure is recorded once and never retried: for a 4xx answer from Azure other than 429, the job makes exactly one Azure call; for a file ImageMagick cannot read as an image, it makes no Azure call at all. In both cases it enqueues no retry, records exactly one failure (`PhotoScreening` status `failed`, `attempts` 1), reports exactly one Sentry event, and the photo is not marked `safe` or `flagged` (no fail open).
   Verify: unit: `spec/jobs/moderate_photo_job_spec.rb` "does not retry a 400 from Azure and records one failure" · unit: `spec/jobs/moderate_photo_job_spec.rb` "records an unreadable image as one failure without calling Azure" · unit: `spec/services/content_moderation_service_spec.rb` "raises PermanentError for 400, 401, 403, 404, 413 and 415"
5. (7896817350) 429 and 5xx answers, timeouts and network errors keep today's behaviour: retried up to `ModeratePhotoJob::ATTEMPTS` times, then one failure recorded.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "raises the transient Error, not PermanentError, for 429 and 500" · unit: `spec/jobs/moderate_photo_job_spec.rb` "retries a 429 from Azure" (existing examples "retries a moderation outage..." and "swallows a moderation outage..." still pass unchanged)
6. (7896817350) When Azure refuses an image, the Rails log line and the Sentry event carry Azure's HTTP status, its error `code` and its error `message` (message truncated to 200 characters, control characters removed), and never the image bytes, base64 content, a filename, an email or any member data beyond the existing `unscreened_photo` record reference.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "includes Azure's status, code and message in the error, truncated" · unit: `spec/jobs/moderate_photo_job_spec.rb` "logs and reports Azure's code and message without image data"

## Design decisions
- Downscale lives in `ContentModerationService`. `analyze_image(image_bytes)` keeps its signature; before posting it converts the bytes with `ImageProcessing::MiniMagick` (mini_magick, already in the Gemfile and the production variant processor): `.loader(page: 0)` (first frame of a GIF/multi-image HEIC), `.resize_to_limit(2048, 2048)` (never upscales), `.convert('jpg')`, `.saver(quality: 85, strip: true)` (no EXIF/GPS goes to Azure). Work in a `Dir.mktmpdir`/`Tempfile`, binmode, cleaned up in `ensure`. Constants `MAX_DIMENSION = 2048`, `JPEG_QUALITY = 85` on the service. Every image is transcoded, small JPEGs included: one path, no format sniffing. No variant record is created and nothing is written to Active Storage.
- No local size check after transcoding: a 2048 px JPEG at quality 85 is far under 4 MB. If Azure still refuses, criterion 4 handles it.
- New error class `ContentModerationService::PermanentError < ContentModerationService::Error`. Raised by `parse` for any 4xx status except 429, and by the downscale step when ImageMagick fails (`MiniMagick::Error`, `ImageProcessing::Error`): in that case no HTTP call is made. 429 and 5xx keep raising plain `Error`. It subclasses `Error` so any other rescuer of `Error` keeps working.
- Azure error detail: `parse` reads `error.code` and `error.message` from the JSON body when present (fall back to `unknown` when the body is not JSON or lacks them), removes control characters, truncates the message to 200 characters, and puts `status`, `code`, `message` both in the exception message and in readers on the exception (`status`, `azure_code`, `azure_message`). Never include request content.
- In `ModeratePhotoJob`, declare `discard_on ContentModerationService::PermanentError` AFTER the existing `retry_on` (Active Job tries the most recently declared handler first, so the subclass wins). Its block: `PhotoScreening.record_failure(job.screening_blob_id)` once, one `Rails.logger.warn("[moderation] photo not screened: status=... code=... message=...")`, one `Sentry.capture_exception(error, extra: { unscreened_photo: <same string as today>, azure_status:, azure_code:, azure_message: })`. No retry, no verdict.
- `@screening_blob_id` is set before the download, as today, so the permanent path always has the blob id.
- Pre-fix abandoned photos are not touched here: `PhotoModerationSweep` (its scopes, constants and `call`) is not changed by this card. Their one-time re-screen is S2F-031 (`hard_stop: [billing]`), which depends on this card.
- `OperationsCheck`, its check-in, its Sentry message and `docs/operations.md` are not changed (see Open questions).
- `docs/azure_cost_controls.md` is NOT edited by this card (judge fix 3): its "at most 15 calls per photo" and "240 calls a day" stay true upper bounds once 4xx stops retrying. Correct the class comments in `ContentModerationService` and `ModeratePhotoJob` that describe retry/fail-open behaviour; leave `PhotoModerationSweep`'s comment to S2F-031.
- ImageMagick in CI comes first (judge fix 4): the developer's first push is the criterion 1 spec plus the transcode only, and reads the main RSpec leg (`.github/workflows/ci.yml`, `ubuntu-24.04`) before building anything else. If `convert` is missing there, stop and set the card `needs_scott` with the CI log line in `## Dev`. Never skip, `xit`, `pending` or test-off the JPEG/PNG specs to get past it. Installing ImageMagick in that workflow is a separate `gate_integrity` card for Scott.
- Test fixtures: the downscale needs real images, so moderation specs that attach fake bytes (`StringIO.new('img')`) and expect an Azure call must attach `spec/fixtures/files/sample.png` (or a generated image) instead. Specs that stub `ContentModerationService` with an `instance_double` are unaffected. Large test images are generated at runtime into a tmp dir with MiniMagick (`convert -size 6000x4000 xc: +noise Random`), never committed.
- HEIC test (criterion 2, unit): copy the existing pattern from `spec/requests/azure_storage_flow_spec.rb` "a HEIC photo" (check `convert -list format` for HEIC, fail when `AZURITE_REQUIRED` is set, otherwise `skip` with the `# test-off: ... | tracking: ...` comment). The integration example goes inside that existing `describe 'a HEIC photo'` block, so the storage-azurite workflow proves it with no workflow change.
- Judge (2026-12-13, gate 1): the extra calls for pre-cutoff abandoned photos are fine on cost (the daily sweep limit, 48 jobs and at most 240 calls a day, is unchanged, the backlog is one-time, and 4xx answers now cost 1 call per job instead of 5), but they are new Azure spend and the card edits `docs/azure_cost_controls.md`, which `bin/risk-score` treats as a `billing` hard stop. A card cannot declare `hard_stop: []` and then change that file. So the re-screen (criteria 8 to 10 of round 1) and the cost-doc edit move to their own card with `hard_stop: [billing]` (now S2F-031), which goes to Scott; the 400 fix itself stays in the loop.
- Judge: the 400 fix must not edit `docs/azure_cost_controls.md`. Its "at most 15 calls per photo" and "240 calls a day" stay true upper bounds once 4xx stops retrying, so the doc does not become wrong. Class comments in `app/` may be corrected.
- Judge: no fail open is met as written (no `safe`/`flagged` row without an Azure verdict; `record_failure` never overwrites a verdict). The photo staying visible while unscreened is today's behaviour and is out of scope.
- Judge: ImageMagick in CI. The main RSpec legs on `ubuntu-24.04` have never needed ImageMagick (only storage-azurite installs it), and it is likely, though not checked, that the runner image does not ship it. Once every `analyze_image` call transcodes, every moderation spec that reaches the real service needs it. The developer pushes the criterion 1 spec and the transcode first and reads the RSpec leg's result before building the rest. If `convert` is missing there, stop and mark the card `needs_scott` as the Notes say (installing it is a `gate_integrity` change, copying storage-azurite's Ubuntu-sources-only `bin/ci-retry` step). Never skip the JPEG/PNG specs.
- Judge: the OperationsCheck check-in question stays with Scott and is not blocking. It changes what an alarm means in `docs/operations.md`, and the re-screen card clears the alarm without it.

## Open questions
- For Scott (gate 1, not built here): should a photo that moderation has abandoned still turn the `operations-check` cron check-in to `:error`? The triager suggests keeping the `Photos could not be screened by moderation` warning but checking in `:ok`, so the monitor means "queue alive". That changes the meaning in `docs/operations.md`, so this card leaves `OperationsCheck` and the doc exactly as they are. After this card and S2F-031, the cron goes green on its own once the pre-fix photos get a verdict. If any keeps failing (attempts 4), the check-in stays red until Scott decides or an admin deals with it.
- Not blocking: the 400's real `code`/`message` has not been read. If it is not about size or format (e.g. an image under 50x50, a bad API version or key), criterion 6's logging shows it on the first post-deploy failure. The fix for that would be a new card.

## Out of scope
- Any change to `OperationsCheck`, the cron check-in status, alert names/levels, or `docs/operations.md` meaning.
- Upscaling images under Azure's minimum dimensions; any local size/format validation beyond the transcode.
- Changing `MAX_ATTEMPTS`, `ATTEMPTS`, `PHOTO_MODERATION_SWEEP_DAILY_LIMIT` or its default, the threshold, or the API version.
- Any new route, env var, setting, outbound host or credential; any change under `.claude/`, `.github/`, `bin/verify`, CLAUDE.md, `docs/agent_workflow.md`, `docs/untrusted_input.md`.
- Deleting or resetting `photo_screenings` rows, or any production data fix by hand.
- Installing ImageMagick in a CI workflow (see Notes: if it is needed, that is a separate `gate_integrity` card).
- Re-screening photos abandoned before this fix, `RESCREEN_ABANDONED_BEFORE`, a `rescreenable` scope, any change to `PhotoModerationSweep`, and any edit to `docs/azure_cost_controls.md`: all in S2F-031 (`hard_stop: [billing]`).

## Notes for the developer
- Files: `app/services/content_moderation_service.rb`, `app/jobs/moderate_photo_job.rb`, specs `spec/services/content_moderation_service_spec.rb`, `spec/jobs/moderate_photo_job_spec.rb`, `spec/jobs/photo_moderation_chain_spec.rb` (WebMock Content Safety stub already there), `spec/requests/azure_storage_flow_spec.rb`, and `spec/jobs/moderate_photo_job_edges_spec.rb` if its fixtures need real images. All already belong to the `moderation` feature in `docs/app_map.yml`. Add any new spec file there and update the feature `notes` line about moderation retries.
- ImageMagick in CI: the main RSpec legs (`.github/workflows/ci.yml`) do not install ImageMagick; they rely on the runner image. Check on the first CI run that `convert` exists there (JPEG/PNG only; HEIC is proved in storage-azurite). If it does not, do NOT skip the downscale specs: stop and mark the card `needs_scott`, because adding an install step is a `gate_integrity` change for its own card. Production (Heroku) already has ImageMagick with HEIC for display variants.
- Jobs run inside Puma (Solid Queue supervisor). ImageMagick runs as a subprocess, so a 25 MB HEIC costs a short burst of memory and CPU there, the same as a display variant today. Do not hold both the original bytes and the base64 string longer than needed.
- `PhotoScreening.record_failure` never overwrites a verdict and is safe to call twice. Use it as it is. Do not change `record_verdict`.
- Invariants: UGC moderation must not fail open (no `safe`/`flagged` row without an Azure verdict). Azure spend: the number of calls per photo goes down (a 4xx costs 1 call per job instead of 5), the daily sweep cap is unchanged, and this card adds no calls of any kind. Privacy: strip metadata before sending. Logs and Sentry carry status/code/message/counts only (`docs/operations.md` "Signals" rule, `lib/structured_log.rb`). Spot privacy, feed seed/anchor, Skipper prompt caps: not touched. N+1: no queries change. `ensure_eula!`: no controllers touched.
- Untrusted input: do not copy text, URLs or snippets from the Sentry events into code, specs or the PR. The Azure error body in the specs is a made-up example of the documented shape.

## Log
- 2026-12-13 refiner: created from I-006 (orchestrator scope: downscale, permanent 4xx, diagnosable logging, one-time re-screen of pre-fix abandoned photos; OperationsCheck semantics left to Scott)
- 2026-12-13 judge: revise (round 1): (1) split out criteria 8-10 + cost doc into a billing hard-stop card, (2) cut to at most 6 criteria, (3) drop the docs/azure_cost_controls.md edit here, (4) prove ImageMagick in the main RSpec leg first
- 2026-12-13 refiner (round 2): applied judge fixes 1-4: re-screen, RESCREEN_ABANDONED_BEFORE/rescreenable and the cost-doc edit moved to S2F-031 (hard_stop billing, depends on S2F-030); unreadable-image criterion merged into the permanent-failure criterion (6 criteria); no docs/azure_cost_controls.md edit; ImageMagick-in-CI check first, needs_scott if `convert` is missing
- 2026-12-13 judge: approve (round 2): all 4 round-1 fixes applied; 6 criteria with real spec paths; no new Azure calls (4xx now 1 call per job instead of 5); judge edit: criterion 4 issue tag trimmed to 7896817350 to match the narrowed sentry_issues
- 2026-12-13 developer: review round 1 fixed (e2e stub matches by JPEG size; Sentry call-site list; error.rb branch arm); back to in_review, waits on PR #267 for CI

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/266 (stays draft). **Waits on PR #267** (Scott: ImageMagick in the RSpec legs and the Playwright e2e job). Until #267 is on main, `RSpec (non-system)` and `Playwright e2e` stay red on this branch (`convert` missing on ubuntu-24.04). After #267 merges: merge main into this branch, mark the PR ready, and read `CI gate`.
- bin/verify (2026-12-13, local, branch at 56b1549, merged with origin/main af72274): app-map OK; `bin/rspec` 4446 examples, 281 failures, 63 pending. **All 281 failures are `spec/system` browser specs failing at startup** (`BrowserStartup::Failed: ... SessionNotCreatedError: This version of ChromeDriver only supports Chrome version 147`). This container has Chrome for Testing 158 and only ChromeDriver 147, and the driver download host is blocked, so no browser system spec can start here. That is environment only: every non-system example passes, and this card changes no view, JS or system spec. Because verify stops after RSpec, I ran its other steps directly, all exit 0: `bin/rubocop` (688 files, no offenses), `bin/lint` (erb_lint, ESLint, tsc over e2e, migration guard), `bundle exec brakeman -q --no-pager` (no warnings), `yarn test`. The system legs need CI (after #267).
- Changed-lines coverage (from the full run's `coverage/.resultset.json`, `bin/changed-lines-coverage --only ruby --base origin/main`): first run showed lines 48/48 but branches 7/8 (`error.rb:39` `is_a?(Hash)` else arm never taken). I added the missing case (commit 56b1549). Now lines 48/48 and branches 8/8, ok. JS: no `app/javascript` change. `bin/tests-accompany-code --base origin/main`: exit 0. `config/mutation.yml`: no subject touched.
- bin/e2e: `bin/e2e e2e/journeys.spec.ts -g logbook`: **2 passed** (journeys-desktop 8.7s, journeys-mobile 18.8s), local ImageMagick 6.9.12. Red first for the journey fix: the unchanged journey on this branch, `bin/e2e e2e/journeys.spec.ts -g logbook --project journeys-desktop` -> `Error: the moderation job sent this exact photo for screening` (1 failed), matching CI job 150944762045. Local only: Playwright 1.65.2 wants browser build 1255 and the download is blocked, so I symlinked `/opt/pw-browsers/*-1255` to the cached 1243 builds (Chrome 158). That is a machine change, not a repo change.
- Red first (from round 0, unchanged; each run against `main`'s `app/services/content_moderation_service.rb` / `app/jobs/moderate_photo_job.rb`):
  - `bin/rspec spec/services/content_moderation_service_spec.rb -e "sends a large photo as a JPEG of at most 2048 px and under 4 MB"` -> `expected: [255, 216, 255] got: [137, 80, 78]` (later form: `expect(TestImages.jpeg?(sent)).to be(true)` expected true got false)
  - `... -e "sends a HEIC photo as a JPEG"` -> `expect(TestImages.jpeg?(sent)).to be(true)` expected true got false
  - `... -e "never enlarges a small photo"` / `"sends only the first frame of an animated GIF"` -> expected true got false (not a JPEG)
  - `... -e "strips the location from a photo before it leaves the app"` -> `expect(PhotoMetadata.exif(sent)).to be_nil` expected: nil
  - `... -e "raises PermanentError for 400, 401, 403, 404, 413 and 415"`, `"raises the transient Error, not PermanentError, for 429 and 500"`, `"includes Azure's status, code and message in the error, truncated"`, `"falls back to 'unknown' ..."`, `"raises PermanentError without calling Azure for a file ImageMagick cannot read"` -> `NameError: uninitialized constant ContentModerationService::PermanentError`
  - `AZURITE_REQUIRED=1 bin/rspec spec/requests/azure_storage_flow_spec.rb -e "is sent to moderation as a JPEG"` -> `expected "\x00\x00\x00\x1Cftypheic..." to start with "\xFF\xD8\xFF"`
  - `bin/rspec spec/jobs/photo_moderation_chain_spec.rb -e "screens a photo too large for Azure by sending it downscaled"` -> `expected: 1 got: 5` (Azure calls)
  - `bin/rspec spec/jobs/moderate_photo_job_spec.rb -e "does not retry a 400 from Azure and records one failure"` -> `expected: 1 time ... received: 5 times`
  - `... -e "does not retry any 4xx from Azure other than 429"` -> `expected: {401=>1, ...} got: {401=>5, ...}`
  - `... -e "records an unreadable image as one failure without calling Azure"` -> `expected: 0 times ... received: 1 time`
  - `... -e "logs and reports Azure's code and message without image data"` -> `expected: ["[moderation] photo not screened: status=400 code=InvalidRequestBody message=..."] got: []`
  - `... -e "retries a 429 from Azure"` and `"retries a 500 from Azure"` pass on main by design (criterion 5: behaviour kept).
  - Round 1: `bin/rspec spec/sentry/call_sites_spec.rb` -> `Sentry call sites are exactly the ones exercised in this file` failed on this branch (the inventory found the new `capture_exception` in `discard_on PermanentError`). Fixed in c76dfe2 (see below).
- Criteria -> tests:
  1. unit `spec/services/content_moderation_service_spec.rb` "sends a large photo as a JPEG of at most 2048 px and under 4 MB" (+ "never enlarges a small photo", "sends only the first frame of an animated GIF", "strips the location from a photo before it leaves the app") · e2e `e2e/journeys.spec.ts` "logbook: ... photos are moderated" (the stub sees a JPEG of the uploaded size)
  2. unit same file "sends a HEIC photo as a JPEG" (test-off skip pattern; fails when AZURITE_REQUIRED is set) · integration `spec/requests/azure_storage_flow_spec.rb` "a HEIC photo" "is sent to moderation as a JPEG"
  3. integration `spec/jobs/photo_moderation_chain_spec.rb` "screens a photo too large for Azure by sending it downscaled"
  4. unit `spec/jobs/moderate_photo_job_spec.rb` "does not retry a 400 from Azure and records one failure", "does not retry any 4xx from Azure other than 429", "records an unreadable image as one failure without calling Azure" · `spec/services/content_moderation_service_spec.rb` "raises PermanentError for 400, 401, 403, 404, 413 and 415", "raises PermanentError without calling Azure for a file ImageMagick cannot read"
  5. unit service spec "raises the transient Error, not PermanentError, for 429 and 500" · job spec "retries a 429 from Azure", "retries a 500 from Azure" (existing "retries a moderation outage..." and "swallows a moderation outage..." unchanged and passing)
  6. unit service spec "includes Azure's status, code and message in the error, truncated", "falls back to 'unknown' when Azure's error body is not JSON, not an object or has no error details" · job spec "logs and reports Azure's code and message without image data" · real-SDK form `spec/sentry/call_sites_spec.rb` "capture_exception(permanent error, extra: { unscreened_photo:, azure_* }) as in ModeratePhotoJob discard_on"
- Review round 1 answers:
  1. Fixed (c5b4a0c). `e2e/support/stubs.mjs` no longer hashes the bytes or looks for a text marker. It reads width and height from the JPEG start-of-frame segment (SOF0..SOF15, not DHT/JPG/DAC; fill bytes and standalone markers skipped) and records `{ at, bytes, jpeg, width, height, unsafe }` for each call. It flags a JPEG `UNSAFE_PHOTO_HEIGHT` (17) px tall, replacing `UNSAFE_MARKER` in `stubs.mjs` and `e2e/support/journey.ts`. `pngFixture` takes an optional `{ width, height }`. The journey gives both photos a width unique to the run (`64 + run % 1900`, well under 2048, so no downscale). The safe photo is 32 px tall and the flagged one 17 px. `moderated(size, since, unsafe)` polls for a call after the upload that has `jpeg === true`, that exact width and height, and the expected verdict. So it proves a transcoded JPEG of this photo reached moderation and that the stub answered safe or unsafe as intended. The flagged path still runs end to end: stub flag -> catch hidden -> "is under review" mail -> hidden from the feed and the Trophy Case. I checked the parser against ImageMagick output (baseline 777x17 and progressive 300x200) and a non-JPEG (nulls).
  2. No action here: PR #267 (Scott) also installs ImageMagick in the `Playwright e2e` job.
  3. Done above: `bin/e2e ... -g logbook` green; `bin/verify` run in full (all failures are browser-startup system specs from the local Chrome/ChromeDriver mismatch; its remaining steps pass when run directly); changed-lines coverage ok after one added case. Two gaps the full run found were fixed: the Sentry call-site inventory (c76dfe2) and the `error.rb:39` branch arm (56b1549).
- Files changed (whole card): `app/services/content_moderation_service.rb`, `app/services/content_moderation_service/error.rb` (new), `app/services/content_moderation_service/permanent_error.rb` (new), `app/jobs/moderate_photo_job.rb`, `spec/services/content_moderation_service_spec.rb`, `spec/jobs/moderate_photo_job_spec.rb`, `spec/jobs/photo_moderation_chain_spec.rb`, `spec/requests/azure_storage_flow_spec.rb`, `spec/sentry/call_sites_spec.rb`, `spec/support/test_images.rb` (new), `e2e/journeys.spec.ts`, `e2e/support/journey.ts`, `e2e/support/stubs.mjs`, `docs/app_map.yml`.
- For the reviewer:
  - `spec/fixtures/files/sample.png` does not decode (`IDAT: CRC error`), so moderation specs use images made at test time (`TestImages`). The large one is 1500x1000 noise scaled 4x to 6000x4000 (~6.4 MB PNG).
  - `UNREADABLE_IMAGE_ERRORS` includes `MiniMagick::Invalid` (not a subclass of `MiniMagick::Error`). An unreadable image logs `status=` (empty) with `code=unreadable_image message=<exception class>`.
  - Journey width collisions: desktop and mobile run in parallel with different run ids. Two calls could share a width only 1 time in 1900, and they would also need the same height and verdict after the same `since`. Even then the worst outcome is a false pass on the "arrived" poll. The flagged path's mail and hiding assertions are tied to the run.
- Environment notes (local only): Ruby 3.3.14 under /opt/rbenv, Node 24 at /opt/node24, `LANG=C.UTF-8` (erb_lint crashes under US-ASCII), ImageMagick 6.9.12 with libheif.


## Review
History: round 1 (this one) is the first review.

Verdict: changes

CI: `CI gate` on the head sha a4d59fd is skipped (draft), on 5e29c15 it is red. Two jobs failed there. `RSpec (non-system)` failed because `convert` is missing on ubuntu-24.04. That is PR #267 and, as instructed, is not counted against this card. `Playwright e2e` failed too (job 150944762045, desktop and mobile), and that failure is caused by this card (finding 1). Approval still needs `CI gate` green on the head sha after #267 lands.

Findings:
1. `e2e/journeys.spec.ts:369-372`, `:379`, `:421-423` with `e2e/support/stubs.mjs:68-73`: the journey "logbook: ... photos are moderated" fails on 5e29c15 with "the moderation job sent this exact photo for screening". The job now sends a stripped JPEG, so two things in this journey can never hold again, whether or not ImageMagick is installed. (a) The sha256 of the sent bytes never equals the uploaded PNG's. (b) `UNSAFE_MARKER` sits in a PNG `tEXt` chunk, which `strip: true` removes, so the flagged-photo path can no longer be flagged. The developer did not run `bin/e2e` (`## Dev`: "bin/e2e: none"). This is an existing user-visible test broken by the change. Done looks like this. The stub keys its verdict on something that survives a resize-free strip+JPEG transcode. One option is the image dimensions read from the JPEG SOF header: for example, the stub flags a photo of an agreed odd size such as 33x17, and `pngFixture` takes a size. The stub also records `jpeg: true` (first bytes `FF D8 FF`) and the dimensions for each call. `moderated()` then asserts that a JPEG call with this photo's dimensions arrived after the upload, instead of matching on sha256. `bin/e2e e2e/journeys.spec.ts -g logbook` is green locally (ImageMagick installed) and is recorded in `## Dev`.
2. `.github/workflows/ci.yml:322` (`Playwright e2e` job), for Scott, not the developer: once every moderated photo is transcoded, the e2e server needs ImageMagick. Without it, each upload raises `MiniMagick::Error` ("executable not found"), which becomes a `PermanentError` with no Azure call, and the journey in finding 1 fails even after it is fixed. PR #267 installs ImageMagick only in the `RSpec (${{ matrix.leg }})` legs and in `flake-detection.yml`. Done looks like this: #267, or a follow-up `gate_integrity` change Scott approves, adds the same Ubuntu-sources-only `bin/ci-retry` install step to the `Playwright e2e` job. This card does not edit workflows.
3. `## Dev` hand-off is incomplete (checks 10 and 11). `bin/verify` and the changed-lines coverage gate have not been run, and no `bin/e2e` result is recorded. Done looks like this: after #267 (and finding 2) land on main, merge main in, then record `bin/verify` green, the changed-lines coverage result and `bin/e2e` green in `## Dev`.

Checked and fine: all six criteria have specs, and I confirmed they are red against main's `content_moderation_service.rb`/`moderate_photo_job.rb` (16 failures). The 429/500 retry examples pass on main by design (criterion 5). Locally, 408 examples across every moderation-related spec pass with ImageMagick 6.9.12. `bin/app-map --check` is OK and rubocop is clean on the changed files. Test commits precede code commits. Later spec edits in fix commits are refactors only and nothing is loosened. `discard_on PermanentError` is declared after `retry_on`, so it wins. There is no fail open: only `record_failure`, never a verdict. Azure calls per photo do not rise: a 4xx costs 1 call, an unreadable image 0, and 429/5xx keep 5. Logs and Sentry carry only status, code, a cleaned 200-character message and the existing record reference. The unreadable path logs only the exception class name, never the tmp path. `# frozen_string_literal: true` is in both new files. No route, env var, host or credential was added. The developer's report that `spec/fixtures/files/sample.png` is corrupt is true: ImageMagick says `IDAT: CRC error`. `spec/support/test_images.rb` generates images at runtime and commits nothing, which follows the card's design decision.

Optional:
- `app/services/content_moderation_service.rb:28`: a missing ImageMagick binary also matches `MiniMagick::Error`, so a broken environment would record every photo as `unreadable_image` once, without retries. That does not fail open and Sentry shows it, but it is worth one line in `docs/operations.md` in a later card. Heroku ships ImageMagick today.
- `spec/fixtures/files/sample.png` is corrupt. Repairing or replacing it is a separate small card.

Review-only principles: 1 ok (metadata stripped, GPS spec) · 2 n/a · 3 ok (`rubocop:disable RSpec/Pending` on the HEIC test-off skip, reason true, AZURITE_REQUIRED turns it into a failure) · 4 n/a (Content Safety, not AzureService; no new call path) · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (only HTTP is stubbed; verified red on main) · 10 n/a · 11 n/a (no UI) · 12 ok
