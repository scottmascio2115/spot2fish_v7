---
id: S2F-145
title: A photo whose GPS scrub fails at upload is re-scrubbed in the background until its location is gone
status: ready_to_release
idea: I-130             # the work/ideas.md entry this came from
branch: card/S2F-145-retry-failed-photo-gps-scrub
depends_on: [S2F-127]          # floor.rb order (judge 2026-12-22); independent of S2F-144 code
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # true if it touches ios/ (needs a supervised bin/ios-test pass: always a hard stop)
flag: none              # restores the stated privacy behaviour; nothing an angler sees changes (judge 2026-12-22)
hard_stop: []           # no deletion, no Procfile/recurring change, no new host, env var or route
overlaps: [S2F-144, S2F-127, S2F-142]  # spec/coverage/floor.rb (all three); docs/app_map.yml moderation feature (S2F-127, and S2F-144 if it adds a spec file)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [spot-privacy, test, admin]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium              # last bin/risk-score verdict/tier, set by the risk scorer
pr: 400
---

## Why
`UploadedImage.scrub_location` (`app/models/concerns/uploaded_image.rb:45-51` on main) runs
`PhotoLocationScrubber.scrub_file!` on each post photo, catch photo and avatar before Active Storage
reads it. It rescues `StandardError`, logs the class, reports to Sentry and lets the upload continue.
That fail-open is deliberate: losing the angler's photo is worse. But nothing follows up. The only
thing that removes the GPS afterwards is `StoredPhotoLocationScrub`, run by hand through
`rake photos:scrub_locations`, and `config/recurring.yml` has no scrub task. So a public catch or
post photo whose scrub raised is stored and served with its exact coordinates until someone reads
the Sentry event and runs the rake task. That is the honey-hole leak spot privacy exists to prevent
(spot-privacy skill, rule 5).

Evidence: work/ideas.md I-130; work/decisions.md 2026-12-22 judge I-130 pick (keep fail-open, a
one-attachment re-scrub with retries reusing StoredPhotoLocationScrub, a spec that forces the scrub
to raise, flag none, no migration, no deletion, privacy-auditor on the diff);
spec/requests/photo_uploads_spec.rb "still stores the photo if scrubbing fails, and reports it"
(pins only the fail-open).

## Acceptance criteria
1. When the upload-time scrub raises for a post photo, a catch photo or an avatar, the upload is
   still accepted exactly as today: the record is saved, the photo is attached and the existing
   Sentry report is sent. After commit, exactly one `ScrubPhotoLocationJob` is enqueued with that
   photo's blob id. An upload whose scrub succeeds enqueues none.
   Verify: integration: spec/requests/photo_uploads_spec.rb "queues a re-scrub of the stored photo when the upload-time scrub fails" (post, catch, avatar) and "queues no re-scrub when the scrub succeeds"
2. Reproduces the bug (fails on main, passes after the fix): with `PhotoLocationScrubber.scrub_file!`
   forced to raise, upload `gps.jpg` as a post photo and `gps.heic` as a catch photo, then run the
   enqueued jobs. Each stored file then has no GPS entries and keeps orientation 6, its blob checksum
   matches its bytes, and its key, filename and content type are unchanged.
   Verify: integration: spec/requests/photo_uploads_spec.rb "removes the location in the background when the upload-time scrub fails" · unit: spec/jobs/scrub_photo_location_job_spec.rb "removes the GPS from the stored file and keeps its key"
