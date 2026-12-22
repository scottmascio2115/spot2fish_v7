---
id: S2F-091
title: Your crew's recent bite reports on a spot page ("Slow bite, 2 days ago"), owners and followers only
status: released         # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-053
branch: card/S2F-091-crew-bite-reports-on-spot
depends_on: [S2F-089, S2F-090]   # rules (crew_recent, viewable_by?); helper, flag and registry entry
touches_schema: false
ios: false
flag: spot_bite_reports
hard_stop: []           # no docs/feature_flags.yml edit: S2F-090's entry already lists these files
overlaps: [S2F-090, S2F-083]     # judge: S2F-083 edits spots/show.html.erb; app/views/spots/show.html.erb, app/helpers/spot_reports_helper.rb
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 350
---

## Why
I-053: the crew should see "slow bite, 2 days ago" on a spot page and have a reason to come back
and plan, without a public map of who was where. This card renders S2F-089's crew rule on the
spot page. It is the privacy-sensitive half of Slice 1 (a report says when someone was at a
spot), so it needs a privacy-auditor pass and the flag is Scott's to widen.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A spot's owner (and each co-owner), and a viewer who follows the reporter, see "Recent bite reports" on the spot page with up to 3 reports from the last 7 days, newest first, each with the reporter's avatar and name (linking to their profile), the bite label, "today" / "2 days ago", the note, and the ice line with its state-agency disclaimer when one was given.
   Verify: e2e: `e2e/journeys.spec.ts` "bite reports: a follower and the spot owner see a crew report, a stranger does not, reporting hides it" (desktop and Pixel 7) · integration: `spec/requests/spot_reports_crew_spec.rb` "the owner sees a stranger's report on their public spot", "a follower sees it", "shows at most 3, newest first, with the ice line and disclaimer"
2. Nobody else sees a report: not a stranger (neither owner nor follower) even on a public spot, not anyone blocked by or blocking the reporter, not after 7 days, not while it is under review (except its author, in their own list), not from a smoke-test account; the viewer's own reports are not repeated here (they are in "Your bite reports here"). With nothing to show the section is not rendered.
   Verify: integration: `spec/requests/spot_reports_crew_spec.rb` "a stranger on a public spot sees none", "a report older than 7 days is gone", "a report under review is hidden", "the viewer's own reports are not repeated", "no section with nothing to show"; `spec/requests/block_visibility_spec.rb` "a blocked or blocking angler's bite report never shows on a spot page"
3. Each crew report has the usual Report button; reporting it shows "Reported", hides it from every other viewer at once and puts it in the admin queue.
   Verify: e2e: same journey · integration: `spec/requests/spot_reports_crew_spec.rb` "a reported crew report is hidden from the next viewer"
