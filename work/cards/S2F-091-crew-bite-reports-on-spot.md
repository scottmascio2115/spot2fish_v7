---
id: S2F-091
title: Your crew's recent bite reports on a spot page ("Slow bite, 2 days ago"), owners and followers only
status: approved        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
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
risk: null
pr: null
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
