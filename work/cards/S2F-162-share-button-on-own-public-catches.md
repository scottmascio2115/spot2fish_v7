---
id: S2F-162
title: Anglers get a Share button on their own public catches
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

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

## QA
Verdict: pass (round 1, 2026-12-22, head `87d304265ae3f88447d3016763612cb9bb3a44da`)

| # | Result | Evidence |
| --- | --- | --- |
| 1 | pass; real share sheet not tested | Journey "the owner shares a public catch and the link opens signed out", desktop and mobile; `catches_spec` "shows Share on the owner's public catches"; Vitest. The sheet is a stand-in in every test. By hand: also on logbook page 2 and with the iOS app's user agent |
| 2 | pass | Journey "copies the link where there is no share sheet", both sizes; Vitest. By hand: Tab, Enter and Space work, focus stays on the button, the `role="status"` text empties and fills again on a second copy; if copying fails the field has focus with the link selected. A sheet that refuses (`NotAllowedError`, `DataError`, a thrown `TypeError`) falls back to copying, no console error |
| 3 | pass | `catches_spec` "no Share on private, reported or other anglers' catches", "no Share for a suspended angler or with the flag off"; `feed_spec`; `catch_share_spec` "shareable_ids agrees with find! for every closed case". By hand: 0 buttons on feed and own profile with own public catches showing |
| 4 | pass | Journey "making it public adds Share, private removes it", both sizes; `catches_spec` "update re-renders Share to match", "re-rendered personal-best cards keep Share" |
| 5 | pass | `catches_spec` "says the photo is still being checked", "no photo line without a photo"; seen at 320 px in light and dark |
| 6 | pass | `list_preloads_query_growth_spec` "logbook share buttons add no query per catch" |

**What I ran**
- Eight spec files, 343 examples, 0 failures, plain and with `SPEC_CLOCK` `utc-midnight`, `month-end`, `year-end`, `leap-day`. `share_controller.test.js`: 9 passed.
- Journeys "share a catch", "shared catch" and the logbook's "unticking share": 22 passed, desktop and mobile.
- By hand in Chromium at 320, 360, 768 and 1280 px, light and dark, with a 67-character species name and a photo: the card never overflows, and axe finds nothing on it before or after the photo line. Screenshots: `/tmp/qa162-shots/`.
- `bin/verify --fast`: passed (3,635 examples, 0 failures, 64 pending; 200 JS tests). `bin/spec-for` found nothing to run on a clean tree. `CI gate` on this head: success.
- No file in this card is a subject in `config/mutation.yml`. No tests added, so the head is unchanged.

**Found, none blocking**
1. "Link copied" does not fit beside the buttons at 1280 px either, not only on a narrow card (Dev, point 6). The Share button drops 48 px to the next line when clicked, so a second click in the same place misses it.
2. A page opened before the catch went private or was reported in another tab still copies the link and says "Link copied". The link answers 404, and the button is gone after a reload. The card asks for no server call, so this is as designed.
3. An angler who edits their own catch in the feed sees Share there until the next load, as the judge accepted.
4. Not this card: at 768 px the top navigation makes every signed-in page 1,100 px wide (`/spots` and `/trips` too).

**Not tested**: a real share sheet, the iOS app, Safari or Firefox, a real screen reader, `spec/system`. Flag off was checked by specs, not in the browser.

## Visual
Round 1, 2026-12-22, head `87d30426` against a scratch merge of S2F-161 (`f66c1f39`) and S2F-167 (`78af5e1d`), which merged without conflict. Not main.

Verdict: pass, with one cosmetic point

Viewports: desktop (1280) and phone (Pixel 7, 412). Default page list plus the card's own pages, one server at a time on one port and one scratch database, flag `catch_share_link` on. The card's pages were compared with zero tolerance, light and dark, two runs. Drawn photos, not real ones. The tap was also looked at on 320, 360, 768 and 1024 px wide screens, light only, with the share sheet and the clipboard replaced by stand-ins.