4. The section shows no coordinates, map, spot address or link to another spot, and no bite report appears on any public or crawlable page (public spot pages, state/city hubs, sitemap) or in the feed, discover or profile pages.
   Verify: integration: `spec/routing/location_privacy_sweep_spec.rb` (spots#show with a crew report: no raw lat/long in the body); `spec/requests/public_spots_spec.rb` "never shows bite reports"; `spec/requests/block_sweep_spec.rb` listing pages carry no bite-report marker text
5. With `spot_bite_reports` off for the viewer no section renders; with it on, the section adds a fixed number of queries whatever the number of reports, reporters and followers (no N+1).
   Verify: integration: `spec/requests/spot_reports_crew_spec.rb` "flag off: no crew section", "query count is the same for 1 and 3 reports from 3 reporters"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- No new route or controller action. `spots/show.html.erb` renders `spot_reports/_crew.html.erb` between the "How was it?" card and "Your bite reports here", inside the same `FeatureFlag.enabled?(:spot_bite_reports, current_user)` check, from `SpotReport.crew_recent(@spot, current_user).includes(user: { avatar_attachment: :blob })` (S2F-089's rule; do not re-implement any part of it in the view or controller).
- Markup: a `card mb-2` with id `crew_bite_reports`, header `m3_icon('groups')` "Recent bite reports", a list; each item: `avatar_tag` + `capitalize_name(user.name)` linked to `profile_path(user)`, `bite_label`, `time_ago_in_words(created_at)` + " ago" (or "today" for the current day), note escaped as plain text, `ice_line` from `SpotReportsHelper` (S2F-090), and `render 'shared/report_button', reportable: report`. A short hint under the header: "Bite reports from anglers you follow, and from anyone on a spot you own, in the last 7 days." (Judge 2026-12-17: the refiner's "From this spot's owners' crew" was wrong for a follower viewing a spot they do not own.) No other copy.
- No coordinates, `display_lat/long`, map controller, spot address or links other than the reporter's profile and the report button.
- `SpotsController#show` is not changed (it still only calls `SpotPatterns.mark_shown!`).
- Smoke-test and official accounts: smoke-test reporters are excluded by the rule; official accounts are treated like anyone (they never post reports today).
- `docs/app_map.yml`: the new partial and spec to the `spots` feature; the `spots` notes gain one line: "Bite reports: crew_recent (owners and the reporter's followers, 7 days, 3, not under review, no blocks) is the only reader for other anglers."

## Out of scope
- A crew feed item for a "hot" report and bite mode's Done offering a report (Slice 2): DEFERRED.
- Push or email to the crew about a report; any public, map or aggregate ("bite index") view of reports.
- Changing the visibility rule itself (S2F-089) or the form/own list (S2F-090).

## Notes for the developer
- Files: `app/views/spot_reports/_crew.html.erb`, `app/views/spots/show.html.erb`, `docs/app_map.yml`, `spec/requests/spot_reports_crew_spec.rb`, `spec/requests/block_visibility_spec.rb`, `spec/requests/block_sweep_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb`, `spec/requests/public_spots_spec.rb`, `e2e/journeys.spec.ts`.
- Invariants: spot privacy (crew-only; nothing crawlable; privacy-auditor runs on this PR); blocks both ways; `Reportable` (auto-hide on report); N+1 (prosopite raises: `includes` the user and avatar; `reported_by_current_user?` is already memoised per type; `blocked_either_way_ids` is memoised); `ensure_eula!` untouched.
- Journey (two browser contexts): angler B posts on a public spot owned by angler C; angler A follows B and sees B's report on that spot page; C (owner) sees it; D (follows nobody) sees no section; A reports it, and C no longer sees it on reload.
- `docs/feature_flags.yml` must not change in this PR; if a file of this card is missing from the entry's `code:` list, stop and send the card back rather than editing the entry.
- Visual reviewer: spot page with 3 crew reports (one with ice), both viewports.
- Rollout reminder (for the flag-rollout run and Scott): `spot_bite_reports` is class privacy, so every widening is Scott's; it should not go past admins before S2F-092 (its metric) is released.

## Log
- 2026-12-17 refiner: created
- 2026-12-17 judge: approve (gate 1 round 1); judge corrected the hint copy to match the S2F-089 rule and filled overlaps (S2F-083); privacy-auditor required; flag widening is Scott's (privacy class), not past admins before S2F-092 is released

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/350 (base main; stacked on S2F-090's head 3b93d9b / PR #348, so it carries S2F-090's commits until #348 merges). Head `8006941`.
- Quick checks (2026-12-18): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` ok, `bin/app-map --check` OK, `bin/changed-lines-coverage --only ruby --base origin/main` 48/48 lines and 18/18 arms. No `app/javascript/` change (no `yarn test` needed beyond --fast's Vitest run).
- CI gate on `8006941`: green.
- SPEC_CLOCK utc-midnight / month-end / year-end / leap-day: the 7 touched spec files, 209 examples, 0 failures each.
- Red first (commit `ecdee28`, before any code):
  - `bin/rspec spec/requests/spot_reports_crew_spec.rb` (11 of the new examples): `expected 'nil.present?' to be truthy, got false` / `undefined method 'to_html' for nil` / `Enumerable::SoleItemExpectedError` (no `#crew_bite_reports` rendered); "query count ..." failed `expected '[].present?' to be truthy`. (Refusal examples, flag off and the turbo-stream removal passed already: the section did not exist.)
  - `bin/rspec spec/helpers/spot_reports_helper_spec.rb -e bite_report_age`: `NoMethodError: undefined method 'bite_report_age'`
  - `bin/rspec spec/requests/block_visibility_spec.rb -e "bite report"`: `NoMethodError: undefined method 'text' for nil` (no crew section for the bystander control)
  - `bin/rspec spec/routing/location_privacy_sweep_spec.rb -e "crew bite report"`: `NoMethodError: undefined method 'text' for nil`
  - `bin/e2e --no-build e2e/journeys.spec.ts -g "a follower and the spot owner see a crew report"`: `expect(locator).toBeVisible() failed  Locator: locator('#crew_bite_reports').getByText('Recent bite reports')  element(s) not found` (desktop and mobile)
  - Guards that pass before and after (nothing public ever showed a report): `public_spots_spec.rb` "never shows bite reports or the bite report form" (extended to hubs, sitemap, owner and follower), `block_sweep_spec.rb` "shows no bite report on any listing page" and the `-BITE` markers.
- bin/e2e: `bin/e2e e2e/journeys.spec.ts -g "a follower and the spot owner see a crew report"` 2 passed (desktop, mobile); `-g "bite reports"` 6 passed (with S2F-090's journeys).
- Files: `app/views/spot_reports/_crew.html.erb` (new), `app/views/spots/show.html.erb`, `app/helpers/spot_reports_helper.rb` (`bite_report_age`), `app/assets/stylesheets/components/_bite-reports.scss` (author byline + hint), `docs/app_map.yml` (spec + summary + notes line), `spec/requests/spot_reports_crew_spec.rb` (new), `spec/helpers/spot_reports_helper_spec.rb`, `spec/requests/block_visibility_spec.rb`, `spec/requests/block_sweep_spec.rb`, `spec/routing/location_privacy_sweep_spec.rb`, `spec/requests/public_spots_spec.rb`, `e2e/journeys.spec.ts`. `docs/feature_flags.yml` unchanged (entry already covers `app/views/spot_reports/**` and `spots/show`); `SpotsController#show` unchanged.
- For the reviewer:
  - Criterion 3 "reporting it shows 'Reported'": I used the usual Report flow. Each item carries `dom_id(report)`, so `reports/create.turbo_stream` removes it at once and shows the "reported and hidden while we review it" snackbar (as posts do). The button's "Reported" state appears on a report the viewer reported that an admin then allowed (tested). If the card meant the item should stay with "Reported" in place, that needs a change to the shared report stream, which is outside this card.
  - Age text is a helper (`bite_report_age`, UTC day like `bite_report_date`) rather than inline in the view, so the "today" boundary is unit-tested; the helper is in the card's overlaps.
  - Under review: `crew_recent` already excludes it; the panel never shows an "Under review" chip (that is the own list's).
  - Prosopite raises if the `includes(user: { avatar_attachment: :blob })` is dropped (checked by removing it).
- Seen, not fixed (unrelated to this card): `spec/requests/spot_patterns_spec.rb` "renders no coordinates in the panel" failed once in a broad local run (seed 44066): the spot factory's random coordinates rounded to "2.5", which matched a "12.5" catch length in the panel. Passes on rerun; no open health idea found. Local system specs fail here only because the sandbox's chromedriver (147) does not match its Chrome (158).

## Review
History: round 1 (2026-12-18) approve on `git diff 3b93d9b 8006941`; round 2 (2026-12-19) catch-up re-review, approve.

Verdict: approve

Diff identity: same apart from one hunk header. Old base `3b93d9b`, old head `281063e`, new main `d5ca0914c7bf3f3ec1d8445e6002d762255b4bcc`, new head `35f6825e0757631f508a42c0033f0d6aec73592c`. `bin/catch-up-check` reports "not clean" (the merge had conflicts; main touched `e2e/journeys.spec.ts`), which is why this was a full re-review. With `index` lines and `@@` offsets removed, `git diff 3b93d9b 281063e` and `git diff d5ca091 35f6825` are byte-identical. The only difference is the journeys hunk at `@@ -1385` -> `@@ -1389`, because S2F-082 added 4 admin lines higher up in that file.

Checks this round:
- S2F-090 as shipped is untouched. `git diff 3b93d9b 17a6323` is only the `Gemfile.lock` crass bump from S2F-110. The branch-vs-main diff does not touch `spot_reports_controller.rb`, the S2F-090 views (`_form`, `_own_list`) or `docs/feature_flags.yml`. In `spot_reports_helper.rb` it only adds `bite_report_age` (+8). In `spots/show.html.erb` it only adds the `_crew` render and widens the comment. The `app_map.yml` changes are the card's own lines.
- S2F-082 (`17a6323..d5ca091`: admin trip-forecast panel, `AdminMetrics`, `TripForecast`, `users.trip_forecast_seen_at` migration, 4 admin journey lines) touches no spot, spot-report or bite-report code, so the two do not interact.
- `CI gate` on `35f6825e0757631f508a42c0033f0d6aec73592c`: completed, success.
- Ran locally on the merged head: crew, helper, block visibility, block sweep, public spots, location privacy sweep, spot_report model and spot_reports request specs. 286 examples, 0 failures.

Findings: none blocking.

Round 1's privacy checklist, accepted developer points and optionals still apply unchanged, because the code is the same. Optional, carried over: the hint in `app/views/spot_reports/_crew.html.erb:12` has two classes and one would do; "today" is the UTC day.

Review-only principles: 1 ok · 2 n/a (spots#show is signed-in) · 3 n/a (no disabled checks) · 4 n/a · 5 ok (only the shared report frame, unchanged) · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 ok (blocks both ways via crew_recent; shared Report button with auto-hide) · 11 ok (journey runs desktop and Pixel 7) · 12 ok

## QA
History: round 1 (2026-12-18) pass, branch head 8006941, QA tests pushed as 281063e.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Owner, co-owner and follower see up to 3 reports from the last 7 days, newest first, with avatar, profile link, label, age, note, and the ice line with its disclaimer | pass | `spot_reports_crew_spec.rb` "the owner sees...", "a co-owner sees it too", "a follower sees it", "shows at most 3, newest first..."; QA: "a follower the spot was shared with sees the report there", "a report exactly inside the 7-day window still shows", "a co-owner who also follows the reporter sees the report once" (all 3 fail with spots/show reverted to 3b93d9b). e2e journey passes on desktop and Pixel 7. Manual run (port 3091, own dev DB, QA Public Pier with 6 reports): owner qa-angler sees Rita (hot, ice 6.5 with disclaimer, "today"), Ray ("2 days ago"), Rob ("5 days ago"); the 8-day-old report is not shown. Screenshots: `/home/user/qa_s2f091/shots/desktop-qa-angler-crew.png`, `phone-qa-angler-bottom.png`, `*-qa-friend-*` (co-owner), `*-qa-fred-*` (follower) |
| 2 | Nobody else: stranger, blocked either way, older than 7 days, under review, smoke account, the viewer's own; no section when empty | pass | the developer's crew spec examples and `block_visibility_spec` "a blocked or blocking angler's..."; QA examples: wrong-way follow, a followed angler's report on another spot, admin non-crew, private spot turned away, a follow edge that survives a block either way, signed out, the author's own report under review shown only in their own list. Manual: stranger qa-sam sees no section; owner does not see Bea (she blocked the owner) but the co-owner and Fred do (correct); Blake (blocked by Rita) sees only Ray; the reporter does not see her own report repeated; the smoke and 8-day notes never appear for anyone |
| 3 | Report button; reporting hides the report for others at once and puts it in the admin queue | pass | crew spec "a reported crew report is hidden from the next viewer", "has the usual Report button"; e2e journey. Manual on Pixel 7 as Fred: Report, Spam, Submit removes the item at once and shows the "reported and hidden while we review it" snackbar (`phone-fred-after-report.png`); co-owner reload no longer shows it; Rita sees it as "Under review" in her own list; it is in `/admin/reports` (`desktop-admin-queue.png`). The in-place "Reported" label shows only for a dismissed report (spec), as accepted in review |
| 4 | No coordinates, map, address or spot links; nothing on public, crawlable, feed, discover or profile pages | pass | crew spec "shows no coordinates, map, address or link..."; `location_privacy_sweep_spec`; `public_spots_spec` "never shows bite reports..."; `block_sweep_spec`. Manual: for every persona at both widths the panel HTML has no 27.77 / 82.67 / city / spot name / leaflet / map controller; the only links are reporter profiles; no "safe", "verified" or "confirmed" in the panel text |
| 5 | Flag off: no section; fixed query count | pass | crew spec "flag off: no crew section", "query count is the same for 1 and 3 reports from 3 reporters". Manual: server restarted without `FEATURE_SPOT_BITE_REPORTS`; the owner sees no crew panel and no form |

Other checks:
- SPEC_CLOCK none, utc-midnight, month-end, year-end and leap-day: the 7 card spec files, 240 examples, 0 failures each (before my additions); the crew spec with QA examples has 27 examples, 0 failures.
- Mark Spot FAB on a phone (Pixel 7): it floats over the panel while scrolling (`phone-qa-angler-bottom.png`) but covers nothing for good. Each row's profile link, note and Report button scrolls clear and was hit-tested uncovered, including the last Report button at the bottom of the view, because the panel is followed by more content. This is the same transient overlap as I-057, not a blocker for this card.
- No mutation subject touched (`spot_report.rb` is unchanged here). Thinking through breakages: flipping `bite_report_age`'s comparison fails the helper spec; dropping `.includes` raises Prosopite or changes the query count; a wrong limit or order fails "shows at most 3, newest first"; the hint and disclaimer copy is asserted.
- Gates on 8006941: CI gate, RSpec (changed-lines coverage), Tests accompany code: green. On 281063e (tests only): CI gate green.
- Ran: `bin/verify --fast` pass; `bin/spec-for --no-system` over the 3 card files, 395 examples, 0 failures; `bin/e2e e2e/journeys.spec.ts -g "bite reports"` 6 passed. System specs not run locally (sandbox chromedriver mismatch); CI runs them.

Verdict: pass

## Conflicts
- 2026-12-19 (orchestrator record): merged main d5ca091 (S2F-090 squash 17a6323 + S2F-082) -> head 35f6825. 7 conflicts, all S2F-090 on both sides, resolved by three-way merge with base 3b93d9b; diff vs main equals the card diff (3b93d9b..281063e) except one hunk-header offset. 215/0, verify --fast, lint, bite-report e2e 6 pass. Catch-up: not clean (conflicts; journeys.spec.ts) -> re-review, then risk.

## Risk
History: round 1 (2026-12-19) scored on head 35f6825.

Verdict: auto_merge
Tier: medium. Structural points: 40 (+20 spot_privacy `app/views/spots/show.html.erb`, +20 size: 12 files, 629 lines).
Changed-line coverage: 100.0% (3/3 ruby lines), tier needs 90%. Full suite on 35f6825 (system specs excluded, no Chrome in this cloud session): 5315 examples, 0 failures, 63 pending (Azurite not reachable); line coverage 97.74%. System specs rely on `CI gate`.
CI gate on 35f6825e0757631f508a42c0033f0d6aec73592c: completed, success.
Hard stops: none.
Sanity check: the new partial `app/views/spot_reports/_crew.html.erb` is ERB, so the script does not count it; read by hand: note escaped, no coordinates or map, only profile and Report links, flag-gated in `spots/show.html.erb:50-55`, behaviour covered by the crew, block, public-spot and location-sweep specs. No raise.
Gaps: none.
- 2026-12-19 catch-up onto main 96d0ab7 (S2F-092) -> head a18dc13, no conflicts; card diff identical apart from one hunk offset; 300/0, verify --fast pass. Catch-up: not clean (journeys.spec.ts offset only). Earlier verdicts carry.

## Release
2026-12-19: merged PR 350 as f4af4090c762545c6b211d19b6912b2f13ceda82 (squash, pinned to a18dc13). Rollback target: Heroku v230, 96d0ab759b44b83e5b7252419ef73fbe09c17a4f. Flag spot_bite_reports off. Hand-off to release-watcher.
- Result 2026-12-19 release-watcher: Heroku v231 (previous v230, 96d0ab7) released f4af409 at 08:04:20Z. Gate run 50463228549 (https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50463228549): success. Sentry watch since 08:04:20Z in windows of 9 and 5 min (to 08:36:46Z): healthy, no regression. monitor.yml latest run predates the release (green). No rollback, no flag change.
- Status: released
