---
id: S2F-100
title: "Log a catch" starts with your usual species on top, the spot you were just at, and the bait you used there
status: deploying        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-025
branch: card/S2F-100-smart-catch-form
depends_on: []          # S2F-041 (BAIT_WINDOW) and S2F-061/S2F-062 (spot_id, from) are already released
touches_schema: false
ios: false              # web form inside the Hotwire Native shell; no Swift
flag: smart_catch_form
hard_stop: []           # new flag entry only (class ui, off), no route, no migration, own data only
overlaps: [S2F-101]     # same flag; app/controllers/catches_controller.rb, app/views/catches/_form.html.erb, spec/requests/catches_spec.rb (serial: S2F-101 after this). No in-flight card in this checkout touches these files; the other thread's S2F-080..092 are not here, so the orchestrator re-checks them for catches_controller.rb / _form.html.erb / e2e/journeys.spec.ts
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium
pr: 343
---

## Why
The regular catch form (`catches#new`) lists every species in the catalog alphabetically
(`Fish.ordered` in `CatchesController#load_form_collections`), starts with no spot and an empty
bait field. An angler who keeps catching the same few species at the same spot on the same lure
re-enters all of it for every fish. Bite mode already does this for one spot and one session,
but most catches go through the normal form. Theme 2 (fewer taps to log a catch), behaviour 1.
Idea I-025 (Source: market, work/market/2026-12-15.md); judge pick 2026-12-18 (work/decisions.md,
slice 1 only). The judge's blocker (stale bait) is gone: S2F-041 limits a copied bait to
`BiteModeSession::BAIT_WINDOW` (12 hours) or the current session.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. On "Log a catch", the species picker opens with a "Your usual" group on top holding the angler's own 5 most-caught species (by number of their own catches, private, public and bite-mode alike; ties by species name), then an "All species" group with every other species alphabetically (a usual species is not listed twice). Typing filters both groups and hides a group heading that has no matching species left. An angler with no catches sees the list exactly as today (no headings). Picking a usual species saves that species.
   Verify: e2e: `e2e/journeys.spec.ts` "smart catch form: usual species, last spot and bait are filled in, and the catch saves in two taps" · integration: `spec/requests/catches_spec.rb` "new lists your top 5 species under Your usual, then the rest", "new shows no Your usual group when you have no catches" · unit: `spec/services/smart_catch_defaults_spec.rb` "usual_fish_ids ranks own catches by count then name, at most 5", "usual_fish_ids never counts another angler's catches" · unit: `spec/builders/combobox_fields_spec.rb` "renders Your usual and All species groups without duplicates", "renders the plain list when usual is empty" · unit: `spec/javascript/controllers/combobox_controller.test.js` "filter hides a group heading with no visible options", "arrow keys skip group headings"
2. If the angler's newest own catch (by `caught_at`, then `id`) was caught in the last 12 hours and is at a spot they still own, the form opens with that spot selected in "Where did you catch it?" and a line under the spot and species fields reading "Spot from your last catch: <spot name>." A newest catch older than 12 hours, a newest catch with no spot, or a spot the angler no longer owns preselects nothing and shows no spot line. An own `spot_id` from the spot page link (S2F-061, behind `spot_patterns`) still wins, without the spot line.
   Verify: e2e: same journey (spot preselected after the first catch) · integration: `spec/requests/catches_spec.rb` "new preselects the spot of your catch from the last 12 hours", "new preselects nothing when your newest catch is over 12 hours old", "new preselects nothing when your newest catch has no spot", "new preselects nothing for a spot you no longer own", "an own spot_id wins over the recent spot" · unit: `spec/services/smart_catch_defaults_spec.rb` "recent_spot takes the newest own catch inside 12 hours", "recent_spot is nil outside 12 hours, without a spot, or for an unowned spot"
3. When a spot is preselected (either way in criterion 2), the bait field holds the bait from the angler's own newest catch at that spot with a bait that was caught in the last 12 hours, and the line says "Bait from your last catch there: <bait>." With no such catch the bait field is empty and there is no bait sentence. Another angler's catch at a shared, co-owned or public spot is never used, however recent. The spot name and bait are HTML-escaped.
   Verify: e2e: same journey (bait shown in the field after the first catch) · integration: `spec/requests/catches_spec.rb` "new prefills the last bait at the preselected spot", "new leaves the bait empty when the spot's bait is over 12 hours old", "new never prefills a bait from another angler's catch at a co-owned or public spot", "new escapes the prefilled spot name and bait" · unit: `spec/services/bite_mode_session_spec.rb` "recent_baits returns the newest recent own bait per spot" and "recent_baits ignores other anglers' catches at a co-owned spot", plus every existing `last_bait` example unchanged
