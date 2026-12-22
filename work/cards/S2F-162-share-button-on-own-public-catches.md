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
2. Without a share sheet, tapping Share copies the link and says "Link copied" next to the button, announced to screen readers. If copying fails, the link appears in a selected read-only field.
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev

PR: https://github.com/scottmascio2115/spot2fish_v7/pull/415, head `87d304265ae3f88447d3016763612cb9bb3a44da`. Base is `card/S2F-161-shared-catch-photo-and-preview`, with S2F-167 merged in at `8eaf767a`; this card's own commits come after that. Do not merge before PRs 408, 412 and 413, then retarget to `main`. `origin/main` has moved on (`00b9ad95`) and is not merged in.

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

**CI gate** on `87d30426`: started by the push, not waited for.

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
6. After a tap on a narrow card, "Link copied" does not fit on the row, so the button moves to the next line together with it.
7. `application.css` is 20,972 bytes of its 21,000-byte budget (20,922 before). The next stylesheet change will probably go over.
8. `bin/rails fonts:material_symbols` is broken: Google's font address no longer ends in `.woff2`, which its pattern expects. I built the font with the task's own steps and a corrected pattern, outside the repo. The task needs a small fix of its own.

## Review

Verdict: changes

Round 1, 2026-12-22, head `2ed8ebb150b169ce58ce208749493c73cf105493`, card diff `8eaf767a..2ed8ebb1` (PR 415). One finding, the red `CI gate`. No code findings: the code needs no change for this verdict to become an approve.

1. **`CI gate` is red on this head**, and the reviewer rules count that as `changes` whatever the cause (`docs/ci.md`). The only cause is iOS UI, run 51079367318: job "XCUITest (app + dev server)" was cancelled in both attempts after 15 minutes with "The job was not acquired by Runner of type hosted even after multiple attempts" (macOS capacity). No step ran, so it says nothing about the code. The other eight workflows that apply succeeded, including RSpec with system specs, Playwright e2e, Lint, PR gates and Runtime smoke. Done looks like: `CI gate` green on the next head, and that head's card diff the same as this one apart from the merged S2F-161 fix.

**What I ran** (scratch copy, own database, since removed)
- The card's Ruby specs on this head: 299 examples, 0 failures. `share_controller.test.js`: 9 passed.
- 16 Ruby faults, one at a time (each sharing rule dropped, ids not set on index or show, replaced cards left out, a lookup per card, the photo rule inverted): 15 failed a spec. The survivor is Optional 2. 6 JS faults: all failed a test.
- Not run here: Playwright. I relied on the green CI job for the three journeys.

**Points the developer raised**
- Edit inside a feed card shows Share until the next load (by reading, not run): not a finding. The design decisions tell `update` to set the ids for every card it re-renders, and nothing in that answer says which page asked. It is the angler's own catch and only when its link opens, so nothing leaks. Criterion 3's wording and that decision do disagree, though: the judge should record "on load" in criterion 3, or ask for a follow-up.
- Criterion 6: accepted. I measured 22 queries for 2 and for 19 catches, 23 for 20; with the flag off 18, 18 and 19. The extra one is the paginator's `COUNT(*)`, there without this card. The test's filter matches only that exact statement, and a lookup per card fails it.
- New files missing from the flag's `code` list: not a finding, the card forbids the edit. See Optional 1.
- Sheet refused for another reason: copying is right. The angler still gets the link, and a refused clipboard shows the field. Unit-tested.
- `application.css` 28 bytes under budget: within the gate. The next stylesheet card has to trim or raise it.
- Icon font built by hand: accepted. Comparing both files, the new one has the same revision and axes, all 108 old icon names, and only `share` added. The broken rake task needs its own card.

**Optional**
1. `docs/feature_flags.yml:213`: the card assumed the entry already lists the files, but the flag check itself moved to `app/services/catch_share/rules.rb:30`, and `concerns/catch_cards.rb` and `share_controller.js` are new. This is a `privacy` flag and `code` is what its reviewers read first, so add all three before it moves to admins, with the judge's OK.
2. `app/services/personal_bests/change.rb:50`: no spec fails when the "loaded once" memo is removed; the save would just load the cards twice.
3. `spec/requests/catches_spec.rb:1263`: the S2F-151 comment now sits above the Share block instead of "Your species".
4. A photo flagged by screening and then allowed by an admin says "still being checked" for good. That follows criterion 5 as written; worth an idea, since the line is untrue there.

Review-only principles: 1 ok (title has size and species only); 2 n/a; 3 n/a (none added); 4 n/a; 5 ok (failure paths unchanged); 6 n/a (feed code unchanged); 7 n/a; 8 n/a; 9 ok (one untested memo, Optional 2); 10 ok (`not_under_review`, own catches only; blocks still asked when the link opens); 11 ok (journeys run at phone and desktop width with an overflow check; no system spec); 12 ok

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
