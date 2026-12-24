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
Round 1, 2026-12-22, app code of `9f47f2ab`. QA then pushed `184bafe3` (specs only): risk needs scoring on that head.

Verdict: pass. Not a merge signal: `CI gate` was green on `9f47f2ab`, still running on `184bafe3` at hand-off.

| # | Result | Evidence |
| --- | --- | --- |
| 1 photo and preview | pass | `catch_share_photos_spec.rb` "serves a screened photo as a JPEG", "the preview image is the share photo URL"; e2e "the page and its preview show the screened photo", phone and desktop. By hand: a 1600x1200 JPEG arrives at 1200 px wide; a 1:3 tall photo fits and causes no sideways scroll at either width; it loads with the iOS app's user agent and for another signed-in member |
| 2 only screened photos | pass | the named examples. By hand: a photo the moderation stub flagged was a 404 at once and after its `flagged` verdict, page still 200. New spec: the real screening job files a report (whole link 404); after an admin allows it the page opens, the photo stays hidden |
| 3 every rule, each request | pass | "answers 404 when ..." per case; e2e "turning the catch private kills the photo URL". By hand: Back in a browser that had shown the photo gives the 404 page. New spec: the flag's real values (unset, admins, off) |
| 4 no storage URL, name or metadata | pass | "links to no storage URL", "names the file catch.jpg", "serves no metadata ...". By hand: uploaded "Honeyhole dock.jpg" with EXIF and GPS; none of it in the served bytes, and the page's only photo request was `/c/<token>/photo` |
| 5 headers and limit | pass | header and throttle specs. By hand: same headers with doubled slashes, a trailing slash and a Range request; of 124 mixed page and photo requests in a minute, 120 were 200 and 4 were 429 |

