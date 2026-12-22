---
id: S2F-167
title: A share link pasted into a post stores nothing about the catch, and opening one from the app never reports its address to analytics
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
pr: null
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