4. Changing the spot in the form changes a bait the angler has not edited to that spot's recent own bait (or empties it when the new spot has none, or when "No spot" is chosen), and updates or removes the bait sentence; the spot sentence goes away once the angler picks a spot themselves. A bait the angler typed is never overwritten.
   Verify: e2e: same journey (switch to a second own spot with its own recent bait, then type a bait and switch back: the typed bait stays) · unit: `spec/javascript/controllers/catch_prefill_controller.test.js` "replaces an untouched bait with the new spot's bait", "empties an untouched bait for a spot without one or No spot", "never overwrites a typed bait", "hides the spot sentence after a spot change"
5. Everything stays editable and is saved as submitted; nothing changes on edit. A failed save re-renders with what the angler submitted (Your usual still on top, no fresh prefill). Editing a catch shows the plain alphabetical list, the catch's own spot and bait, and no prefill line. `catch_params` still refuses a spot the angler does not own.
   Verify: integration: `spec/requests/catches_spec.rb` "create saves a changed spot and bait as submitted", "a failed create keeps the submitted spot and bait", "edit shows no Your usual group and no prefill line", and the existing "logs the catch spot-less rather than at a spot the user does not own" example still green
6. With `smart_catch_form` off for the viewer, `catches#new` renders as before this card (alphabetical list, no preselect beyond S2F-061, empty bait, no prefill line, no prefill data on the form). The page keeps `authenticate_user!` and `ensure_eula!`, and opening the form with 1 or 30 own spots and catches runs the same number of queries (no N+1).
   Verify: integration: `spec/requests/catches_spec.rb` "new is unchanged when smart_catch_form is off", the existing "redirects a guest to sign in" and "new sends a user without terms to the EULA page" examples, and "new runs a fixed number of queries however many spots and catches you have" (prosopite raises in test) · `spec/agent_loop/flag_registry_spec.rb` (new entry present)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- Flag: `FeatureFlag.enabled?(:smart_catch_form, current_user)`, read only in `CatchesController` (a private `smart_catch_form?`). Add one new entry to `docs/feature_flags.yml` (add only; editing any existing entry is a `gate_integrity` stop): `added: "<merge date>"`, `class: ui`, summary "Catch form opens with your usual species on top, the spot of your catch from the last 12 hours and its recent bait (S2F-100).", `code:` [`app/controllers/catches_controller.rb`, `app/services/smart_catch_defaults.rb`, `app/views/catches/_form.html.erb`, `app/javascript/controllers/catch_prefill_controller.js`], `metric: /admin Smart catch form panel (share of prefilled form catches saved unchanged, catches per active angler), S2F-101; required before smart_catch_form goes past admins`.
- One service `app/services/smart_catch_defaults.rb`, `SmartCatchDefaults.new(user, now: Time.current)`:
  - `usual_fish_ids`: one grouped query over `user.catches` joined to `fishes`, `GROUP BY fishes.id, fishes.name ORDER BY COUNT(*) DESC, fishes.name ASC LIMIT 5`, plucking ids. `USUAL_LIMIT = 5`.
  - `recent_spot`: the newest of `user.catches.where(caught_at: (now - BiteModeSession::BAIT_WINDOW)..now)` by `caught_at DESC, id DESC`; return `user.spots.find_by(id: that.spot_id)` when it has a spot, else nil. Only the single newest catch counts: if it has no spot, nothing is preselected (do not fall back to an older catch).
  - `recent_baits`: `BiteModeSession.recent_baits(user, user.spots.select(:id), since: now)` (see next point), a `{ spot_id => bait }` hash for the angler's own spots.
