---
id: S2F-167
title: A share link pasted into a post stores nothing about the catch, and opening one from the app never reports its address to analytics
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-167-share-links-leave-no-copy-in-posts-or-analytics
depends_on: [S2F-160]
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-161, S2F-162]   # catch_share.rb and the "share" journeys in e2e/journeys.spec.ts
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 412
---

## Why
S2F-160's privacy audit found two LOW leaks that become real once S2F-162 hands out links.
A `/c/` link pasted into a post is unfurled, so the catch's title, date and city stay on the post
after the catch turns private. A Turbo visit into `/c/` from an app page with analytics loaded can
report the link's token. This card closes both first.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. When an angler posts a shared-catch link, the post keeps no title, description or image from the share page, whether or not the catch is public at the time. The same holds when the pasted address redirects to a share link. Other web links, including another site's `/c/` pages, still get their preview.
   Verify: integration: `spec/requests/posts_spec.rb` "does not enqueue unfurling for a shared-catch link" · unit: `spec/jobs/unfurl_link_job_spec.rb` "never fetches a shared-catch link", "stores nothing when a link redirects to a shared catch", "still unfurls another site's /c/ page"; `spec/services/catch_share_spec.rb` "link? knows a share link by its signed token, on any host, with a trailing slash, suffix or query"
2. That post shows a link card reading "A catch shared on Spot2fish" straight away, never "Loading preview…", and names nothing about the catch. Tapping it opens the share page in its own tab. After the catch turns private the card reads the same and opens the 404 page.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch: a link pasted into a post shows a plain card and keeps nothing" · integration: `spec/requests/posts_spec.rb` "shows a plain card for a shared-catch link", "does not subscribe a shared-catch link to preview updates"
3. A Turbo visit from an app page to a working share link is a full page load, so scripts loaded by the app page are gone when the share page's address appears.
   Verify: e2e: `e2e/journeys.spec.ts` "shared catch: a Turbo visit into the page is a full page load" · integration: `spec/requests/catch_shares_spec.rb` "asks Turbo for a full page load on 200 and 404"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- `CatchShare.link?(url)`: true when the URL's path is `/c/<token>` and the token's signature verifies for the `:catch_share` purpose. Verify only; do not load the catch, so a private or deleted catch still counts. Do not compare hosts: the app answers on several. An unparseable URL is false.
