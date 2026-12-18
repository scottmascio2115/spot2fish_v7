---
id: S2F-101
title: Admins see how often anglers keep the catch form's prefilled spot and bait, next to catches per active angler
status: in_review        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-025
branch: card/S2F-101-smart-catch-form-admin-metric
depends_on: [S2F-100]   # the prefill (@catch spot/bait, @prefill_spot_from_recent) and the smart_catch_form registry entry whose metric line names this panel
touches_schema: false   # reuses the catches.logged_via string column (S2F-040) with two new values
ios: false
flag: smart_catch_form
hard_stop: []           # no docs/feature_flags.yml edit, counts only
overlaps: [S2F-100]     # app/controllers/catches_controller.rb, app/views/catches/_form.html.erb, spec/requests/catches_spec.rb, app/models/catch.rb; also app/services/admin_metrics.rb and admin/dashboard/index.html.erb with any other admin-panel card in flight
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [admin, spot-privacy, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 344
---

## Why
The judge (work/decisions.md, 2026-12-18, I-025) set the metric for `smart_catch_form`: the
share of catches saved from the form with the prefill unchanged, next to catches per active
angler per week. Today a prefilled catch looks like any other form catch, so the 4-week flag
review would have nothing to read. Same pattern as S2F-060/S2F-062: `smart_catch_form` stays at
admins until this card is released (S2F-100's registry entry says so).

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. A catch saved from a "Log a catch" form that S2F-100 prefilled (a spot preselected from the recent catch, or a bait prefilled) is stored with `logged_via = 'smart_form_kept'` when its saved spot and bait equal what was prefilled, and `'smart_form_changed'` when either differs (including after the in-form bait update on a spot change). A failed save that re-renders and is then fixed keeps the marker. A catch from a form that prefilled nothing, an edit, a bite-mode catch, a catch from the spot page link (`from=spot_patterns` keeps `spot_patterns`), or any catch with `smart_catch_form` off is stored as before. A `logged_via` inside `catch[...]` is still ignored.
   Verify: e2e: `e2e/journeys.spec.ts` "smart catch form: usual species, last spot and bait are filled in, and the catch saves in two taps" (extended: the form carries the hidden prefill fields and the save succeeds) · integration: `spec/requests/catches_spec.rb` "marks a catch saved with the prefill unchanged as smart_form_kept", "marks a catch with a changed spot or bait as smart_form_changed", "keeps the prefill marker through a failed save", "leaves logged_via nil when nothing was prefilled", "spot_patterns wins over the prefill marker", "ignores prefill fields when smart_catch_form is off", "update never sets logged_via from prefill fields", and the existing "ignores a logged_via param on create" example still green · unit: `spec/models/catch_spec.rb` "accepts bite_mode, spot_patterns, smart_form_kept, smart_form_changed and nil, and rejects any other value"
2. An admin's `/admin` dashboard shows a "Smart catch form" panel for the last 7 days: form catches (all catches except bite mode), prefilled form catches, saved with the prefill unchanged, the unchanged share of prefilled catches as a whole percent (0 when none), and catches per angler who logged (one decimal). Test and house accounts are excluded as in the other panels. It is shown whatever the flag stage and shows zeros while the flag is off.
   Verify: e2e: `e2e/journeys.spec.ts` "admin: dashboard, analytics, reports queue; everyone else is refused" (panel heading "Smart catch form" visible) · integration: `spec/requests/admin_spec.rb` "dashboard shows the smart catch form panel" and "smart catch form panel shows zeros with smart_catch_form off" · unit: `spec/services/admin_metrics_spec.rb` "smart_catch_form_stats counts prefilled and kept form catches over 7 days, excluding test and house accounts", "smart_catch_form_stats with no prefilled catches reports zero share" and "smart_catch_form_stats uses one query"
3. A member opening `/admin` is still refused, and the panel names no angler, email, spot, bait or coordinate (counts only).
   Verify: e2e: `e2e/pages.spec.ts` "admin pages are refused to a member" (existing) · integration: `spec/requests/admin_spec.rb` "smart catch form panel shows counts only" (no seeded angler name, email, spot name or bait in the section)

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- No migration: `Catch::LOGGED_VIA = %w[bite_mode spot_patterns smart_form_kept smart_form_changed].freeze` (string column; the inclusion validation already allows nil). `catch_params` still does not permit `logged_via`.
- What was prefilled rides in top-level hidden fields outside `catch[...]`: `prefill[spot_id]` and `prefill[bait]` (empty string when none), rendered in `catches/_form.html.erb` only when S2F-100 prefilled something on `new` (the same condition that renders `#catch_prefill_note`), and re-rendered from the submitted `params[:prefill]` on a failed `create` so the marker survives. The Stimulus spot-change update does not touch these fields: they record what the server prefilled, so a spot switch counts as changed.
- In `create`, after building from `catch_params` and after S2F-062's `mark_from_spot_patterns`: when `smart_catch_form?` and `params[:prefill]` is a hash and `@catch.logged_via` is still nil, set `'smart_form_kept'` if `@catch.spot_id.to_s == prefill[:spot_id].to_s && @catch.bait_used.to_s.strip == prefill[:bait].to_s.strip`, else `'smart_form_changed'`. Read only those two keys (`params.fetch(:prefill, {}).permit(:spot_id, :bait)`). `update`/`edit` never read `prefill`. Do not touch `BiteModeController`.
- Accepted: an angler could hand-craft `prefill[...]`; that only marks their own catch for an admin count (same reasoning as `from=spot_patterns` in S2F-062). The spot id in `prefill` is never looked up or rendered, so it cannot probe other spots.
- `AdminMetrics#smart_catch_form_stats` returns `{ form_catches:, prefilled:, kept:, kept_pct:, catches_per_active_angler: }` from ONE `pick` over `Catch.unscoped.where(user_id: AnglerActivity.anglers.select(:id), created_at: 7.days.ago..)` (the `bite_mode_counts` exclusion and window): `COUNT(*)`, `COUNT(*) FILTER (WHERE catches.logged_via IS DISTINCT FROM 'bite_mode')`, `COUNT(*) FILTER (WHERE catches.logged_via IN ('smart_form_kept','smart_form_changed'))`, `COUNT(*) FILTER (WHERE catches.logged_via = 'smart_form_kept')`, `COUNT(DISTINCT catches.user_id)`. `kept_pct = prefilled.zero? ? 0 : (kept * 100.0 / prefilled).round`; `catches_per_active_angler` = all catches / distinct loggers rounded to 1 decimal, 0.0 with none (same as `bite_mode_stats`). Do not use `percentage_of`.
- Panel `app/views/admin/dashboard/_smart_catch_form.html.erb`: same markup as `_bite_mode.html.erb` (`admin-section`, id `smart-catch-form`, title "Smart catch form", hint "Form catches in the last 7 days, how many opened with a prefilled spot or bait, and how many kept it unchanged. Excludes test and house accounts."). Labels: "Form catches", "Prefilled form catches", "Saved with prefill unchanged", "Prefill kept", "Catches per angler who logged". Rendered from `admin/dashboard/index.html.erb` right after the `spot_patterns` render. Not flag-gated. No new SCSS.
- Do NOT edit `docs/feature_flags.yml`: S2F-100's `smart_catch_form.metric` line already names this panel. If its wording ends up not matching, leave it and note it in ## Dev.
- Judge: dev starts after S2F-100 merges (it needs S2F-100's form conditions and registry entry). `smart_catch_form` stays at admins until this card is released, as S2F-100's `metric:` line says. A prefill marker is set only from a well-formed `params[:prefill]`. A non-hash `prefill` (for example a string) is ignored without a 500, and the request spec covers that case inside "ignores prefill fields when smart_catch_form is off" or next to it.
- `docs/app_map.yml`: add the partial to the `admin` feature; one sentence in the `admin` notes ("Smart catch form panel: logged_via smart_form_kept/smart_form_changed, S2F-101") and one in the `catches` notes on the `prefill[...]` fields.

## Out of scope
- Time from form open to save (needs client timing or a column; not asked by the judge).
- Whether the species came from "Your usual" (not part of the judged metric).
- Charts or per-week history. Any change to member-visible behaviour, the flag stage or `docs/feature_flags.yml`.

## Notes for the developer
- Files: `app/models/catch.rb`, `app/controllers/catches_controller.rb`, `app/views/catches/_form.html.erb`, `app/services/admin_metrics.rb`, `app/views/admin/dashboard/{index,_smart_catch_form}.html.erb`, `docs/app_map.yml`, and the specs named above (`spec/models/catch_spec.rb`'s LOGGED_VIA example changes).
- Invariants: counts only on /admin (operations rule: no names, emails, coordinates, baits). Own catches only; the hidden fields carry the angler's own spot id and bait, already on their own form. N+1: one aggregate query. `ensure_eula!` unchanged.
- Model the AdminMetrics spec on the `#spot_patterns_stats` block in `spec/services/admin_metrics_spec.rb`.

## Log
- 2026-12-18 refiner: created
- 2026-12-18 judge: approve (gate 1 round 1; after S2F-100 merges; 1 Judge: decision added: serial order, flag held at admins, malformed prefill param ignored)

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/344 (branch `card/S2F-101-smart-catch-form-admin-metric`, from origin/main adc57ba)
- Quick checks (2026-12-18): `bin/verify --fast` pass, `bin/lint` pass, `bin/rubocop app/ spec/` clean, `bin/tests-accompany-code --base origin/main` ok, `bin/changed-lines-coverage --only ruby` 35/35 lines and 18/18 branch arms, `bin/app-map --check` OK. No file from `config/mutation.yml` touched. The new and touched spec files pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (222 examples, 0 failures each).
- CI gate on head: green on d80adfbb (2026-12-18), Playwright e2e included
- Red first:
  - `bin/rspec spec/models/catch_spec.rb:41` -> `expected: ["bite_mode", "spot_patterns", "smart_form_kept", "smart_form_changed"] got: ["bite_mode", "spot_patterns"]`
  - `bin/rspec spec/requests/catches_spec.rb -e 'prefill marker'` -> kept: `expected: ["smart_form_kept", "smart_form_kept", "smart_form_kept"] got: [nil, nil, nil]`. changed: `expected ["smart_form_changed"]*6 got [nil...]`. failed save: `expect(prefill_fields).to eq('prefill[spot_id]' => ...)` got `{}`. The new-form field examples failed the same way. The regression guards ("leaves logged_via nil", "spot_patterns wins", "flag off", "malformed", "update never") passed before the code, as guards should.
  - `bin/rspec spec/services/admin_metrics_spec.rb -e smart_catch_form_stats` -> `ActiveRecord::RecordInvalid: Validation failed: Logged via is not included in the list`
  - `bin/rspec spec/requests/admin_spec.rb -e 'smart catch form'` -> `Validation failed: Logged via is not included in the list`. The end-to-end example failed with `expected: "smart_form_kept" got: nil`.
  - `bin/rspec spec/services/smart_catch_prefill_spec.rb` -> `NameError: uninitialized constant SmartCatchPrefill`
  - Commits: c47daddc (failing specs, criteria 1..3), c6793ab1 (failing SmartCatchPrefill unit spec), d80adfbb (code)
- bin/e2e: not runnable in this cloud session (no browser or server). The extended journeys ("smart catch form: ..." and "admin: dashboard, ...") get their proof from the CI gate's e2e job. `yarn typecheck` passes over e2e/.
- Files: app/models/catch.rb, app/controllers/catches_controller.rb, app/services/smart_catch_prefill.rb (new), app/views/catches/_form.html.erb, app/services/admin_metrics.rb, app/views/admin/dashboard/_smart_catch_form.html.erb (new), app/views/admin/dashboard/index.html.erb, docs/app_map.yml, spec/models/catch_spec.rb, spec/requests/catches_spec.rb, spec/requests/admin_spec.rb, spec/services/admin_metrics_spec.rb, spec/services/smart_catch_prefill_spec.rb (new), e2e/journeys.spec.ts
- For the reviewer:
  - Changed from the design decision: the kept/changed rule lives in `SmartCatchPrefill` (app/services). It does not use `params.fetch(:prefill, {}).permit(:spot_id, :bait)` in the controller, for three reasons. Inline, the controller went over `Metrics/ClassLength` (101/100). `permit(:spot_id, ...)` trips the house cop `Spot2fish/UnverifiedOwnerParam`. And `fetch(...).permit` raises on a string `prefill`. The PORO reads only `[:spot_id]` and `[:bait]`, and only when the value is an `ActionController::Parameters` with both keys as strings. The comparison is the card's (`spot_id.to_s ==`, stripped bait), and the spot id is never looked up.
  - "Well-formed" means both keys are present as strings. A lone key, a string, an array, or an array or hash value is ignored without a 500 (request spec "ignores a malformed prefill param without an error", plus unit spec).
  - Hidden fields render when `new` prefilled a recent spot or a bait (`@prefill_spot_from_recent || bait present`), the same condition that makes `#catch_prefill_note` visible. A spot chosen by the link with no recent bait gets none. `#catch_prefill_note` is still always rendered (hidden when empty) on a fresh form with the flag on, per the S2F-100 review. `prefill[spot_id]` is the spot the form opened with, so a link-chosen spot plus a prefilled bait, kept, counts as kept.
  - `docs/feature_flags.yml` is not edited. Its `smart_catch_form.metric` line was left as S2F-100 wrote it.
