---
id: S2F-161
title: A shared catch link previews and shows the fish photo once the photo has passed screening
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
pr: null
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
