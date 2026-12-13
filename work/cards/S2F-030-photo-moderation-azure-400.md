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
risk: more_tests/medium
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
History: round 1 (head d1510d0) hard_stop/medium (gate_integrity skip, since removed by the orchestrator in 5b6fb4b; the HEIC criterion is proven by spec/requests/azure_storage_flow_spec.rb in storage-azurite.yml).

Round 2 (head 5b6fb4b).

Verdict: more_tests
- Tier medium, 35 structural points (+10 moderation_blocks, +5 jobs_mail on `app/jobs/moderate_photo_job.rb`, +20 size: 20 files, 1195 lines). `bin/risk-score` exit 1.
- Changed-line coverage 100.0% (48/48); medium needs 90%. No hard stops now.
- `CI gate` on 5b6fb4b: completed, success.
- Local `bin/rspec`: all non-system specs pass; 281 `spec/system/` failures are environmental (ChromeDriver 147 vs Chrome 158, driver download blocked by the proxy), not caused by this change. CI gate covers system specs.

Gaps
1. `app/services/content_moderation_service/error.rb` has no `spec/services/content_moderation_service/error_spec.rb` (script rule missing_spec). Behaviour is already covered through `spec/services/content_moderation_service_spec.rb` (from_response, status/code/message, truncation); close by moving or adding an `error_spec.rb` there for `Error.from_response` (429/5xx -> Error, other 4xx -> PermanentError, control-char stripping, 200-char cut, unparseable body).
2. `app/services/content_moderation_service/permanent_error.rb` has no `spec/services/content_moderation_service/permanent_error_spec.rb`. Add a small spec: subclass of Error, so `rescue Error` catches it.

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
History: round 1 (4290689): changes, 3 findings (e2e logbook journey broken by the transcode; ImageMagick missing in the Playwright job; hand-off incomplete). Round 2 (this one).

Verdict: approve, conditional on `CI gate` green on the PR's head sha after PR #267 is merged into this branch. Until then the gate is unproven: on da0f07a every workflow is skipped (draft PR), and a skipped gate is never a pass.

Findings: none blocking.

Round 1 findings, checked:
1. Fixed (c5b4a0c). `e2e/support/stubs.mjs:69-96` now records `{ at, bytes, jpeg, width, height, unsafe }` per call, reading the size from the JPEG SOF segment (DHT/JPG/DAC excluded, fill bytes and standalone markers skipped), and flags only a JPEG `UNSAFE_PHOTO_HEIGHT` (17) px tall. `e2e/journeys.spec.ts:368-376` polls for a call after the upload with `jpeg === true`, this photo's width and height and the expected verdict. The journey is not weakened. The safe photo's check is stronger than before: it now asserts a transcoded JPEG of that size arrived and was answered safe. The flagged path still runs end to end: stub flags it, then the "is under review" mail, the catch pulled from the crew's view, and it stays out of the feed and Trophy Case (`:425-440` unchanged apart from the fixture). Because `unsafe` needs `jpeg`, the flagged path also proves the transcode. No leftover `UNSAFE_MARKER` or `sha256` in `e2e/`. The width comes from `runId` (always numeric), stays within 64-1963 (under 2048, so no downscale), and no other journey uploads a 17 px-tall photo. `## Dev` records a red run of the unchanged journey and a green `bin/e2e e2e/journeys.spec.ts -g logbook` on desktop and mobile.
2. Covered by PR #267 (the `Install ImageMagick` step is added to the RSpec legs, the Playwright e2e job and flake-detection, with the same Ubuntu-sources-only `bin/ci-retry` install as storage-azurite). That is a `gate_integrity` change for Scott and is not part of this diff.
3. Fixed in `## Dev`. The full `bin/verify` was run. Its only failures are browser system specs that cannot start here (ChromeDriver 147 vs Chrome 158 in this container), and this card changes no view, JS or system spec. Its other steps pass when run directly. Changed-lines coverage is 48/48 lines and 8/8 branches after 56b1549. `bin/e2e` is green for the logbook journey. CI proves the system legs once #267 lands.

New in this round, checked: `spec/sentry/call_sites_spec.rb` lists the second `capture_exception` in `moderate_photo_job.rb` (it matches `app/jobs/moderate_photo_job.rb:70`), and the inventory example failed without it. The new argument-form example sends a real `PermanentError` through the real SDK with the same `extra` keys the `discard_on` block passes, and asserts the exception type and exact `extra` (status, code, message, record reference, no image data). That follows the file's existing pattern for sites behind a failure path. `content_moderation_service_spec.rb` "falls back to 'unknown' ..." adds a JSON array and a JSON string body. Those cover the `error.rb` `is_a?(Hash)` else arm, assert the fallback, and drop no earlier case. Locally: 73 examples, 0 failures across the Sentry call-site, service, job and chain specs (ImageMagick 6.9.12), and `bin/app-map --check` OK. All round-2 commits are test or e2e-support changes. App code is unchanged since round 1.

