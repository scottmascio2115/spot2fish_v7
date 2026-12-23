---
id: S2F-171
title: The landing page's demo video plays from YouTube's no-cookie address
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-171-landing-video-from-youtubes-no-cookie-address
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-160, S2F-161, S2F-162, S2F-165, S2F-167, S2F-170]   # specs only: e2e/pages.spec.ts; S2F-165 home_spec.rb; S2F-162 and S2F-167 posts_spec.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 430
---

## Why
On 2026-12-22 (18:25Z) Scott approved this policy sentence (S2F-165): "The only third-party tracking
is Google Analytics, described under "Automatically Collected Information" above." The landing page
embeds its demo video from `www.youtube.com`, which can set YouTube's own cookies on every visitor
as the page loads. Videos in posts already use `www.youtube-nocookie.com`.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. The landing page shows the same demo video, embedded from `https://www.youtube-nocookie.com/embed/`. Nothing on the page is embedded from `www.youtube.com`.
   Verify: e2e: `e2e/pages.spec.ts` "the landing page embeds its video from the no-cookie address" (also runs on the live site in the post-deploy gate) · integration: `spec/requests/home_spec.rb` "embeds the demo video from YouTube's no-cookie address"
2. The content security policy no longer allows `https://www.youtube.com` in `frame-src`. The other `frame-src` entries stay as they are.
   Verify: integration: `spec/requests/content_security_policy_spec.rb` "allows frames only from the hosts the pages embed" (the exact `frame-src` list)
3. The browser does not block the landing page's video, and videos in posts still embed.
   Verify: e2e: `e2e/gates/performance.spec.ts` "landing stays within its performance budget" (existing, with the no-cookie host in place of `www.youtube.com`) · integration: `spec/system/landing_page_spec.rb` "shows the demo video without the browser blocking it"; `spec/system/feed_spec.rb` (existing post-video examples, unchanged). Every JS system example already fails on a policy violation (`spec/support/csp_violations.rb`).
4. A Vimeo video in a post is embedded from `https://player.vimeo.com/video/<id>?dnt=1`, the setting that asks Vimeo's player not to track. The link stored with the post does not change, and YouTube videos in posts keep the address they have.
   Verify: unit: `spec/models/embeddable_link_spec.rb` "recognizes a vimeo link" (existing, with the new address; its YouTube examples unchanged) · integration: `spec/requests/posts_spec.rb` "embeds a Vimeo link with Vimeo's tracking turned off"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- In `home/index.html.erb` change only the host of the iframe address. Keep the video id, `?autoplay=0`, `allow` and `title`.
- Remove `https://www.youtube.com` from `policy.frame_src`, and correct the `frame-src` line in that file's header comment. No other directive changes.
- In `performance.spec.ts`, the landing entry's hosts become `[OSM, 'www.youtube-nocookie.com']`: one host replaces another, and `i.ytimg.com` is not added. If the run then reports any other host, stop and put it in `## Dev`; do not add it.
- No flag: the page looks the same, and a flag that starts off would leave the approved sentence untrue.
- No migration.
- Judge: Vimeo's `dnt=1` is in this card (criterion 4). It serves the same purpose, embeds that track less. It is one string in `EmbeddableLink#vimeo_embed_url`, computed when a post is shown, so old posts get it too and nothing needs a backfill. A second release would cost more than the line. Nothing else about Vimeo changes here, and no other third party joins this card.
- Judge: `flag: none` is an accepted exception to the flag guardrail: the pages look the same, and a flag that starts off would keep the tracking embeds.
- Judge: this card makes two embeds track less. It does not prove the sentence "The only third-party tracking is Google Analytics": items 2 to 4 in "Notes for Scott" stay open, and S2F-165 waits for his answer on them.

## Out of scope
- Every other third party in "Notes for Scott" below, except Vimeo's `dnt=1` (criterion 4).
- Links to `www.youtube.com` in posts: they are stored addresses, embedded through `EmbeddableLink`, which already uses the no-cookie host.
- Click-to-play or lazy loading for the landing video.

