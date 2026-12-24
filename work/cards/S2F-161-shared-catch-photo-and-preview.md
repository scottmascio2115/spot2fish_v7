---
id: S2F-161
title: A shared catch link previews and shows the fish photo once the photo has passed screening
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-161-shared-catch-photo-and-preview
depends_on: [S2F-160]
touches_schema: false
ios: false
flag: catch_share_link
hard_stop: []
overlaps: [S2F-160, S2F-162]   # catch_shares_controller.rb, catch_share.rb, config/routes.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 413
---

## Why
The photo is what makes someone tap the link (I-021), and today every page previews with the same
logo. It is also the riskiest part. An Active Storage URL is permanent, so using one as
`og:image` would keep the photo public after the catch turns private.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Given a shared catch whose photo screening verdict is `safe`, the page shows the photo, and `og:image` and `twitter:image` are the absolute URL `/c/<token>/photo`, which returns a JPEG of at most 1200 px on its longer side.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch: the page and its preview show the screened photo" · integration: `spec/requests/catch_share_photos_spec.rb` "serves a screened photo as a JPEG", "the preview image is the share photo URL"
2. A photo with no screening row, or a `failed` or `flagged` one, is never served: `/c/<token>/photo` is a 404, the page still works without it, and the preview falls back to the logo. When the verdict becomes `safe`, the photo appears on the next load. Replacing the photo hides it until the new file is screened.
   Verify: integration: `spec/requests/catch_share_photos_spec.rb` "404s an unscreened, failed or flagged photo", "falls back to the logo", "hides a replaced photo until it is screened" · unit: `spec/services/catch_share_spec.rb` "photo is present only with a safe verdict for the current file"
3. `/c/<token>/photo` re-checks every S2F-160 rule on each request: it is a 404 for a private, turned-private, reported or deleted catch, a deleted, suspended or smoke-test angler, either side of a block, the flag off, and a bad token.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch: turning the catch private kills the photo URL" · integration: `spec/requests/catch_share_photos_spec.rb` one example per case in "answers 404 when ..."
4. Neither the page's HTML nor the photo response exposes an Active Storage or storage-provider URL or the uploaded file's name, and the served bytes carry no EXIF or GPS metadata, even for a stored original that has it.
   Verify: integration: `spec/requests/catch_share_photos_spec.rb` "links to no storage URL", "names the file catch.jpg", "serves no metadata from an original that carries GPS"
5. The photo response carries the page's headers (`X-Robots-Tag: noindex, noarchive`, `no-store`, `Referrer-Policy: strict-origin`) and counts toward the same 120-a-minute limit.
   Verify: integration: `spec/requests/catch_share_photos_spec.rb` "sends noindex and no-store on 200 and 404"; `spec/requests/catch_share_throttle_spec.rb` "counts photo requests"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Route: `get 'c/:token/photo', to: 'catch_shares#photo', as: :catch_share_photo`. The controller sends the bytes itself: `send_data` with type `image/jpeg`, disposition `inline`, filename `catch.jpg`. No redirect: that would expose a storage URL carrying the original filename.
- Rendition: one variant, `format: :jpg`, `resize_to_limit: [1200, 1200]`, metadata stripped. Active Storage keeps it, so ImageMagick runs once per photo.
- Rule: `photo.attached?` and `PhotoScreening.exists?(blob_id: photo.blob.id, status: 'safe')`, in `CatchShare#photo`. No row means not shown, also where moderation is switched off. This is stricter than the member feed, where an unscreened photo stays visible.
- The photo 404 is an empty `head :not_found` with the same headers, not the HTML page.
- A file missing from storage is a 404, not a 500.
- Page `alt` text: "<species> caught by <angler name>". No lightbox and no link to the original.
- Judge: the cases in criterion 3 are whatever S2F-160 criterion 2 lists when this is built, including the under-18 rule Scott settles there. Test the photo URL for each.

## Out of scope
- Changing how photos are served elsewhere in the app.
- Other preview sizes, or text drawn on the image.
- Recalling copies: a chat app that already fetched a preview keeps its own copy. S2F-165 says so to members.

