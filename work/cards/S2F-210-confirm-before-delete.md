---
id: S2F-210
title: Deleting a catch, spot or trip asks "are you sure?" first
status: released
idea: I-096
branch: card/S2F-210-confirm-before-delete
depends_on: []
touches_schema: false
ios: false
flag: delete_confirm
hard_stop: []
overlaps: []   # e2e/journeys.spec.ts may also be touched by S2F-185 / PR 446: catch up before release
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 448
---

## Why
One tap on "Delete catch" (app/views/catches/edit.html.erb:13), "Delete" (app/views/spots/edit.html.erb:13) or "Delete trip" (app/views/trips/show.html.erb:46) removes the record with its photos and trophies, with no confirm. Delete account, post delete and block already use `data-turbo-confirm`. Idea I-096, judge 4.1 (2026-12-23).

## Acceptance criteria
1. With delete_confirm on, tapping Delete catch shows a confirm dialog; dismissing it deletes nothing, accepting it deletes the catch as today.
   Verify: e2e: e2e/journeys.spec.ts "delete catch asks first" (dismiss + accept) · integration: existing catches destroy request specs still pass
2. Same for Delete (spot) on the spot edit page.
   Verify: e2e: e2e/journeys.spec.ts "delete spot asks first"
3. Same for Delete trip on the trip page.
   Verify: e2e: e2e/journeys.spec.ts "delete trip asks first"
4. With delete_confirm off, the three buttons render exactly as today (no data-turbo-confirm).
   Verify: integration: request/view spec rendering each page with the flag off and on
5. delete_confirm is listed in docs/feature_flags.yml (class ui, starts off).
   Verify: unit: the feature_flags registry spec / bin/flag status

## Design decisions
- Use the house pattern: `data: { turbo_confirm: "..." }` on the existing button_to, gated by `FeatureFlag.enabled?(:delete_confirm, current_user)`.
- Copy: "Delete this catch? This can't be undone." / "Delete this spot? This can't be undone." / "Delete this trip? This can't be undone."
- No change to controllers, routes or what gets deleted.

## Out of scope
- Other delete buttons (comments, photos). iOS native code (the shell already shows turbo_confirm dialogs).

## Notes for the developer
- Existing S2F-130 journey (catch deletion) accepts a dialog before clicking, so it should keep passing; check it.
- Add any new files to docs/app_map.yml. New flag entry: follow existing entries in docs/feature_flags.yml.

