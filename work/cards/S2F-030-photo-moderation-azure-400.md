---
id: S2F-030
title: Uploaded photos get a moderation verdict again instead of failing with Azure 400 for ever
status: refined         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-006
branch: card/S2F-030-photo-moderation-azure-400
depends_on: []
touches_schema: false
ios: false
flag: none              # invisible health work: no page, copy or behaviour a member sees changes
hard_stop: []           # see "Open questions": the OperationsCheck check-in meaning stays as it is (Scott's call, not in this card)
overlaps: []
fixes_release: null
release_attempt: 0
sentry_issues: [7896817350, 7896911376, 7896911416]
skills: [test, admin, check]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: null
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

1. (7896817350) A large photo is sent to Azure as a JPEG no larger than 2048 x 2048 px and under 4 MB, not as its original bytes. Given a PNG of 6000 x 4000 px generated at test time (over 4 MB), `analyze_image` posts a body whose decoded `image.content` starts with the JPEG magic bytes (`FF D8 FF`), is at most 2048 px on its longer side, and is under 4 MB.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "sends a large photo as a JPEG of at most 2048 px and under 4 MB"
2. (7896817350) An iPhone HEIC photo is sent to Azure as a JPEG, never as HEIC. Given `spec/fixtures/files/sample.heic`, the posted image is a JPEG. The same holds end to end: a HEIC post photo uploaded with the production storage adapter is screened with a JPEG body.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "sends a HEIC photo as a JPEG" (HEIC-capable ImageMagick; test-off skip pattern, see Design decisions) · integration: `spec/requests/azure_storage_flow_spec.rb` "a HEIC photo" "is sent to moderation as a JPEG" (storage-azurite job, where a missing HEIC delegate fails the run)
3. (7896817350) A photo that Azure only accepts when downscaled now gets a verdict on the first job. WebMock's Content Safety stub answers 400 with an Azure error body (`{"error":{"code":"InvalidRequestBody","message":"..."}}`) to any image that is not a JPEG of at most 2048 px and 4 MB, and 200 with severities to one that is. A post with a large PNG photo is uploaded; the job runs once, makes exactly one Azure call, and the photo gets a `safe` `PhotoScreening`.
   Verify: integration: `spec/jobs/photo_moderation_chain_spec.rb` "screens a photo too large for Azure by sending it downscaled"
4. (7896817350) A 4xx answer from Azure other than 429 is permanent: the job makes exactly one Azure call, enqueues no retry, records exactly one failure (`PhotoScreening` status `failed`, `attempts` 1), and reports exactly one Sentry event. The photo is not marked `safe` or `flagged` (no fail open).
   Verify: unit: `spec/jobs/moderate_photo_job_spec.rb` "does not retry a 400 from Azure and records one failure" · unit: `spec/services/content_moderation_service_spec.rb` "raises PermanentError for 400, 401, 403, 404, 413 and 415"
5. (7896817350) 429 and 5xx answers, timeouts and network errors keep today's behaviour: retried up to `ModeratePhotoJob::ATTEMPTS` times, then one failure recorded.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "raises the transient Error, not PermanentError, for 429 and 500" · unit: `spec/jobs/moderate_photo_job_spec.rb` "retries a 429 from Azure" (existing examples "retries a moderation outage..." and "swallows a moderation outage..." still pass unchanged)
6. (7896817350) A file ImageMagick cannot read as an image is a permanent failure recorded once, with no Azure call at all, and no verdict.
   Verify: unit: `spec/jobs/moderate_photo_job_spec.rb` "records an unreadable image as one failure without calling Azure"
7. (7896817350) When Azure refuses an image, the Rails log line and the Sentry event carry Azure's HTTP status, its error `code` and its error `message` (message truncated to 200 characters, control characters removed), and never the image bytes, base64 content, a filename, an email or any member data beyond the existing `unscreened_photo` record reference.
   Verify: unit: `spec/services/content_moderation_service_spec.rb` "includes Azure's status, code and message in the error, truncated" · unit: `spec/jobs/moderate_photo_job_spec.rb` "logs and reports Azure's code and message without image data"
8. (7896911376, 7896911416) A photo that was abandoned before this fix (`failed`, `attempts` exactly `MAX_ATTEMPTS`, `updated_at` before `PhotoModerationSweep::RESCREEN_ABANDONED_BEFORE`) is re-queued by the sweep once, within the existing per-run limit and after never-screened/pending photos. If that job fails again (attempts becomes 4) it is never re-queued again. A photo with `attempts` above `MAX_ATTEMPTS`, or abandoned after the cutoff, is not re-queued. Nothing is deleted.
   Verify: unit: `spec/services/photo_moderation_sweep_spec.rb` "re-queues a photo abandoned before the fix once", "does not re-queue it a second time after it fails again", "leaves photos abandoned after the cutoff alone", "fills the per-run limit with pending photos first"
