---
id: S2F-162
title: Anglers get a Share button on their own public catches
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-021
branch: card/S2F-162-share-button-on-own-public-catches
depends_on: [S2F-160, S2F-161, S2F-150, S2F-167]
touches_schema: false
ios: false
flag: catch_share_link
hard_stop: []
overlaps: [S2F-150, S2F-160, S2F-161, S2F-167]   # S2F-150 (PR 386) changes catches_controller.rb, _catch.html.erb and the three catches turbo_stream views; it merges first
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 415
---

## Why
The moment to brag is right after the catch is logged. The page and photo exist (S2F-160,
S2F-161); this gives the angler the link (I-021).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. With the flag on, an angler sees a "Share" button on each of their own public catches, in the logbook and on the catch's page, at phone and desktop width. Where the browser has a share sheet, tapping it opens the sheet with the link and a title like "24 in walleye on Spot2fish". Dismissing the sheet shows no error.
   Verify: e2e: `e2e/journeys.spec.ts` "share a catch: the owner shares a public catch and the link opens signed out" · integration: `spec/requests/catches_spec.rb` "shows Share on the owner's public catches" · unit: `spec/javascript/controllers/share_controller.test.js` "opens the share sheet", "ignores a dismissed sheet"
2. Without a share sheet, tapping Share copies the link and says "Link copied" on its own line directly below the buttons, announced to screen readers. If copying fails, the link appears there in a selected read-only field. Neither moves a button.
   Verify: e2e: `e2e/journeys.spec.ts` "share a catch: copies the link where there is no share sheet" · unit: `spec/javascript/controllers/share_controller.test.js` "copies and confirms", "shows the link when copying fails"
3. There is no Share button on a private catch, a catch under review, another angler's catch, any catch in the feed or on a profile when the page loads, or any catch of an angler who is suspended, a smoke-test account or outside the flag. A catch gets the button only when its link would open.
   Verify: integration: `spec/requests/catches_spec.rb` "no Share on private, reported or other anglers' catches", "no Share for a suspended angler or with the flag off"; `spec/requests/feed_spec.rb` "own catches in the feed have no Share" · unit: `spec/services/catch_share_spec.rb` "shareable_ids agrees with find! for every closed case"