- One bait rule, not two: add `BiteModeSession.recent_baits(user, spot_ids, since:)` returning `{ spot_id => bait }` from ONE query (`SELECT DISTINCT ON (catches.spot_id) catches.spot_id, catches.bait_used ... ORDER BY catches.spot_id, catches.caught_at DESC, catches.id DESC`) over `user.catches.where(spot_id: spot_ids).where.not(bait_used: [nil, ''])` with the same recency clause `last_bait` has today (`caught_at >= BAIT_WINDOW.ago OR created_at >= since`). `last_bait` becomes `self.class.recent_baits(@user, [@spot.id], since: @since)[@spot.id]`. Every existing `bite_mode_session_spec.rb`, `bite_mode_spec.rb` and `bite_mode_qa_spec.rb` example stays green unchanged. On the form, `since` is `now`, so only the 12-hour rule applies (there is no session).
- `CatchesController#new` with the flag on: build as today; if S2F-061's `spot_id` branch set no spot, set `@catch.spot = defaults.recent_spot` and remember `@prefill_spot_from_recent = true`; then `@catch.bait_used = recent_baits[@catch.spot_id]` when a spot is set. `@usual_fish_ids` is set in `load_form_collections` for `new` and `create` only (never `edit`/`update`), and only with the flag on. S2F-062's `from`/`logged_via` handling is untouched. `create`, `update`, `catch_params` are untouched.
- Combobox groups: `md_combobox` gets an optional `usual:` (array of ids, default `[]`). When non-empty, the list renders `<li role="presentation" class="m3-combobox__group">Your usual</li>`, those species in usual order, `<li role="presentation" class="m3-combobox__group">All species</li>`, then the rest of the collection in its given order minus the usual ids. When empty, the markup is byte-identical to today. `combobox_controller.js` keeps reading only `[role='option']` for options and navigation; `filter()` additionally hides each `.m3-combobox__group` whose options up to the next heading are all hidden. Style the heading in `app/assets/stylesheets/components/_combobox.scss` (label-small, muted, not clickable).
- Prefill line: `<p id="catch_prefill_note" class="text-muted small mb-2 m3-catch-form__prefill">` directly after the spot/species `m3-form-row`, rendered only when something was prefilled, holding `<span data-catch-prefill-target="spotNote">Spot from your last catch: <name>.</span>` (only when `@prefill_spot_from_recent`) and `<span data-catch-prefill-target="baitNote">Bait from your last catch there: <bait>.</span>` (only with a bait). ERB escaping only (no `html_safe`/`raw`). The "Add details" expander stays collapsed; the line is how the angler sees the bait without opening it.
- Changing spots needs no new route or fetch: the form carries the angler's own recent baits as `data-catch-prefill-baits-value` (JSON `{ "<spot id>": "<bait>" }`, own spots only, from `recent_baits`) on a new Stimulus controller `catch-prefill` (`app/javascript/controllers/catch_prefill_controller.js`, then `bin/rails stimulus:manifest:update`), attached only on `new` with the flag on. This replaces the idea's "small Stimulus fetch": no JSON endpoint to refuse, probe or rate-limit, and it works offline in the shell. The controller remembers the bait it last put in the field; on `change->catch-prefill#spotChanged` from the spot `md-outlined-select`, if the bait field's value still equals that remembered value, it sets the field (and the remembered value) to the new spot's bait or `''`, and updates or hides `baitNote`; it always hides `spotNote`. Any other value in the field is left alone.
- Order of species inside "Your usual" is by count, not name; ties by name. No minimum count: one own catch of a species puts it in the group.
- Existing journeys get the prefill too (an unset flag is on in test and e2e). The spot patterns journey "spot patterns: log three catches at my spot and see what works here" types its bait into a field that will now hold the previous bait, so its `logCatch` clears `#catch_bait_used` before typing (e.g. select-all + Delete, or a `clear` option on `typeInto` in `e2e/support/journey.ts`). Do not loosen any assertion or its expected value.
- `docs/app_map.yml`: add `app/services/smart_catch_defaults.rb`, `app/javascript/controllers/catch_prefill_controller.js` and their specs (`spec/services/smart_catch_defaults_spec.rb`, `spec/javascript/controllers/catch_prefill_controller.test.js`) to `catches`; add `spec/builders/combobox_fields_spec.rb` to the feature that owns `app/builders/combobox_fields.rb` (`bin/app-map for`). One sentence in the `catches` notes: "smart_catch_form (S2F-100): new puts the angler's top 5 own species under Your usual, preselects the spot of their own catch from the last 12 hours, and prefills that spot's recent own bait (BiteModeSession.recent_baits); edit is unchanged."
- Judge: no feature owns `app/builders/combobox_fields.rb` today (`bin/app-map for` prints nothing; `app/builders/` is not a watched glob). Add both `app/builders/combobox_fields.rb` (code) and `spec/builders/combobox_fields_spec.rb` (specs) to `ui_shell` ("Material 3 helpers"). Do not move `combobox_controller.js` out of `trips`.
- Judge: the `catch-prefill` controller and its baits data are rendered only when `action_name == 'new'` (the GET), never on a failed `create` re-render. After a failed save nothing changes the submitted bait on a spot change, so criterion 5's "as submitted" holds. On connect the controller's remembered value is the server-prefilled bait (`''` when none), so an empty field is still untouched.
- Judge: like the spot patterns journey, any existing system spec or journey that logs a second catch through the form and then types a bait clears `#catch_bait_used` first (or sets the bait with a fill that replaces the value). No assertion or expected value is loosened. If an existing example asserts an empty bait or no spot on `new` after an earlier catch, stub the flag off in that example rather than changing what it expects.
- Judge: overlap with the other thread: PR 334 (trips) edits `e2e/journeys.spec.ts`, and PR 337 edits `docs/app_map.yml`. Neither touches the same hunks (this card adds a journey and changes the spot patterns journey's `logCatch`), so the conflicts are mechanical. Run `bin/catch-up-check` after either one merges.

## Out of scope
- Any admin metric or `logged_via` value (S2F-101).
- Prefilling species, time, weather, length or weight; reordering the spot select; hiding species.
- Any change to edit/update, bite mode behaviour, `catch_params`, or the spot page.
- Slice 2+ of I-025 (none carded). Native iOS work.

## Notes for the developer
- Files: `app/controllers/catches_controller.rb`, `app/services/smart_catch_defaults.rb` (new), `app/services/bite_mode_session.rb`, `app/builders/combobox_fields.rb`, `app/views/catches/_form.html.erb`, `app/javascript/controllers/combobox_controller.js`, `app/javascript/controllers/catch_prefill_controller.js` (new) + `index.js` (generated), `app/assets/stylesheets/components/_combobox.scss`, `docs/feature_flags.yml` (new entry only), `docs/app_map.yml`, specs named above, `e2e/journeys.spec.ts` (+ maybe `e2e/support/journey.ts`).
- Invariants: own data only. Every query starts from `current_user.catches` / `current_user.spots`; never `Catch.where(spot:)` (that would read other anglers' catches at a shared or public spot). No coordinates rendered; the spot is shown by name only, as the select already does. `ensure_eula!`/`authenticate_user!` unchanged. N+1: the new work is 4 fixed queries (usual, newest catch, spot `find_by`, baits); prosopite raises in test.
- The JSON in the data attribute goes through Rails attribute escaping (`data: { catch_prefill_baits_value: hash.to_json }`); a bait containing `"` or `<` must round-trip (cover it in the escape spec).
- `md-outlined-select` emits `change`; use the explicit `change->catch-prefill#spotChanged` prefix (frontend skill gotcha). Read the bait field through its `value` property.
- The journey: seed an angler with two own spots and a species; log one catch at spot A with bait "Wacky Senko" through the form; reopen "Log a catch": the species is under "Your usual", spot A is selected, the bait field holds "Wacky Senko", the line names both; pick the species, Save (two taps). Then switch spot to B (seed a recent own catch there with another bait via backdoor) and check the bait follows; type a bait and switch back and check it stays.

## Log
- 2026-12-18 refiner: created
- 2026-12-18 judge: approve (gate 1 round 1; 4 Judge: decisions added: app map owner ui_shell, catch-prefill controller on GET new only, existing specs clear bait before typing, PR 334/337 overlap)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk
- History: round 1 on head c731299 (auto_merge/medium, 100% coverage); round 2 (this one) after the clean catch-up onto e6f3082.
Verdict: auto_merge
- Head `cc0442d730f508ec2a03730ffef8647d32464d62` (base origin/main e6f3082). Tier medium, 25 structural points (size only: 22 files, 1244 lines), no other factors. `bin/risk-score` exit 0.
- Changed-line coverage 100.0% (47/47), tier needs 90%.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5106 examples, 0 failures, 63 pending (Azurite not reachable). System specs rely on `CI gate`.
- `CI gate` on the head: completed, success.
- Gaps: none. Hard stops: none.
- Sanity check: queries start from `user.catches`/`user.spots`, no coordinates rendered, flag entry is add-only; nothing raised.

## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/343 (branch `card/S2F-100-smart-catch-form`, head `54898f4b6448acf828b645c2b0358746589c26cf`)
- Quick checks (2026-12-18), all passed: `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `yarn test` (310 passed) plus `yarn test:coverage` (thresholds held), `bin/changed-lines-coverage` for Ruby (47/47 lines, 18/18 arms) and JS (21/21 lines, 14/14 arms), `bin/app-map --check`, and `spec/agent_loop/flag_registry_spec.rb`. The new and changed specs passed under SPEC_CLOCK set to utc-midnight, month-end, year-end and leap-day (102 examples, 0 failures each).
- CI gate on head 54898f4: **green**. The first head (c6f3220) went red on one check: `spec/requests/template_digests_spec.rb`. An ERB comment in the form contained the words "re-render never", and the template digester read that as a `render` call. I reworded the comment and pushed again. On that first head Playwright e2e (including the new journey) and RSpec (system) were already green.
- Red first (commit f12bf57, before any code existed):
  - `bin/rspec spec/services/smart_catch_defaults_spec.rb` failed with "NameError: uninitialized constant SmartCatchDefaults" (covers every example in the file).
  - `bin/rspec spec/services/bite_mode_session_spec.rb`: the 4 `.recent_baits` examples (including "recent_baits returns the newest recent own bait per spot" and "recent_baits ignores other anglers' catches at a co-owned spot") failed at `described_class.recent_baits(...)` because the method did not exist.
  - `bin/rspec spec/builders/combobox_fields_spec.rb`: "renders Your usual and All species groups without duplicates" and "ignores a usual id that is not in the collection" failed on the rows not matching, and "renders the plain list when usual is empty" failed at `combobox(usual: [])` because `usual:` was an unknown keyword.
  - `bin/rspec spec/requests/catches_spec.rb`: "new lists your top 5 species under Your usual, then the rest" and "a failed create keeps the submitted spot and bait" failed on the `species_rows` expectation. "new preselects the spot of your catch from the last 12 hours", "new prefills the last bait at the preselected spot", "new leaves the bait empty when the spot's bait is over 12 hours old", "new never prefills a bait from another angler's catch at a co-owned or public spot" and "new escapes the prefilled spot name and bait" all failed at `expect(chosen_spot_ids).to eq([...])` (nothing was preselected). "an own spot_id wins over the recent spot" failed at `expect(bait_value).to eq('Lake spoon')`.
  - `npx vitest run spec/javascript/controllers/combobox_controller.test.js`: "filter hides a group heading with no visible options" failed with "expected [ 'Your usual', 'All species' ] to deeply equal [ 'Your usual' ]".
  - `npx vitest run spec/javascript/controllers/catch_prefill_controller.test.js` failed with "Failed to resolve import .../catch_prefill_controller.js".
  - These were already green before the code, and are kept as guards because the old behaviour already met them: the three "preselects nothing" examples, "edit shows no Your usual group and no prefill line", the flag-off examples, "create saves a changed spot and bait as submitted", the fixed query count example, and "arrow keys skip group headings" (headings are not `role=option`).
- e2e: I could not run `bin/e2e` here (no browser in this session). In CI, Playwright e2e passed on both heads. That covers the new journey "smart catch form: usual species, last spot and bait are filled in, and the catch saves in two taps" and the changed spot patterns journey.
- Files: `app/services/smart_catch_defaults.rb` (new), `app/services/bite_mode_session.rb` (`.recent_baits`; `last_bait` now calls it), `app/controllers/catches_controller.rb`, `app/builders/combobox_fields.rb`, `app/views/catches/_form.html.erb`, `app/javascript/controllers/combobox_controller.js`, `app/javascript/controllers/catch_prefill_controller.js` (new), `app/javascript/controllers/index.js` (regenerated), `app/assets/stylesheets/components/_combobox.scss`, `docs/feature_flags.yml` (new entry only, `added: 2026-12-18`), `docs/app_map.yml`. Specs: `spec/services/smart_catch_defaults_spec.rb` (new), `spec/builders/combobox_fields_spec.rb` (new), `spec/javascript/controllers/catch_prefill_controller.test.js` (new), `spec/services/bite_mode_session_spec.rb`, `spec/requests/catches_spec.rb`, `spec/javascript/controllers/combobox_controller.test.js`. e2e: `e2e/journeys.spec.ts`, `e2e/support/journey.ts` (`typeInto` gained a `clear` option), `e2e/support/backdoor/recent_catch.rb` (new command `recent_catch`), `e2e/support/backdoor.rb`, `e2e/support/backdoor/commands.rb`.
- For the reviewer:
  1. **Departure from the design text.** `#catch_prefill_note` and its `baitNote` span are rendered whenever the `catch-prefill` controller is attached (GET new with the flag on), and carry `hidden` when there is nothing to say. The design says the line is rendered "only when something was prefilled". Followed literally, a form that opened with no bait could not show the bait sentence after the angler switches to a spot that has a recent bait, while the bait itself would land silently in the collapsed details. The `spotNote` span is still rendered only for a spot taken from the last catch. Flag off, edit, and a failed create render no line at all.
  2. When the bait field holds something the angler typed (or cleared), a spot change leaves the field alone and hides the bait sentence, because the sentence no longer describes what is in the field. The card does not say what the sentence should do in this case.
  3. If every species is in Your usual, the "All species" heading is left out. If none of the usual ids is in the list, the plain list is rendered.
  4. One spec setup changed before any code: in "new leaves the bait empty when the spot's bait is over 12 hours old", the stale catch now has `created_at: now - 13.hours`. With the clock frozen, `created_at == now` satisfies the `created_at >= since(now)` half of the bait rule, a coincidence that cannot happen in a real request. No assertion changed.
  5. `combobox_fields.rb` takes `usual:` through `**options` (`options.delete(:usual)`) to stay within `Metrics/ParameterLists`. The S2F-061 `spot_id` branch moved into the private `preselect_linked_spot` to keep `new` under `Metrics/AbcSize`; its behaviour is unchanged.

## Review
- History: round 1 approve (head 54898f4, full review below); round 2 (2026-12-18, this one) diff-identity check after catch-up merge.
- Diff identity: same. Old base `e5dd5467cb619928732696286fa16a2bca14377a`, old head `c731299dd98cbc7b5f09dc3d054486425c6f973f`, new main `e6f308281241e17a3d5a851d2908b77e2491e42b`, new head `cc0442d730f508ec2a03730ffef8647d32464d62`. `bin/catch-up-check` reports "Catch-up: clean" (exit 0), and a manual compare of both diffs (ignoring `index` lines) shows no difference across the card's 22 files. The earlier verdict stands.
- Reviewed: merge-base `e5dd5467cb619928732696286fa16a2bca14377a` (origin/main) .. head `54898f4b6448acf828b645c2b0358746589c26cf`, full diff (22 files). `CI gate` on the head sha: success (RSpec, RSpec system, Playwright e2e, Vitest, Brakeman, RuboCop, lint, Tests accompany code, Changed JS lines all success).

Verdict: approve

Findings: none blocking.

Checked:
- Criteria 1-6 are implemented as the design says. `SmartCatchDefaults` makes 4 fixed queries, all starting from `user.catches` / `user.spots`. `BiteModeSession.recent_baits` is one `DISTINCT ON` query, and `last_bait` now calls it, so the bite-mode specs run unchanged. `@usual_fish_ids` is set only for new/create with the flag on. The prefill controller and baits JSON appear only when `action_name == 'new'` and `@prefill_baits` is set. `create`, `update` and `catch_params` are not changed. Each criterion has request, unit, Vitest and e2e tests as its Verify line names them. The fixed query-count example and prosopite cover N+1.
- Privacy: the code never runs `Catch.where(spot:)`. Request and unit specs cover another angler's bait at co-owned and public spots and a spot the user no longer owns. The page shows no coordinates; spots appear by name only, as before.
- XSS: the spot name and bait go through ERB escaping, the JSON goes through Rails attribute escaping, and the JS writes with `textContent`. A request spec and a Vitest example cover `<`, `"` and `'` round-tripping.
- Auth: `authenticate_user!` and `ensure_eula!` are unchanged, and the existing guest and EULA examples still run.
- Flag: one new entry in `docs/feature_flags.yml`, add only. The app map lists the new files under `catches`, adds `combobox_fields.rb` and its spec to `ui_shell` as the judge asked, and adds the catches note.
- Existing tests: no assertion was loosened. The spot patterns journey's `logCatch` now uses `typeInto(..., { clear: true })`. The existing journey at e2e/journeys.spec.ts:1230 and spec/system/catches_spec.rb already use a value-replacing fill.
- History: test commit f12bf57 comes before code commit 51c1457, and `## Dev` has Red-first lines. The new journey is in `e2e/journeys.spec.ts`, which runs on Desktop Chrome and Pixel 7. No new route, no coverage skips, no `config/mutation.yml` change.
- Untrusted input: the idea's source is market. The only new surface is the e2e backdoor command `recent_catch`, which the journey needs as the card's notes say. No outbound host and nothing copied from another app.

Optional:
- app/views/catches/_form.html.erb:32-43: departure from the design. `#catch_prefill_note` and the `baitNote` span are always rendered (with `hidden`) on GET new with the flag on, where the design said to render them only when something was prefilled. I accept it: criterion 4 says to "update" the bait sentence after a spot change, which needs somewhere to put it, and the request specs treat a hidden line as no line. Record it in work/decisions.md or the card log so S2F-101 does not undo it.
- app/builders/combobox_fields.rb:39: "All species" is left out when every species is a usual one. The card does not cover this case. The test for it arrived in the code commit (51c1457), not the red-first commit.
- `## Dev` item 4 says the stale-catch `created_at` setup changed "before any code". It actually changed in code commit 51c1457. The change itself is right: under `travel_to`, `created_at == now` meets `created_at >= since`.
- app/services/bite_mode_session.rb:31: `recent_baits` uses `BAIT_WINDOW.ago` (wall clock), not the `now` passed to `SmartCatchDefaults`. That matches `last_bait` today and makes no difference in a request, but `SmartCatchDefaults.new(user, now: past)` would mix two clocks.

Review-only principles: 1 ok (no coordinates; only spot ids, names and baits) · 2 n/a (signed-in form only) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 n/a (create's failure path unchanged) · 6 n/a (no feed code) · 7 n/a (no admin aggregation) · 8 n/a (no backfill or migration) · 9 ok (new tests fail without the change per Red-first; the flag stub is only for the flag-off examples) · 10 n/a (own data on a private form, no new way to see others' content) · 11 ok (plain line and list headings; the journey runs on Pixel 7; no new system spec) · 12 ok (commits and comments carry no personal details)

## QA
- History: round 1 (2026-12-18, this one).
- Tested head `c731299` (dev head `54898f4` + one QA test-only commit; the orchestrator should re-score risk on the new head). `CI gate` on `c731299`: success. Worktree `/home/user/wt/S2F-100`, test DB `spot2fish_test_s2f100_qa`. No mutation subject in the diff (`config/mutation.yml`).
- Ran: card specs (`smart_catch_defaults_spec`, `combobox_fields_spec`, `bite_mode_session_spec`, `requests/catches_spec`, `requests/bite_mode_spec`, `agent_loop/flag_registry_spec`) 162 examples, 0 failures; the same under SPEC_CLOCK utc-midnight / month-end / year-end / leap-day (all 0 failures); Vitest `catch_prefill_controller.test.js` + `combobox_controller.test.js` 30 passed; `bin/verify --fast` passed; `bin/spec-for --no-system` 2564 examples, 0 failures. System specs and Playwright could not run here; on `54898f4` CI ran them green (`RSpec (system)`, `Playwright e2e` incl. the new journey, `Tests accompany code`, `Changed JS lines are tested`, `CI gate` success). No live browser session (no browser here); the UI flow is proven by the CI journey on Desktop Chrome and Pixel 7.
- Added (commit `c731299`, `spec/requests/catches_spec.rb`, describe "Catches smart catch form (QA)", 7 examples): signed-out `new` redirects; a stranger's `spot_id` never preselects their spot or shows their bait; a spot only shared with you (SpotShare) is never preselected and its bait is not in the form data; saving a species picked from Your usual; a failed create that sent no spot or bait is not filled in again; a failed update shows no Your usual and no prefill; the iOS `:app` variant gets the same prefill. To prove two of them catch a real bug, I changed `SmartCatchDefaults#recent_spot` and `preselect_linked_spot` to use `Spot.find_by`: both examples failed, and the app files were then reverted.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Your usual top 5 by own count then name, All species, filter hides empty heading, no catches = plain list, usual pick saves | pass | requests "new lists your top 5 species under Your usual, then the rest", "new shows no Your usual group when you have no catches", QA "saves a species picked from Your usual"; service "usual_fish_ids ranks own catches by count then name, at most 5" / "never counts another angler's catches"; builder specs; Vitest "filter hides a group heading with no visible options", "arrow keys skip group headings"; CI journey |
| 2 | Spot of newest own catch within 12h, else nothing; own spot_id wins without spot line | pass | requests "new preselects the spot ...", the three "preselects nothing" examples, "an own spot_id wins over the recent spot"; service boundary example (exactly 12h kept, 12h+1s dropped, tie by id, future catch ignored); QA stranger spot_id and SpotShare examples |
| 3 | Bait of newest recent own catch at that spot; never another angler's; escaped | pass | requests "new prefills the last bait ...", "... over 12 hours old", "never prefills a bait from another angler's catch at a co-owned or public spot", "new escapes the prefilled spot name and bait"; `bite_mode_session_spec` recent_baits examples, existing last_bait examples unchanged and green |
| 4 | Spot change moves an untouched bait, never a typed one; spot sentence goes | pass | Vitest `catch_prefill_controller.test.js` (7 examples incl. cleared bait and no-spot-sentence); CI journey switches A->B->A with typed bait kept |
| 5 | Saved as submitted; failed create keeps submission; edit unchanged; catch_params unchanged | pass | requests "create saves a changed spot and bait as submitted", "create saves an emptied bait and no spot ...", "a failed create keeps the submitted spot and bait", "edit shows no Your usual group and no prefill line", existing spot-less refusal example; QA failed-create-with-nothing and failed-update examples |
| 6 | Flag off = as before; auth + EULA; fixed query count | pass | requests "new is unchanged when smart_catch_form is off" (+ spot_id and failed-create flag-off variants), "redirects a guest to sign in", QA signed-out `new`, "new sends a user without terms to the EULA page", "new runs a fixed number of queries however many spots and catches you have"; `flag_registry_spec` green |

Notes (not blocking): the reviewer accepted the always-rendered, hidden prefill line (Dev item 1); I agree that criterion 4 needs it. A non-owned `spot_id` falls back to the recent own spot, which the card does not cover. It leaks nothing (QA example).

Verdict: pass

## Risk
- History: round 1 (this one).
Verdict: auto_merge
- Head `c731299dd98cbc7b5f09dc3d054486425c6f973f`. Tier medium, 25 structural points (size only: 22 files, 1244 lines), no other factors. `bin/risk-score` exit 0.
- Changed-line coverage 100.0% (47/47), tier needs 90%.
- Specs: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (cloud session, no Chrome): 5096 examples, 0 failures, 63 pending (Azurite not reachable). System specs rely on `CI gate`.
- `CI gate` on the head: completed, success.
- Gaps: none. Hard stops: none.
- Sanity check: queries start from `user.catches`/`user.spots`, no coordinates rendered, flag entry is add-only; nothing raised.

## Visual
- History: round 1 (2026-12-18, this one).
- Compared origin/main `e6f30828` (baseline) with branch head `c731299d`, both on scratch dev DB `spot2fish_visual_s2f-100` (seeded, plus 4 own catches added to the dev-login user before the baseline: Largemouth x3 / Smallmouth x1 at spots "expedita" and "est", newest 2 h ago at "est" with bait "Green pumpkin wacky-rigged Senko, 5 inch"; "expedita" has a 9 h old "Chartreuse spinnerbait"). Branch server ran with `FEATURE_SMART_CATCH_FORM=on`; port 3071.
- Pages: the default list in `e2e-visual/visual.spec.ts` (guest `/`, `/discover`; angler `/feed`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`; admin `/admin`) plus `/catches/new` and `/catches/66/edit`, on desktop (Desktop Chrome) and mobile (Pixel 7), in light AND dark (`colorScheme: dark`). Plus a review-only interaction pass on `/catches/new` (species list open, filter "bass", "Add details" open, spot switched to "expedita"), same 4 viewport/theme combos. Comparison run twice.
- Differences:
  - `/catches/new`, desktop + mobile, light + dark (both runs): **intended**. Spot preselected ("est") and the line "Spot from your last catch: est. Bait from your last catch there: Green pumpkin wacky-rigged Senko, 5 inch." under the spot/species row (criteria 2, 3); the page grows by that line (769->841 px desktop, 945->1041 px mobile). Species list opens with YOUR USUAL (Largemouth, Smallmouth, Greater Amberjack, Lingcod, by count then name) then ALL SPECIES (criterion 1); typing "bass" keeps both headings with only matching species. Switching to "expedita" replaces the bait with "Chartreuse spinnerbait" and the line becomes the bait sentence only (criterion 4). Headings are small, uppercase, muted on-surface-variant: readable in light and dark, clearly not options. Long bait wraps cleanly at 412 px, no horizontal scroll (page width unchanged at 412 px).
  - `/profiles`, mobile, light, run 1 only: **noise**. Angler card order changed (AnglerRanker's per-login RankingSeed comes from `current_sign_in_at`); not in run 2, and the card does not touch profiles.
  - Every other page (including `/catches/66/edit`, light and dark): no difference.
- Non-blocking polish (not breakage): the prefill line sits about 24 px below the spot/species row but only `mb-2` above the "When?" field, so on a phone it reads closer to "When?" than to the fields it describes. Equalising the gap (or a little more space below it) would group it better.
- Screenshots (branch, flag on): /mnt/project-files/feature-loop-2026-12-18/S2F-100/ `{desktop,mobile,desktop-dark,mobile-dark}-catches_new{,_species_open,_species_filter_bass,_details_open,_spot_switched}.png`. Bottom nav overlapping mid-page in mobile shots is Playwright full-page capture of the fixed bar (same on main), not a layout bug.

Verdict: pass

## Privacy

privacy-auditor, 2026-12-18, card/S2F-100-smart-catch-form head c731299 vs merge-base e5dd546: 0 findings (0 HIGH / 0 MEDIUM / 0 LOW). Raw coordinates: clean (spots by name only; the only new JSON is `{spot_id => bait}` from the user's own catches). Public surfaces: clean (no new route/endpoint; auth + EULA kept). Param trust: clean (`spot_id` via `current_user.spots.find_by`; create/update/catch_params untouched). User data: clean (every query from `user.catches`/`user.spots`; escaped in ERB, attribute and `textContent`). Note below LOW: `BiteModeSession.recent_baits` uses wall-clock `BAIT_WINDOW.ago`, no privacy effect.

## Conflicts

conflict-resolver, 2026-12-18: merged origin/main e6f3082 (S2F-088 winter notes, #341) into card/S2F-100-smart-catch-form. Conflicted files: none (main touched db/data/fish_winter.yml, e2e/pages.spec.ts, spec/requests/fish_spec.rb, spec/requests/marketing_spec.rb, spec/services/winter_species_notes_spec.rb; none in this card's diff). Quick check: `bin/verify --fast` green; card Verify specs (catches_spec, smart_catch_defaults_spec, bite_mode_session_spec, combobox_fields_spec, flag_registry_spec) 116 examples, 0 failures. CI gate on cc0442d: success.
Verdict: resolved
Catch-up: clean (old base e5dd546, old head c731299, new main e6f3082, new head cc0442d; `bin/catch-up-check` exit 0)
History: 2026-12-18 catch-up onto e6f3082, clean.

## Release
- 2026-12-18: merged PR 343 as adc57ba6007a9b0041527422c2f3b468a4ca6cb1 (squash, head cc0442d). Previous release v216 e6f308281241e17a3d5a851d2908b77e2491e42b. Deploy method auto; release-watcher next.