## Notes for the developer
- Files: `app/views/home/index.html.erb`, `config/initializers/content_security_policy.rb`, `app/models/embeddable_link.rb`, and the spec files above.
- Checked on `origin/main` at `5fca45fa`: the landing iframe is the only thing that frames `www.youtube.com`. The other matches are stored links, seeds, URL parsing and their specs. The runtime smoke does not mention the host; the post-deploy check and the production monitor look only for `default-src` in the policy. None of them needs an edit.
- The policy change only removes a host, and `bin/risk-score` does not list the file under `gate_integrity`. Anything that loosens the policy comes back to the judge.
- The refiner could not reach YouTube from this environment, so nobody has yet checked that this video plays from the no-cookie address. QA should play it in a browser that can reach YouTube, or say it was not checked.
- Judge: Vimeo was not reachable from here either, so `dnt=1` rests on general knowledge of Vimeo's player settings. QA should read Vimeo's own page on it and play one Vimeo post, or say neither was checked. What QA could not play is played once on the live site after the release, before PR 418 goes live.
- `e2e/pages.spec.ts` also runs on production: read the iframe's address only, and do not depend on YouTube answering.
- Release order: before PR 418 (S2F-165), never after. The landing page is not publicly cached, so this card adds no waiting time.
- Invariants: no spot data, feed, AI or query change.

## Notes for Scott
Other third parties a visitor's browser contacts, from the code on 2026-12-22. All receive the
visitor's IP address and browser type, and usually our site's address (not the page: we send
`strict-origin-when-cross-origin`). What each company does with that is general knowledge, not
tested here. Only Vimeo's `dnt=1` is in this card (criterion 4).

Could make the sentence untrue:
1. **Vimeo** (`player.vimeo.com`), when a post links a Vimeo video. Its player can set Vimeo's own cookies and measure viewing. Vimeo documents a `dnt=1` setting that turns this off; we do not send it today. Criterion 4 of this card adds it.
2. **Link preview images** in posts, loaded straight from whatever site was linked. That site can set a cookie or log the view. Fixing it means serving the images ourselves: a larger card.
3. **Google Maps** (`maps.googleapis.com` and other Google hosts), on the signed-in spots pages (web) and the feed's Public Spots tab. Google receives the map area viewed and what is typed in the place search, and may use its own cookies.
4. **YouTube, even without cookies** (`www.youtube-nocookie.com`, `i.ytimg.com`), on the landing page and in posts with a YouTube video. Google still receives the visit, and more once the video is played.

Contacted to run the service, not known to track:
5. **Cloudflare Turnstile** (`challenges.cloudflare.com`), on the landing page, on the sign-in and sign-up pages, and on signed-in web and app pages. It reads browser signals to tell people from bots, and may set a security cookie.
6. **OpenStreetMap** (`tile.openstreetmap.org`), on the landing map, public spot pages and spot cards. It receives which map squares are shown, so roughly where the spot is. On your own private spot's card that is the real area, not the rounded one.
7. **Microsoft Azure storage**, for uploaded photos and avatars. It receives which file is opened. The policy already names a file-storage provider.

Not contacted by the browser: Google Fonts for our own pages (self-hosted; Google Maps loads its
own), preset avatars (ours), Sentry, Azure OpenAI, the weather service and place-name lookups (all
from our server).