9. (7896911376, 7896911416) End to end: a large photo abandoned before the fix is re-queued by the sweep, gets a verdict from the stubbed Azure of criterion 3, and the next `OperationsCheck.call` sends no `Photos could not be screened by moderation` event and checks in `ok`.
   Verify: integration: `spec/services/photo_moderation_sweep_spec.rb` "clears the abandoned-photo alarm once a pre-fix photo is screened" (WebMock Content Safety stub, real job, then `OperationsCheck.call` with `:sentry_capture`)
10. Azure call count does not rise: a photo Azure refuses with 4xx costs at most 1 call per job and at most `MAX_ATTEMPTS` (+1 for a pre-cutoff abandoned photo) calls in total, instead of 15; the sweep's daily limit is unchanged.
   Verify: unit: `spec/services/photo_moderation_sweep_spec.rb` "a photo Azure always refuses costs one call per sweep and is given up on after MAX_ATTEMPTS" · unit: `spec/services/photo_moderation_sweep_spec.rb` existing "never exceeds the daily limit over a day of runs" still passes

## Design decisions
- Downscale lives in `ContentModerationService`. `analyze_image(image_bytes)` keeps its signature; before posting it converts the bytes with `ImageProcessing::MiniMagick` (mini_magick, already in the Gemfile and the production variant processor): `.loader(page: 0)` (first frame of a GIF/multi-image HEIC), `.resize_to_limit(2048, 2048)` (never upscales), `.convert('jpg')`, `.saver(quality: 85, strip: true)` (no EXIF/GPS goes to Azure). Work in a `Dir.mktmpdir`/`Tempfile`, binmode, cleaned up in `ensure`. Constants `MAX_DIMENSION = 2048`, `JPEG_QUALITY = 85` on the service. Every image is transcoded, small JPEGs included: one path, no format sniffing. No variant record is created and nothing is written to Active Storage.
- No local size check after transcoding: a 2048 px JPEG at quality 85 is far under 4 MB. If Azure still refuses, criterion 4 handles it.
- New error class `ContentModerationService::PermanentError < ContentModerationService::Error`. Raised by `parse` for any 4xx status except 429, and by the downscale step when ImageMagick fails (`MiniMagick::Error`, `ImageProcessing::Error`): in that case no HTTP call is made. 429 and 5xx keep raising plain `Error`. It subclasses `Error` so any other rescuer of `Error` keeps working.
- Azure error detail: `parse` reads `error.code` and `error.message` from the JSON body when present (fall back to `unknown` when the body is not JSON or lacks them), removes control characters, truncates the message to 200 characters, and puts `status`, `code`, `message` both in the exception message and in readers on the exception (`status`, `azure_code`, `azure_message`). Never include request content.
- In `ModeratePhotoJob`, declare `discard_on ContentModerationService::PermanentError` AFTER the existing `retry_on` (Active Job tries the most recently declared handler first, so the subclass wins). Its block: `PhotoScreening.record_failure(job.screening_blob_id)` once, one `Rails.logger.warn("[moderation] photo not screened: status=... code=... message=...")`, one `Sentry.capture_exception(error, extra: { unscreened_photo: <same string as today>, azure_status:, azure_code:, azure_message: })`. No retry, no verdict.
- `@screening_blob_id` is set before the download, as today, so the permanent path always has the blob id.
- Pre-fix abandoned photos (criterion 8): no schema change, no data deleted, no counters reset. Add `PhotoModerationSweep::RESCREEN_ABANDONED_BEFORE = Time.utc(2027, 1, 1)` and a scope `rescreenable` = `abandoned` rows with `photo_screenings.attempts = MAX_ATTEMPTS` and `photo_screenings.updated_at < RESCREEN_ABANDONED_BEFORE`, newest blob first. `call` fills the per-run limit from `pending` first, then from `rescreenable`. `pending` and `abandoned` keep their current definitions, so `OperationsCheck`'s counts (`photos_given_up_on`, `photos_waiting_for_the_sweep`) do not change meaning. A re-queued photo either gets a verdict or fails to attempts 4, which no scope re-queues again: each one gets exactly one extra job. The cutoff is a fixed date a couple of weeks after this card is expected to merge. If the card merges after 2026-12-31, move it to 14 days after the merge date. A later contract card may delete the constant and scope once the date is past (DEFERRED note below).
- `OperationsCheck`, its check-in, its Sentry message and `docs/operations.md` are not changed (see Open questions).
- `docs/azure_cost_controls.md`, "The unscreened-photo sweep" bullets: update the per-photo ceiling sentence to state the new numbers (a 4xx costs 1 call per job, so at most 3; a transient failure still costs up to 5 per job and 15 per photo; a photo abandoned before the cutoff gets one more job). The daily limit and its arithmetic are unchanged. Also correct the class comments in `ContentModerationService`, `ModeratePhotoJob` and `PhotoModerationSweep` that describe retry/fail-open behaviour.
- Test fixtures: the downscale needs real images, so moderation specs that attach fake bytes (`StringIO.new('img')`) and expect an Azure call must attach `spec/fixtures/files/sample.png` (or a generated image) instead. Specs that stub `ContentModerationService` with an `instance_double` are unaffected. Large test images are generated at runtime into a tmp dir with MiniMagick (`convert -size 6000x4000 xc: +noise Random`), never committed.
- HEIC test (criterion 2, unit): copy the existing pattern from `spec/requests/azure_storage_flow_spec.rb` "a HEIC photo" (check `convert -list format` for HEIC, fail when `AZURITE_REQUIRED` is set, otherwise `skip` with the `# test-off: ... | tracking: ...` comment). The integration example goes inside that existing `describe 'a HEIC photo'` block, so the storage-azurite workflow proves it with no workflow change.