4. Editing a catch from private to public adds the button to the card without a reload, and public to private removes it. Other cards the save re-renders (S2F-150's personal-best changes) keep theirs.
   Verify: e2e: `e2e/journeys.spec.ts` "share a catch: making it public adds Share, private removes it" · integration: `spec/requests/catches_spec.rb` "update re-renders Share to match", "re-rendered personal-best cards keep Share"
5. While a public catch's photo has no `safe` verdict, a line by the button says "The link shows your photo only after it passes an automatic check." A catch with no photo shows no such line.
   Verify: integration: `spec/requests/catches_spec.rb` "says the photo is still being checked", "no photo line without a photo"
6. The logbook runs the same number of queries for 2 catches as for 20.
   Verify: integration: `spec/requests/list_preloads_query_growth_spec.rb` "logbook share buttons add no query per catch"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- `CatchShare.shareable_ids(user, catches)` returns the ids whose link would open for a signed-out visitor, from batched queries over the given records. `CatchShare.photo_pending_ids(catches)` does the same for criterion 5. Both reuse the rules behind `find!`.
- Follow S2F-150's pattern: `catches#index`, `show`, `create` and `update` set the ids and `_catch.html.erb` only reads them through a helper, never a lookup of its own. The feed and profiles set nothing, so they show no button and run no query. For `create`, `update` and `destroy`, pass every card the response re-renders, including `personal_best_replacements`.
- Button: `m3-btn m3-btn--outlined`, `type="button"`, share icon plus the word "Share", in `.m3-spot-card__actions`, `aria-label` "Share <species>". The URL is `catch_share_url(CatchShare.token_for(catch))` in a data attribute.
- One new Stimulus controller, `share_controller.js`: `navigator.share({ title, url })` when it exists, else the clipboard, else the field. An `AbortError` is ignored. No server call and no share count.
- Do not start until S2F-167 has merged: it closes the two leaks S2F-160's privacy audit found, before this card hands out links. Render no `<a>` to the share page here; the button and the read-only field only carry the URL.
- iOS: same button in the web view. No Swift and no path-configuration change.
- No edit to `docs/feature_flags.yml` (S2F-160's entry already lists these files).
- Judge: do not start until S2F-150 (PR 386) has merged: criterion 4 and the helper pattern use its code. Treat it as a dependency, not only an overlap.
- Judge: criterion 3 also covers any angler S2F-160 closes by age, once Scott has answered there. The button follows `find!`, so no separate rule here.
- Judge (2026-12-22, criterion 3): no code change. "Any catch in the feed or on a profile" means as the page loads. A card the angler has just edited there may show Share until the next load: it is their own catch, only they see the button, and it appears only when the link opens. The refiner changes those words in criterion 3 to "any catch in the feed or on a profile when the page loads".
- Judge (2026-12-22, flag entry): PR 415 still does not edit `docs/feature_flags.yml`, and the edit does not go into PR 408 either. The reason given above ("already lists these files") is no longer true: `app/services/catch_share/rules.rb`, `app/controllers/concerns/catch_cards.rb` and `app/javascript/controllers/share_controller.js` are missing. They are added by a follow-up card of its own, `hard_stop: [gate_integrity]`, that adds those three lines to the `code` list of `catch_share_link` and changes nothing else. It needs its own yes from Scott: his approval of 2026-12-21 was for the entry as S2F-160 adds it. It merges after PR 415 (the registry spec refuses paths that do not exist) and before the flag leaves `off`. It does not hold up PR 415.
- Judge (2026-12-22, criterion 5): change now, the words only. The line becomes "The link shows your photo only after it passes an automatic check." That is true for a photo that is waiting, that could not be checked, or that was flagged and then allowed. When the line shows does not change, and the spec names stay. The refiner puts the new sentence in criterion 5; the developer changes `_catch.html.erb` and the text in `catches_spec.rb` and `list_preloads_query_growth_spec.rb`.
- Judge (2026-12-22): an admin's "Allow" does not clear a photo for the link in this card. The policy text in S2F-165 says the shared page shows a photo only after it passed an automated check, so changing that is a separate idea and Scott's call.

## Out of scope
- A share prompt on private catches ("make it public to share"), and Share on trophies, trips or posts.
- Native share code in `ios/`. DEFERRED: before Scott widens the flag past admins, someone taps Share once in the iOS app on a real phone; CI cannot prove the share sheet inside the app.

## Notes for the developer
- Files: `app/controllers/catches_controller.rb`, `app/helpers/catches_helper.rb` (added by PR 386), `app/views/catches/_catch.html.erb`, `app/services/catch_share.rb`, `app/javascript/controllers/share_controller.js`, `controllers/index.js` (regenerate the manifest), `docs/app_map.yml`.
- If the share icon is new, run `bin/rails fonts:material_symbols` and commit the result.
- Invariants: N+1 (prosopite), spot privacy (the share title never names the spot), feed output unchanged.

## Log
- 2026-12-21 refiner: created
- 2026-12-21 judge: approve (gate 1 round 1): 6 observable criteria with Verify paths, button shown only when the link would open, batched queries, no Swift; judge added two design lines (wait for PR 386; age rule)
- 2026-12-22 refiner: now depends on S2F-167 (new), which holds the two LOW findings from S2F-160's privacy audit; criteria unchanged
- 2026-12-22 judge: approve stands with the new S2F-167 dependency: no link is handed out before both leaks are closed, there is no dependency cycle, and the "no `<a>` to the share page" line fits S2F-167's rule
- 2026-12-22 developer: built on S2F-161's head with S2F-167 merged in; PR 415 opened with base card/S2F-161-shared-catch-photo-and-preview, head 2ed8ebb1; CI not waited for
- 2026-12-22 reviewer: changes (round 1) on 2ed8ebb1: 1 finding, CI gate red only because no macOS runner was acquired for iOS UI; no code findings
- 2026-12-22 judge: rulings on the points in `## Review` (details in Design decisions): criterion 3 reworded to "when the page loads", no code change; the flag's `code` list is corrected by its own `gate_integrity` card with its own yes from Scott, before the flag leaves `off`; the photo line gets new words in this PR. Next: refiner for the wording of criteria 3 and 5, then developer for the line. The next head needs a review of that change as well as a green `CI gate`
- 2026-12-22 conflict-resolver: merged S2F-161 (f66c1f39) and S2F-167 (78af5e1d) in; conflicts in catch_share.rb and app_map.yml resolved keeping both sides; new head 272d1fa7; catch-up not clean; quick checks passed, CI not waited for
- 2026-12-22 developer: photo line reworded as the judge ruled, reviewer's optional items 2 and 3 done; head 87d30426, pushed; CI not waited for
- 2026-12-22 refiner: criteria 3 and 5 reworded as the judge ruled on 2026-12-22; Verify names unchanged; the flag's `code` list is now card S2F-169
- 2026-12-22 reviewer: approve (round 2) on 87d30426: conflict resolution right against both parents, photo line as the judge ruled, CI gate green; no findings
- 2026-12-22 qa: pass (round 1) on 87d30426: all 6 criteria, checked with specs and by hand on phone and desktop; 1 small layout note, no tests added; real share sheet and iOS app not tested
- 2026-12-22 visual-reviewer: pass (round 1) on `87d30426` against S2F-161 + S2F-167 merged: button, photo line, "Link copied" and link field right on desktop and phone, light and dark; 1 cosmetic point (the button drops a line when tapped), no breakage
- 2026-12-22 developer: a tap on Share moves no button any more (QA's and the visual review's cosmetic point), with a check in the copy journey; head 4a88b720, pushed; CI not waited for
- 2026-12-22 judge: criterion 2 reworded: "Link copied" and the link field go on their own line directly below the buttons, and neither moves a button. A button that jumps 48 px from under the finger is worse than a message one line lower. This matches `4a88b720` as read in the code; Verify names unchanged. Review, QA and visual passed on `87d30426`, so the change since then still needs its checks
- 2026-12-22 reviewer: approve (round 3) on 4a88b720: no button moves on a tap, checked in the browser at six widths, light and dark; CI gate green; no findings, 1 optional
- 2026-12-22 qa: pass (round 2) on `4a88b720`: reworded criterion 2 holds in 48 cases on phone and desktop widths, no button moves; the other criteria re-checked by specs and journeys; no tests added
- 2026-12-23 conflict-resolver: PR 415 head `4a88b720` merged as `3787444d` into `card/S2F-160-161-162-167-batch` (head `3787444d`, on batch A `aee1f63f`); conflicts in `catches_controller.rb` (`show` keeps S2F-152's `for_viewer` and this card's `offer_share`), `docs/app_map.yml` and an import line in `e2e/journeys.spec.ts`, both sides kept; quick checks and journeys pass; original branch untouched
- 2026-12-23 developer: three last jobs on the batch branch `card/S2F-160-161-162-167-batch`, head `baa0a02e` (was `3787444d`), pushed, no PR yet: blog and share page styles moved out of `application.css` (20,585 bytes; 20,850 with PR 424), long one-word city wraps, "Make private" closes the share page and photo (spec); CI not waited for
- 2026-12-23 reviewer: changes in batch B (PR 440, head `baa0a02e`), 1 finding: `CI gate` red from the known trips date bug on phones (S2F-185) and iOS UI without a result; code approved, no edit needed
- 2026-12-23 qa: pass (batch B) on PR 440 head `baa0a02e`: the four cards together in the running app, desktop and phone, light and dark; no tests added; `CI gate` red only on the known mobile trips journey, iOS UI still running
- 2026-12-23 conflict-resolver: batch B (PR 440) caught up with batch A `a46a1e43` and main `a290526f` (PR 438): head `e623edc7`; one conflict, `spec/services/personal_bests/change_spec.rb`, both sides' examples kept; `application.css` limit back to 21,000 (it is 20,853); quick checks and journeys pass, trips included; catch-up not clean
- 2026-12-23 reviewer: approve in batch B (PR 440, round 2, head `e623edc7`), 0 findings: `CI gate` green with iOS UI; catch-up with main `a290526f` leaves this card's lines unchanged
- 2026-12-23 risk-scorer: batch B (PR 440, head `e623edc7`, base `a46a1e43`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 150/150, 0 gaps, `CI gate` success; for Scott to merge, after PR 437
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `8b39db92`, head `5902bbc5` pushed, PR base now `main`. One real conflict (`app/controllers/catches_controller.rb`); a catch sent twice (S2F-200) keeps its Share button. Catch-up not clean; quick checks and mapped browser tests passed.
- 2026-12-24 reviewer: approve in batch B (PR 440, round 3, head `5902bbc5` on main `8b39db92`), 0 findings, `CI gate` green; no unscrubbed copy through a share link; `main` has moved to `eda10b87` and conflicts in `docs/feature_flags.yml`, so one more catch-up is needed
- 2026-12-24 qa: pass (round 4) in batch B (PR 440, head `5902bbc5` on main `8b39db92`), flag on, admins and off; a public catch sent twice keeps its Share button. Main has moved to `eda10b87`, so a new head follows
- 2026-12-24 risk-scorer: batch B (PR 440, head `5902bbc5`, main `8b39db92`): hard_stop/high (`gate_integrity`, the flag entry only), changed lines 151/151, 0 gaps, `CI gate` success; `main` is now `eda10b87` and conflicts, so the next head needs a re-score
- 2026-12-24 visual: batch B pass (round 1) at `5902bbc5` (PR 440) against main `8b39db92`: flag off nothing changed, blog pages included; flag on, Share button right and it no longer moves when tapped; desktop and phone, light and dark
- 2026-12-24 conflict-resolver: batch B (PR 440) merged with `main` `43a3cb5b` (S2F-210, S2F-211), head `9ebe1f3b` pushed. Three list conflicts, both sides kept; block rules and the catch card agree. Catch-up not clean; specs, app map and `bundle-audit` passed, slower checks after the next commit.
- 2026-12-24 reviewer: approve in batch B (PR 440, round 4, head `a7aedb57` on main `43a3cb5b`), 0 findings, `CI gate` green; S2F-169's flag paths, folded in, still need Scott's yes
- 2026-12-24 reviewer: batch B (PR 440) `Diff identity: same` on `c6ecf496` (main `1ff45dca`), approve kept; `CI gate` still running when read (08:20Z)
- 2026-12-24 qa: pass (round 5) in batch B (PR 440, head `c6ecf496` on main `1ff45dca`), flag on, admins and off; deleting a shared catch with the question on, blocks, and the photo during and after a location scrub all as they should be
- 2026-12-24 risk-scorer: batch B final (PR 440, head `c6ecf496`, main `1ff45dca`): hard_stop/high (`gate_integrity`, the appended flag entry only), changed lines 153/153, 0 gaps, `CI gate` success; for Scott to merge
- 2026-12-24 visual: batch B pass (round 2) at `c6ecf496` (PR 440) against main `1ff45dca`: flags off nothing changed; Share button right, edit page with `delete_confirm` on and trophy cards same as main; desktop and phone, light and dark
- 2026-12-24 release-watcher: **not released**. `CI gate` on `main` (`dd84b2cd`) failed at about 15:40Z only because iOS UI got no macOS runner (two attempts). Production stays on v300 (`1b987bb3`). Fix idea I-152; needs Scott to re-run iOS UI, then `CI gate`
- 2026-12-24 release-watcher: **released** as v302 (21:51:59Z, `a2e98804`, with PRs 455 and 446); post-deploy gate success (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51673443433), Sentry watch healthy to 22:23:36Z (weak evidence: no error event since 12-17). Flag `catch_share_link` left off

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

**On the batch branch (2026-12-23), `3787444d..baa0a02e`** (`card/S2F-160-161-162-167-batch`, pushed, no PR yet; covers S2F-160, 161, 162, 167)
1. Stylesheets. The blog and the share page now load `blog.css` and `catch_share.css`, linked only by their own views through the public layout's `:stylesheets` slot (web and app variants). They are tracked `dynamic`, not `reload` as `agentic_flow.css` is: Turbo adds and removes them without a full page load. `_share.scss` (the Share button) stays in `application.css`.
   - Gzipped bytes, budget 21,000: `application.css` 20,984 before, 20,585 now; 20,850 with PR 424 (`db1a324b`) merged in a scratch copy. PR 424 itself raises the budget to 21,100; that is no longer needed. `blog.css` 466 (new budget 700), `catch_share.css` 361 (600).
   - Same look: screenshots before and after of 13 pages (blog index in two orders, all four posts, three share pages, a dead link, FAQ, agentic flow, landing) at 1280, 412 and 320 px and with the iOS app's user agent, light and dark. 98 of 104 are pixel for pixel the same; the other 6 are the long one-word city, changed on purpose. Hover and focus were not captured.
   - `assets:precompile` (test environment) writes both files. No content security policy change: they are same-origin.
2. Long one-word city: `overflow-wrap: anywhere` on `dd`. New journey "shared catch: a very long one-word city stays inside the card". All four width checks of the share journeys now use `expectFitsScreen` (`e2e/support/journey.ts`), which compares with the configured viewport.
3. `shared_catches_spec.rb` "closes the share page and its photo at once". It passed from the start, being a guard; with the action changed to leave the catch public it fails (`expected [404, 404], got [200, 200]`).
- Red first (commit `a6ea150f`): `blog_spec` and `catch_shares_spec` "links its own stylesheet ...": only `/assets/application-...css` found; `bin/e2e` "the blog brings its own stylesheet ...": `Expected: 1 Received: 0`; "reaches sign-up": the same for `catch_share`; long city, phone: `Expected: <= 412 Received: 524` (desktop passed before too).
- Passed: `bin/verify --fast` (4,459 examples, 0 failures, 64 pending; 217 JS tests), `bin/lint`, `bin/rubocop`, `bin/tests-accompany-code`, app map; the four cards' and the blog's specs on the real clock and four `SPEC_CLOCK` values (443 each); 38 Playwright tests (blog pages, shared catch, share a catch, unticking share, privacy signal; setup included); performance and bundle budget gates.
- Failed, not from this change: the accessibility gate "admin pages (light theme)" on desktop, grey chart text on `/admin/ai_usage` (contrast 2.84). It fails the same way on `3787444d`. The rest of that gate passes.
- Not run: `spec/system`, the other journeys, a real iOS app. `CI gate`: no result read.

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/415, head `4a88b72029f8f102ea1790554e34dbcf19d50181`. Base is `card/S2F-161-shared-catch-photo-and-preview`, with S2F-167 merged in at `8eaf767a`; this card's own commits come after that. Do not merge before PRs 408, 412 and 413, then retarget to `main`. `origin/main` has moved on (`00b9ad95`) and is not merged in.

**After QA and visual review (2026-12-22), `87d30426..4a88b720`**
- A tap on Share no longer moves a button. "Link copied" and the link field are now items of the card's button row, as wide as the card, so each takes its own line below the buttons.
- Screen readers: the `role="status"` element is on the page before the tap, as before. While empty it takes no room but is not hidden; the journey finds it by its role while empty.
- Criterion 2 says "next to the button"; the message is now directly below the buttons, as the orchestrator asked.
- Red first: the copy journey now compares the place of all three buttons before a tap, after "Link copied" and after the link field. Before the fix it failed on phone and desktop: Share went from left 195, top 126 to left 21, top 174.
- Measured at 320, 360, 412, 768, 1024 and 1280 px: Share stays where it was in both cases. What is below the buttons still moves down by the height of the message or the field.
- `application.css` is still 20,972 of 21,000 bytes: the message reuses `m3-spot-card__meta`, and the width comes from `w-100`. `yarn budget` passes.
- Passed: `bin/verify --fast` (3,635 examples, 0 failures, 64 pending; 200 JS tests), `bin/lint`, `bin/tests-accompany-code`, the card's specs (305 examples), `share_controller.test.js` (9), and the "share a catch" and "shared catch" journeys (22 passed, desktop and mobile). Not run: `spec/system` and the rest of Playwright.

**After round 1 (2026-12-22), `272d1fa7..87d30426`**
1. Review finding 1 (`CI gate` red, no macOS runner): nothing to change in the code. This push starts a new run, not waited for.
2. Judge's ruling on criterion 5: the photo line now reads "The link shows your photo only after it passes an automatic check." When it shows is unchanged, and the spec names stay.
3. Optional 2: `change_spec.rb` "loads the changed cards once, until the next capture". It fails with the memo removed (6 queries instead of 0).
4. Optional 3: the S2F-151 comment is back above "Your species".
5. Not done here: Optional 1, which the judge gave its own card.
- Red first (commit `9f1dcd28`): "says the photo is still being checked": the new line was not on `/catches`; "logbook share buttons add no query per catch": expected 2 lines, got 0.
- Passed on `87d30426`: `bin/verify --fast` (3,635 examples, 0 failures, 64 pending; 200 JS tests), `bin/lint`, `bin/rubocop`, `bin/tests-accompany-code`, the card's specs (305 examples), and the "share a catch" and "shared catch" journeys (22 passed, desktop and mobile). Not run: `spec/system` and the rest of Playwright.

**Quick checks on `2ed8ebb1` (2026-12-22)**
- Passed: `bin/verify --fast` (3,626 examples, 0 failures, 64 pending; 200 JS tests), `bin/lint`, `bin/rubocop`, `bin/app-map --check`, brakeman (0 warnings), `yarn budget`. Against `8eaf767a`: `bin/tests-accompany-code`, `bin/changed-lines-coverage` (Ruby 57/57 lines, 23/23 arms; JS 20/20 lines, 4/4 arms).
- The six edited Ruby spec files passed under `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end` and `leap-day`.
- `bin/e2e e2e/journeys.spec.ts -g "share.a.catch" --repeat-each=3`: 18 passed, desktop and mobile. The shared-catch, logbook, personal-bests and link-post journeys passed too. Run from a copy of the script with its own ports.
- Failed here, not from this card: the accessibility gate "admin pages (light theme)", on the grey text in a chart on `/admin/ai_usage`. It fails the same way on `8eaf767a`. I ran only part of the suite; CI runs all of it.
- Not run: `spec/system` (the installed ChromeDriver does not match the browser here); CI runs it.

**CI gate** on `4a88b720`: started by the push, not waited for.

**Red first** (commit `ee8d8ee7`)
- `catch_share_spec`: `undefined method 'shareable_ids' for class CatchShare`; the same for `photo_pending_ids` and `share_title`
- `catches_helper_spec`: `undefined method 'share_button?'`
- `catches_spec`, "the Share button": 8 of 8 failed. "shows Share on the owner's public catches": the button's catch ids were missing, `[]`; "says the photo is still being checked": the line was not on `/catches`; the others: expected the public catch's id, got `[]`
- `feed_spec` "own catches in the feed have no Share": failed on its last step, that the logbook does have one
- `list_preloads_query_growth_spec` "logbook share buttons add no query per catch": expected 2 buttons, got 0
- `share_controller.test.js`: the controller file does not exist
- `bin/e2e ... -g "share.a.catch"`: 6 of 6 failed, `getByRole('button', { name: 'Share ...' })` not found
- Changed after the red run: the card lookup in `catches_spec` found the outer frame; the "asks nothing" unit example created its catch inside the count; the query test leaves out the paginator's count (point 2 below).
- Green from the start: `/c/<token>/photo`, in five spellings, in `catch_shares_spec` "opens at every spelling of the address that CatchShare.link? knows" (the small job left by S2F-167).

**Files**: `app/services/catch_share.rb`, `app/services/catch_share/rules.rb` (new), `app/controllers/catches_controller.rb`, `app/controllers/concerns/catch_cards.rb` (new), `app/helpers/catches_helper.rb`, `app/services/personal_bests/change.rb`, `app/views/catches/_catch.html.erb`, `app/javascript/controllers/share_controller.js`, `components/_share.scss`, the icon font and its list (`share`), `docs/app_map.yml`, specs, `e2e/journeys.spec.ts`.

**For the reviewer**
1. Criterion 3 says no button in the feed. By reading the code: an angler who edits their own catch inside a feed card gets the card back with the button, until the next load. The save's answer is the same one the logbook gets, as the design asks, and the PB chip already behaves this way.
2. Criterion 6: a full page of 20 runs one more query than a page of 2, the paginator's `COUNT(*)`, which is there without the button. The test leaves out that statement and compares the rest, cache hits included.
3. Criterion 5: a `flagged` photo whose report an admin allowed never gets a `safe` verdict, so it keeps the photo line. With the new words that line is true for it too.
4. A share sheet that refuses to open for any reason other than being dismissed falls back to copying. The card does not cover that case.
5. Two new Ruby files, because rubocop's 100-line class limit was reached: `CatchShare::Rules` holds the rules by angler and the batched answers, and `CatchCards` holds what the save answers set. `PersonalBests::Change#changed_catches` now remembers its answer, so the controller and the view do not load it twice. Neither new file is in the flag's `code` list, as the card says not to edit `docs/feature_flags.yml`.
6. Fixed in `4a88b720`: the button moved to the next line when "Link copied" appeared.
7. `application.css` is 20,972 bytes of its 21,000-byte budget (20,922 before). The next stylesheet change will probably go over.
8. `bin/rails fonts:material_symbols` is broken: Google's font address no longer ends in `.woff2`, which its pattern expects. I built the font with the task's own steps and a corrected pattern, outside the repo. The task needs a small fix of its own.

## Review

Verdict: approve

Round 3, 2026-12-22, head `4a88b72029f8f102ea1790554e34dbcf19d50181`, range `87d30426..4a88b720`. `CI gate` on this head: success (run 51129420581), all nine workflows that apply. No findings.

History: round 1, changes on `2ed8ebb1`: `CI gate` red only because no macOS runner was acquired; no code findings. Round 2, approve on `87d30426`: conflict resolution right against both parents, photo line as the judge ruled. Both stand for the code this range leaves alone.

**The delta** (one stylesheet, two class lists in `_catch.html.erb`, one journey)
- Criterion 2 as reworded: "Link copied" and the link field each get their own line directly below the buttons, and neither moves a button.
- The `role="status"` element is on the page before the tap and never `display: none`, so it can still announce. The controller did not change.
- Test first (`78710c76`). With the old layout put back, the journey fails on desktop and phone: Share goes from left 195, top 126 to left 21, top 174.

**In the browser** (Chromium, own server and database, since removed; clipboard replaced by a stand-in for the failing copy)
- 24 cases: 1280, 1024, 768, 412, 360 and 320 px, light and dark, logbook and catch page. No button moved in any of them, after "Link copied" or after the link field.
- I looked at the 1280 and 412 px cards in both themes, and some at 360 and 320: text and field are readable, the focus ring shows, nothing overlaps or is cut off. The three phone widths do not scroll sideways. The page is wider than the screen at 768 and 1024 px before a tap too, as QA and the visual review saw on the base.
- The three "share a catch" journeys: 6 passed, desktop and mobile. `yarn budget`: `application.css` still inside its budget.
- Not looked at: Safari, Firefox, the iOS app, a real screen reader, a card with a photo or the photo line.

**Optional**
1. `app/assets/stylesheets/components/_share.scss:9`: while empty, the status is `position: absolute` with `w-100`, and no parent is positioned, so it measures as wide as the screen (412 px, starting 37 px in). It has no height, and Chromium does not scroll for it; I could not check Firefox or Safari. `max-width: 0` in that rule would rule it out.

Review-only principles: 1 ok; 2 n/a; 3 n/a (none added); 4 n/a; 5 ok; 6 n/a; 7 n/a; 8 n/a; 9 ok (fails with the old layout); 10 ok; 11 ok (journey runs at phone and desktop width; no system spec); 12 ok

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
**A. The combination (`aee1f63f..3787444d`)**: ok. All four heads are ancestors, and a line-by-line comparison finds no lost line; what differs is only the hand-resolved places.
- `CatchesController#show` keeps `for_viewer` and `offer_share`. Specs fail if either is undone (4 and 2 failures).
- With S2F-168, S2F-170 and S2F-172: nothing found that only the combination could cause. Details in the other three cards.

**B. New work (`3787444d..baa0a02e`)**: ok
- In Chromium, web and iOS user agent, phone and desktop, with and without `DNT: 1`, each new stylesheet held back 600 ms: 16 steps between FAQ, blog, agentic flow, a 404, the share page, a dead link and the landing page, Back and Forward included, plus logbook to blog and share page. Checked on every animation frame: no frame showed the blog or the share page without its style. The style is gone after leaving, and the next page is right.
- No reload loop. A blog visit is one request. The share page is one fetch and one full load, as designed (`turbo-visit-control`). Switching the signal on costs one extra load, once.
- If the blog's stylesheet fails to load, the page shows unstyled and stays put.
- Look: computed styles of every element on the share page, blog index, a post and the FAQ are identical before and after, light and dark, web and app, except the intended `overflow-wrap`.
- Caching: the blog's one-hour public copy names its stylesheet by digest. The share page stays `no-store`.
- Budgets: `application.css` 20.6 of 21.0 kB, limit unchanged; the two new sheets have limits of their own.
- Tests are real: `reload` instead of `dynamic`, no link, no slot in the app layout, no wrap (524 px on a 412 px phone) and "Make private" doing nothing each fail a test. `expectFitsScreen` is stricter than the check it replaces. Failing specs were committed first; the "Make private" spec is a guard and passed from the start.
- Ran in a scratch copy: 1,900 examples, 0 failures, 14 pending (Azurite not running here; its CI workflow is green), 324 JS tests, 39 Playwright tests. Not run here: `spec/system` (green in CI), Safari, the iOS app itself.

**Optional**
1. `app/views/agentic_flows/show.html.erb:4`: still tracked `reload`, so every Turbo visit to or from that page loads it twice, blog included. It was so before; `dynamic` would end it.
2. Turbo waits at most 2 seconds for a new stylesheet; on a slower connection the blog can show unstyled for a moment. Accepted.
3. `app/controllers/concerns/catch_cards.rb:3-7`: the comment says the feed and profiles show no PB chip. Since S2F-152 they do (`feed_controller.rb:44`, `profiles_controller.rb:36`); only the Share button is missing there.

Review-only principles (batch): 1 ok; 2 ok; 3 n/a (no check disabled); 4 n/a; 5 ok; 6 ok; 7 n/a; 8 n/a; 9 ok; 10 ok; 11 ok (journeys on phone and desktop; no system spec); 12 ok

## QA
Verdict: pass

Round 5, 2026-12-24, in batch B (PR 440), head `c6ecf4964d3f91659c220a7ff6935299b089773e`, on main `1ff45dca`. Flag on unless said.
History: round 1 pass at 87d30426; round 2 pass at 4a88b720; batch B pass at baa0a02e (2026-12-23) and 5902bbc5 (2026-12-24).

| # | Result | Evidence on this head |
| --- | --- | --- |
| 1 Share button and sheet | pass; real share sheet not tested | Named specs, Vitest, journey. By hand on the logbook and the catch page: with a stand-in share sheet the title is "24 in <species> on Spot2fish" and the link opens signed out; nothing names the spot |
| 2 copy without a sheet | pass | Vitest, journey. By hand: "Link copied", and the copied link opens |
| 3 no button when the link is closed | pass | Named specs. By hand none on a private, reported or another angler's catch, when suspended, 18 tomorrow or 14, on the feed or a profile, or with the flag off; there for an adult, no birthdate and 18 today. At the admins stage only the admin has it |
| 4 editing adds and removes it | pass | Named specs, journey, both sizes |
| 5 photo line | pass | Named specs |
| 6 same number of queries | pass | Named spec |

**A public catch sent twice (S2F-200) keeps its Share button.** In the open logbook, sent as a form twice, and as the phone's late JSON and then the form: one catch, one card, one button, and the copied link opens; still there after a reload. A private catch sent twice gets no button, nor does a public one with the flag off. Spec: `catch_client_uuid_spec.rb` "form Turbo Stream, which keeps the Share button on a public catch".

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
History: round 1 (2026-12-22) pass at `87d30426`, with one cosmetic point since fixed (the button moved when tapped); batch B round 1 (2026-12-24) pass at `5902bbc5` against `8b39db92`.

Verdict: pass

**Flags off, against main** (desktop 1280, phone Pixel 7 412): nothing changed.
- Standard suite, one run, 23 pages at each width: 45 of 46 passed. The other is `/profiles` on the phone, noise: the order of the anglers is seeded from the sign-in time. `tmp/visual/batch-b-440-r2/suite-off-run1/`
- Compared again with no pixel difference allowed, light and dark: the blog, FAQ, fish and 404 pages, the logbook and seven catch pages, two edit pages, the Trophy Case and six trophy pages, the feed's Catches tab, two profiles. 136 of 136 passed.

**`catch_share_link` and `delete_confirm` on**, the signed-in pages of that list again: only the logbook and the pages of the catches that may be shared differ from main. The edit pages, trophy cards, the feed's Catches tab and the private and reported catches are identical. An angler's own profile differed only by its clock ("about 4 hours ago" became 5) and matches main captured at the same time.

**The Share button**, desktop and phone, light and dark:

| Page | Class | What changed |
| --- | --- | --- |
| `/catches` and the page of each own public catch | intended | Criterion 1: an outlined "Share" button after "Edit", same height and style |
| The same, photo not screened | intended | Criterion 5: the small grey line under the buttons |
| Private or reported catch, trophy cards, the feed's Catches tab | no difference | Criterion 3 |

- The button does not move when tapped. "Link copied" and the link field sit on their own line below it (criterion 2). The share sheet and the clipboard were stand-ins.
- **With `delete_confirm` on:** the edit page looks the same as on main. "Delete catch" asks "Delete this catch? This can't be undone.", and saying no stays on the page. A catch edited inside its logbook card keeps Share after saving (criterion 4).

Seen, not from this card: on the edit form the trophy hint ("Add a photo and share this catch ...") breaks into three narrow columns, the link in the middle one. Main shows the same.

Photos are drawn, not real ones. Not checked: Safari, the real iOS app, the real share sheet, a real chat preview.

Screenshots: `tmp/visual/batch-b-440-r2/share/{desktop,mobile}-{tap,logbook,edit,card-after-save}*.png`, against main in `tmp/visual/batch-b-440-r2/strict-on/`. For Scott: `/mnt/project-files/catch-share-link/final/share-button-phone.png`.

## Privacy
Re-checked 2026-12-24 at PR 440 head c6ecf496 on main 1ff45dca: **pass**, 0 new findings; the 2 earlier LOW ones stand (Google Analytics outbound clicks, Sentry token = I-133). Recorded by the orchestrator.

Verdict: pass (privacy-auditor, 2026-12-22, 8eaf767a..2ed8ebb1). HIGH 0 / MEDIUM 0 / LOW 0. Ran 287 Ruby specs and probes: no button or token for a closed catch, another angler, an under-18 account, or in the feed, profile or discover. Not tested with real analytics loaded, a real share sheet or the iOS app.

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

History: 2026-12-22 S2F-161 (`f66c1f39`) and S2F-167 (`78af5e1d`) merged in as `272d1fa7`, conflicts in `app/services/catch_share.rb` and `docs/app_map.yml`, both sides kept; then batch B (PR 440, head `e623edc7`); 2026-12-24 batch B onto main `8b39db92` (head `5902bbc5`: S2F-200 overlap, a catch sent twice keeps its Share button), PR base now `main`; then onto `43a3cb5b` (this one).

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