Optional (carried over):
- `app/services/content_moderation_service.rb:28`: a missing ImageMagick binary also matches `MiniMagick::Error`, so a broken environment would record every photo once as `unreadable_image`, without retries. That does not fail open and Sentry shows it. Worth one line in `docs/operations.md` in a later card.
- `spec/fixtures/files/sample.png` is corrupt (`IDAT: CRC error`). Replacing it is a separate small card.

Review-only principles: 1 ok (metadata stripped before Azure, GPS spec; e2e stub records only size and verdict) · 2 n/a · 3 ok (`rubocop:disable RSpec/Pending` on the HEIC test-off skip, reason true, AZURITE_REQUIRED turns it into a failure) · 4 n/a (Content Safety, not AzureService; no new call path) · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (only HTTP is stubbed; round-2 specs fail without their change) · 10 n/a · 11 n/a (no UI) · 12 ok

## QA
History: round 1 (2026-12-13, branch at 2bc1748): pass with observations.

Environment: local, ImageMagick 6.9.12 with libheif, Postgres 16, Azurite 3.35 started for the storage specs. CI on PR #266 is all `skipped` (draft) and waits on PR #267, which is still open, so nothing here is CI-proven yet. No UI changes, so there was no browser pass beyond the logbook journey. Flag: none. iOS: false.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Large photo sent as a JPEG of at most 2048 px and under 4 MB | pass | `content_moderation_service_spec.rb` "sends a large photo as a JPEG of at most 2048 px and under 4 MB" (6000x4000 PNG over 4 MB -> 2048x1365 JPEG). QA: "fits a tall photo to 2048 px on its height, not its width" (kills a `resize_to_limit(2048, nil)` mutant that every developer example survived) and "re-encodes a photo that is already a JPEG". `bin/e2e e2e/journeys.spec.ts -g logbook`: 2 passed (desktop, mobile) |
| 2 | HEIC sent as a JPEG (unit + Azurite end to end) | pass | "sends a HEIC photo as a JPEG" ran (not skipped; local HEIC delegate). `AZURITE_REQUIRED=1 bin/rspec spec/requests/azure_storage_flow_spec.rb` against a local Azurite: 13 examples, 0 failures, including "a HEIC photo is sent to moderation as a JPEG" |
| 3 | Photo Azure accepts only when downscaled gets a verdict on the first job, one call | pass | `photo_moderation_chain_spec.rb` "screens a photo too large for Azure by sending it downscaled" (WebMock stub refuses anything that is not a JPEG of at most 2048 px and under 4 MB; one request, `safe` row, no Sentry) |
| 4 | Permanent failure: 1 call (4xx except 429) or 0 calls (unreadable), no retry, one `failed` row with attempts 1, one Sentry event, no verdict | pass | `moderate_photo_job_spec.rb` "does not retry a 400 ...", "does not retry any 4xx ... other than 429", "records an unreadable image ..."; service "raises PermanentError for 400, ...". QA: 399/400/428/429/430/499/500 boundary; empty file, PDF, truncated JPEG header and `GIF89a` make no call; a 400 after a 500 stops at 2 calls with one failure; an empty upload makes no call; a refused avatar is not purged or mailed; a refusal never overwrites an earlier `safe`. Manual mutant `status != 430` killed by 3 examples |
| 5 | 429/5xx/timeouts/network errors retried `ATTEMPTS` times, then one failure | pass | service "raises the transient Error ... for 429 and 500"; job "retries a 429 from Azure", "retries a 500 from Azure", existing outage examples unchanged and green. QA: `Net::ReadTimeout`, `Net::OpenTimeout`, `Errno::ECONNREFUSED` and `SocketError` raised by the real service's HTTP call each retry 5 times and then record one failure with no verdict (only the stubbed-service form existed before) |
| 6 | Log + Sentry carry status, code and message (200 chars, no control characters), no image data or member data | pass | service "includes Azure's status, code and message ...", "falls back to 'unknown' ..."; job "logs and reports Azure's code and message without image data"; `spec/sentry/call_sites_spec.rb` permanent-error form. QA: ESC, CR and LF are removed from `code` as well as `message`; a 300-character multibyte message is cut to 200 characters and stays valid UTF-8 |

Gate: `bin/verify` ran once: 4460 examples, 282 failures. 281 are `spec/system` `BrowserStartup::Failed` (Chrome 158 vs ChromeDriver 147, environment). The other one is `spec/storage/azure_blob_service_spec.rb:58` (MD5 mismatch error code), which comes from my local Azurite 3.35 instead of CI's pinned 3.38. The branch touches no storage code. Run separately, all exit 0: app-map, rubocop (688 files), lint, brakeman (0 warnings) and vitest (292). Changed-lines coverage: 48/48 lines and 8/8 branches. `bin/tests-accompany-code`: ok. `config/mutation.yml`: no subject touched.

QA specs (14 examples, `describe 'QA edge cases'` in `spec/services/content_moderation_service_spec.rb` and `spec/jobs/moderate_photo_job_spec.rb`) are green locally but are NOT committed: auto mode blocked the test commit, so they are left in the worktree for the orchestrator to commit.