## Open questions
- For Scott (gate 1, not built here): should a photo that moderation has abandoned still turn the `operations-check` cron check-in to `:error`? The triager suggests keeping the `Photos could not be screened by moderation` warning but checking in `:ok`, so the monitor means "queue alive". That changes the meaning in `docs/operations.md`, so this card leaves `OperationsCheck` and the doc exactly as they are. After this card, the cron goes green on its own once the pre-fix photos get a verdict. If any keeps failing (attempts 4), the check-in stays red until Scott decides or an admin deals with it.
- Not blocking: the 400's real `code`/`message` has not been read. If it is not about size or format (e.g. an image under 50x50, a bad API version or key), criterion 7's logging shows it on the first post-deploy failure. The fix for that would be a new card.

## Out of scope
- Any change to `OperationsCheck`, the cron check-in status, alert names/levels, or `docs/operations.md` meaning.
- Upscaling images under Azure's minimum dimensions; any local size/format validation beyond the transcode.
- Changing `MAX_ATTEMPTS`, `ATTEMPTS`, `PHOTO_MODERATION_SWEEP_DAILY_LIMIT` or its default, the threshold, or the API version.
- Any new route, env var, setting, outbound host or credential; any change under `.claude/`, `.github/`, `bin/verify`, CLAUDE.md, `docs/agent_workflow.md`, `docs/untrusted_input.md`.
- Deleting or resetting `photo_screenings` rows, or any production data fix by hand.
- Installing ImageMagick in a CI workflow (see Notes: if it is needed, that is a separate `gate_integrity` card).
- DEFERRED: a contract card after `RESCREEN_ABANDONED_BEFORE` has passed, to remove the constant and the `rescreenable` scope.

## Notes for the developer
- Files: `app/services/content_moderation_service.rb`, `app/jobs/moderate_photo_job.rb`, `app/services/photo_moderation_sweep.rb`, `docs/azure_cost_controls.md`; specs `spec/services/content_moderation_service_spec.rb`, `spec/jobs/moderate_photo_job_spec.rb`, `spec/jobs/photo_moderation_chain_spec.rb` (WebMock Content Safety stub already there), `spec/services/photo_moderation_sweep_spec.rb`, `spec/requests/azure_storage_flow_spec.rb`, and `spec/jobs/moderate_photo_job_edges_spec.rb` if its fixtures need real images. All already belong to the `moderation` feature in `docs/app_map.yml`. Add any new spec file there and update the feature `notes` line about moderation retries.
- ImageMagick in CI: the main RSpec legs (`.github/workflows/ci.yml`) do not install ImageMagick; they rely on the runner image. Check on the first CI run that `convert` exists there (JPEG/PNG only; HEIC is proved in storage-azurite). If it does not, do NOT skip the downscale specs: stop and mark the card `needs_scott`, because adding an install step is a `gate_integrity` change for its own card. Production (Heroku) already has ImageMagick with HEIC for display variants.
- Jobs run inside Puma (Solid Queue supervisor). ImageMagick runs as a subprocess, so a 25 MB HEIC costs a short burst of memory and CPU there, the same as a display variant today. Do not hold both the original bytes and the base64 string longer than needed.
- `PhotoScreening.record_failure` never overwrites a verdict and is safe to call twice. Use it as it is. Do not change `record_verdict`.
- Invariants: UGC moderation must not fail open (no `safe`/`flagged` row without an Azure verdict). Azure spend: the number of calls per photo goes down, the daily sweep cap is unchanged, and the only extra calls are one job per pre-cutoff abandoned photo, inside the daily cap. Privacy: strip metadata before sending. Logs and Sentry carry status/code/message/counts only (`docs/operations.md` "Signals" rule, `lib/structured_log.rb`). Spot privacy, feed seed/anchor, Skipper prompt caps: not touched. N+1: the sweep's queries are batch scopes. Keep `rescreenable` a single query with `.limit`. `ensure_eula!`: no controllers touched.
- Untrusted input: do not copy text, URLs or snippets from the Sentry events into code, specs or the PR. The Azure error body in the specs is a made-up example of the documented shape.

## Log
- 2026-12-13 refiner: created from I-006 (orchestrator scope: downscale, permanent 4xx, diagnosable logging, one-time re-screen of pre-fix abandoned photos; OperationsCheck semantics left to Scott)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