- One predicate on `Post` (a web link that is not a share link) decides all three: `PostsController` enqueues, `UnfurlLinkJob#unfurlable?` proceeds, and `posts/_post` and `posts/_link` wait for a preview. The job also stores nothing when `CatchShare.link?(page.url)` is true for the final URL after redirects.
- The card is the existing `m3-post-card__link-card` link with the fixed title above, no description or image, and keeps `target="_blank"` and its `rel`. No lookup of the catch, so no query.
- Add `<meta name="turbo-visit-control" content="reload">` to the head from `catch_shares/_private_address`, so the page and its 404 both carry it. Keep `turbo-root` and `skip_analytics`.
- The meta tag does not cover a dead link: Turbo renders an error answer in the same document and changes the address without checking the tag. So no page may link to `/c/` with a Turbo link: use `target="_blank"` or `data-turbo="false"`. The post card is the only in-app link.
- No flag: these are guards and must hold even when `catch_share_link` is off. No edit to `docs/feature_flags.yml`.
- Judge: `CatchShare.link?` must also recognise the other spellings that open the page: repeated slashes (`//c/<token>` and `/c//<token>`, both noted in S2F-160's review) and a percent-encoded token. Cover them in the `link?` unit example.
- Judge: the post card is not the only in-app link. `linkify` also turns an address typed in a post's text or a comment into a link. Those already open with `target="_blank"` and store no preview, so they need no change; keep that `target`.
- Judge: `flag: none` is accepted as an exception to the flag guardrail, as for S2F-166: a flag starting off would leave the leak open, and nobody sees the new card until S2F-162 hands out links.

## Out of scope
- The Share button (S2F-162).
- A live preview of the catch inside the post.
- A post whose link redirects to a share link keeps showing "Loading preview…", as any link that fails to load does today.
- Links pasted into other apps: their previews are their own copies.

## Notes for the developer
- Files: `app/services/catch_share.rb`, `app/models/post.rb`, `app/controllers/posts_controller.rb`, `app/jobs/unfurl_link_job.rb`, `app/views/posts/_link.html.erb`, `app/views/posts/_post.html.erb`, `app/views/catch_shares/_private_address.html.erb`, `docs/app_map.yml` (notes).
- S2F-160's e2e backdoor command `shared_catch` sets up the catch. For criterion 3, set a marker on `window` in an app page, call `Turbo.visit` with the link, and expect the marker to be gone.
- Never log the pasted URL or the token.
- Invariants: spot privacy, N+1 (prosopite; the predicate runs per post in the feed), feed seed/anchor and order unchanged.
- No clean-up of old posts: no page hands out a link before S2F-162.

## Log
- 2026-12-22 refiner: created from the two LOW findings in S2F-160's `## Privacy`
- 2026-12-22 judge: approve (gate 1 round 1): 3 observable criteria with Verify paths, no migration, no hard stop, both audit findings covered; Turbo's source confirms the reload happens before the address changes, and that error pages skip the tag. Judge added three design lines (other link spellings, linkified text, flag exception). Development waits for S2F-160 to merge
- 2026-12-22 developer: built, PR 412, head 351ca27e, stacked on S2F-160's branch (PR 408 merges first, then retarget to main)
- 2026-12-22 reviewer: approve (round 1), head 351ca27e, 0 blocking findings; CI gate still running at 13:21Z, must be green before merge
- 2026-12-22 developer: photo address and `URI::Error` fixed after review and audit, head b115cbe5, pushed; CI gate running, review approved 351ca27e only
- 2026-12-22 reviewer: approve (round 2), head b115cbe5, 0 blocking findings; CI gate success on that head
- 2026-12-22 qa: pass (round 1), 3 of 3 criteria on `b115cbe5`; specs-only commit pushed, new head `78af5e1d`, `CI gate` queued, risk to be scored on it
- 2026-12-22 visual-reviewer: pass (round 1) on `78af5e1d` against `64a2f73d`: only the link card's title changes, desktop and phone, light and dark; no breakage
- 2026-12-23 conflict-resolver: PR 412 head `78af5e1d` merged as `ba697779` into `card/S2F-160-161-162-167-batch` (head `3787444d`, on batch A `aee1f63f`); no conflicts; quick checks and journeys pass; original branch untouched
- 2026-12-23 reviewer: changes in batch B (PR 440, head `baa0a02e`), 1 finding: `CI gate` red from the known trips date bug on phones (S2F-185) and iOS UI without a result; code approved, no edit needed
- 2026-12-23 qa: pass (batch B) on PR 440 head `baa0a02e`: the four cards together in the running app, desktop and phone, light and dark; no tests added; `CI gate` red only on the known mobile trips journey, iOS UI still running
- 2026-12-23 conflict-resolver: batch B (PR 440) caught up with batch A `a46a1e43` and main `a290526f` (PR 438): head `e623edc7`; one conflict, `spec/services/personal_bests/change_spec.rb`, both sides' examples kept; `application.css` limit back to 21,000 (it is 20,853); quick checks and journeys pass, trips included; catch-up not clean
- 2026-12-23 reviewer: approve in batch B (PR 440, round 2, head `e623edc7`), 0 findings: `CI gate` green with iOS UI; catch-up with main `a290526f` leaves this card's lines unchanged
- 2026-12-23 risk-scorer: batch B (PR 440, head `e623edc7`, base `a46a1e43`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 150/150, 0 gaps, `CI gate` success; for Scott to merge, after PR 437
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `8b39db92`, head `5902bbc5` pushed, PR base now `main`. One real conflict (`app/controllers/catches_controller.rb`); a catch sent twice (S2F-200) keeps its Share button. Catch-up not clean; quick checks and mapped browser tests passed.
- 2026-12-24 reviewer: approve in batch B (PR 440, round 3, head `5902bbc5` on main `8b39db92`), 0 findings, `CI gate` green; no unscrubbed copy through a share link; `main` has moved to `eda10b87` and conflicts in `docs/feature_flags.yml`, so one more catch-up is needed
- 2026-12-24 qa: pass (round 3) in batch B (PR 440, head `5902bbc5` on main `8b39db92`), flag on, admins and off; a public catch sent twice keeps its Share button. Main has moved to `eda10b87`, so a new head follows
- 2026-12-24 risk-scorer: batch B (PR 440, head `5902bbc5`, main `8b39db92`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 151/151, 0 gaps, `CI gate` success; `main` is now `eda10b87` and conflicts, so the next head needs a re-score
- 2026-12-24 visual: batch B pass (round 1) at `5902bbc5` (PR 440) against main `8b39db92`: flag off nothing changed, blog pages included; a post with a share link shows the plain card; desktop and phone, light and dark
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `43a3cb5b` (S2F-210, S2F-211), head `9ebe1f3b` pushed. Three list conflicts, both sides kept; block rules and the catch card agree. Catch-up not clean; specs, app map and `bundle-audit` passed, slower checks after the next commit.
- 2026-12-24 reviewer: approve in batch B (PR 440, round 4, head `a7aedb57` on main `43a3cb5b`), 0 findings, `CI gate` green; S2F-169's flag paths, folded in, still need Scott's yes
- 2026-12-24 reviewer: batch B (PR 440) `Diff identity: same` on `c6ecf496` (main `1ff45dca`), approve kept; `CI gate` still running when read (08:20Z)
- 2026-12-24 qa: pass (round 4) in batch B (PR 440, head `c6ecf496` on main `1ff45dca`), flag on, admins and off; deleting a shared catch with the question on, blocks, and the photo during and after a location scrub all as they should be
- 2026-12-24 risk-scorer: batch B final (PR 440, head `c6ecf496`, main `1ff45dca`): hard_stop/high (`gate_integrity`, the appended flag entry only), changed lines 153/153, 0 gaps, `CI gate` success; for Scott to merge
- 2026-12-24 visual: batch B pass (round 2) at `c6ecf496` (PR 440) against main `1ff45dca`: flags off nothing changed; a post with a share link shows the plain card; desktop and phone, light and dark
- 2026-12-24 release-watcher: **not released**. `CI gate` on `main` (`dd84b2cd`) failed at about 15:40Z only because iOS UI got no macOS runner (two attempts). Production stays on v300 (`1b987bb3`). Fix idea I-152; needs Scott to re-run iOS UI, then `CI gate`
- 2026-12-24 release-watcher: **released** as v302 (21:51:59Z, `a2e98804`, with PRs 455 and 446); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51673443433), Sentry watch healthy to 22:23:36Z (weak evidence: no error event since 12-17). Flag `catch_share_link` left off

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/412, head `b115cbe5b45731dbf638cb11db82403a30936b9f`, base `card/S2F-160-public-catch-share-page`. Must not merge before PR 408; retarget to `main` then.

**After the review and the audit (2026-12-22), `351ca27e..b115cbe5`**
1. Privacy item 2: `LINK_PATH` also matches `/c/<token>/photo`, with a trailing slash, repeated slashes, a query, a format suffix (S2F-161's route accepts one) or a percent-encoded token. Any other extra segment is still false. A post with that address gets the fixed card and is not fetched.
2. Review, first optional item: `link?` rescues `URI::Error`, so `mailto:x` is false instead of raising.
3. Not changed: Privacy item 1 (outbound-click measurement; to check before the flag goes past admins) and the review's dot-segment note.
- Red first (commit `83ae362c`): `link? knows a share link`: `.../photo` was not true; `link? is false for any other address`: `URI::InvalidComponentError: unrecognised opaque part for mailtoURL: x`; `posts_spec` "shows the same plain card for the address of the catch's photo, and never fetches it": `expected not to enqueue at least 1 jobs, but enqueued 1`.
- Passed on `b115cbe5`: `bin/verify --fast` (3,030 examples, 0 failures, 63 pending; 161 JS tests), `bin/lint`, changed-lines coverage (12/12 lines, 11/11 arms), the card's five spec files (119 examples), the two edited spec files under all four `SPEC_CLOCK` values, and `bin/e2e e2e/journeys.spec.ts e2e/pages.spec.ts -g "shared.catch"` (15 passed).
- `CI gate` on `b115cbe5`: started by the push, not waited for.
- `/c/<token>/photo` has no route on this branch, so no test here opens it. Once both cards are together, adding it to "opens at every spelling of the address that CatchShare.link? knows" would tie the two.

**Quick checks on `351ca27e` (2026-12-22)**
- `bin/verify --fast`: passed (3,029 examples, 0 failures, 63 pending; the pending ones I saw need Azurite, which is not running here; 161 JS tests).
- Passed: `bin/lint`, `bin/rubocop`, `bin/app-map --check`, `bin/tests-accompany-code`, brakeman (0 warnings), `bin/changed-lines-coverage --only ruby` against the base branch (12/12 lines, 11/11 arms).
- The five spec files with new examples passed under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `bin/e2e e2e/journeys.spec.ts e2e/pages.spec.ts -g "shared.catch|social: link post" --repeat-each=2`: 32 passed on the head, desktop and mobile. Run from a copy of `bin/e2e` with its own ports, because the script fixes the stub port at 4010.

**CI gate** on `351ca27e`: still running at that hand-off. The workflows have no base-branch filter, so they run on this stacked PR.

**Red first** (commit `0cf58276`)
- `bin/rspec spec/services/catch_share_spec.rb` (3 `link?` examples): `NoMethodError: undefined method 'link?' for class CatchShare`
- `bin/rspec spec/models/post_spec.rb`: `expected #<Post ...> to respond to `previewable_link?``
- `bin/rspec spec/jobs/unfurl_link_job_spec.rb`: "never fetches": `expected: 0 times with any arguments, received: 1 time`; "stores nothing when a link redirects": the preview was stored and broadcast
- `bin/rspec spec/requests/posts_spec.rb`: "does not enqueue": `expected not to enqueue at least 1 jobs, but enqueued 2`; "plain card": `expected: "a" got: "div"`; "does not subscribe": the page included `turbo-cable-stream-source`; "never prints preview text": `got: "24 in walleye"`
- `bin/rspec spec/requests/catch_shares_spec.rb`: "asks Turbo for a full page load": `expected: ["reload"] got: []`; "opens at every spelling": `undefined method 'link?'`
- `bin/e2e e2e/journeys.spec.ts -g "shared.catch: a (link|Turbo)"`: plain card: `Expected: "A catch shared on Spot2fish"`, element not found; Turbo visit: `the visit was a full page load ... Received: true`
- Green from the start, so a guard: "still unfurls another site's /c/ page".
- Changed after the red run: both journeys now open `/feed` once after sign-in. `signedInPage` returns before the page's JavaScript has run, so the first `Turbo.visit` failed, and once on mobile the composer did not open. The older "social: link post" journey clicks the composer the same way and may be exposed to this; I left it alone.

**Files**: `app/services/catch_share.rb`, `app/models/post.rb`, `app/controllers/posts_controller.rb`, `app/jobs/unfurl_link_job.rb`, `app/views/posts/_link.html.erb`, `app/views/posts/_post.html.erb`, `app/views/catch_shares/_private_address.html.erb`, `app/views/layouts/_turbo_meta.html.erb`, `docs/app_map.yml` (notes), specs, `e2e/journeys.spec.ts`.

**For the reviewer**
1. The reload tag is printed by `layouts/_turbo_meta`, set from `_private_address`: the layouts have no general head slot, and `turbo-root` already works this way.
2. `Post#previewable_link?` is the one predicate for the enqueue, the job and both views. `posts/_link` also asks `CatchShare.link?` to choose the fixed card, so a title already stored on such a post is never shown.
3. `link?` ignores dot segments (`/x/../c/<token>`): a browser resolves them when the card is tapped, but the card does not recognise the address. By reading the code, our fetch sends the path as typed, which should be a 404 and so store nothing. I did not test it.
4. Nothing I added logs the pasted address or the token.

## Review

Verdict: approve

Round 2, head `b115cbe5b45731dbf638cb11db82403a30936b9f`, delta `351ca27e..b115cbe5`. `CI gate` on this head: success. No blocking findings.

History: round 1, approve on `351ca27e` (diff from `64a2f73d`), 0 findings. Its results still stand for the code the delta leaves alone: 12 injected faults each failed a spec, the journeys passed 42 of 42 on desktop and mobile, and dot-segment addresses answered 404 from a real Puma, so nothing is stored.

**The delta**: `LINK_PATH` also matches `/c/<token>/photo`; `link?` rescues `URI::Error`. Failing specs were committed first (`83ae362c`). `/photo` belongs to S2F-161, not to this card's criteria; accepted, because it is the same token and the same promise that a post keeps nothing.

**What I ran** (scratch copy, own database)
- The card's five spec files on this head: 119 examples, 0 failures.
- 4 faults, one at a time: `/photo` removed, a single slash only, any segment instead of `photo`, the old rescue. Each made at least one spec fail.
- A clean scratch merge with S2F-161 (`9f47f2ab`): the same specs plus S2F-161's photo spec, less `post_spec`: 145 examples, 0 failures.
- On that merge, 1,896 spellings asked of the app's own router and of `link?`, and 47 of them also sent as full requests for a public catch with a screened photo; those agreed with the router every time.

**Can it miss a spelling the photo route accepts?** None found: every spelling that opened the page or the photo was recognised. `/%70hoto`, `/Photo`, `/photo/x` and dot segments answer 404.

**Can it match an address that is not a share link?** Never without a valid signed catch token. It does say true for some addresses with a valid token that answer 404, all with a doubled or odd suffix (`/c/<token>.jpg.png`, `/c/<token>/photo.jpg.png`). Harmless: the post shows the fixed card and fetches nothing. The `.jpg.png` case without `/photo` was there in round 1. The pattern takes linear time on 32,000-character paths.

**Optional**
- When this card and S2F-161 are both on `main`, add the photo address to `spec/requests/catch_shares_spec.rb` "opens at every spelling of the address that CatchShare.link? knows", so a change to either is caught.
- A dot-segment link pasted into a post shows "Loading preview…" for good, like any link that fails to load.

Review-only principles: 1 ok, 2 n/a, 3 n/a (no disabled check), 4 n/a, 5 n/a, 6 ok (feed order untouched), 7 n/a, 8 n/a, 9 ok, 10 ok (the card shows nothing of the catch; the share page keeps its own block and report rules), 11 ok (journeys run at phone width; no new system spec), 12 ok

### Batch B, catch-up (2026-12-24)
Diff identity: same. Old `43a3cb5bf2f5ca5f630e6e55a4b47d9726047fdb..a7aedb570493c1e5d539309794489d2003bbda68`, new `1ff45dca9b6d050452b9a5566343c58056ef0077..c6ecf4964d3f91659c220a7ff6935299b089773e` (PR 440). `bin/catch-up-check`: clean, exit 0; the two diffs are byte for byte the same apart from `index` lines. Main brought 9 files, all under `work/`; the merge has no hand edits.
Verdict: approve, kept from round 4. `CI gate` was still running on the new head at 08:20Z; it must be `success` there before the merge. Scott's yes for S2F-169's flag paths and the `gate_integrity` stop stay open.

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
- This card's lines all survived; its merge had no conflict. The photo address of S2F-161 is recognised in the combined code, and the "link pasted into a post" journey passes on desktop and phone.
- New stylesheet: see S2F-162's Batch B note.

## QA
Verdict: pass

Round 4, 2026-12-24, in batch B (PR 440), head `c6ecf4964d3f91659c220a7ff6935299b089773e`, on main `1ff45dca`. Flag on unless said.
History: round 1 pass at b115cbe5 (QA pushed 78af5e1d, one spec); batch B pass at baa0a02e (2026-12-23) and 5902bbc5 (2026-12-24).

| # | Result | Evidence on this head |
| --- | --- | --- |
| 1 a post keeps nothing | pass | Named specs (post, preview job, `link?`); journey, both sizes |
| 2 plain card | pass | Named specs; journey "a link pasted into a post shows a plain card and keeps nothing", both sizes |
| 3 full page load | pass | Named spec; journey "a Turbo visit into the page is a full page load", both sizes |

These three were re-tested by specs and journeys only, not again by hand: the by-hand results of `baa0a02e` are carried over, as this card's lines have not changed since.

**The batch on this head**
- New on this head, by hand at both sizes: deleting a shared catch with `delete_confirm` on. "Delete this catch? This can't be undone." shows; Cancel leaves the link and photo working; OK removes the card, then page and photo are 404 and the stored file's record is gone. While it was deleted, 147 of 159 photo requests got 404 and 12 got the photo, none an error. With both flags off nothing is asked, and the link dies too.
- New: the photo while the real location scrub ran on a stored original with GPS. With the scrub held half way, four of four requests got an empty 404 with the right headers and the page stayed up; afterwards the photo loads again and the stored file has no GPS. With four visitors asking during 12 scrubs in a row (four such runs), every answer was the photo without GPS or a 404, none an error.
- A block closes the link and photo for the other member, whichever of the two set it. Flag off: no button, no wording, every link a 404.
- Setup: three servers on one scratch database (flag on, admins, off), Chromium 1259 at desktop size and as a Pixel 7. The 8 walks of the last round again, plus 6 new ones: all pass.
- Specs: every spec file the batch changes plus those of S2F-210, S2F-211 and the scrub jobs, 983 examples, 0 failures, 14 pending (they need Azurite; green in CI); the share, catch, block and preview specs at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day, 401 each, 0 failures; 22 JS tests. `bin/e2e`: the share, shared-catch, logbook, delete-confirm, trophy, social (block) and account deletion journeys, 48 passed, setup included.
- `CI gate` is success on this head, iOS UI included. `main` has since moved to `f7c7a08f`, which changes only files under `work/` and merges without conflict.
- Not run: `bin/verify --fast` and `bin/spec-for` on this head; `spec/system` (CI). Not tested: the real iOS app, a real share sheet, Safari, Firefox, Google's real script, previews in real chat apps, `pct:25`.
- No tests added, nothing pushed. Screenshots: `/tmp/qa440/shots/`.

## Visual
Batch B round 2, 2026-12-24. PR 440 (S2F-160, 161, 162, 167), head `c6ecf496`, baseline main `1ff45dca` (with S2F-210 and S2F-211). Same scratch database and port for both. Main was at `1b987bb3` when this was written, with only records added since.
History: round 1 (2026-12-22) pass at `78af5e1d`; batch B round 1 (2026-12-24) pass at `5902bbc5` against `8b39db92`.

Verdict: pass

**Flags off, against main** (desktop 1280, phone Pixel 7 412): nothing changed.
- Standard suite, one run, 23 pages at each width: 45 of 46 passed. The other is `/profiles` on the phone, noise: the order of the anglers is seeded from the sign-in time. `tmp/visual/batch-b-440-r2/suite-off-run1/`
- Compared again with no pixel difference allowed, light and dark: the blog, FAQ, fish and 404 pages, the logbook and seven catch pages, two edit pages, the Trophy Case and six trophy pages, the feed's Catches tab, two profiles. 136 of 136 passed.

**`catch_share_link` and `delete_confirm` on**, the signed-in pages of that list again: only the logbook and the pages of the catches that may be shared differ from main. The edit pages, trophy cards, the feed's Catches tab and the private and reported catches are identical. An angler's own profile differed only by its clock ("about 4 hours ago" became 5) and matches main captured at the same time.

**A post with a share link**, desktop and phone, light and dark, on its page and in the feed's Posts tab: captured again, and it still shows the plain card "A catch shared on Spot2fish" (criterion 2). Posts with an ordinary link, and one still loading, match main. The card does not depend on the flag.

Photos are drawn, not real ones. Not checked: Safari, the real iOS app, the real share sheet, a real chat preview.

Screenshots: `tmp/visual/batch-b-440-r2/share/{desktop,mobile}-{post-share,feed-posts}-{light,dark}.png`.

## Privacy
Re-checked 2026-12-24 at PR 440 head c6ecf496 on main 1ff45dca: **pass**, 0 new findings; the 2 earlier LOW ones stand (Google Analytics outbound clicks, Sentry token = I-133). Recorded by the orchestrator.

Delta 351ca27e..b115cbe5: pass. Finding 2 below is closed; finding 1 stays open for Scott to check.

Verdict: pass (privacy-auditor, 2026-12-22, 64a2f73d...351ca27e). HIGH 0 / MEDIUM 0 / LOW 2. Both S2F-160 findings are closed for working links; no test ran with real analytics loaded.
1. LOW `app/views/posts/_link.html.erb:22`, `app/helpers/posts_helper.rb:23`: if production uses Google Analytics 4 with outbound-click measurement, a tap on a share link on another host sends the link, token included. Unverified: the provider and its settings are unknown. To check before the flag goes past admins.
2. LOW `app/services/catch_share.rb:18`: `link?` does not recognise `/c/<token>/photo` (S2F-161), so a pasted photo address shows "Loading preview" for good. Nothing is copied today.

## Risk
Batch B, 2026-12-24, final: PR 440 (S2F-160, 161, 162, 167, one release), head `c6ecf4964d3f91659c220a7ff6935299b089773e`, scored against `main` `1ff45dca9b6d050452b9a5566343c58056ef0077`. One score for the whole diff. History: batch B round 1 (`e623edc7`): hard_stop/high, 150/150; round 2 (`5902bbc5`): hard_stop/high, 151/151; `gate_integrity` only both times.

Verdict: hard_stop

- Hard stop, the only one: `gate_integrity`, `docs/feature_flags.yml` (one entry, `catch_share_link`, `class: privacy`, appended at the end; 16 lines added, none edited or removed). Scott merges this one himself.
- Tier high, 80 structural points: auth 20 (`concerns/catch_cards.rb`, `concerns/catch_form_from_phone.rb`, `rack_attack.rb`), config 15, dependencies 10 (`package.json`, the CSS build script only), routes 5, jobs 5, size 25. 69 files, 3,565 lines.
- Changed-line coverage 100% (153/153), tier needs 95%. Gaps: none.
- CI on the head: `CI gate` success (completed 08:39:31Z, read 08:48Z; 26 check runs succeeded, none failed). PR 440 reads `clean`.
- Local run: a subset (the batch's non-system specs, `spec/routing`, `spec/lib`, the throttle guard, `catch_client_uuid`, `bite_mode`): 2,045 examples, 0 failures, 14 pending. One branch arm (`unfurl_link_job.rb:52`, no post) is not taken by that subset; CI's merged `RSpec` check passed. System, Azurite and JS tests are CI's.
- S2F-210's confirm step and the Share button: no clash. The confirm is only on the edit page's Delete, not on the catch card. A throwaway request spec with every flag on passed: deleting keeps Share on the card the PB moved to and makes the deleted catch's link a 404.
- `main` is now `f7c7a08f` (PR 458, records); the head needs no catch-up to merge.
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

## Release
- Merged: PR 440 (with PRs 408, 412, 413, 415; S2F-169 folded in), `dd84b2cd1e20642aa09921b2caafa152d1e3be59`, 2026-12-24T15:08:58Z, 20 seconds after PR 455 (`f390ae8c`).
- **Failed, never deployed.** Heroku at 15:40Z: still v300, commit `1b987bb3cc8cda39734710af5d2a2e19151c9dcf`; no release time.
- `CI gate` on `main`: failure, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577506. The one failed job is `XCUITest (app + dev server)` (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51611577587), "not acquired by Runner of type hosted", attempt 2. iOS UI had passed on the PR head `c6ecf496`; every other workflow on `dd84b2cd` passed.
- Post-deploy gate, Sentry watch and live checks: not run (nothing new is live). Flag `catch_share_link` not touched (off). No migration.
- Undone: nothing. `main` holds code production does not run: release freeze.
- Fix idea: I-152 (release attempt 1). Status: needs_scott.
- **Released**, superseding "never deployed", the freeze and needs_scott above.
  - Heroku: v302, commit `a2e98804c0bee2e1d055304b4944cdc014bd84ba`, created **2026-12-24T21:51:59Z**. It contains `dd84b2cd` (PR 440), PR 455 and PR 446 (S2F-201). Rollback target: v301, commit `1b987bb3cc8cda39734710af5d2a2e19151c9dcf`. No file under `db/` changed: no migration.
  - `dd84b2cd` itself could not deploy: the 17:20Z scheduled smoke run left a red check on it (I-174), after the iOS runner failure.
  - Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51673443433 (curl checks 26 of 26; Playwright 76 passed).
  - Sentry watch: healthy, no regression reasons, to 22:23:36Z. Foreground windows with the same `--since`: 8 min (5 checks, ended 22:01:01Z), 8 min (5, 22:09:19Z), 8 min (5, 22:17:32Z), 6 min (4, 22:23:36Z). No issue seen and no error event since 21:10:15Z. The project shows 0 error events in 24 hours (newest 2026-12-17), so the quiet proves little. `operations-check` check-ins ok every 10 minutes to 22:20Z.
  - Live, read-only: a made-up `/c/<random>` and its `/photo` answer 404 with `X-Robots-Tag: noindex, noarchive`; blog index and a post load with `application` and `blog` stylesheets; landing and sign-up 200; `/up/ready` ok. A real shared link was not tried (flag off).
  - Flags `catch_share_link` and `offline_catch_queue`: not touched. Undone: nothing.
  - Status: released.