3. A job run that raises is retried with a growing wait, 5 attempts in all, and is put back on the
   queue if its worker process dies. When the attempts are used up, exactly one Sentry event is
   sent. It carries the error and `extra: { unscrubbed_photo_blob_id: <id> }`, and never the
   filename, the bytes or any coordinate. The photo and its record are left in place.
   Verify: unit: spec/jobs/scrub_photo_location_job_spec.rb "retries, then reports the blob id once and leaves the photo" · spec/jobs/retry_policy_spec.rb (ScrubPhotoLocationJob in idempotent_jobs) · spec/sentry/call_sites_spec.rb (inventory gains the job's capture_exception, with an example that the event holds no filename)
4. The job is safe to run again and when the photo has gone:
   - a blob that is already clean is not re-uploaded;
   - a blob that no longer exists (the photo was replaced or its record deleted before the job
     ran) makes the job finish with nothing done and nothing sent to Sentry;
   - variant records made from the unscrubbed bytes are destroyed.
   Verify: unit: spec/jobs/scrub_photo_location_job_spec.rb "does not rewrite a clean photo", "does nothing for a blob that is gone", "discards variants made before the scrub"
5. Nothing else changes:
   - a refused file (wrong type or too large) or a save that fails validation enqueues no re-scrub;
   - `ModeratePhotoJob` is still enqueued exactly once per new photo;
   - `rake photos:scrub_locations` gives the same results as before.
   Verify: integration: spec/requests/photo_uploads_spec.rb "queues no re-scrub for a refused file" · unit: spec/models/concerns/photo_moderatable_spec.rb (existing examples unchanged) · spec/services/stored_photo_location_scrub_spec.rb (existing examples unchanged, plus "scrub_blob rewrites one blob")

## Design decisions
- **Keep fail-open.** `UploadedImage.scrub_location` keeps its rescue, its log line and its
  `Sentry.capture_exception(e)` call exactly as they are. It now returns `:failed` from the rescue,
  and whatever it returns today otherwise.
- **How the failure reaches commit.** The setter defined by `accepts_image` records the attachment
  name on the record when `scrub_location` returns `:failed`, and clears it when a later assignment
  to the same attachment succeeds. `accepts_image` registers an `after_save` that does what
  `PhotoModeratable#schedule_photo_moderation` does: when that name is still in
  `attachment_changes` (so a refused file, which `validate_uploaded_image` drops, does not count),
  it registers `self.class.current_transaction.after_commit { ... }`. That callback enqueues
  `ScrubPhotoLocationJob.perform_later(public_send(name).blob.id)`. It must be a transaction-level
  callback, not a record `after_commit`, so it runs after Active Storage has uploaded the file (see
  the comment in `photo_moderatable.rb`). Enqueue once per failed attachment per save.
- **The job:** `app/jobs/scrub_photo_location_job.rb`, `ScrubPhotoLocationJob < ApplicationJob`,
  `queue_as :default`, `self.recover_after_process_death = true`, and `perform(blob_id)` with a
  plain id (house rule).
  - Load the blob with `ActiveStorage::Blob.find_by(id: blob_id)`; nil means return.
  - Then call `StoredPhotoLocationScrub.scrub_blob(blob)`.
  - `retry_on StandardError, wait: :polynomially_longer, attempts: 5`, with a block that sends the
    one Sentry event in criterion 3 and logs
    `[uploads] Location re-scrub gave up: blob=<id> <ErrorClass>` (class name only, never the
    message). This mirrors ModeratePhotoJob.
  - `discard_on ActiveStorage::FileNotFoundError`, since the file is gone. Declare it after
    `retry_on` so it is tried first.
  - Retrying every error is safe because the job only writes when the scrubbed bytes differ.
- **Reuse, do not copy.** Make `StoredPhotoLocationScrub#scrub` callable for one blob as the public
  class method `StoredPhotoLocationScrub.scrub_blob(blob)`. It returns `:scrubbed`/`:unchanged` and
  raises on error. The rake path calls the same method, so its behaviour is unchanged. The same key,
  new checksum and variant discard apply as in the rake task today.
- **Hiding the photo while the retry is pending: not in this card.** It cannot be done with the
  existing states:
  - `PhotoScreening` (`safe`/`flagged`/`failed`/no row) does not decide whether a photo is shown.
    Unscreened photos are shown on purpose (ModeratePhotoJob's header).
  - The only hide mechanisms are a system Report, which makes Post/Catch `under_review`, and a
    purge, which is what happens to avatars. A Report puts a privacy retry into the admin abuse
    queue and sends the author a "your post was reported" notice. A purge deletes user data.
  - A new "pending" marker checked by every photo render (feed cards, permalinks, lightbox, avatar,
    OG tags) is a user-visible product change that needs a flag.

  So this card shrinks the window instead. The job is enqueued right after commit and its first
  attempt has no wait, so on Solid Queue in Puma that is seconds. See the open question.
- No migration, no new column or blob-metadata key, no change to `config/recurring.yml` or the
  Procfile, and no new route, env var or outbound host.
- Raise-only floor entries in `spec/coverage/floor.rb` "Spot location privacy" for
  `app/models/concerns/uploaded_image.rb` and `app/jobs/scrub_photo_location_job.rb`, at their merged
  CI result rounded down. No other number changes.
- docs/app_map.yml `moderation` feature: add the job to `code:` and its spec to `specs:`, and add
  "a failed upload scrub is retried by ScrubPhotoLocationJob" to `summary`/`notes`.
- docs/operations.md: add one row for the new Sentry event (`unscrubbed_photo_blob_id`): what it
  means (a stored photo may still carry its GPS), the first step (`rake photos:scrub_locations`,
  then investigate the error class), threshold: any.

## Open question (for gate 1)
- Should a photo with a pending or abandoned re-scrub be hidden from other anglers? It cannot be
  done in the existing moderation/screening states without misusing the report queue or deleting
  data (see Design decisions). A dedicated "location scrub pending" state would be its own card with
  `hard_stop: [product]` and a flag. The refiner's recommendation: not now. The retry closes the
  realistic case (an I/O or tempfile failure at upload) within seconds. A deterministic scrubber
  failure would also fail the retries and would show up as the new Sentry event. That event points
  at a scrubber fix card, not at hiding. This card does not depend on the answer.

- Judge: merge order for the spec/coverage/floor.rb editors (S2F-127, S2F-142, S2F-144, S2F-145): S2F-127 (PR 377) merges first; each of the others depends_on [S2F-127] and then merges one at a time in the order it reaches ready_to_release, catching up floor.rb on main before its merge (releaser, bin/catch-up-check). Entries are added lines only; a catch-up that changes any other floor number, or OVERALL, is a stop.
- Judge: open question answered: no, do not hide a photo whose re-scrub is pending or abandoned in this card. Every route to hiding misuses the abuse queue (a system Report notifies the author), deletes user data (purge) or adds a user-visible state across every photo render, which is a product change needing a flag; the retry closes the realistic failure within seconds and an abandoned scrub surfaces as the new Sentry event (docs/operations.md, threshold any), whose answer is a scrubber fix. If a hiding state is wanted later, it is its own card with hard_stop [product] and a flag.
- Judge: destroying variant records made from the unscrubbed bytes is derived data the rake task already discards, not user_data_deletion; the original blob, record and key are never deleted. Any purge of a blob or record makes this card hard_stop [user_data_deletion].

## Out of scope
- Hiding or blurring a photo while its scrub is pending (open question above; would be a separate
  hard_stop [product] card).
- A recurring scrub sweep in `config/recurring.yml` (the idea's alternative; the judge chose the
  per-photo job).
- Purging or deleting any photo, record or blob (user_data_deletion).
- Photos attached without the setter (`record.photo.attach(...)`, seeds, house assets). That is
  today's behaviour, unchanged.
- Specs that kill the scrubber's surviving mutants: S2F-144. `config/mutation.yml`: Scott's card.
- Changing the spot-privacy skill text (`.claude/` is gate_integrity). If rule 5 should mention the
  retry, note it in `## Dev` for the orchestrator.

## Notes for the developer
- Files: app/models/concerns/uploaded_image.rb, app/services/stored_photo_location_scrub.rb,
  app/jobs/scrub_photo_location_job.rb (new), spec/jobs/scrub_photo_location_job_spec.rb (new),
  spec/requests/photo_uploads_spec.rb, spec/services/stored_photo_location_scrub_spec.rb,
  spec/jobs/retry_policy_spec.rb (add to `idempotent_jobs`, or "covers every job class in app/jobs"
  fails), spec/sentry/call_sites_spec.rb (inventory list near line 35), spec/coverage/floor.rb,
  docs/app_map.yml, docs/operations.md.
- `UploadedImage` is included in `ApplicationRecord`, so every model has the concern. Register the
  `after_save` only from inside `accepts_image` (Post, Catch, User), and only once per class even if
  a class ever accepts two images.
- Specs use the `:test` adapter. Use `have_enqueued_job(ScrubPhotoLocationJob).with(blob.id)` for
  criterion 1, and `perform_enqueued_jobs` for criterion 2. Stub only `scrub_file!` (the upload
  path). The job uses `PhotoLocationScrubber.scrub` on downloaded bytes, so it runs for real.
  `PhotoMetadata.exif` reads the result independently.
- Invariants:
  - spot privacy (rule 5: a stored photo must not carry its location);
  - signals carry counts, ids and class names only, never coordinates, filenames or bytes (CLAUDE.md
    Production health);
  - N+1: no change to read paths;
  - ensure_eula!: no controller change.
- privacy-auditor runs on this diff (judge condition).
- To check and record in `## Dev`: does an Active Storage `resize_to_limit` variant (HEIC shown as
  JPEG through `web_image`, and avatars) keep the original's EXIF? If it does, this card's variant
  discard already covers re-scrubbed photos. Write down what you found either way. Any wider fix
  (stripping metadata from every variant) is a new idea, not part of this card.
- Ordering with ModeratePhotoJob: both are enqueued after the same commit. The re-scrub rewrites
  the file under the same key and blob id, so a PhotoScreening row (keyed by blob_id) stays valid
  whichever runs first.

## Log
- 2026-12-22 refiner: created from I-130 (judge pick 2026-12-22); ids S2F-144/145 checked free in work/cards, origin/main and all branches; one open question (hiding while pending), not blocking
- 2026-12-22 judge: approve (gate 1): 5 observable criteria, Verify in photo_uploads_spec.rb, scrub_photo_location_job_spec.rb, retry_policy_spec.rb, call_sites_spec.rb, stored_photo_location_scrub_spec.rb; open question answered (no hiding now), fail-open kept, no migration or deletion, privacy-auditor on the diff, depends_on [S2F-127]

## Dev
Round 2 (2026-12-22): privacy-audit fixes. Head 74c8fcc9 (failing specs 476602b2, then fix 74c8fcc9; normal pushes, no force). PR https://github.com/scottmascio2115/spot2fish_v7/pull/400 body updated with a "Privacy-audit fixes" section.

Privacy audit findings:
1. MED 1 (clean-up ran only in the run that rewrote the file): fixed. `StoredPhotoLocationScrub.scrub_blob(blob, repair: false)`. The job calls it with `repair: true`. On that path every run sets `blob.checksum` to the MD5 of the stored bytes when they differ (`update_columns` only then), and always discards the blob's variant records, even when this run found the file already clean. The rake path calls `scrub_blob(blob)` and keeps its old behaviour: clean-up only after a rewrite. Variant discard is now `StoredPhotoLocationScrub.discard_variants(blob_id)`, a fresh `VariantRecord.where(blob_id:).find_each(&:destroy)`, so a retry never sees a cached association.
2. MED 2 (a variant recorded concurrently survives): fixed with a second, delayed discard. After a successful `scrub_blob`, `ScrubPhotoLocationJob` queues `DiscardPhotoVariantsJob.set(wait: 1.minute).perform_later(blob.id)` (`VARIANT_RECHECK_WAIT`). The new job (`app/jobs/discard_photo_variants_job.rb`) only calls `discard_variants(blob_id)`. It never downloads or rewrites the file and never touches the blob or its record. A gone blob has no variant rows, so it does nothing. It is idempotent with `recover_after_process_death = true`. It retries 3 times with `retry_on StandardError, wait: :polynomially_longer`, then logs `[uploads] Variant re-discard gave up: blob=<id> job=<job_id> <ErrorClass>`, and `ApplicationJob#report_dropped` reports and drops it, so there is no new Sentry call site. Added to `spec/jobs/retry_policy_spec.rb` (`idempotent_jobs`) and `spec/queue/solid_queue_end_to_end_spec.rb` (inventory, plus a stored/claimed/executed example; the ScrubPhotoLocationJob example now also asserts the follow-up is stored, scheduled in the future, with the blob id). web_image metadata stripping was not touched (separate idea).
3. LOW 3 (job spec only covered the clean path): fixed. The new specs were committed red first (476602b2):
   - `spec/jobs/scrub_photo_location_job_spec.rb` "repairs the checksum and discards the variants on the retry when the checksum write raised": `ActiveStorage::Blob#update_columns` raises once and `perform_enqueued_jobs(only: ScrubPhotoLocationJob)` runs the retry, so the delayed discard cannot mask the result. It asserts GPS 0, orientation 6, a checksum equal to the MD5 of the stored bytes, no variant rows and no Sentry.
   - "... when the variant discard raised": `VariantRecord#destroy` raises once, with the same assertions.
   - "the delayed variant discard": queued a minute out with the blob id; "removes a variant recorded after the first discard, without rewriting the file"; not queued for a gone blob.
   - Added green after the fix, pinning behaviour: "leaves a clean photo whose checksum already matches as it is" (no `update_columns`); `spec/services/stored_photo_location_scrub_spec.rb` "with repair: true, fixes a stale checksum ..." (red first) and "without repair (the rake path), leaves a clean photo and its variants alone" (pins the rake path, green before and after); `spec/jobs/discard_photo_variants_job_spec.rb` "retries a failure, then reports it once and drops the job".

Red first (round 2, commit 476602b2, before the fix):
- `bin/rspec spec/jobs/scrub_photo_location_job_spec.rb:147` (checksum write raised once) -> `expected: "9BrSAgPf+a3xnJQKLTuQ7g==" got: "PGDzpzcaS9RV8WUy1ignZw=="`: the retry returned :unchanged and left the original file's checksum on the scrubbed bytes.
- `bin/rspec spec/jobs/scrub_photo_location_job_spec.rb:157` (variant destroy raised once) -> `expected #<ActiveRecord::Relation [#<ActiveStorage::VariantRecord ... variation_digest: "made-before-the-scrub">]>.empty? to be truthy, got false`.
- `bin/rspec spec/jobs/scrub_photo_location_job_spec.rb:193` (queued a minute later) -> `expected nil to include {args: [3]}`; `:200` (late variant removed) -> `expected: not nil got: nil` (no follow-up queued).
- `bin/rspec spec/services/stored_photo_location_scrub_spec.rb:109` -> `ArgumentError: wrong number of arguments (given 2, expected 1)` (`repair:` did not exist).
- `bin/rspec spec/jobs/discard_photo_variants_job_spec.rb`, `spec/jobs/retry_policy_spec.rb`, and the two new examples in `spec/queue/solid_queue_end_to_end_spec.rb` -> `NameError: uninitialized constant DiscardPhotoVariantsJob`.

Quick checks (2026-12-22, head 74c8fcc9): `bin/verify --fast` green (2500 examples, 0 failures, 63 pending; vitest 9/9); `bin/lint` clean; `bin/tests-accompany-code --base origin/main` ok; `bin/changed-lines-coverage --only ruby --base origin/main` ok (60/60 lines, 18/18 arms); `bin/app-map --check` ok; rubocop clean. The 8 card spec files: 206 examples, 0 failures. SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: the five changed job/service/queue spec files pass (127 examples each).
CI gate on 74c8fcc9: **green** (completed success, 2026-12-22); no failed check run.

Files changed in round 2: app/services/stored_photo_location_scrub.rb (`repair:`, `discard_variants`, private `clean_up`), app/jobs/scrub_photo_location_job.rb (`repair: true`, queues the delayed discard), app/jobs/discard_photo_variants_job.rb (new), spec/jobs/discard_photo_variants_job_spec.rb (new), spec/jobs/scrub_photo_location_job_spec.rb, spec/services/stored_photo_location_scrub_spec.rb, spec/jobs/retry_policy_spec.rb, spec/queue/solid_queue_end_to_end_spec.rb, docs/app_map.yml (moderation code/specs/notes), docs/operations.md (caught-error row for DiscardPhotoVariantsJob).

For the reviewer (round 2):
- Deletion: still only variant records (and, through VariantRecord's own attachment, their derived variant image blobs, as before). No photo, blob or record is deleted. `config/recurring.yml`, `Procfile` and `config/mutation.yml` are untouched.
- The rake path is unchanged by design (`repair:` defaults to false), so its MED 2 window is not closed. The audit asked only about the job path. A rake run could queue the same follow-up if the auditor wants it.
- I added no `spec/coverage/floor.rb` entry for the new job, so the round-1 entries are unchanged and the judge's floor merge order is not disturbed.
- Residual window: a variant whose processing takes longer than a minute after the rewrite could still be recorded after the second discard. One minute is far above the normal variant time (a single resize of a photo of at most `MAX_BYTES`).

Round 1 (kept for history):
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/400 (branch `card/S2F-145-retry-failed-photo-gps-scrub`, worktree /home/user/wt/S2F-145). Assigned to Scott, no review requested.
- Quick checks (2026-12-22): `bin/verify --fast` green apart from `spec/redis/rack_attack_spec.rb:35`, the known parallel flake, which is green run alone (7 examples, 0 failures); `bin/lint` clean; `bin/tests-accompany-code --base origin/main` ok; `bin/changed-lines-coverage --only ruby --base origin/main` ok (43/43 lines, 12/12 arms, every changed method called); `bin/app-map --check` ok; rubocop clean. No `app/javascript/` change, so no `yarn test`.
- SPEC_CLOCK: the 8 changed spec files (213 examples) pass under utc-midnight, month-end, year-end and leap-day. The job spec runs with the clock frozen.
- CI gate on head 01bde4b7: **green** (2026-12-22). Every check passed, including RSpec aggregate (floor + changed-lines gate), RSpec system/non-system, Playwright e2e, Tests accompany code and Redis integration.
- bin/e2e: not run, no e2e added. Nothing an angler sees changes (flag none), and a scrub failure cannot be forced from a browser.

Red first (commit 68609659, before any app code):
- `bin/rspec spec/jobs/scrub_photo_location_job_spec.rb` -> `NameError: uninitialized constant ScrubPhotoLocationJob` (load error: the job did not exist)
- `bin/rspec spec/jobs/retry_policy_spec.rb` -> `Failure/Error: ScrubPhotoLocationJob]` `NameError` (load error, same cause)
- `bin/rspec spec/requests/photo_uploads_spec.rb:121` "removes the location in the background when the upload-time scrub fails" -> `expected {gps_entries: 6, orientation: 6} to include {gps_entries: 0}` (the bug: after running every enqueued job, the stored photo still has its GPS)
- `bin/rspec spec/requests/photo_uploads_spec.rb` "queues a re-scrub ... (post photo / catch photo / avatar)", "queues no re-scrub when the scrub succeeds" (x3), "queues no re-scrub for a refused file", "... when the save fails validation" -> `NameError: uninitialized constant ScrubPhotoLocationJob`
- `bin/rspec spec/models/concerns/uploaded_image_spec.rb:22` -> `expected: :failed got: nil`
- `bin/rspec spec/models/concerns/uploaded_image_spec.rb:140` "registers it once even when a class accepts two images" -> `expected: 1 got: 0` (and the same for Post/Catch/User: `expected: [1, 1, 1]`)
- `bin/rspec spec/models/concerns/uploaded_image_spec.rb` re-scrub examples (queued after storage, avatar, two saves, rollback, later clean assignment, later save, attach without setter) -> `NameError: uninitialized constant ScrubPhotoLocationJob` from the `allow(ScrubPhotoLocationJob)` stub
- `bin/rspec spec/services/stored_photo_location_scrub_spec.rb:86` "scrub_blob rewrites one blob" and `:100` -> `NoMethodError: undefined method 'scrub_blob'`
- `bin/rspec spec/sentry/call_sites_spec.rb:12` -> the inventory `expected` diff, missing `app/jobs/scrub_photo_location_job.rb: Sentry.capture_exception`; `:176` -> `NameError: uninitialized constant ScrubPhotoLocationJob`
- Added after the first green commit: the Solid Queue end-to-end examples (commit 3, see below) and "does not register it again in a subclass that accepts the image again" (commit 4). They pin the same behaviour and were not red first.

Files changed:
- app/models/concerns/uploaded_image.rb: `scrub_location` returns `:failed` from its rescue (log line and `Sentry.capture_exception(e)` unchanged). The setter records or clears the attachment name. `register_location_rescrub` adds `after_save :schedule_location_rescrub` once per class (checks `_save_callbacks`). That callback registers `current_transaction.after_commit` only while the name is still in `attachment_changes`.
- app/jobs/scrub_photo_location_job.rb (new): `retry_on StandardError, wait: :polynomially_longer, attempts: 5` with the log line and the one Sentry event, then `discard_on ActiveStorage::FileNotFoundError`. `find_by` nil returns.
- app/services/stored_photo_location_scrub.rb: private `#scrub` becomes public `.scrub_blob(blob)` with the same body. `#tally` calls it, so the rake path is unchanged.
- spec/jobs/scrub_photo_location_job_spec.rb (new), spec/models/concerns/uploaded_image_spec.rb (new), spec/requests/photo_uploads_spec.rb, spec/services/stored_photo_location_scrub_spec.rb, spec/jobs/retry_policy_spec.rb, spec/sentry/call_sites_spec.rb, spec/queue/solid_queue_end_to_end_spec.rb
- spec/coverage/floor.rb: two added lines under "Spot location privacy": `uploaded_image.rb` line 100 / branch 95, `scrub_photo_location_job.rb` 100 / 100. These are the local result rounded down; the single uncovered arm in uploaded_image.rb is the existing `tempfile&.path` nil arm. Added before S2F-127 merged; the catch-up resolves the order (judge).
- docs/app_map.yml (moderation: job, new spec files, summary and notes), docs/operations.md (Sentry event row for `unscrubbed_photo_blob_id`, threshold any, plus two "caught on purpose" rows)

For the reviewer:
- **Second job inventory the card did not name.** `spec/queue/solid_queue_end_to_end_spec.rb` "covers every job class in app/jobs" failed in `bin/verify --fast`. I added the job to its list, with a stored-claimed-run example and a real-enqueue-path example (failed scrub -> the job is stored with the blob id after the file is in storage).
- **Fixed a spec that was not testing what it said.** The first draft of "does nothing for a blob that is gone (row gone)" used `blob.delete`. `ActiveStorage::Blob#delete` removes the stored file, not the row, so the example was really testing the missing-file path. Coverage showed the `return unless blob` arm unrun. It now deletes the rows with `delete_all` and asserts `find_by` was called.
- **Storage key in Sentry breadcrumbs (outside this card).** In the call-site example, the storage key of the photo uploaded during setup appears in the event's breadcrumbs (`service_upload.active_storage` data `key`). `config/initializers/sentry.rb` drops `:key` only from cache breadcrumbs. This is existing behaviour for every event raised after an upload in the same scope. It is not a filename, bytes or a coordinate, so criterion 3 holds, and I did not assert on it. But the key names a stored photo in the storage account. It could become a health idea for the orchestrator (drop `key` from Active Storage breadcrumbs too). I did not change it here.
- **Variant EXIF (asked in the card).** I ran the MiniMagick `image_processing` pipeline production uses for variants (`resize_to_limit` then convert to JPEG) on `gps.jpg`: the variant still had all 6 GPS entries (orientation was normalised to 1 by auto-orient). So a variant built from unscrubbed bytes carries the location, and the job's variant discard matters. I could not check HEIC to JPEG locally because this container's ImageMagick lacks the HEVC codec. Production variants only exist for HEIC/HEIF (`web_image`; JPEG/PNG/WebP photos and avatars are served as stored), and they go through the same transformer with no `-strip`, so they presumably keep EXIF too. Stripping metadata from every variant is a separate idea, not this card.
- **Ordering:** the job is enqueued from a transaction `after_commit`, like `PhotoModeratable`. `uploaded_image_spec.rb` "is queued after the file has been stored" pins that the file exists when `perform_later` is called. Two saves in one transaction enqueue once, and a rollback enqueues nothing (the name is kept, so the next committed save still enqueues).
- spot-privacy skill rule 5 could mention the retry ("a failed upload scrub is retried by ScrubPhotoLocationJob"). `.claude/` is gate_integrity, so that is for the orchestrator.
- No photo, blob or record is deleted anywhere. The only `destroy` is the variant records, which the judge ruled are derived data. `config/recurring.yml`, the Procfile and `config/mutation.yml` are untouched.

Privacy re-audit LOW (docs/operations.md:93), 2026-12-22: fixed in 4b19ef5f. The `unscrubbed_photo_blob_id` runbook step now repairs the named blob from a Rails console first (`StoredPhotoLocationScrub.scrub_blob(ActiveStorage::Blob.find(<blob id>), repair: true)`, with the reason the rake task cannot) and keeps `rake photos:scrub_locations` for the general case. Docs only; no spec pins that text. `bin/verify --fast` passed; `CI gate` green on 4b19ef5f.

## Review
History: round 1 (2026-12-22): approve, head 01bde4b7, no findings. Round 2 (2026-12-22): approve, privacy-audit fixes, head 74c8fcc9 (range c499456c..74c8fcc9), no blocking findings.

Round 3 (2026-12-22, code-reviewer): full re-review after the catch-up merge with main 7d1dca60. The catch-up was not clean because the card's `spec/coverage/floor.rb` hunk moved. Old range 5382eb65..4b19ef5f, new range 7d1dca60..83298090. The merge base of 83298090 with main is 7d1dca60, and PR 400's head is 83298090.

Verdict: changes

The card's own change is intact. I compared `git diff 5382eb65 4b19ef5f` with `git diff 7d1dca60 83298090`, ignoring `index` lines. They are the same 15 files, with the same added and removed lines. The only differences are hunk line numbers and the surrounding context in `docs/app_map.yml` (moderation specs list) and `spec/coverage/floor.rb`. floor.rb is still exactly two added lines under "Spot location privacy" (`uploaded_image.rb` 100/95, `scrub_photo_location_job.rb` 100/100). Nothing else in floor.rb changed, OVERALL included. Neither file had an entry on main before.

Findings:
1. CI: `CI gate` on the head 83298090 is red (check run in Actions run 51132428900, attempt 1, conclusion failure). The gate log says `FAIL | PR gates | MISSING: should have run for this change but no run exists after 600s`. The `PR gates` run (51132428892) did finish later with success, and every other workflow on the sha (CI, Lint, Heroku build, Runtime smoke, Queue in Puma, Storage, Secret scan) succeeded. So this looks like a gate timing failure, not a code failure. But a red `CI gate` on the head sha is never a pass (docs/ci.md), and the gate does not re-evaluate by itself. Done looks like: re-run the `CI gate` workflow for 83298090 (or push the next head) until `CI gate` is `completed success` on PR 400's head. No code change is needed, and once the gate is green nothing else in this review blocks.

Whole diff against main, re-read in full:
- Criteria 1-5: each is implemented, with its named example (photo_uploads_spec, scrub_photo_location_job_spec, discard_photo_variants_job_spec, uploaded_image_spec, stored_photo_location_scrub_spec, retry_policy_spec, call_sites_spec, solid_queue_end_to_end_spec). At 83298090 those eight spec files gave 208 examples, 0 failures. No spec was deleted, skipped or loosened. The fail-open pin "still stores the photo if scrubbing fails, and reports it" is unchanged.
- Main-side interaction: between the old base 5382eb65 and 7d1dca60, main changed `app/controllers/catches_controller.rb` (S2F-150/151/152 personal bests: a `before_action` and notice wrapping around `@catch.update`) and `app/models/user.rb` (`signup_source`). Neither adds a transaction or another way to attach a photo. The re-scrub still hangs off the `accepts_image` setter (Post, Catch, User) and `current_transaction.after_commit`. The image-attach paths on the head are the three `accepts_image` models plus `DefaultAvatars.attach` (house asset, out of scope as before). No other photo, variant or scrubber file changed on main.
- Privacy (photo GPS), re-checked against the merged code:
  - The upload stays fail-open, and the stored file is re-scrubbed after commit under the same key. The checksum is repaired, and variants built from the unscrubbed bytes are destroyed, then destroyed again by `DiscardPhotoVariantsJob` a minute later.
  - Logs and Sentry carry the blob id, job id and error class only: `[uploads] Location re-scrub gave up: blob=<id> <Class>`, `extra: { unscrubbed_photo_blob_id: }`, and the variant re-discard log. They never carry a filename, key, bytes or coordinate. The call_sites_spec example still asserts that the event holds no filename.
  - Only variant records (derived files) are destroyed. No photo, blob, attachment or record is purged, so there is no `user_data_deletion`.
  - Hiding a photo while its re-scrub is pending stays out of scope (judge ruling).
- Scope: the card's files, plus the second job inventory and `DiscardPhotoVariantsJob` from the round-2 audit fix. No `config/recurring.yml`, Procfile, `config/mutation.yml`, `.github/`, `script/ci/`, `bin/ci-*` or `.claude/` change. No new route, host or env var. `docs/app_map.yml` (moderation summary, code, specs, notes) and `docs/operations.md` (Sentry row, caught-error rows) still describe the behaviour truthfully.
- Gates: no coverage skip, no `config/mutation.yml` change, no disabled check. floor.rb entries are added lines only.
- Test-driven: the history keeps the failing specs before their code: `68609659` before `2149ad6c`, and `476602b2` before `74c8fcc9`. QA's commits `c499456c` and `61739bdd` and the docs commit `4b19ef5f` come next, then the merge `83298090`. `## Dev` has `Red first:` lines. There is no user-visible criterion (flag none, nothing an angler sees changes) and no new route.

Optional:
- Merge order: this head and S2F-144's head c52c0856 both add lines at the same spot in `spec/coverage/floor.rb`, and a trial merge of the two conflicts. Whichever merges second needs another catch-up (the judge's floor.rb order). A trial merge of 83298090 with current main 5fca45fa (PR 416) is clean.
- Carried from round 2: give the rake path the same delayed variant discard, or strip metadata in every variant (`web_image`). Both would be separate ideas.

Review-only principles: 1 ok (no coordinates, key or filename in logs or Sentry; blob id and class names only; re-scrub removes GPS from the stored file and its variants) · 2 n/a · 3 ok (no disables added) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 ok (no migration or backfill; both jobs idempotent, variant discard uses `find_each`, no callbacks fired from a migration) · 9 ok (red-first commits precede code; the fail-once wrappers call the original method, the scrubber and discard run for real) · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1 (2026-12-22, QA): head 01bde4b7 -> c499456c (test-only commit), pass. Round 2 (2026-12-22, QA): head 74c8fcc9 -> 61739bdd (test-only commit), pass.

Round 2 checked every criterion again at 74c8fcc9, after the privacy-audit fixes (`scrub_blob(repair: true)` on the job path, and `DiscardPhotoVariantsJob` one minute after a successful scrub). It also ran the orchestrator's two live checks against Solid Queue in Puma. The proof plan is unchanged from round 1.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Fail-open upload kept; exactly one job with the blob id after commit; none when the scrub succeeds | pass | photo_uploads_spec "queues a re-scrub ..." (post/catch/avatar), "queues no re-scrub when the scrub succeeds" (x3), the round-1 QA edit-path example. Live: each forced-failure upload stored exactly one `ScrubPhotoLocationJob` row with its blob id (jobs 8 -> [6], 13 -> [8]). |
| 2 | Stored file has no GPS after the job; orientation 6, checksum matches, key/filename/type unchanged | pass | photo_uploads_spec "removes the location in the background ...", job spec "removes the GPS from the stored file and keeps its key". Live: blobs 6 and 8 ended with `{orientation: 6, gps_entries: 0}`, checksum_ok true, the same key, gps.jpg, image/jpeg. |
| 2+ (a) | Checksum write fails once: after the retry the checksum matches the stored bytes and there are no variants | pass | Live: queue paused, gps.jpg posted with the upload scrub forced to fail (blob 6), real `resize_to_limit [400,400]` variant built (variant had 6 GPS entries). Armed a one-time `update_columns(checksum:)` IOError (stub outside the repo, `/tmp/qa145/force_checksum_failure.rb`) and resumed the queue. Log: "Retrying ScrubPhotoLocationJob ... after 1 attempts in 3 seconds, due to a IOError (QA forced checksum write failure)". The retry (job 9, executions=1) finished 4 s later: checksum_ok true, gps 0, variants 0, and the variant image blob purged (PurgeJob 10). All of this happened before the delayed discard (job 11, +60 s), so the retry itself did the repair. No give-up log. New QA spec "finishes the clean-up on the retry when the checksum write fails once" covers the same path with real variants. After the failed first attempt it asserts a stale checksum and a variant that is still recorded. After the retry it asserts the repair and that the rebuilt variant has no GPS. |
| 2+ (b) | A variant built after the first scrub is gone after the delayed discard, and a rebuilt one has no GPS | pass | Live: blob 8 was scrubbed by job 13 at 06:23:15, and `DiscardPhotoVariantsJob` (job 14) was stored for 06:24:15. Within the minute I built a real variant (record 4, image blob 9). I also recorded a forged late variant holding unscrubbed bytes (record 5, image blob 10, 6 GPS entries) to simulate the race. Job 14 ran at 06:24:17: blob 8 had 0 variant records, image blobs 9 and 10 were purged (PurgeJobs 15, 16), and the photo blob and its key were untouched. The rebuilt variant (blob 11) had `gps_entries: 0`. New QA spec "removes a variant recorded from the unscrubbed bytes after the re-scrub, once the delayed discard runs" uses the real variation digest, shows the late variant is served with GPS before the discard, then checks the record and image blob are gone and the rebuild is clean. |
| 3 | 5 attempts with growing waits, recovered after process death, one Sentry event with only the blob id, photo kept | pass | job spec "retries, then reports the blob id once and leaves the photo", "waits longer before each retry", "is put back on the queue if its worker process dies"; retry_policy_spec (both jobs in `idempotent_jobs`); call_sites_spec. The new job has no new Sentry call site: discard_photo_variants_job_spec "retries a failure, then reports it once and drops the job" (3 attempts, via `report_dropped`). Live: the first-attempt retry used a 3 s wait. |
| 4 | Idempotent; gone blob -> nothing; pre-scrub variants destroyed | pass | job spec "does not rewrite a clean photo", "leaves a clean photo whose checksum already matches as it is" (no `update_columns`), "does nothing for a blob that is gone", "discards variants made before the scrub", the two "when the clean-up after the rewrite fails once" examples, and "the delayed variant discard" (not queued for a gone blob). discard_photo_variants_job_spec "discards that blob's variant records and no other blob's", "neither reads nor rewrites the photo". |
| 5 | Refused file / failed validation enqueue nothing; moderation enqueued once; rake unchanged | pass | photo_uploads_spec "queues no re-scrub for a refused file", "... when the save fails validation"; photo_moderatable_spec unchanged and green; stored_photo_location_scrub_spec "without repair (the rake path), leaves a clean photo and its variants alone" pins the rake path's old clean-up-only-after-rewrite behaviour. |

Tests added (commit 61739bdd, spec/requests/photo_uploads_spec.rb, tests only), under "when the upload-time scrub fails / with real variants". Unlike the developer's specs, which use fake variant records and call the job directly, these go through the upload path with real mini_magick variants:
- "finishes the clean-up on the retry when the checksum write fails once"
- "removes a variant recorded from the unscrubbed bytes after the re-scrub, once the delayed discard runs"
Both were proven to fail against round-1 app code (c499456c's `stored_photo_location_scrub.rb` and `scrub_photo_location_job.rb`, without `discard_photo_variants_job.rb`). The first fails with a stale checksum (expected 9BrS..., got PGDz...). The second fails with NameError for DiscardPhotoVariantsJob. Both pass at head. Side finding while writing them: variant processing opens the blob with checksum verification, so the stale checksum MED 1 described would also have stopped the photo's variant from rendering (IntegrityError), not just left it stale.

Live run: worktree /home/user/wt/S2F-145 at 74c8fcc9, scratch DB `spot2fish_qa_s2f145_dev`, `bin/rails server -p 3045` with `SOLID_QUEUE_IN_PUMA=1 SOLID_QUEUE_IN_DEV=1` and `RUBYOPT` loading `/tmp/qa145/force_scrub_failure.rb` and `/tmp/qa145/force_checksum_failure.rb` (both outside the repo and file-armed). Signed in as qa-angler and posted with curl multipart. Helper scripts are in /tmp/qa145/scripts. The server log is /tmp/qa145/server2.log. The server was stopped afterwards. No screenshots: nothing an angler sees changes.

Unhappy paths: gone blob (row or file) for both jobs; a failure in the delayed discard (retried, then reported and dropped); refused file and failed validation; replacement before the job runs (round-1 QA spec). Signed-out and another user's record are unchanged, since no controller changed.

Time: the 9 card spec files (234 examples) pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day. The job specs freeze the clock.

Test quality: on 61739bdd CI "Tests accompany code" and RSpec (with the changed-lines gate) are green. config/mutation.yml lists none of the changed files. Mental mutations each break a named example:
- dropping `|| repair`: job spec "checksum write raised" and the new QA spec
- dropping `discard_variants` from `clean_up`: "variant discard raised" and "discards variants made before the scrub"
- dropping the checksum guard: "leaves a clean photo whose checksum already matches"
- dropping the follow-up enqueue or changing its wait: "is queued a minute after the scrub"
- widening `where(blob_id:)`: "no other blob's"
- defaulting `repair` to true: "without repair (the rake path)"

Ran: card specs (234 examples, 0 failures); `bin/verify --fast` (2502 examples, 0 failures, 63 pending); `bin/spec-for --no-system` (2502 examples, 0 failures, 63 pending); rubocop clean on the changed spec. CI gate on 61739bdd: completed success.

Verdict: pass

## Risk
History: round 1: head c499456c, auto_merge/medium, 43/43 lines, no gaps. Round 2: head 4b19ef5f, auto_merge/medium, 60/60 lines, no gaps.

Verdict: auto_merge

- Head f6b88eae (catch-up of main 5fca45fa), PR 400. origin/main was d7f2b7eb at scoring; the one commit not in the branch changes only work/.
- Tier: medium. 25 structural points: jobs_mail +5 (app/jobs/discard_photo_variants_job.rb, app/jobs/scrub_photo_location_job.rb), size +20 (15 files, 1041 lines).
- Changed-line coverage: 100% (60/60), tier needs 90%.
- Gaps: none.
- Hard stops: none.
- Local specs: all non-system specs in two legs (cloud session, system specs cannot start Chrome): 6090 examples, 0 failures, 63 pending. System specs rely on CI.
- `CI gate` on f6b88eae: completed success; no failed check runs ("RSpec (system)" success).
- Sanity check of the script: no raise. spec/coverage/floor.rb has two added lines and no changed number. The only destroy is of variant records (derived files). No new route, param, env var or host.

## Privacy audit
- 2026-12-22 privacy-auditor on 5382eb65..c499456c: 3 findings (0 high / 2 med / 1 low). MED 1: stored_photo_location_scrub.rb:30-39, cleanup (checksum, variant discard) runs only in the run that rewrites the file; a retry after a mid-cleanup failure returns :unchanged and leaves unscrubbed variants and a stale checksum. MED 2: a variant generated concurrently with the job is recorded after the discard and survives (HEIC/HEIF only, variant_with_record create_or_find_by!). LOW 3: job spec covers only the clean path. Sent back to the developer.
- 2026-12-22 privacy re-audit on 5382eb65..74c8fcc9: MED 1, MED 2, LOW 3 closed. New LOW: docs/operations.md:93 runbook step for unscrubbed_photo_blob_id says to run rake photos:scrub_locations, which can't repair a run that failed in clean_up; add a scrub_blob(..., repair: true) step.

## Conflicts

- 2026-12-22: merged origin/main (7d1dca60, includes batch PR 411) into card/S2F-145-retry-failed-photo-gps-scrub with a normal merge commit. Conflicted files: none (git merged cleanly; 0 hunks resolved by hand). Main side: PRs since 5382eb65 incl. 411; this side: background re-scrub of photos whose upload-time GPS scrub failed. Card specs: photo_uploads, scrub_photo_location_job, retry_policy, sentry call_sites, photo_moderatable, stored_photo_location_scrub, discard_photo_variants_job, uploaded_image, solid_queue_end_to_end, spec/coverage 242 examples, 0 failures. `bin/verify --fast`: pass. Pushed.
- Catch-up: not clean (old base 5382eb65, old head 4b19ef5f, new main 7d1dca60, new head 83298090). Reasons from bin/catch-up-check: main changed spec/coverage/floor.rb, which the card's diff touches, and the card's diff of it differs after the catch-up (its two added floor lines are unchanged; main's surrounding lines moved; registry docs/app_map.yml changed on both sides: allowed).
- Verdict: resolved
- CI gate on 83298090: red only because it stopped waiting ("PR gates: MISSING ... after 600s", "CI"/"Queue in Puma"/"Runtime smoke" still queued on busy runners); every workflow then passed (PR gates, CI, Queue in Puma, Runtime smoke, Lint, Heroku build, Secret scan, Storage). The gate run (51132428900) needs a re-run; the agent token could not re-run it (403).
- 2026-12-22 (second catch-up, for a fresh CI gate): merged origin/main (5fca45fa, blog sort PR 416) into card/S2F-145-retry-failed-photo-gps-scrub with a normal merge commit f6b88eae. Conflicted files: none (0 hunks by hand). Card Verify specs (retry_policy, scrub_photo_location_job, photo_moderatable, photo_uploads, sentry call_sites, stored_photo_location_scrub): 190 examples, 0 failures. `bin/verify --fast`: pass. Pushed.
- Catch-up: clean (old base 7d1dca60, old head 83298090, new main 5fca45fa, new head f6b88eae). bin/catch-up-check: registry docs/app_map.yml changed on both sides: allowed.
- Verdict: resolved
- CI gate on f6b88eae: green (2026-12-22 20:12Z).
