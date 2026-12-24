---
id: S2F-167
title: A share link pasted into a post stores nothing about the catch, and opening one from the app never reports its address to analytics
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
Round 1, 2026-12-22, app code of `b115cbe5`. QA then pushed `78af5e1d` (one spec only): risk needs scoring on that head.

Verdict: pass. Not a merge signal: `CI gate` was green on `b115cbe5`, still queued on `78af5e1d` at hand-off.

| # | Result | Evidence |
| --- | --- | --- |
| 1 the post keeps nothing | pass | the named examples. By hand, through the composer on phone and desktop: plain, spaces around it, trailing newline, `HTTP://`, query and fragment, `|` or a space in the query, user:password, and `/photo`; the database held no title, description or image for any. New spec: a real chain of redirects through `PublicPageFetcher` ends at a share link and nothing is stored (the existing example stubs the fetcher) |
| 2 fixed card | pass | e2e "a link pasted into a post shows a plain card and keeps nothing"; `posts_spec.rb` named examples. By hand: the card for every spelling above, also on the angler's profile seen by another member; a link typed in the text opens in its own tab |
| 3 full page load | pass | e2e "a Turbo visit into the page is a full page load"; "asks Turbo for a full page load on 200 and 404". By hand: a Turbo link clicked on `/feed`, `/catches` and, signed out, `/faq`, with a recorder on history and Turbo events: it never saw the token, going in or coming Back |

- The new spec is in `spec/jobs/unfurl_link_job_spec.rb`; it failed with the check on the final address removed.
- Ran: the card's five spec files, 120 examples, on the real clock and under `utc-midnight`, `month-end`, `year-end`, `leap-day`; e2e `-g "shared.catch|social: link post"` 17 passed; `bin/verify --fast` pass (3,031 examples, 0 failures, 63 pending). No file of the diff is in `config/mutation.yml`.
- `bin/spec-for`: its non-browser specs are the ones in `--fast`. Its 8 system specs could not start here (ChromeDriver and Chrome versions differ); CI ran them green on `b115cbe5`.
- Seen, not blocking: an address with dot segments (`/x/../c/<token>`) shows "Loading preview…" for good and stores nothing (known, see Review). An address with an unencoded `é` or emoji is refused by the form, as for any link.
- Not tested by QA: a real analytics script (the recorder stands in for one), the outbound-click question in Privacy item 1, the two cards merged together (the reviewer did that), the iOS app itself.

**Batch B (2026-12-23), PR 440, head `baa0a02e787db3930408bdd54256a183d6a41581`: pass.** The four cards (S2F-160, 161, 162, 167) tested together in the running app. No tests added, nothing pushed.
- A pasted page link and photo link both show "A catch shared on Spot2fish" at once; the database held no title, description or image, and no unfurl job was queued.
- What a post does keep is the address the angler pasted (`posts.link_url`), token included, because the card needs it. A search of the whole test database found the token nowhere else. The production log scrubber turns the path into `/c/[FILTERED]/photo`.
- Analytics stand-in: no page view, history change or referrer carried the token, going in by Turbo or by the card, out, Back and Forward. A script that listens to link clicks does see the address when the card is tapped: Privacy item 1 is still open, to check in Google Analytics (outbound clicks) before the flag goes past admins.
- Setup: four servers on one scratch database (flag on, admins, off, and PR 437's head `aee1f63f`), Chromium at 1280 px and as a Pixel 7, light and dark, all four combinations. The analytics tag was switched on with a local stand-in for Google's script.
- Flag off: on 11 pages (feeds, catch pages, logbook, shared list, blog, FAQ, agentic flow), web and iOS user agent, the HTML and the picture match PR 437's, apart from security tokens, "minutes ago" text and the spec file count on the agentic flow page. With the flag on only the Share button and the photo line differ.
- Ran: this batch's 18 spec targets, 1,632 examples, 0 failures on the real clock and under each of `utc-midnight`, `month-end`, `year-end`, `leap-day`; the named journeys and pages, 40 passed; `bin/verify --fast` pass (4,459 examples, 0 failures, 64 pending; 217 JS tests). `bin/spec-for` was only listed: its non-browser specs are in `--fast`, its 15 `spec/system` files were not run here. No file in `config/mutation.yml` is touched.
- Not a merge signal: `CI gate` is red on this head. The one failed test is the mobile trips journey, with the same error as on two other branches (runs 51217085448, 51205902394). iOS UI was still running.
- Not tested: the real iOS app and a real share sheet, Safari, Firefox, Google's real script, previews in real chat apps, `pct:25`. Screenshots: `/tmp/qabb/shots/` (temporary).

## Visual
Round 1, 2026-12-22, head `78af5e1d` against its base `64a2f73d` (S2F-160), not main.

Verdict: pass

Viewports: desktop (1280) and phone (Pixel 7, 412). Default page list plus the card's own pages, one server at a time on one port and one scratch database, flag `catch_share_link` on. The card's pages were compared with zero tolerance, light and dark, two runs. Drawn photos, not real ones.

| Page | Class | What changed |
| --- | --- | --- |
| Post page, posts feed and the angler's profile, for a post with a share link | intended | Criterion 2: the card reads "A catch shared on Spot2fish" where it read "Loading preview…". Only the title text differs: same box, host line and spacing. Readable in both themes; a long host name wraps inside the card on the phone, also for a post without text and for a `/photo` address |
| Posts with an ordinary preview, and one still loading | no difference | criterion 1: other links keep their preview |
| `/c/<token>`, its 404, logbook, catch pages, default pages | no difference, or noise below | |

Noise: `/profiles` on the phone in one run of two (the angler order depends on the login). "2 minutes ago" on posts in the first pass; repeated with fixed dates, gone.

One comparison run was cut off by a time limit; the pages it missed were run again.

Not checked: Safari, the iOS app.

Screenshots: `tmp/visual/S2F-167/` in the main checkout (`*-before-after-diff.png`, `{desktop,mobile}-feed-{light,dark}.png`).

## Privacy
Delta 351ca27e..b115cbe5: pass. Finding 2 below is closed; finding 1 stays open for Scott to check.

Verdict: pass (privacy-auditor, 2026-12-22, 64a2f73d...351ca27e). HIGH 0 / MEDIUM 0 / LOW 2. Both S2F-160 findings are closed for working links; no test ran with real analytics loaded.
1. LOW `app/views/posts/_link.html.erb:22`, `app/helpers/posts_helper.rb:23`: if production uses Google Analytics 4 with outbound-click measurement, a tap on a share link on another host sends the link, token included. Unverified: the provider and its settings are unknown. To check before the flag goes past admins.
2. LOW `app/services/catch_share.rb:18`: `link?` does not recognise `/c/<token>/photo` (S2F-161), so a pasted photo address shows "Loading preview" for good. Nothing is copied today.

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
