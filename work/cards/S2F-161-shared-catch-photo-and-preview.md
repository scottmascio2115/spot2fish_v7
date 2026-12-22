---
id: S2F-161
title: A shared catch link previews and shows the fish photo once the photo has passed screening
status: in_checks        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/413, head `9f47f2abe72b7b83f7385fa384be2df54fbead94`. Base is `card/S2F-160-public-catch-share-page`: do not merge before PR 408, then retarget to `main`. Workflows here do not list the `edited` event, so retargeting alone starts no CI run; the catch-up merge push will.

**Quick checks (2026-12-22, this worktree, on the head)**
- Passed: `bin/verify --fast` (2,847 examples, 0 failures, 64 pending), `bin/lint`, `bin/app-map --check`, `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (20/20 lines, 10/10 arms; the last two against the S2F-160 branch), brakeman (0 warnings; run on `fc6055e3`, not again).
- `catch_share_photos_spec`, `catch_shares_spec`, `catch_share_throttle_spec` and `catch_share_spec` passed under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `bin/e2e e2e/pages.spec.ts e2e/journeys.spec.ts -g "shared.catch"`: 16 passed, desktop and mobile, run from a copy of the script with its own ports.
- `azure_storage_flow_spec.rb`: 14 passed against a local Azurite, with a HEIC decoder this machine lacks unpacked to a temporary folder. In `bin/verify --fast` those examples are skipped; the `storage-azurite` workflow runs them.

**CI gate**: green on `fc6055e3` (read by the reviewer). Running on `9f47f2ab` at hand-off, not waited for.

**The reviewer's optional items (round 1)**
1. Done. `CatchShare#photo_jpeg` makes a lost rendition again: when its file is missing and the original exists, it drops the row and rebuilds, once per request. Original gone: 404, row left alone.
2. Done. `development.rb` uses mini_magick; `spec/config/development_environment_spec.rb` boots development and checks it.
3. Done, in `CatchShare#photo` instead of the controller's rescue: a type no JPEG can be made from counts as no photo. So the photo address is the empty 404, and the page and preview leave the photo out too. A test holds that every type members may upload is still shown.
4. Done. The comment is corrected.

Red first for these (commit `2128b4a0`):
- "is made again after the storage failed on the first request": expected 200, got 404
- "is tried once per request, then a 404": `upload` expected 1 time, received 0 times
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
5. If two people open a brand-new photo at the same moment, the second request may find the row before its file and make the JPEG again. Both should get the photo; an unused stripped copy could stay in storage. Not tested.
6. `strip` also drops the colour profile, so wide-gamut phone photos may look slightly different.
7. The privacy audit passed on `fc6055e3`; it has not read the two commits after it.

## Review

Verdict: approve (round 2, 2026-12-22, head `9f47f2abe72b7b83f7385fa384be2df54fbead94`, delta `fc6055e3..9f47f2ab`)

History: round 1 approved `fc6055e3` with 4 optional items; all 4 are done in this delta.

`CI gate`: success on this exact head, read 14:15Z. 0 blocking findings.

Checked in a scratch copy with its own database: 105 examples of the card's specs and the new development spec, 0 failures. Four mutations each failed at least one example: no `variable?` check, no check that the original exists, no drop of the broken row, no `strip`. The HEIC example ran and passed in the `Storage specs (Azurite)` job, lost original included.

Judgements:
- Changed test expectations: accepted, not loosened. A lost rendition whose original exists now gives the photo (criterion 1); a lost original is still a 404, and a new example holds one rebuild attempt per request.
- `InvariableError` handled in `CatchShare#photo`: accepted, better than the rescue, because the page and preview leave the photo out too. Every type a member may upload is still shown (tested).
- The race, run with real threads, a 150 ms upload delay and purge jobs live (25 photos per case):
  - Two requests: all 50 got the photo, at the same moment and 50 ms apart. The old code gave one of the two a 404 every time.
  - Four at the same moment: 42 of 100 got a 404 (old code: 75). Four, 100 ms apart: 1 of 100 (old: 35). So the developer's "both should get the photo" holds for two, not for a burst.
  - No wrong, cut-off or unstripped image and no 500. One row was left each time and every later request got the photo.
  - No loop: one rebuild per request by construction. A request can drop a rendition another is still uploading, so a burst can redo work; it settles when the burst ends, and the 120-a-minute limit per address applies.

Optional (not blocking):
1. `app/services/catch_share.rb:78`: a rendition dropped while its upload is still running can leave a file with no row, which deleting the catch or account will not remove. It is stripped, has a random key and no page links to it. Making the rendition under a lock on the photo's blob would end this and the burst 404s.

Outside this review: the privacy audit read `fc6055e3`, not this delta. The delta adds no new data to a response, but whether to re-run it is the orchestrator's call.

Review-only principles (whole card): 1 ok (metadata stripped, tested), 2 n/a, 3 n/a (no check disabled), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (the storage stubs only simulate an outage), 10 ok (blocks and reports re-asked per request), 11 ok (journey runs at desktop and phone width; no system spec), 12 ok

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

## Privacy
Delta fc6055e3..9f47f2ab: pass, LOW 1 (`app/services/catch_share.rb:71-78`: a rendition dropped while another request is still uploading it can leave a stripped copy in storage that deleting the catch does not remove; reproduced with a forced ordering). Fix before release.

Verdict: pass (privacy-auditor, 2026-12-22, 64a2f73d...fc6055e3). HIGH 0 / MEDIUM 0 / LOW 0.
- Ran: the branch's specs (100 examples), a JPEG with EXIF, XMP, IPTC, a comment and trailing GPS text, a GIF and a PNG: no marker, filename or storage URL reached the response. Responses are `private, no-store`. Variant, original and screening rows are gone after a catch or account is destroyed.
- Not verified by the auditor: HEIC input, the Azure adapter, the Playwright journeys.
- Not counted: Sentry `request.url` carries the token on photo requests (accepted on S2F-160).