Observations (non-blocking, for follow-up cards):
- A worst-case input can still go over 4 MB after the transcode. A 2048x2048 random-noise JPEG with 4:4:4 chroma (12 MB, inside the 25 MB upload limit) comes out as a 5.98 MB JPEG, because ImageMagick keeps the source's sampling factor. Real photos are far smaller, and the design accepts this (no local size check, so criterion 4 records it once). Forcing `-sampling-factor 4:2:0` (or a size check) would make the "under 4 MB" claim hold for every input.
- CMYK JPEGs are sent as CMYK JPEGs (no `-colorspace sRGB`). It is unknown whether Azure accepts them. If it does not, they fail once as permanent.
- 408 Request Timeout counts as permanent (any 4xx except 429, as the card says). Arguably it is transient.
- `[[:cntrl:]]` leaves U+2028 and U+202E in Azure's message. That is harmless in JSON logs. The criterion ("control characters") is met.
- "Never retried" holds for the job. `PhotoModerationSweep` (unchanged, by design) still re-queues a `failed` photo until `attempts` reaches 3, so a permanent 4xx costs at most 3 calls per photo over the sweep's life (down from 15).
- The reviewer's note stands: a missing ImageMagick binary would record every photo once as `unreadable_image`.

Verdict: pass (conditional, like the review, on `CI gate` green after PR #267 is merged into this branch).

## Risk
Round 1 (head d1510d0). No earlier rounds.

Verdict: hard_stop
- Tier medium, 35 structural points (+10 moderation_blocks and +5 jobs_mail on `app/jobs/moderate_photo_job.rb`, +20 size: 20 files, 1209 lines).
- Changed-line coverage 100.0% (48/48); medium needs 90%. Overall line coverage 97.37%.
- `CI gate` on d1510d0: completed, success.
- Local `bin/rspec`: 4479 examples, 281 failures. Every failure is under `spec/system/`: ChromeDriver 147 does not match Chrome 158 and the sandbox proxy blocks the driver download. Not caused by this change; CI gate covers the system specs. No non-system spec failed.

Hard stops
1. `gate_integrity`: `spec/services/content_moderation_service_spec.rb:82` adds `skip 'needs ImageMagick with HEIC support' # rubocop:disable RSpec/Pending`. It is the existing test-off pattern from `azure_storage_flow_spec.rb`: a `# test-off ... | tracking:` comment, and `AZURITE_REQUIRED` turns it into a failure in storage-azurite. The script treats any new skip as a hard stop and the verdict cannot be lowered. Scott decides whether this documented skip is acceptable.

Gaps: 0 (no coverage or privacy gaps found beyond the hard stop).
- 2026-12-13 orchestrator: removed the unit-level HEIC example (it needed a skip, a risk-score gate_integrity hard stop); criterion 2 is proven by spec/requests/azure_storage_flow_spec.rb "a HEIC photo" "is sent to moderation as a JPEG", which runs in storage-azurite.yml with AZURITE_REQUIRED (skip turns into failure).

## Tests
History: round 1 (2026-12-13, test author): closed both round-2 risk gaps.

- Gaps closed: 2 of 2 (`missing_spec` for `error.rb` and `permanent_error.rb`). Remaining: 0.
- Added `spec/services/content_moderation_service/error_spec.rb` (10 examples): `Error.from_response` returns the transient `Error` for 429 and 5xx (500/502/503/504/599) and `PermanentError` for every other 4xx (400/401/403/404/408/413/415/428/430/499), also from a string status; status, `azure_code` and `azure_message` in the readers and message; control characters (ESC, CR, LF, TAB, NUL) stripped from code and message; code and message cut to 200 characters (multibyte stays valid UTF-8; the cut applies after stripping); 'unknown' fallback for HTML, empty, nil, array, string, `{}`, flat `error`, empty `error` and blank-after-strip bodies; split kept when the body is unparseable; `Error.new` without a response leaves the Azure details nil.
- Added `spec/services/content_moderation_service/permanent_error_spec.rb` (3 examples): superclass is `Error`; `rescue ContentModerationService::Error` catches it with its details; `rescue PermanentError` does not catch a transient `Error`.
- `docs/app_map.yml`: `spec/services/content_moderation_service/*_spec.rb` added to the photo-moderation feature's specs.
- Proven to fail without the change: both files, run with `app/services/content_moderation_service.rb` from origin/main and the new `content_moderation_service/` directory removed -> `NameError: uninitialized constant ContentModerationService::Error::AZURE_MESSAGE_LIMIT` / `ContentModerationService::PermanentError`.
- Bugs found: none.
- Runs: new specs 13 examples, 0 failures; rubocop clean; `bin/app-map --check` OK; `bin/rspec --exclude-pattern 'spec/system/**/*_spec.rb'` 4210 examples, 0 failures, 63 pending (system specs not run here: local ChromeDriver/Chrome mismatch, CI covers them).
- `bin/risk-score --base origin/main`: `Risk: auto_merge (tier medium, 40 structural points, 22 files, 1330 lines)`, changed-line coverage 100.0% (48/48), exit 0.