| Page | Class | What changed |
| --- | --- | --- |
| `/catches`, `/catches/<id>`, own public catch | intended | Criterion 1: an outlined "Share" button after "Edit", same height and style, icon drawn. Beside the PB chip and with a long species name nothing collides. At 320, 360 and 768 px it starts on its own line |
| The same, photo not screened | intended | Criterion 5: the line under the buttons, two lines long, in the card's small grey text |
| After a tap: "Link copied" | intended | Criterion 2: next to the button, readable in both themes. See the cosmetic point |
| After a tap when copying fails | intended | Criterion 2: the field is as wide as the text column, whole address selected, focus ring visible in both themes. It shows the end of the address, not the start |
| Private catch, reported catch | no difference | criterion 3 |
| Posts feed, profile, share page, default pages | no difference | criterion 3 for the feed and profile |

Cosmetic, not blocking: the tap moves the button. "Link copied" (or the field) no longer fits beside "Edit", so Share drops one line, 48 px, from under the finger, and what is below it moves down. The Dev note calls this "a narrow card", but it happens at 412, 1024 and 1280 px; at 320, 360 and 768 px it does not, because Share is already on its own line. Nothing overlaps or is cut off. Done looks like: the button stays where it was tapped, for example with the message on a line of its own below the row. See `mobile-tap-no-photo-light.png`, `desktop-tap-pending-photo-light.png`.

Not from this card: at 768 and 1024 px the top bar is wider than the screen and the page scrolls sideways; the same on the base.

Noise: none.

Not checked: the real share sheet, Safari, the iOS app.

Screenshots: `tmp/visual/S2F-162/` in the main checkout (`*-logbook-*-before-after.png`; `*-tap-*.png` show before, copied, field).

## Privacy
Verdict: pass (privacy-auditor, 2026-12-22, 8eaf767a..2ed8ebb1). HIGH 0 / MEDIUM 0 / LOW 0. Ran 287 Ruby specs and probes: no button or token for a closed catch, another angler, an under-18 account, or in the feed, profile or discover. Not tested with real analytics loaded, a real share sheet or the iOS app.

## Conflicts

Verdict: resolved (2026-12-22). New head `272d1fa713b4671aad1bbb9d1bff0660dcd6c1ba`, pushed; old head `2ed8ebb1`. `main` not merged, on purpose: the base cards are not on it yet.

Catch-up: not clean

**Merged in**
- S2F-161 at `f66c1f39` (was `9f47f2ab`), merge commit `2a528afd`: conflicts in two files, below.
- S2F-167 at `78af5e1d` (was `b115cbe5`), merge commit `272d1fa7`: no conflict, one new spec; the tree is exactly git's own merge.

**Conflicts**
- `app/services/catch_share.rb`. S2F-161 wanted a missing rendition stored again under the same row and key, never dropped (`photo_jpeg`, `download_or_restore`, `kept?`). S2F-162 wanted the sharing rules in `CatchShare::Rules`, `screened_safe` behind `photo`, and a `fish` helper for both titles. They only met where private methods sit side by side: S2F-161's three methods and S2F-162's code are both kept as written. `rendition_of` is gone, as in S2F-161; nothing calls it.
- `docs/app_map.yml`. S2F-161's new rendition note is kept, then S2F-162's Share button note. S2F-161's line "No page hands out a link yet (S2F-162)" is left out, because this card makes it untrue.
- `spec/services/catch_share_spec.rb` merged by itself; both cards' examples are there.

**Quick checks on the new head**
- `bin/verify --fast`: passed (3,634 examples, 0 failures, 64 pending; 200 JS tests). `bin/lint`: passed.
- Request, service, job and helper specs of S2F-161, S2F-162 and S2F-167: 375 examples, 0 failures. `share_controller.test.js`: 9 passed.
- Playwright, desktop and mobile, "shared catch", "share a catch" and "unticking share" journeys: 22 passed.
- Not run: `spec/system`, the rest of Playwright; `CI gate` started by the push, not waited for.

**`bin/catch-up-check`** has no answer for two stacked bases, so it was run on the S2F-161 merge with that branch as "main": old base `9f47f2ab`, old head `2ed8ebb1`, new main `f66c1f39`, new head `2a528afd`. Exit 1:
- merging the old head with the new main conflicts
- main changed `app/services/catch_share.rb` and `spec/services/catch_share_spec.rb`, which the card's diff touches
- the card's diff of `app/services/catch_share.rb`, `docs/app_map.yml` and `spec/services/catch_share_spec.rb` differs after the catch-up

History: 2026-12-22 S2F-161 and S2F-167 merged in, resolved.