## Log
- 2026-12-23 orchestrator: created from I-096 (judge 4.1).

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/448 (branch card/S2F-210-confirm-before-delete, head aeb82c69)
- Quick checks passed (2026-12-23): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/app-map --check`, `bin/test-hygiene`; new request examples green with SPEC_CLOCK utc-midnight, month-end, year-end, leap-day.
- CI gate on aeb82c69: green (RSpec system + non-system, Playwright e2e 248 passed, all others success or not applicable).
- Red first:
  - `bin/rspec spec/requests/catches_spec.rb -e "Delete catch link"`: `expected: "Delete this catch? This can't be undone." got: nil`
  - `bin/rspec spec/requests/spots_spec.rb -e "Delete spot link"`: `expected: "Delete this spot? This can't be undone." got: nil`
  - `bin/rspec spec/requests/trips_spec.rb -e "Delete trip link"`: `expected: "Delete this trip? This can't be undone." got: nil`
  - `bin/rspec -r rails_helper spec/agent_loop/flag_registry_spec.rb`: `expected ["delete_confirm"].empty? to be truthy, got false` (entry listed, no code read it yet)
  - The three flag-off request examples were green before the code on purpose: they pin today's markup (attribute set href/class/data-turbo-method, plus data-method/rel on spot and trip) and stayed green after.
  - System specs (accept_confirm/dismiss_confirm) and e2e journeys could not run locally (Chrome 158 vs chromedriver 147, no Playwright browsers); red not observed locally, green in CI.
- bin/e2e: not runnable locally; in CI "delete catch asks first", "delete spot asks first", "delete trip asks first" passed on journeys-desktop and journeys-mobile, and the existing spots, trips and S2F-130 catch journeys passed.
- Files: app/views/catches/edit.html.erb, app/views/spots/edit.html.erb, app/views/trips/show.html.erb, docs/feature_flags.yml, docs/app_map.yml (notes for spots/trips/catches), e2e/journeys.spec.ts, spec/requests/{catches,spots,trips}_spec.rb, spec/system/{catches,spots,trips}_spec.rb.
- For the reviewer: flag off passes `"turbo-confirm": nil`, which Rails omits, so the markup is byte-for-byte the old link (pinned by the attribute-set examples). The existing spots and trips journeys now answer the dialog explicitly through a new `answerDeleteConfirm` helper (Playwright would auto-dismiss it otherwise); the S2F-130 journey only had its comment updated. Overlap: S2F-185 / PR 446 also touches e2e/journeys.spec.ts.

## Review
Round 1 (2026-12-23), main 5ee046d2, head aeb82c69 (merge-base 5ee046d2).

Verdict: approve

Findings: none blocking.

Checks:
- Criteria 1-3: the three views add `data-turbo-confirm` with the card's copy, gated by `FeatureFlag.enabled?(:delete_confirm, current_user)`. Request specs assert the copy (red first recorded), system specs accept and dismiss inside the existing `across_viewports` blocks, and e2e journeys "delete catch/spot/trip asks first" dismiss (record kept, URL unchanged) then accept (record gone). The existing spots, trips and S2F-130 journeys now answer the dialog explicitly.
- Criterion 4: flag-off examples stub `FeatureFlag.enabled?` for `:delete_confirm` only (the documented pattern in lib/feature_flag.rb) and pin the exact attribute set, so markup with the flag off is unchanged. They were green before the code, which is expected for a "renders as before" pin, and the pair kills a mutant that always or never adds the confirm.
- Criterion 5: entry in docs/feature_flags.yml, class ui; flag_registry_spec was red before the views read it.
- No controller, route, schema, auth or deletion-scope changes. Scope matches the card. app_map notes updated for spots, trips and catches; no new files. Idea I-096 is Source: loop (not untrusted). No coverage skips, mutation entries or disabled checks.
- CI gate on aeb82c69: success.
- Test-first: 7b6ef6f0 (tests + registry) comes before ce56723f (views); `Red first:` lines are present. The system and e2e reds were not seen locally (no browser) and are disclosed.

Optional:
- The flag-plus-copy ternary appears three times in long ERB lines. A small helper (e.g. `delete_confirm_data(kind)`) would be easier to retire when the flag is removed.
- The card's Design decisions say `button_to`, but the three controls are `link_to` with `data-turbo-method`. The implementation is correct; only the card's wording is off.

Review-only principles: 1 ok (no coordinates or location text added) · 2 n/a · 3 n/a (no disabled checks added) · 4 n/a · 5 ok (no new failure path; confirm is client-side before the request) · 6 n/a · 7 n/a · 8 n/a · 9 ok (the stub replaces the flag, not the view under test) · 10 n/a (no new way to see content) · 11 ok (system specs run inside across_viewports; e2e ran on journeys-desktop and journeys-mobile) · 12 ok

## QA
Round 1 (2026-12-23), head aeb82c69, worktree /home/user/wt/S2F-210 (test DB spot2fish_test_s2f210_qa). No tests added, nothing committed or pushed.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Delete catch asks first; dismiss keeps, accept deletes | pass | CI Playwright job 158825222130: "delete catch asks first" passed on journeys-desktop and journeys-mobile (asserts the exact copy, dismiss leaves the URL and logbook unchanged, accept deletes and the URL then reads "Record not found"); S2F-130 catch journey green. CI RSpec (system) 158825221262: 302 examples, 0 failures, including "keeps the catch when the confirm is dismissed" and the accept_confirm example. Locally: spec/requests/catches_spec.rb (all, including the existing destroy examples) green |
| 2 | Same for Delete (spot) | pass | CI: "delete spot asks first" passed on desktop and mobile; the existing spots journey (accepts through answerDeleteConfirm) green; system spots dismiss/accept green. Locally: spec/requests/spots_spec.rb green |
| 3 | Same for Delete trip | pass | CI: "delete trip asks first" passed on desktop and mobile; the existing trips journey green; system trips dismiss/accept green. Locally: spec/requests/trips_spec.rb green |
| 4 | Flag off: buttons render as today | pass | Request examples "renders without a confirm, as before, with delete_confirm off" pin the exact attribute set (catch: href/class/data-turbo-method; spot and trip: plus data-method/rel) and "asks ... with delete_confirm on" checks the copy. Inverting the ternary or hard-coding the confirm would fail one of the pair. Extra ad hoc check (in /tmp, not committed): with FEATURE_DELETE_CONFIRM=admins, a member gets no confirm and an admin gets it, so the per-user gate is wired to current_user; a non-creator trip member sees no Delete link |
| 5 | Listed in docs/feature_flags.yml, class ui, starts off | pass | Entry present (class ui, added 2026-12-23, code globs, metric); spec/agent_loop/flag_registry_spec.rb 7/7 green. "Starts off": the registry stores no stage by design; FeatureFlag returns off when FEATURE_DELETE_CONFIRM is unset outside test. bin/flag status not run (it reads production config) |

Other checks: SPEC_CLOCK utc-midnight, month-end, year-end and leap-day all green for the new request examples (6/6 each). No `:app` variant templates for these views (the iOS shell shows turbo_confirm natively, out of scope). Signed-out and other-user access are unchanged (no controller or route diff). CI gate success on aeb82c69, including Tests accompany code and Changed JS lines are tested. No file in the diff is in config/mutation.yml. Local system/e2e not run (Chrome/chromedriver mismatch), so those results come from CI.
Ran: `bin/verify --fast` (pass) and `bin/spec-for --no-system` over the three views and docs/feature_flags.yml (1292 examples, 0 failures).

Verdict: pass

## Risk
Verdict: auto_merge

Round 1 (2026-12-23), head aeb82c698751427f2e2b25bca6b000e87b735f8a, base origin/main 1f294148. `bin/risk-score` exit 0.

- Tier: medium, 26 structural points: spot_privacy +20 (app/views/spots/edit.html.erb), size +6 (12 files, 270 lines).
- Changed-line coverage: 100% reported, but 0/0 measurable lines (the app changes are ERB only); the tier needs 90%. The evidence for the views is the flag-on and flag-off request examples for all three pages, plus the system and e2e specs.
- Gaps: none.
- Hard stops: none. The new docs/feature_flags.yml entry (delete_confirm, class ui, off by default) raised no gate_integrity stop.
- Local specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, system specs cannot start Chrome): 6487 examples, 0 failures, 63 pending; line coverage 98.27%. System specs rely on CI.
- CI: `CI gate` success on aeb82c69; RSpec (system), RSpec (non-system) and Playwright e2e success.
- Sanity check: no raise. The spot_privacy factor comes from the file path; the diff only adds a confirm attribute to the Delete link and renders no coordinates or location text. No controller, route, schema or deletion-scope change.
- Note for merge: origin/main is one commit ahead of the merge-base (#450, Gemfile.lock only, no file in common with this branch). PR 446 (S2F-185) also touches e2e/journeys.spec.ts.

## Review (catch-up 8b39db92)
Verdict: approve

Diff identity: same in content (old base d770072b, old head e3efeb5b, new main 8b39db92, new head b490c5b3).
- Merge delta: `git diff <old head> <new head>` equals `git diff d770072b 8b39db92` (main's 21 files) once `index` lines are dropped; the only differences are hunk line offsets in docs/app_map.yml and e2e/journeys.spec.ts. The card's own changes are untouched by the merge.
- `bin/catch-up-check` reports "not clean" only because main changed e2e/journeys.spec.ts (docs/app_map.yml both sides: allowed).
- Main's journeys change (S2F-164) is 4 read-only assertion lines inside the existing admin dashboard journey (the `#catch-share-signups` panel). It adds no test, renames no helper, and deletes no catch, spot or trip, so it needs no answer to a turbo confirm when delete_confirm is on in e2e. No duplicate test names in the merged file.
- Dialog handling: answerDeleteConfirm and the existing `once('dialog')` answers are unchanged by the merge; main's new lines sit in the admin dashboard journey, which deletes nothing.
- CI: `CI gate` on b490c5b3 was in progress at review time; merge waits for it to finish green.

## Release
Status: released
- Merge: eda10b871b8a082a6b4cf9c063aacbe0caf4e702 (PR 448, squash, 2026-12-24T05:05:57Z)
- Release: Heroku v294, live 2026-12-24T05:09:46Z. Previous: v293 (8b39db92). Migrations: none.
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51515280295
- Sentry watch: healthy 05:09:46Z to 05:41:24Z, four foreground windows with the same --since (healthy each; checks 5, 5, 5, 4), no reasons. Latest monitor.yml run (2026-12-23T18:11:44Z, before this release) was green.
- Flag: delete_confirm off in production (as given by the orchestrator; not changed or read here).
- Undone: nothing. New idea: none.