- New specs, both in `spec/requests/catch_share_photos_spec.rb`. Each failed with its rule broken (a flagged photo let through; the flag ignored).
- Ran: the card's four main spec files, 106 examples, on the real clock and under `utc-midnight`, `month-end`, `year-end`, `leap-day`; e2e `-g "shared.catch"` 16 passed; `bin/verify --fast` pass (2,849 examples, 0 failures, 64 pending). No file of the diff is in `config/mutation.yml`.
- `bin/spec-for`: its non-browser specs are the ones in `--fast`. Its 7 system specs could not start here (ChromeDriver and Chrome versions differ); CI ran them green on `9f47f2ab`.
- Cosmetic, not blocking: the transparent parts of a PNG come out black.
- Not tested by QA: HEIC and the Azure adapter (CI's Azurite job covers them), a real chat app's preview, the iOS app itself.
- Screenshots (seeded data, drawn picture): `/mnt/project-files/catch-share-link/share-page-photo-phone.png`, `share-page-photo-desktop.png`.

**Batch B (2026-12-23), PR 440, head `baa0a02e787db3930408bdd54256a183d6a41581`: pass.** The four cards (S2F-160, 161, 162, 167) tested together in the running app. No tests added, nothing pushed.
- A 1600x1200 JPEG with GPS, camera name and description, uploaded through the edit form as "Honeyhole dock.jpg": served as `catch.jpg`, 1200 px wide, with none of that in the bytes or headers. The preview tags point at `/c/<token>/photo`; title and description name no spot.
- The photo address closed with the page in every case listed on S2F-160's card. A flagged photo is a 404 while the page stays open.
- Setup: four servers on one scratch database (flag on, admins, off, and PR 437's head `aee1f63f`), Chromium at 1280 px and as a Pixel 7, light and dark, all four combinations. The analytics tag was switched on with a local stand-in for Google's script.
- Flag off: on 11 pages (feeds, catch pages, logbook, shared list, blog, FAQ, agentic flow), web and iOS user agent, the HTML and the picture match PR 437's, apart from security tokens, "minutes ago" text and the spec file count on the agentic flow page. With the flag on only the Share button and the photo line differ.
- Ran: this batch's 18 spec targets, 1,632 examples, 0 failures on the real clock and under each of `utc-midnight`, `month-end`, `year-end`, `leap-day`; the named journeys and pages, 40 passed; `bin/verify --fast` pass (4,459 examples, 0 failures, 64 pending; 217 JS tests). `bin/spec-for` was only listed: its non-browser specs are in `--fast`, its 15 `spec/system` files were not run here. No file in `config/mutation.yml` is touched.
- Not a merge signal: `CI gate` is red on this head. The one failed test is the mobile trips journey, with the same error as on two other branches (runs 51217085448, 51205902394). iOS UI was still running.
- Not tested: the real iOS app and a real share sheet, Safari, Firefox, Google's real script, previews in real chat apps, `pct:25`. Screenshots: `/tmp/qabb/shots/` (temporary).

## Visual
Round 1, 2026-12-22, head `f66c1f39` against its base `64a2f73d` (S2F-160), not main.

Verdict: pass

Viewports: desktop (1280) and phone (Pixel 7, 412). Default page list plus the card's own pages, one server at a time on one port and one scratch database, flag `catch_share_link` on. The card's pages were compared with zero tolerance, light and dark, two runs. Drawn photos, not real ones.

| Page | Class | What changed |
| --- | --- | --- |
| `/c/<token>`, screened photo | intended | Criterion 1 "the page shows the photo". Landscape, a 9:16 phone photo and a 240 px small photo, each both widths and themes. It sits centred between the angler's name and the facts, rounded like the facts box. The phone photo was stored sideways with an EXIF rotation and shows upright. Phone: 330 x 587; desktop: 284 x 504, so the height limit holds. The small one is not blown up. No sideways scroll |
| `/c/<token>`, unscreened photo, no photo, closed link (404) | no difference | criterion 2: the page still works without the photo |
| Default pages, logbook, catch pages, posts, feed | no difference, or noise below | |

Noise: `/profiles` on the phone in one run of two (the angler order depends on the login). On the angler's own profile (phone, light) the edges of the "4.3 lb" text over a trophy photo, 1,259 pixels, same words in the same place, trophy code untouched. "2 minutes ago" on posts in the first pass; repeated with fixed dates, gone.

Not checked: Safari, the iOS app, a real chat preview, a PNG with transparency (QA noted black there).

Screenshots: `tmp/visual/S2F-161/` in the main checkout (`{desktop,mobile}-share-{land,port,small,pending}-{light,dark}.png`).

## Privacy
Delta 9f47f2ab..f66c1f39: pass, 0/0/0. The orphaned rendition is closed (four forced orderings, 0 files left).

Delta fc6055e3..9f47f2ab: pass, LOW 1 (`app/services/catch_share.rb:71-78`: a rendition dropped while another request is still uploading it can leave a stripped copy in storage that deleting the catch does not remove; reproduced with a forced ordering). Fix before release.

Verdict: pass (privacy-auditor, 2026-12-22, 64a2f73d...fc6055e3). HIGH 0 / MEDIUM 0 / LOW 0.
- Ran: the branch's specs (100 examples), a JPEG with EXIF, XMP, IPTC, a comment and trailing GPS text, a GIF and a PNG: no marker, filename or storage URL reached the response. Responses are `private, no-store`. Variant, original and screening rows are gone after a catch or account is destroyed.
- Not verified by the auditor: HEIC input, the Azure adapter, the Playwright journeys.
- Not counted: Sentry `request.url` carries the token on photo requests (accepted on S2F-160).

## Risk
Batch B, 2026-12-23: PR 440 (S2F-160, 161, 162, 167, one release), head `e623edc702200d3534ae75499a6b89cf253df599`, base PR 437's head `a46a1e437d29a0fedd8daa28717efb287cad6673`. One score for the whole diff. No earlier rounds.

Verdict: hard_stop

- Hard stop, the only one: `gate_integrity`, `docs/feature_flags.yml` (one appended entry, `catch_share_link`, `class: privacy`). Scott merges this one himself.
- Tier high, 80 structural points: auth 20 (`concerns/catch_cards.rb`, `rack_attack.rb`), config 15, dependencies 10 (`package.json`, the CSS build script only), routes 5, jobs 5, size 25. 67 files, 3,499 lines.
- Changed-line coverage 100% (150/150), tier needs 95%. Gaps: none.
- CI on the head: `CI gate` success (26 check runs succeeded, none failed).
- Local run: a subset (the batch's non-system specs, `spec/routing`, the throttle guard): 1,655 examples, 0 failures, 14 pending. System, Azurite and JS tests are CI's.
- Re-score after PR 437 merges and PR 440 moves to `main`, if the head changes.
- What Scott should know before merging is listed under `## Risk` in the S2F-160 card.

## Conflicts
Verdict: resolved

Batch B (PR 440: S2F-160, 161, 162, 167) merged with `main` `8b39db92`, 2026-12-24. New head `5902bbc5` (merge `4db4ead3` plus one fix commit), pushed normally; the PR's base is now `main`. This card's lines are unchanged.

The branch was stacked on PR 437's branch, whose four cards are on main as squash merges. Git's own merge therefore showed 10 conflicts, 9 of them false. The merge was redone from the stack base `a46a1e43`, so main's version of those cards' lines is used as it is. The diff against main holds only the four share cards (67 files) plus the fix (2 more files).

- `app/controllers/catches_controller.rb` (the one real conflict): S2F-200 added `include CatchFormFromPhone`, S2F-162 `include CatchCards`. Both apply. Together the class was 101 lines (limit 100), so `CatchFormFromPhone`, which now calls `CatchCards`, includes it.
- `app/controllers/concerns/catch_form_from_phone.rb` (S2F-200, no text conflict): a catch sent twice came back without its Share button. It now answers with `respond_with_saved_cards`, as create, update and destroy do. New example in `spec/requests/catch_client_uuid_spec.rb`, seen failing first.
- `application.css` budget: main still has 21,100, ours stays 21,000; the built file is 20,850 bytes gzipped.
- rubocop:disable reasons: the four cards add no disable; RuboCop passes on the changed files.
- `config/routes.rb`, `spec/support/route_access.rb`, `e2e/route_coverage.yml`, both routing sweeps (Sentry test route) and `docs/app_map.yml`: merged by git, both sides' entries kept. `docs/feature_flags.yml`: main's, plus `catch_share_link` (off).

Checks: before the push, the changed specs and their neighbours (2,119 examples, 0 failures, 14 pending), the catch and share specs again on the final code (384, 0 failures), `bin/app-map --check` and `bundle-audit`. After it, `bin/verify --fast` (4,182 examples, 0 failures, 64 pending; 204 JS tests), `bin/lint`, and Playwright on the share, catch, admin, Skipper, blog and gate tests (106 passed, 1 skipped; local Chromium 1243, not CI's 1259). Not run: `spec/system`. `CI gate` on this head not read.

Catch-up: not clean
- old base `a46a1e437d29a0fedd8daa28717efb287cad6673`, old head `e623edc702200d3534ae75499a6b89cf253df599`, new main `8b39db9287df7c398412a87786a420c6188d9db4`, new head `5902bbc57a08e0eadc27ffc7ee32e33fca619a1b`
- merging the old head with the new main conflicts
- main changed `app/controllers/catches_controller.rb`, `config/routes.rb`, `e2e/journeys.spec.ts`, `e2e/route_coverage.yml`, `spec/requests/azure_storage_flow_spec.rb`, `spec/requests/catches_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb`, `spec/routing/native_variant_sweep_spec.rb` and `spec/support/route_access.rb`, which the card's diff touches
- the card's diff of `app/controllers/catches_controller.rb`, `app/controllers/concerns/catch_cards.rb`, `app/controllers/concerns/catch_form_from_phone.rb`, `e2e/journeys.spec.ts`, `spec/requests/catch_client_uuid_spec.rb` and `spec/requests/catches_spec.rb` differs after the catch-up
- registry `docs/app_map.yml` changed on both sides: allowed

History: merged into S2F-162's branch and then batch B (PR 440, head `e623edc7`), 2026-12-22 and 2026-12-23; 2026-12-24 batch B onto main (this one).
