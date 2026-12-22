---
id: S2F-162
title: Anglers get a Share button on their own public catches
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
pr: null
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
3. There is no Share button on a private catch, a catch under review, another angler's catch, any catch in the feed or on a profile, or any catch of an angler who is suspended, a smoke-test account or outside the flag. A catch gets the button only when its link would open.
   Verify: integration: `spec/requests/catches_spec.rb` "no Share on private, reported or other anglers' catches", "no Share for a suspended angler or with the flag off"; `spec/requests/feed_spec.rb` "own catches in the feed have no Share" · unit: `spec/services/catch_share_spec.rb` "shareable_ids agrees with find! for every closed case"
4. Editing a catch from private to public adds the button to the card without a reload, and public to private removes it. Other cards the save re-renders (S2F-150's personal-best changes) keep theirs.
   Verify: e2e: `e2e/journeys.spec.ts` "share a catch: making it public adds Share, private removes it" · integration: `spec/requests/catches_spec.rb` "update re-renders Share to match", "re-rendered personal-best cards keep Share"
5. While a public catch's photo has no `safe` verdict, a line by the button says "Your photo is still being checked. The link shows it once it clears." A catch with no photo shows no such line.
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

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->