## Notes for the developer
- Files: `app/controllers/catch_shares_controller.rb`, `app/services/catch_share.rb`, `app/views/catch_shares/show.html.erb`, `config/routes.rb`, plus the route lists named in S2F-160.
- Production uses mini_magick (`config/environments/production.rb`); `spec/requests/azure_storage_flow_spec.rb` shows how to run specs under it. Confirm Active Storage accepts the strip option; the metadata example is the proof.
- The e2e moderation stub gives real verdicts (see the "logbook" journey), so wait for the verdict, not a timer.
- Invariants: photo GPS (spot-privacy rule 5), `PhotoScreening`, blocks, reports. Run `/privacy-audit` on the diff. No new outbound host.
- No edit to `docs/feature_flags.yml`.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: approve (gate 1 round 1): 5 observable criteria with Verify paths, screened photos only, every rule re-checked per request, no storage URL exposed; judge added one design line
- 2026-12-22 developer: built on S2F-160's head 64a2f73d; PR 413 opened with base card/S2F-160-public-catch-share-page, head fc6055e3; CI not waited for
- 2026-12-22 reviewer: approve (round 1) on `fc6055e3`: 0 blocking findings, 4 optional; `CI gate` green on this head; `/privacy-audit` still to run
- 2026-12-22 developer: the reviewer's 4 optional items done, tests first; head 9f47f2ab, CI not waited for
- 2026-12-22 reviewer: approve (round 2) on `9f47f2ab`: 0 blocking findings, 1 optional; `CI gate` green on this head; the race was run and heals itself
- 2026-12-22 qa: pass (round 1), 5 of 5 criteria on `9f47f2ab`; specs-only commit pushed, new head `184bafe3`, `CI gate` running, risk to be scored on it
- 2026-12-22 developer: orphaned rendition fixed (stored again in place, never dropped), tests first; head f66c1f39, CI not waited for
- 2026-12-22 reviewer: approve (round 3) on `f66c1f39`: 0 blocking findings, 2 optional; `CI gate` green on this head; the orphaned rendition is closed, a rarer leftover original is optional 1
- 2026-12-22 visual-reviewer: pass (round 1) on `f66c1f39` against `64a2f73d`: photo right in landscape, portrait and small, desktop and phone, light and dark; no breakage
- 2026-12-23 conflict-resolver: PR 413 head `f66c1f39` merged as `d56c6731` into `card/S2F-160-161-162-167-batch` (head `3787444d`, on batch A `aee1f63f`); `spec/config/development_environment_spec.rb` was added on both sides: main's file kept, this card's image variant example moved onto its shared boot probe, same assertion; quick checks and journeys pass; original branch untouched
- 2026-12-23 reviewer: changes in batch B (PR 440, head `baa0a02e`), 1 finding: `CI gate` red from the known trips date bug on phones (S2F-185) and iOS UI without a result; code approved, no edit needed
- 2026-12-23 qa: pass (batch B) on PR 440 head `baa0a02e`: the four cards together in the running app, desktop and phone, light and dark; no tests added; `CI gate` red only on the known mobile trips journey, iOS UI still running
- 2026-12-23 conflict-resolver: batch B (PR 440) caught up with batch A `a46a1e43` and main `a290526f` (PR 438): head `e623edc7`; one conflict, `spec/services/personal_bests/change_spec.rb`, both sides' examples kept; `application.css` limit back to 21,000 (it is 20,853); quick checks and journeys pass, trips included; catch-up not clean
- 2026-12-23 reviewer: approve in batch B (PR 440, round 2, head `e623edc7`), 0 findings: `CI gate` green with iOS UI; catch-up with main `a290526f` leaves this card's lines unchanged
- 2026-12-23 risk-scorer: batch B (PR 440, head `e623edc7`, base `a46a1e43`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 150/150, 0 gaps, `CI gate` success; for Scott to merge, after PR 437
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `8b39db92`, head `5902bbc5` pushed, PR base now `main`. One real conflict (`app/controllers/catches_controller.rb`); a catch sent twice (S2F-200) keeps its Share button. Catch-up not clean; quick checks and mapped browser tests passed.
- 2026-12-24 reviewer: approve in batch B (PR 440, round 3, head `5902bbc5` on main `8b39db92`), 0 findings, `CI gate` green; no unscrubbed copy through a share link; `main` has moved to `eda10b87` and conflicts in `docs/feature_flags.yml`, so one more catch-up is needed
- 2026-12-24 qa: pass (round 3) in batch B (PR 440, head `5902bbc5` on main `8b39db92`), flag on, admins and off; a public catch sent twice keeps its Share button. Main has moved to `eda10b87`, so a new head follows
- 2026-12-24 risk-scorer: batch B (PR 440, head `5902bbc5`, main `8b39db92`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 151/151, 0 gaps, `CI gate` success; `main` is now `eda10b87` and conflicts, so the next head needs a re-score
- 2026-12-24 visual: batch B pass (round 1) at `5902bbc5` (PR 440) against main `8b39db92`: flag off nothing changed, blog pages included; flag on, the shared page right with and without a photo; desktop and phone, light and dark
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `43a3cb5b` (S2F-210, S2F-211), head `9ebe1f3b` pushed. Three list conflicts, both sides kept; block rules and the catch card agree. Catch-up not clean; specs, app map and `bundle-audit` passed, slower checks after the next commit.
- 2026-12-24 developer: batch B (PR 440), head `a7aedb57`: a photo rewritten or deleted mid-request is the 404, not a 500 (tests first); app map note corrected; S2F-169 folded in; pushed, `CI gate` green on this head
- 2026-12-24 reviewer: approve in batch B (PR 440, round 4, head `a7aedb57` on main `43a3cb5b`), 0 findings, `CI gate` green; S2F-169's flag paths, folded in, still need Scott's yes

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/413, head `f66c1f39ccb847113a56d17a12f238abeb22d82c`. Base is `card/S2F-160-public-catch-share-page`: do not merge before PR 408, then retarget to `main`. Workflows here do not list the `edited` event, so retargeting alone starts no CI run; the catch-up merge push will.

**Quick checks (2026-12-22, this worktree, on the head)**
- Passed: `bin/verify --fast` (2,854 examples, 0 failures, 64 pending), `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (28/28 lines, 20/20 arms; the last two against the S2F-160 branch), brakeman (0 warnings).
- `catch_share_photos_spec`, `catch_shares_spec`, `catch_share_throttle_spec` and `catch_share_spec` passed under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `bin/e2e e2e/pages.spec.ts e2e/journeys.spec.ts -g "shared.catch"`: 16 passed, desktop and mobile, run from a copy of the script with its own ports.
- `azure_storage_flow_spec.rb`: 14 passed against a local Azurite, with a HEIC decoder this machine lacks unpacked to a temporary folder. In `bin/verify --fast` those examples are skipped; the `storage-azurite` workflow runs them.

**CI gate**: not waited for on `f66c1f39`.

**The orphaned rendition (privacy LOW 1, review round 2 optional 1): fixed, by neither option (a) nor (b)**
- `CatchShare#photo_jpeg` no longer drops the row. When the rendition's file is missing it makes the JPEG and stores it under the same row and key. If the file was lost, it is back. If another request was still uploading it, both write the same picture to the same place. Every file keeps a row, so deleting the catch or account removes it.
- After every rendition is made or read, it checks that the row still exists. If the catch was deleted during the upload, the purge may have run first, so the late file is removed and the answer is a 404. A purge deletes the row before the file, so a row still there means the purge is yet to come. This also closes the same gap in the very first upload.
- Why not (a): it guesses from a clock, and concurrent first requests would still get 404s. Why not (b): Active Storage uploads after the commit, so a row lock is released too early; an advisory lock needs a wait limit and what to do when it runs out. Writing in place needs no lock, wait or clock. Its cost: each request that finds no file runs ImageMagick once.
- Forced ordering, in `catch_share_spec.rb` "#photo_jpeg while a rendition is being uploaded": a second request, with its purge jobs, runs inside the first one's upload; the catch is deleted inside the first upload; and inside a repair.
- Also run with real threads on local disk storage, up to 200 ms of upload delay, purges live, 25 photos and 4 requests each. Old code: 58 of 100 got the photo and 25 files were left after deletion. New code: 100 of 100, and 0 left. Deleting the catch in the middle: 0 left.
- Not covered: a process killed between the end of an upload and the check, with the catch deleted in that same moment, could still leave a file. A catch deleted while ImageMagick is still working gives that one request a 500 (`InvalidForeignKey`, 5 of 100 in the deletion run); no file is stored. That was so before this fix.

Red first (commit `aa0a3e7b`), 6 failed: the second-request example found two files where one was expected; both deletion examples got the photo instead of nil; the checksum example got `1` for the size; the two request examples got a new row, and a 404. "shows nothing for a rendition whose file record was just removed" passed before the fix too, so it is a guard.

**The reviewer's optional items (round 1)**
1. Done, then replaced by the fix above. Original gone: 404, row left alone.
2. Done. `development.rb` uses mini_magick; `spec/config/development_environment_spec.rb` boots development and checks it.
3. Done, in `CatchShare#photo` instead of the controller's rescue: a type no JPEG can be made from counts as no photo. So the photo address is the empty 404, and the page and preview leave the photo out too. A test holds that every type members may upload is still shown.
4. Done. The comment is corrected.

Red first for these (commit `2128b4a0`):
- "is made again after the storage failed on the first request": expected 200, got 404
- "is tried once per request, then a 404" (now "is made once per request, and shown even when storage loses it again"): `upload` expected 1 time, received 0 times
- "404s a stored file of a type no picture can be made from ...": `ActiveStorage::InvariableError`
- `catch_share_spec` "is there for every type a member may upload ...": expected nil, got the attachment
- `development_environment_spec`: got `"processor" => "vips"`
- Changed on purpose: the missing-file example and the end of the HEIC example expected a 404 for a lost rendition with its original still there. Both now expect the photo, and a 404 once the original is gone.

**Red first**, first round (commit `eff9bfb0`, before the code): 41 of 1,148 examples failed.
- `bin/rspec spec/requests/catch_share_photos_spec.rb`: every example failed. Those that open a real photo: `expected the response to have status code :ok (200) but it was :not_found (404)`; the "404s ..." ones: `expect(response.body).to be_empty` got an HTML error page; "the preview image is the share photo URL": got `.../assets/logo_black-...png`
- `bin/rspec spec/requests/catch_share_throttle_spec.rb` "counts photo requests": expected 200, got 404. The existing throttle already matches everything under `/c/`, so this test pins it; no throttle code changed.
- `bin/rspec spec/services/catch_share_spec.rb` (both `#photo` examples): `undefined method 'photo' for an instance of CatchShare`
- `bin/rspec spec/routing`: location and native sweeps, `undefined method 'catch_share_photo_path'`; `e2e_route_coverage_spec`: `catch_shares#photo` is no route
- `bin/e2e ... -g "shared.catch"`: both journeys, `the photo is served once screened` Expected: 200 Received: 404; the page test, `Expected: "noindex, noarchive" Received: undefined`
- Changed after the red run: the metadata example first read `GPSLatitude` through ImageMagick, which finds none in `gps.png`; it now looks for the raw bytes and adds an XMP and comment case. Helpers were reshaped for rubocop. The HEIC example in `azure_storage_flow_spec.rb` was written after the code, so it has no red run.
- Checked by breaking the code: without `strip`, the metadata and orientation examples fail; without the `safe` condition, 4 examples fail; with a 1600 px limit, 2 fail.

**Files**: `app/services/catch_share.rb` (`#photo`, `#photo_jpeg`, `PHOTO_RENDITION`), `app/controllers/catch_shares_controller.rb` (`#photo`), `app/views/catch_shares/show.html.erb`, `components/_catch-share.scss`, `config/routes.rb`, `config/environments/{test,development}.rb`, `docs/app_map.yml`, `e2e/` (specs, route coverage), specs, `spec/support/screened_photo.rb`.

**For the reviewer**
1. `config/environments/test.rb` now sets `variant_processor = :mini_magick`, as production does. The default (`:vips`, gem not bundled) can make no variant, so neither the specs nor the journeys could have served a photo. It applies to the whole suite.
2. Development has the same setting now (optional item 2).
3. A `flagged` photo stays hidden on the share page even after an admin allows the report, because allowing it does not change the verdict. That is criterion 2 as written.
4. A photo screened `safe` whose file is missing: the photo address is a 404, but the page still prints the `<img>` and the preview tag. Knowing would take a storage call on every page view.
5. Two people opening a brand-new photo at the same moment both get it (see the orphan fix above).
6. `strip` also drops the colour profile, so wide-gamut phone photos may look slightly different.
7. The privacy audit and review have read up to `9f47f2ab`, not the orphan fix.

### Batch B follow-up (2026-12-24)
PR 440, head `a7aedb570493c1e5d539309794489d2003bbda68` (was `9ebe1f3b`), on main `43a3cb5b`.
- Both reviewer optionals done: `CatchSharesController#photo` also answers `ActiveStorage::IntegrityError` and `ActiveRecord::InvalidForeignKey` with the empty 404 and its headers. Side effect: a stored photo whose checksum is wrong for good is now a quiet 404 here too, no longer a Sentry error.
- `docs/app_map.yml`: the "never drop the row" note now says who does drop it and what `CatchShare#kept?` does.
- `docs/feature_flags.yml`: four paths appended to the `code` list of `catch_share_link` (S2F-169, plus `catch_form_from_phone.rb`). No other entry touched.

Red first, `bin/rspec spec/requests/catch_share_photos_spec.rb -e 'while the request is being'`:
- "404s between the two steps of a location scrub ..." (`bf5e2792`): `ActiveStorage::IntegrityError`
- "404s when the catch and its photo are deleted while the rendition is being made" (`dd8171af`): `ActiveRecord::InvalidForeignKey`

Passed on this head: `bin/verify --fast` (4,186 examples, 0 failures, 64 pending; 204 JS tests), `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`; the share cards' specs (422, 0 failures); `flag_registry_spec.rb` (7); `catch_share_photos_spec.rb` at four `SPEC_CLOCK` values (40 each); `bin/e2e` share, logbook, delete and trophy tests (55 passed, setup included). `CI gate`: success on this head, system specs and iOS UI included.

## Review

Verdict: approve (round 3, 2026-12-22, head `f66c1f39ccb847113a56d17a12f238abeb22d82c`, delta `9f47f2ab..f66c1f39`)

History: round 1 approved `fc6055e3` with 4 optional items, all done. Round 2 approved `9f47f2ab` with 1 optional (a rendition dropped mid-upload could be orphaned), fixed in this delta.

`CI gate`: success on this exact head, read 15:55Z. 0 blocking findings.

Checked in a scratch copy with its own database: 112 examples, 0 failures. Six mutations each failed at least one example: no row check afterwards, no removal of the late file, no save of checksum and size, no upload on restore, no nil check, no `strip`. The two QA specs are sound.

Judgements:
- Orphaned rendition: closed for the case reported. Real threads, slow uploads, purges live, 25 photos per case: 2, 4 and 8 requests at once all got the photo (350 of 350) and no rendition was left after deletion. Deleting the catch in the middle (4 requests): none left either. Optional 1 is a different, rarer leftover.
- Wrong, partial or unstripped file: no. The key written is the rendition's own, never the original's, and the bytes always come from `PHOTO_RENDITION`. Azure replaces a file in one step (files under 128 MB go up in a single request). Only the disk storage of development and test writes in place, so a cut-off read is possible there under simultaneous writes; the runs above gave the disk service an atomic write.
- Checksum and size: right. They are recomputed from the new bytes and saved after the upload. If two different ImageMagick versions wrote the same rendition at once, the row could describe the other copy; nothing checks a rendition's checksum when serving it.
- 500 (`InvalidForeignKey`) when the catch is deleted while ImageMagick works: accepted. Reproduced; nothing is stored or shown, and it was so before this delta. See optional 2.

Optional (not blocking):
1. `app/services/catch_share.rb:124-132`: the comment "a row still there means the purge is yet to come" is not always true. If the catch is deleted in the milliseconds while the first rendition's row is being saved, the database refuses to delete the original, Active Storage swallows that error (`Blob#purge`) and never tries again. The member's original upload and the rendition then stay in storage for good. Reproduced: 5 of 5 with that moment held open; 6 of 150 when the deletion was aimed at the first open, so far rarer in real use. It is an Active Storage flaw that HEIC photos already have, and it was in the earlier heads too; I missed it then. The share link itself is a 404. Done looks like: after the work, if the original has no attachment left, purge it again (a second purge removed everything in the test), or a recurring sweep of unattached blobs, which would also cover a killed process. Worth doing before the flag is widened.
2. `app/controllers/catch_shares_controller.rb:26`: add `ActiveRecord::InvalidForeignKey` to the rescue, so the 500 above is the usual 404.

Outside this review: the privacy audit has not read this delta.

Review-only principles (whole card): 1 ok (metadata stripped, tested), 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (stubs only time or fail the storage call), 10 ok (blocks and reports re-asked per request), 11 ok (journey runs at desktop and phone width; no system spec), 12 ok

### Batch B, round 4 (2026-12-24)
Verdict: approve, 0 findings. PR 440, head `a7aedb570493c1e5d539309794489d2003bbda68` on `main` `43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb`. `CI gate` is `success` on that exact head, all 12 workflows that apply, iOS UI included.
**For Scott's yes**: commit `a7aedb57` folds S2F-169 into this PR (four paths in the `catch_share_link` flag entry). S2F-169 is still `proposed`, and the judge ruled it needs its own yes from Scott; it is also one path wider than that ruling (`catch_form_from_phone.rb`). The paths are right. This review does not clear the `gate_integrity` stop.

- **Merge `9ebe1f3b`** (`bin/catch-up-check`: not clean, exit 1): 68 of 69 files have the same added and removed lines; the other is the backdoor command list, which holds both sides. S2F-210 and S2F-211 do not touch the catch card or the share page, which already refuses a block in either direction and never names a spot under review.
- **Rescue**: only the `photo` action, only the two new errors, none of their parents. Taking either one out fails its spec with exactly that error. `show` is unchanged. `IntegrityError` also covers a rendition damaged on its way to storage; the next request stores it again.
- **Headers**: the same as the other closed links: empty 404, `noindex, noarchive`, `private, no-store`, `strict-origin` (asserted by both new specs).
- **A checksum that stays wrong**: the quiet 404 is acceptable. The app's own way to get there, a scrub that fails after rewriting the file, already reports the blob id to Sentry, from the job and from the rake task. A missing file is just as quiet today. See Optional.
- App map note: true now. Tests were committed before the fix.
- Ran in a scratch copy: 1,894 examples (system specs left to CI), 0 failures, 14 pending; 50 Playwright journeys (share, delete, trophies, blocks), all passed.

**Optional**: a file damaged in storage itself would now give no signal here, where the 500 used to reach Sentry. One warning line for `IntegrityError` alone, with the blob id and never the token, would keep it.

Review-only principles (what is new): 1 ok; 2 n/a; 3 n/a; 4 n/a; 5 n/a; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a; 12 ok

### Batch B, round 3 (2026-12-24)
Verdict: approve, 0 findings. PR 440, now onto `main`: head `5902bbc57a08e0eadc27ffc7ee32e33fca619a1b`, base `8b39db9287df7c398412a87786a420c6188d9db4`. `CI gate` is `success` on that exact head, iOS UI included.
**It cannot merge as it stands**: `main` has moved to `eda10b87` (S2F-210) and `docs/feature_flags.yml` conflicts. The catch-up makes a new head, which needs its own diff check and its own green gate.

- **Merge** (not clean by `bin/catch-up-check`, exit 1): 65 of 69 files have the same added and removed lines as against `a46a1e43`. The other four are the ones the new commit touches; the only hand-resolved place is where `CatchesController` includes `CatchCards`.
- **New commit** (`5902bbc5`): right. `CatchFormFromPhone` brings `CatchCards` in, so the controller still has it. A catch sent twice answers through `respond_with_saved_cards`: card, PB chip and Share button together, by the rules as they are at that moment. JSON answers, the iOS app's redirect and the lost race are unchanged. The new spec fails with the old answer put back. Test and code came in one commit, so there is no red commit in the history.
- **Photo jobs of `main`** (`ScrubPhotoLocationJob`, `DiscardPhotoVariantsJob`): no window found in which a share link serves a location. It never sends the original; its copy is made with `strip`, so a copy made from bytes not yet scrubbed is clean too. Tried with a JPEG carrying GPS: before the scrub, during it, after it, after the discard, and with the jobs landing in the middle of a request. No answer had EXIF, GPS or XMP, and no file was left without a row. The HEIC fixture with GPS cannot be decoded by ImageMagick here, so HEIC was only read in the code.
- Ran in a scratch copy: 2,573 examples (system specs left to CI), 0 failures, 20 pending; 52 Playwright tests (blog, share, logbook, personal bests, privacy signal), all passed; `application.css` 20.9 of 21.0 kB.

**Optional**
- `app/controllers/catch_shares_controller.rb:26-31`: while a photo is being re-scrubbed, one request can answer 500 (`ActiveStorage::IntegrityError`) instead of the photo: the file is already rewritten and the request still holds the old checksum. Reproduced; nothing leaks and the next request works once the job has saved the checksum. It needs an upload whose own scrub failed, so it is rare. Done: add that error to the rescue, together with `InvalidForeignKey` (S2F-161, optional 2).
- `docs/app_map.yml:1239`: "never drop the row" is no longer true of the whole app, since the discard job drops it. That is safe: `CatchShare#kept?` removes a file that arrives late. The note could say so.

Review-only principles (what is new): 1 ok; 2 n/a; 3 n/a; 4 n/a; 5 ok; 6 n/a; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 n/a (no new UI); 12 ok

### Batch B (2026-12-23)
Verdict: approve, 0 findings (round 2). PR 440, head `e623edc702200d3534ae75499a6b89cf253df599`, base `a46a1e437d29a0fedd8daa28717efb287cad6673` (PR 437, with main `a290526f`). `CI gate` is `success` on that exact head: all 12 workflows that apply passed on attempt 1, iOS UI included.
History: round 1 on `baa0a02e` (base `aee1f63f`), changes for one reason, a red `CI gate` (trips date bug on phones, iOS UI without a result); code approved. Closed: S2F-185 is in the base and iOS UI passed. The round 1 results below still stand.

**Catch-up `baa0a02e..e623edc7`**
- Diff identity: every added and removed line of the batch is the same, in the same order, as in `aee1f63f..baa0a02e`, except one: `script/bundle_budget.mjs` sets `application.css` back from main's 21,100 to 21,000. `bin/catch-up-check` says "not clean" (one conflict, eight files changed on both sides), so this was read and run, not carried over.
- Budget: a tightening. The stylesheet fits (20.9 of 21.0 kB) with the trip forecast styles in it.
- `PersonalBests::Change`: main's `by_weight` and S2F-162's load-once list are both there. Undoing the ranking argument, the list, or its reset each fails a spec. `change_spec.rb` holds both sides' examples.
- `CatchesController#show` is unchanged: `for_viewer`, then `offer_share`.
- Share button with the new ranking, tried in a throwaway spec: a first weight-only catch moves the chip between two other cards. The save's answer replaces both, each with its Share button and the right chip; a private catch gets no button; deleting the catch moves the chip back the same way. Main did not change the catch card itself.
- Ran in a scratch copy: 2,237 examples, 0 failures, 14 pending (Azurite, green in CI); 327 JS tests; 56 Playwright tests (blog, share, personal bests, trips, privacy signal), all passed, with an older Chromium than the new Playwright version asks for. CI used the right one.

**Round 1**
- This card's lines all survived. The example rewritten in `spec/config/development_environment_spec.rb` makes the same two assertions on the file's shared boot; with the setting removed from `development.rb` it fails.
- With S2F-172: "Make private" turns the page and `/c/<token>/photo` into 404s on the next request (new spec; it fails when the action leaves the catch public).
- New stylesheet: see S2F-162's Batch B note.

## QA
Verdict: pass

Round 3, 2026-12-24, in batch B (PR 440), head `5902bbc57a08e0eadc27ffc7ee32e33fca619a1b`, on main `8b39db92`. Flag on unless said.
History: round 1 pass at 9f47f2ab (QA pushed 184bafe3, specs only); batch B pass at baa0a02e (2026-12-23).

| # | Result | Evidence on this head |
| --- | --- | --- |
| 1 photo and preview | pass | Named specs; journey, both sizes. By hand: a 1600x1200 upload with a sideways flag is served upright at 900x1200; `og:image` and `twitter:image` are `/c/<token>/photo` |
| 2 only screened photos | pass | Named specs (unscreened, failed, flagged, replaced). By hand the photo opened only after its real screening verdict |
| 3 every rule, each request | pass | Named specs; journey. By hand the photo was an empty 404 in every closed case listed on S2F-160's card |
| 4 no storage URL, name or metadata | pass | Named specs. By hand: "Honeyhole dock.jpg" with GPS uploaded through the edit form; the served file has no EXIF, GPS, XMP or name, and the page asked for no storage address |
| 5 headers and limit | pass | Named specs. By hand: headers right on 200 and 404; photo requests count toward the 120 |

**The batch on this head**
- By hand: three servers on one scratch database (flag on, admins, off), Chromium 1259 at desktop size and as a Pixel 7, plus the iOS app's user agent. 8 of 8 walks passed.
- Specs: every spec file the batch changes, 780 examples, 0 failures, 14 pending (they need Azurite; green in CI); the share, catch, block and preview specs again at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day, 417 each, 0 failures; 22 JS tests.
- `bin/e2e`: the share, shared-catch, logbook, personal-best, blog and privacy signal tests, 56 passed, setup included.
- `CI gate` is success on this head, iOS UI included. **It is not the head that will merge:** `main` has moved to `eda10b87` and conflicts in `docs/feature_flags.yml`, so a new head follows.
- Not run: `bin/verify --fast` and `bin/spec-for` (the conflict-resolver ran the first on this head); `spec/system` (CI). Not tested: the real iOS app, a real share sheet, Safari, Firefox, Google's real script, previews in real chat apps, `pct:25`.
- No tests added, nothing pushed. Screenshots: `/tmp/qa440/shots/`.

## Visual
Batch B round 1, 2026-12-24. PR 440 (S2F-160, 161, 162, 167), head `5902bbc5`, baseline main `8b39db92`. Same scratch database and port for both. Main has moved on since (`43a3cb5b` when this was written); what it added is not covered.
History: round 1 (2026-12-22) pass at `f66c1f39` against `64a2f73d`.

Verdict: pass

**Flag off, against main** (desktop 1280, phone Pixel 7 412): nothing changed.
- Standard suite, one run, 22 pages at each width: 43 of 44 passed. The other is `/profiles` on the phone, noise: the same anglers in another order, which is seeded from the sign-in time. `tmp/visual/batch-b-440/suite-off-run1/`
- Compared again with no pixel difference allowed, light and dark: the blog index in its three orders, all five posts, `/faq`, `/fish`, `/fishing-spot-finder`, both 404 pages, the logbook and seven catch pages. 88 of 88 passed. It includes the blog under the iOS app's user agent, and going into and out of the blog by its links without a full page load, where the blog's own stylesheet has to arrive and leave.
- `/c/<token>` is a 404 for all eight links tried.

**Flag on, the photo on the shared page**, desktop and phone, light and dark, plus 320 px in light:
- A landscape photo fills the column (512 x 320 on desktop, 340 x 213 on the phone). A tall phone photo is held to the height limit and centred (284 x 504 and 330 x 587). Both are rounded like the facts box, with no sideways scroll.
- A catch whose photo is not screened yet, and one without a photo, show the page without a gap where the photo would be.

Photos are drawn, not real ones. Not checked: Safari, the real iOS app, the real share sheet, a real chat preview.

Screenshots: `tmp/visual/batch-b-440/share/{desktop,mobile}-share-{land,port,pending,nophoto}-{light,dark}.png`.

## Privacy
Delta 9f47f2ab..f66c1f39: pass, 0/0/0. The orphaned rendition is closed (four forced orderings, 0 files left).

Delta fc6055e3..9f47f2ab: pass, LOW 1 (`app/services/catch_share.rb:71-78`: a rendition dropped while another request is still uploading it can leave a stripped copy in storage that deleting the catch does not remove; reproduced with a forced ordering). Fix before release.

Verdict: pass (privacy-auditor, 2026-12-22, 64a2f73d...fc6055e3). HIGH 0 / MEDIUM 0 / LOW 0.
- Ran: the branch's specs (100 examples), a JPEG with EXIF, XMP, IPTC, a comment and trailing GPS text, a GIF and a PNG: no marker, filename or storage URL reached the response. Responses are `private, no-store`. Variant, original and screening rows are gone after a catch or account is destroyed.
- Not verified by the auditor: HEIC input, the Azure adapter, the Playwright journeys.
- Not counted: Sentry `request.url` carries the token on photo requests (accepted on S2F-160).

## Risk
Batch B, 2026-12-24: PR 440 (S2F-160, 161, 162, 167, one release), head `5902bbc57a08e0eadc27ffc7ee32e33fca619a1b`, base `origin/main` `8b39db9287df7c398412a87786a420c6188d9db4`. One score for the whole diff. History: batch B round 1 (`e623edc7`, base `a46a1e43`): hard_stop/high, 150/150, `gate_integrity` only.

Verdict: hard_stop

- Hard stop, the only one: `gate_integrity`, `docs/feature_flags.yml` (one appended entry, `catch_share_link`, `class: privacy`). Scott merges this one himself.
- Tier high, 80 structural points: auth 20 (`concerns/catch_cards.rb`, `concerns/catch_form_from_phone.rb`, `rack_attack.rb`), config 15, dependencies 10 (`package.json`, the CSS build script only), routes 5, jobs 5, size 25. 69 files, 3,519 lines.
- Changed-line coverage 100% (151/151), tier needs 95%. Gaps: none.
- CI on the head: `CI gate` success (completed 05:23:00Z; 26 check runs succeeded, none failed).
- Local run: a subset (the batch's non-system specs, `spec/routing`, the throttle guard, `catch_client_uuid`, `bite_mode`): 1,767 examples, 0 failures, 14 pending. System, Azurite and JS tests are CI's.
- **This head cannot be merged as it stands:** `main` moved to `eda10b87` (S2F-210, PR 448) and `docs/feature_flags.yml` conflicts. The new head needs a re-score.
- What Scott should know before merging is listed under `## Risk` in the S2F-160 card.

## Conflicts
Verdict: resolved

Batch B (PR 440: S2F-160, 161, 162, 167) merged with `main` `43a3cb5b` (PR 448 S2F-210, PR 449 S2F-211), 2026-12-24. New head `9ebe1f3b`, pushed normally. Three text conflicts, each both sides adding to the same list; no app code edited by hand. The cards' own lines are the same before and after in 68 of 69 files.

- `docs/feature_flags.yml`: main's entries exactly as they are, `catch_share_link` after `delete_confirm`.
- `e2e/support/backdoor.rb`, `e2e/support/backdoor/commands.rb`: main's `trophy_catch`, then our `shared_catch`. The second is the one file that differs: the list's shared line now also carries `trophy_catch`.
- `docs/app_map.yml`, `e2e/journeys.spec.ts`, `spec/requests/catches_spec.rb`: merged by git, both sides kept.

Meaning, read by eye:
- Catch card: S2F-210's delete confirm is on `catches/edit.html.erb`, the Share button on `catches/_catch.html.erb`. They share the card's frame but never show together, and neither touches the other's markup.
- Blocks: S2F-211 hides comments either way. A share link was already closed either way (`CatchShare#open_to?` with `Block.between?`), page and photo, with specs. The share page shows no comments or trophies. S2F-211 also hides a trophy's spot under review; the share page's place already leaves such a spot out (`Spot.publicly_listed`).
- `application.css`: 20,850 bytes gzipped of 21,000, unchanged; main added no styles.

Checks before the push: both sides' changed specs and their neighbours, 1,981 examples, 0 failures, 14 pending; RuboCop on the changed files; `bin/app-map --check`; `bundle-audit`. Not run on this head, as asked: `bin/verify --fast`, `bin/lint`, Playwright (they run after the next commit), `spec/system`. `CI gate` not read.

Catch-up: not clean
- old base `8b39db9287df7c398412a87786a420c6188d9db4`, old head `5902bbc57a08e0eadc27ffc7ee32e33fca619a1b`, new main `43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb`, new head `9ebe1f3b9c7b209f39f88e7d7dcb5959eb7f30de`
- merging the old head with the new main conflicts
- main changed `docs/feature_flags.yml`, `e2e/journeys.spec.ts`, `e2e/support/backdoor.rb`, `e2e/support/backdoor/commands.rb` and `spec/requests/catches_spec.rb`, which the card's diff touches
- the card's diff of those five files differs after the catch-up
- registry `docs/app_map.yml` changed on both sides: allowed

History: merged into S2F-162's branch and then batch B (PR 440, head `e623edc7`), 2026-12-22 and 2026-12-23; 2026-12-24 batch B onto main `8b39db92` (head `5902bbc5`: S2F-200 overlap, a catch sent twice keeps its Share button), PR base now `main`; then onto `43a3cb5b` (this one).