## Privacy
Privacy audit 2026-12-23, PR 430, head 1c2a335b on main 85343cba: **pass**, 0 findings (recorded by the orchestrator from the auditor's report). `frame-src` only gets narrower; no new host, spot data or member data. Limit: both players still receive the viewer's IP address when they load. Real playback not verified.

## Log
- 2026-12-22 refiner: created from Scott's 18:25Z wording; read on `origin/main` at `5fca45fa`, no spec run, YouTube not reachable from here
- 2026-12-22 judge: approve (gate 1 round 1): 4 observable criteria with Verify paths, one PR, no migration, no hard stop; the content security policy only loses a host. Judge added criterion 4 (Vimeo `dnt=1`), kept the landing page's host budget to one swapped host, and added S2F-162, S2F-165 and S2F-167 to the overlaps. No tests run, and neither YouTube nor Vimeo was reachable
- 2026-12-22 developer: built, PR 430 opened at `e4ea37b9`; quick checks pass; system specs not run here (ChromeDriver mismatch); `CI gate` not waited for
- 2026-12-22 reviewer: approve (round 1) at `e4ea37b9`, 0 findings; `CI gate` green on that sha, system specs included; neither video was played
- 2026-12-22 qa: pass (round 1) at `e4ea37b9`, no tests added; real playback of both videos and Vimeo's own page on `dnt` not checked (both sites refused from here)
- 2026-12-22 visual: pass (round 1) at `e4ea37b9` against `d7f2b7eb`: no visible change on the landing page or video posts, desktop and phone, light and dark; a placeholder stood in for both players on both sides, real players not seen
- 2026-12-22 risk-scorer: `e4ea37b9`: auto_merge/low (15 points), changed lines 1/1, 0 gaps, no hard stop, `CI gate` success; behind main `87f9f6b2`, catch up and re-score before release
- 2026-12-22 conflict-resolver: PR 430 head `e4ea37b9` merged as `6dc118e4` into `card/S2F-168-171-172-164-batch` (head `0733542f`, on PR 434's `6f0b77eb`), no conflicts, no lines lost; quick checks and journeys pass, system specs left to CI; original branch untouched
- 2026-12-23 reviewer: approve in batch A (PR 437, head `aee1f63f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass at `aee1f63f` (PR 437); real playback still not tested
- 2026-12-23 conflict-resolver: batch A (PR 437) caught up with main `a290526f` (PR 438): head `a46a1e43`, no conflicts, no lines of ours changed; quick checks and journeys pass, trips included; catch-up not clean (`config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb`, `e2e/journeys.spec.ts`)
- 2026-12-23 reviewer: approve batch A's catch-up (PR 437, head `a46a1e43`, main `a290526f`), 0 findings; this card's lines unchanged; `CI gate` green on that head
- 2026-12-23 qa: batch A pass (round 2) at `a46a1e43` (PR 437, caught up with PR 438): embeds re-checked; real playback still not tested
- 2026-12-23 risk-scorer: batch A (PR 437, head `a46a1e43`, main `a290526f`): auto_merge/high, changed lines 49/49, 0 gaps, no hard stop, `CI gate` success
- 2026-12-23 conflict-resolver: main `85343cba` merged as `1c2a335b` and pushed, no conflicts, our lines unchanged; quick checks, pages, gates and landing journeys pass; catch-up not clean (`e2e/pages.spec.ts`, `spec/requests/posts_spec.rb` changed on both sides)
- 2026-12-23 reviewer: approve (round 2) PR 430 on its own at `1c2a335b`, main `85343cba`: 0 findings, our lines unchanged, nothing new on main frames `www.youtube.com`; `CI gate` green on that head
- 2026-12-23 qa: pass (round 3) at `1c2a335b` (PR 430 alone, main `85343cba`): all 4 criteria, desktop and phone; real playback still not tested
- 2026-12-23 risk-scorer: `1c2a335b` (PR 430 alone, main `85343cba`): auto_merge/low, changed lines 1/1, 0 gaps, no hard stop, `CI gate` success; visual review due on this head, no privacy audit on the card
- 2026-12-23 visual: pass (round 2) at `1c2a335b` (PR 430 alone) against main `85343cba`: no visible change on the landing page or video posts, desktop and phone, light and dark; placeholder players on both sides, real players not seen
- 2026-12-23 release-watcher: **released** as v287 (16:31:54Z, `623ff3f7`); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51382787037), Sentry watch healthy to 17:03:09Z (weak evidence: no error events since 12-17), live landing page and CSP use the no-cookie host. Playback not checked: needs a person

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/430 (head `e4ea37b9`, base `d7f2b7eb`)

Checks on 2026-12-22, all passing: `bin/verify --fast` (2854 examples, 0 failures, 63 pending; Vitest 117 passed), `bin/lint`, brakeman (0 warnings), `bin/tests-accompany-code`, `bin/changed-lines-coverage --only ruby` (1/1 lines, 2/2 branch arms), and the four request and model spec files under `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
`CI gate`: not waited for at hand-off. The full suite was not run.
**Not run: system specs.** ChromeDriver 147 does not match Chrome 158 here, so CI is the first run of `landing_page_spec.rb` (new example included) and `feed_spec.rb`.

Red first (before any app code):
- `bin/rspec spec/requests/home_spec.rb`, "embeds the demo video from YouTube's no-cookie address": `got: ["https://www.youtube.com/embed/VKieO1LZz6w?autoplay=0"]`
- `bin/rspec spec/requests/content_security_policy_spec.rb`, "allows frames only from the hosts the pages embed": `the extra elements were: ["https://www.youtube.com"]`
- `bin/rspec spec/models/embeddable_link_spec.rb`, "recognizes a vimeo link" and "asks for no tracking on a vimeo player link too, whatever its own query says": `got: "https://player.vimeo.com/video/123456789"`
- `bin/rspec spec/requests/posts_spec.rb`, "embeds a Vimeo link with Vimeo's tracking turned off": `got: ["https://player.vimeo.com/video/123456789"]`
- `bin/e2e e2e/pages.spec.ts`, "the landing page embeds its video from the no-cookie address": `Received string: "https://www.youtube.com/embed/VKieO1LZz6w?autoplay=0"`
- `bin/e2e e2e/gates/performance.spec.ts`, "landing stays within its performance budget", both viewports: `requests to hosts that are not on this page's list`, `"www.youtube.com"`
- No red run for `landing_page_spec.rb` "shows the demo video without the browser blocking it": the browser did not start (see above).
- Green from the start, as a guard: "ignores a vimeo path it cannot extract an id from" (the other arm of the changed line).

e2e: `bin/e2e` on `pages.spec.ts`, `smoke.spec.ts`, `gates/performance.spec.ts` and `gates/third_party.spec.ts`, all passing (109 passed, including 2 runs of the temporary check below). The landing page contacted only `www.youtube-nocookie.com` in the performance test.
Temporary Playwright check, not committed, both viewports: the browser's policy blocked neither the landing video nor an added `player.vimeo.com` frame, and blocked an added `www.youtube.com` frame.

Files: `app/views/home/index.html.erb`, `config/initializers/content_security_policy.rb`, `app/models/embeddable_link.rb`; `e2e/pages.spec.ts`, `e2e/gates/performance.spec.ts`; `home_spec.rb`, `content_security_policy_spec.rb`, `posts_spec.rb`, `embeddable_link_spec.rb`, `landing_page_spec.rb`. No new files, so `docs/app_map.yml` is unchanged.

For the reviewer and QA:
- Not checked: that either video plays, and Vimeo's own page on `dnt`. Neither site is reachable from here.
- The performance test refuses all third-party requests, so it does not show what YouTube's player loads.
- Overlap: PRs 408, 412, 413, 415 and 427 edit `e2e/pages.spec.ts`; 412, 415 and 417 edit `posts_spec.rb`; 418 edits `home_spec.rb`. Trial merges had no conflict in this PR's files.
- Release before PR 418.

## Review
Verdict: approve (round 2, 2026-12-23, PR 430 on its own, head `1c2a335b`; see "Alone, caught up with main" below)

History: round 1, approve at head `e4ea37b9edc7d9bbc0e37cf89e63bb48ddec7138`, base `d7f2b7eb`, its text follows; then approve in batch A (PR 437) at `aee1f63f` and `a46a1e43`.
`CI gate`: green on that exact sha (11 applicable workflows passed). `RSpec (system)` ran all of `spec/system`: 296 examples, 0 failures, so `landing_page_spec.rb` and `feed_spec.rb` have now run in a browser. Playwright: 223 passed, 1 skipped (`bundle_budget.spec.ts` on the mobile project, unrelated); the new landing test and the landing budget at both sizes passed.

Findings: none.

What I checked:
- **Anything still framing `www.youtube.com`:** nothing. The app has two iframes: `app/views/home/index.html.erb:165` and `app/views/posts/_link.html.erb:3`. The second only uses `EmbeddableLink#embed_url`, computed on each render, so stored YouTube links (posts, starter feed, founder posts) become no-cookie addresses. No embed in admin, the onboarding tour or `ios/`; the app's web view gets the same policy and pages.
- **`dnt=1` on each Vimeo shape:** ran 15 through the class (plain, unlisted with hash, channel, group, showcase, album, on demand, event, manage, player with its own query, fragment, trailing slash, `www`, upper-case host). The address is rebuilt from the numeric id, so the author's query never carries over and `?dnt=1` is always the only query.
- **Tests fail without the change** (scratch copy, own database, since dropped): removing `dnt=1` fails 3 examples, the old landing host 1, the old `frame-src` entry 1. Unmodified: 62 examples, 0 failures. The failing-tests commit `18c15fc6` precedes the code.
- **Judge's lines:** only the host changed in the landing iframe; one `frame-src` host removed and nothing else in the policy; one budget host swapped; no flag, no migration, no other third party.

Not checked: that either video plays, and what Vimeo's documentation says about `dnt`. Neither was checked in development either; QA has both in its notes.

Optional (none blocks):
1. Already so before this card: `app/models/embeddable_link.rb:73` takes the first number in the path, so showcase and album links (`/showcase/99/video/123`) embed 99, and an unlisted link loses the hash its player needs. Worth a separate card.
2. `docs/app_map.yml:526` could record the rule that embeds use the no-cookie host and `dnt=1`. The current summary is still true.

Review-only principles: 1 n/a, 2 n/a, 3 ok (no disabled checks), 4 n/a, 5 n/a, 6 n/a, 7 n/a, 8 n/a, 9 ok (one guard passes either way and `## Dev` says so; the system example's red run was not seen, but its address check cannot match the old host), 10 n/a, 11 n/a (no new UI; the landing budget ran at both sizes), 12 ok.

### Batch A (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `aee1f63f0997bd8b3d34c0ad05751850f585324c`, base `27ad1470`. `CI gate` is green on that exact head.
- This card's added and removed lines are the same in the batch as on `e4ea37b9`, and every merge is exactly what git produces by itself.
- Own run in a scratch copy: the batch's changed specs (system specs left to CI) plus the caching, analytics, blog, feed and logbook specs, 980 examples, 0 failures.
- No other change in the batch or on newer `main` touches the content security policy or frames another host. Playback of either video is still unchecked.

### Batch A catch-up (2026-12-23)
Verdict: approve, 0 findings. PR 437, head `a46a1e437d29a0fedd8daa28717efb287cad6673`, caught up with main `a290526f` (PR 438). `CI gate` is green on that exact head.
- Diff identity: same added and removed lines in every file; old `27ad1470..aee1f63f`, new `a290526f..a46a1e43`. `bin/catch-up-check` says not clean only because main also edited `config/initializers/sentry.rb`, `spec/initializers/sentry_spec.rb` and `e2e/journeys.spec.ts`, so those were read for meaning. Both merges are exactly what git produces by itself.
- Own run in a scratch copy, in four parallel parts with a database each: 1,938 examples, 0 failures (system specs and the browser journeys left to CI).
- PR 438 touches neither the video embeds nor the content security policy. Playback of either video is still unchecked.

### Alone, caught up with main (2026-12-23)
Verdict: approve, 0 findings. PR 430, head `1c2a335bfc04f472e950a6e3718a99dd4f27d1f3`, main `85343cba8ccdabea311d01f12b9dcda074ef90b0`. `CI gate` is green on that exact head (14:28:32Z).
- Diff identity: same added and removed lines in all 10 files; old `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22..e4ea37b9edc7d9bbc0e37cf89e63bb48ddec7138`, new `85343cba..1c2a335b`. The merge is exactly what git produces by itself. `bin/catch-up-check` says not clean only because of the two spec files below.
- `e2e/pages.spec.ts`: main added S2F-170's privacy signal tests, in another part of the file. They look only for analytics hosts, so the video frame does not affect them.
- `spec/requests/posts_spec.rb`: main added S2F-180's link fetch example, which turns WebMock on and off again inside itself. This card's Vimeo example is untouched; the file passes in two different orders.
- Nothing new on main embeds a video or changes the policy: none of its added or removed lines outside `docs/` and `work/` mentions YouTube, Vimeo, an iframe or `frame-src`. The app still has two iframes, the landing page's and the one for posts. The remaining `www.youtube.com` addresses are stored links, seeds and URL parsing.
- Probed: eight pages, signed out and as an admin, the new `/shared_catches` included, all send the same `frame-src` list without `www.youtube.com`, and none has a frame from it.
- Own run in a scratch copy: 136 examples, 0 failures, twice (posts, policy, landing page, embeds, analytics signal, feed). System specs and Playwright left to CI.
- Still unchecked: that either video plays. Play each once on the live site after release, before PR 418 goes live.

## QA
Verdict: pass

Round 3, 2026-12-23, PR 430 alone, head `1c2a335bfc04f472e950a6e3718a99dd4f27d1f3`, caught up with main `85343cba`. `CI gate` is success on this head.
History: round 1 pass at e4ea37b9; batch A (PR 437) pass at aee1f63f and a46a1e43.

**Not tested: real playback.** YouTube and Vimeo are refused from here, so a stand-in page answered for both players. That shows our pages ask for the right address and the policy lets the frame load. It does not show that either video plays, that the no-cookie address sets no cookies, or that Vimeo honours `dnt=1`. Play the landing video and one Vimeo post on the live site after release, before PR 418.

| # | Criterion | Result | Evidence |
| --- | --- | --- | --- |
| 1 | Landing video from the no-cookie address | pass | `home_spec.rb` and `e2e/pages.spec.ts` examples pass. By hand, desktop and phone, plain, with `DNT: 1` and with the iOS user agent: the only video frame is `https://www.youtube-nocookie.com/embed/VKieO1LZz6w?autoplay=0`; no sideways scroll |
| 2 | `www.youtube.com` gone from `frame-src` | pass | `content_security_policy_spec.rb` passes. The running app's header has the five expected entries, and a `www.youtube.com` frame added by hand was blocked every time |
| 3 | Nothing blocked; post videos still embed | pass | Landing performance test passes on both sizes. By hand, the frame loaded on the landing page and in posts with no policy violation. `landing_page_spec.rb` and `feed_spec.rb` (system specs) were left to CI |
| 4 | Vimeo gets `?dnt=1`; stored link and YouTube unchanged | pass | `embeddable_link_spec.rb` and `posts_spec.rb` pass. Posted through the composer on both sizes, seen by the poster, a follower and the iOS variant: `https://player.vimeo.com/video/76979871?dnt=1` and `https://www.youtube-nocookie.com/embed/VKieO1LZz6w`; the stored links are as typed |

**Ran:** the four request and model spec files, 63 examples, 0 failures, also at `SPEC_CLOCK` utc-midnight, month-end, year-end, leap-day; `bin/e2e` on `pages`, `gates/performance` and `gates/third_party`, 93 passed (Chromium 1259); own browser walk, 8 of 8.

**Not run:** `bin/verify --fast` and `bin/spec-for` (the conflict-resolver ran the first on this head); system specs here. No tests added, nothing pushed. Screenshots: `/tmp/qa171/shots/`.

## Visual
Round 2, 2026-12-23. PR 430 alone, head `1c2a335b`, baseline main `85343cba`. Same scratch database and port for both.
History: round 1 (2026-12-22) pass at `e4ea37b9` against `d7f2b7eb`.

Verdict: pass

**Real players not seen.** The network refuses YouTube and Vimeo, so a plain blue "PLACEHOLDER PLAYER" page stood in for both on main and on the branch. This covers the frame's place, size and styling, and that the page's policy lets it load. It does not cover how the real players look or whether they play.

Viewports: desktop (1280) and phone (Pixel 7, 412). Seeded data has no video posts, so I added three (YouTube, YouTube Short, Vimeo).

| Check | Pages | Result |
| --- | --- | --- |
| Each player scrolled into view, light and dark | landing, the three posts, all three in the feed's Videos tab | placeholder visible every time; branch files byte-identical to main |
| Full page, light and dark | the same, plus the feed's All tab | no pixel difference allowed, none found; no policy violation, no sideways scroll |
| Standard suite (1% threshold; frames, maps and charts masked) | `/`, `/discover`, `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, the three posts, the Videos tab | 28 of 28 passed, twice |

The first two rows are one run of 44 tests; it passed twice.

Differences (both under the suite's threshold; no intended change, no breakage):
- noise: `/profiles`, both viewports: two more runs of main differ from the baseline too.
- noise: `/trips`, phone: 8 pixels at the bottom edge of the top bar. Two more runs of main show the same 8.

Screenshots (this checkout, not committed): `tmp/visual/S2F-171-164-r2/embeds-171-branch/baseline/` (branch), `tmp/visual/S2F-171-164-r2/embeds/baseline/` (main), `tmp/visual/S2F-171-164-r2/suite-171-branch/baseline/` and `tmp/visual/S2F-171-164-r2/suite/baseline/` (standard suite), `tmp/visual/S2F-171-164-r2/scripts/`.

## Risk
Round 3, 2026-12-23, this card alone (PR 430), head `1c2a335bfc04f472e950a6e3718a99dd4f27d1f3`, base `origin/main` `85343cba8ccdabea311d01f12b9dcda074ef90b0`.
History: round 1 (`e4ea37b9`): auto_merge/low, 1/1, `CI gate` success; round 2 (batch A, PR 437, `a46a1e43`): auto_merge/high for the four cards, 49/49.

Verdict: auto_merge

- Tier low, 15 structural points: config 15 (`config/initializers/content_security_policy.rb`, which only loses a `frame-src` host). 10 files, 71 lines.
- Changed-line coverage 100% (1/1), tier needs 80%. Branch arms 2/2.
- Gaps: none. Hard stops: none. No raise: the added and removed lines are the same as at `e4ea37b9`.
- CI on the head: `CI gate` success (completed 14:28:32Z, read 14:32Z), no failed check.
- Local run: a subset (`embeddable_link`, content security policy, `home` and `posts` request specs): 63 examples, 0 failures. System specs are CI's.

Not gaps, for the releaser:
- Catch-up is not clean, so under `docs/agent_workflow.md` step 7 the `## Visual` pass on `e4ea37b9` does not carry over: visual review is due on this head.
- The diff changes the landing page, a public page, and the card has no `## Privacy` section, which the pre-merge table asks for on public pages.
- Neither video has been played: play both on the live site after release, before PR 418.

## Conflicts
Verdict: resolved (2026-12-23, main `85343cba` merged into the branch as `1c2a335b`)

History: first catch-up of this branch itself; batch A (PR 437) merged the same head earlier without conflicts.

Git merged every file without a conflict and nothing was edited by hand. This card's added and removed lines are the same before and after in all 10 files. Files both sides changed:
- `e2e/pages.spec.ts`: main (S2F-170, S2F-174) added the privacy signal tests, this card the no-cookie video test. Both kept.
- `spec/requests/posts_spec.rb`: main (S2F-180) added an example that never fetches a link resolving to an IPv4-compatible IPv6 address, this card one about embedded videos. Both kept.

Meaning: nothing main added embeds from `www.youtube.com`, which this card takes out of the content security policy; the only such addresses left in the code are links to videos, not frames.

Checks on `1c2a335b`: before the push, this card's specs (63 examples, 0 failures) and `bin/app-map --check`. After it, `bin/verify --fast` pass (2,951 examples, 0 failures, 63 pending; 117 JS tests); `bin/lint` pass; `bin/e2e` `pages.spec.ts`, `turbo.spec.ts`, every gate (performance, third party, accessibility, keyboard, hygiene, bundle budget) and the landing, link post and Skipper journeys: 138 passed, 1 skipped, on the local Chromium 1243. Not run: system specs, `landing_page_spec.rb` included (ChromeDriver does not match Chrome here; CI runs them). `CI gate` on this head not read.

Catch-up: not clean
Old base `d7f2b7ebad7cf9ffb941a9621676a42e13bebb22`, old head `e4ea37b9edc7d9bbc0e37cf89e63bb48ddec7138`, new main `85343cba8ccdabea311d01f12b9dcda074ef90b0`, new head `1c2a335bfc04f472e950a6e3718a99dd4f27d1f3`. Reasons from `bin/catch-up-check`:
- main changed `e2e/pages.spec.ts` and `spec/requests/posts_spec.rb`, which the card's diff touches
- the card's diff of `spec/requests/posts_spec.rb` differs after the catch-up

## Release
- 2026-12-23 merged: PR 430, `623ff3f74d34057b0ce7d7a941b5fc720ae9bee5`, 16:27:57Z.
- Heroku: v287, created **2026-12-23T16:31:54Z**. Previous and rollback target: v286, commit `85343cba8ccdabea311d01f12b9dcda074ef90b0`. No migration, no flag: live for everyone.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51382787037 (curl checks 26 of 26; Playwright 73 passed, including "the landing page embeds its video from the no-cookie address").
- Sentry watch: healthy, no regression reasons, to 17:03:09Z. Foreground windows with the same `--since`: 8 min (5 checks, ended 16:40:42Z), 8 min (5, 16:48:59Z), 8 min (5, 16:57:04Z), 6 min (4, 17:03:09Z).
- What the quiet is worth: little. The project shows 0 error events received in the last 24 hours and the newest is 2026-12-17T17:21:34Z. `operations-check` check-ins are ok at 16:40, 16:50 and 17:00Z, so production reaches Sentry, but that does not show that an error event would arrive. The evidence for health is the gate, `/up/ready` and the live reads.
- Live, read-only, `https://www.spot2fish.com/`: the one iframe is `https://www.youtube-nocookie.com/embed/VKieO1LZz6w?autoplay=0`; the page names `www.youtube.com` nowhere; CSP `frame-src` is `'self' https://www.youtube-nocookie.com https://player.vimeo.com https://*.google.com https://challenges.cloudflare.com`. `/up/ready` ok.
- Not checked: that the video plays (needs a person in a real browser), and a Vimeo post's `?dnt=1` on the live site.
- Undone: nothing.
- Status: released.
