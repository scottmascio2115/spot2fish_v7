---
id: S2F-087
title: The best-times-to-fish page links to each species' winter tips
status: deploying
idea: I-052
branch: card/S2F-087-best-times-winter-tips-line
depends_on: [S2F-086]
touches_schema: false
ios: false
flag: winter_species_content
hard_stop: []
overlaps: [S2F-086]
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [frontend, test, flag-rollout]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 340
---

## Why
`/best-times-to-fish` is a public solunar page that people read when they plan a trip, and in winter it says nothing about cold water. Idea I-052, Slice 1 asks for one line there that sends winter planners to the species winter sections built in S2F-086. This links our new cold-water content from a page that already gets search traffic.

## Acceptance criteria
1. With the flag on, a visitor on `/best-times-to-fish` sees a short "Fishing this winter?" line. It links, by species name, to `/fish/<slug>#winter` for every species that has an entry in `db/data/fish_winter.yml` and exists in the catalog, ordered by name. Following the Walleye link lands on the Walleye page's winter section.
   Verify: e2e: `e2e/pages.spec.ts` "the best-times page links to a species' winter tips" · integration: `spec/requests/marketing_spec.rb` "best-times page links each species with winter notes to its #winter section"
2. A winter entry whose species is not in the `fishes` table gets no link, so the page never points at a 404.
   Verify: integration: `spec/requests/marketing_spec.rb` "best-times page skips winter notes for species missing from the catalog"
3. When the flag is off, the line is absent and the page is otherwise unchanged. At the `admins` stage, a signed-in admin sees it and an anonymous visitor does not.
   Verify: integration: `spec/requests/marketing_spec.rb` "best-times page hides the winter line when winter_species_content is off" and "shows the winter line only to admins at the admins stage"
4. A response that shows the line to a visitor for whom anonymous visitors would not see it (an admin at the `admins` stage) is not sent `Cache-Control: public`. Anonymous responses keep today's `public, max-age` of 3 hours.
   Verify: integration: `spec/requests/public_pages_http_cache_spec.rb` "best-times page is not shared-cached when it shows the winter line to an admin only"
5. Building the links costs one query for the linked species, with no N+1.
   Verify: integration: the `marketing_spec.rb` examples above run under prosopite (no `allow_n_plus_one`)

## Design decisions
- **Placement and copy (fixed):** a `<p>` at the end of the "Understanding solunar fishing" section, before the FAQ list. The text is "Fishing this winter? Read our cold-water and ice tips for " followed by the species links, joined with `to_sentence`, and ending with a period. Each link's text is the species name, and its target is `fish_page_path(fish.slug, anchor: 'winter')`. The line makes no ice-condition claim and needs no ice notice, because each linked section carries it.
- **Data:** `MarketingController#best_times_to_fish` sets `@winter_fish = Fish.where(name: WinterSpeciesNotes.names).ordered` only when `winter_species_content?` is true (the helper from S2F-086). The view renders the line only if `@winter_fish` is present.
- **Caching:** call `cache_public 3.hours` unless the visitor sees the line while `FeatureFlag.enabled?(:winter_species_content, nil)` is false. In that case leave Rails' default private caching. The SOLUNAR_FAQS and FAQPage JSON-LD are unchanged.
- No new route and no change to `/fish` (index).
- Judge: no `docs/feature_flags.yml` edit in this PR; the registry entry (with this card's files) comes from S2F-086, so hard_stop stays [].

## Out of scope
- Winter content on `/fish` (index), state hubs or the FAQ page.
- The `/ice-fishing` hub (Slice 2, DEFERRED).
- Any change to the solunar outlook or `MoonPhase`.

## Notes for the developer
- Feature: `public_seo` in `docs/app_map.yml`. Do not edit `docs/feature_flags.yml` (Judge 2026-12-17: S2F-086's new entry already lists this card's files; editing an existing entry is gate_integrity). If either file is missing from the entry's `code`, stop and send the card back.
- Files: `app/controllers/marketing_controller.rb`, `app/views/marketing/best_times_to_fish.html.erb`.
- e2e: `pages.spec.ts` runs against production after deploy. Use the `bootedLocally` pattern from `e2e/features.spec.ts`: in CI the Walleye link must exist and land on a visible "In winter and through the ice" heading. When deployed and the line is absent (flag off), skip with a `test-off: flag off in this environment | tracking: never skipped in the CI e2e job` comment.
- In the test env an unset flag is on. Stub it off for criterion 3.
- Invariants: no spots are printed (spot privacy is untouched), N+1 (one `Fish` query), no Skipper or AI use, and public controllers already skip `ensure_eula!`.

## Log
- 2026-12-17 refiner: created from I-052 Slice 1
- 2026-12-17 judge: approve (gate 1 round 1); judge replaced the Notes instruction to edit the flag entry (would be gate_integrity) with the S2F-086 entry carrying these files; dev after S2F-086 merges

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/340 (branch `card/S2F-087-best-times-winter-tips-line`, from origin/main 4c8d215)
- Quick checks (2026-12-18): `bin/verify --fast` pass, `bin/lint` pass, `bin/tests-accompany-code --base origin/main` ok, `bin/changed-lines-coverage --only ruby` 5/5 lines and 4/4 branch arms. The specs I added also pass with SPEC_CLOCK=utc-midnight, month-end, year-end and leap-day (84 examples, 0 failures each). I did not run `yarn test`: `app/javascript/` is unchanged.
- CI gate on eb3cbd7: green (completed success, 2026-12-18)
- Red first (commit c3ca958, before any app code):
  - `bin/rspec spec/requests/marketing_spec.rb:65` failed with `expect(winter_line).to be_present` / expected `nil.present?` to be truthy
  - `bin/rspec spec/requests/marketing_spec.rb:84` failed with `expect(fish_queries.size).to eq(1)` / expected: 1 (got 0: no species loaded)
  - `bin/rspec spec/requests/marketing_spec.rb:94` failed with `winter_line.css('a')` NoMethodError on nil (no line)
  - `bin/rspec spec/requests/marketing_spec.rb:122` failed with `expect(winter_line).to be_present` (admin at the admins stage)
  - `bin/rspec spec/requests/public_pages_http_cache_spec.rb:335` failed with `expect(response.body).to include('Fishing this winter?')` (the admin response)
  - `bin/rspec spec/requests/public_pages_http_cache_spec.rb:354` failed the same way (anonymous visitor, flag on)
  - The flag-off examples (marketing "hides the winter line…", "no winter line when no winter species…", cache "…when the flag is off") passed before the change, as expected: they guard the old behaviour.
  - `bin/e2e e2e/pages.spec.ts -g "winter tips"` failed with `the flag is on in the CI e2e job: no winter line is a failure there` (Expected: true, Received: false)
- bin/e2e (local, PORT=3087): `bin/e2e --no-build e2e/pages.spec.ts -g winter` gave 4 passed (the new test plus S2F-086's).
- Files: `app/controllers/marketing_controller.rb`, `app/views/marketing/best_times_to_fish.html.erb`, `docs/app_map.yml` (public_seo summary), `spec/requests/marketing_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`, `e2e/pages.spec.ts`. `docs/feature_flags.yml` is untouched; S2F-086's entry already lists both code files.
- For the reviewer:
  - The links are joined with the ActionView `to_sentence` helper (OutputSafetyHelper), so there is no `html_safe`.
  - `winter_line_for_this_visitor_only?` keeps Rails' private caching when `@winter_fish` is present and `FeatureFlag.enabled?(:winter_species_content, nil)` is false. That covers an admin at the admins stage and a member in the pct:25 bucket. A signed-in member who does not see the line still gets `public, max-age=10800`, which is today's behaviour for this page.
  - The e2e test uses S2F-086's no-skip pattern instead of the `test-off:` skip in the card Notes, because an added `test.skip` is a risk-score hard stop (orchestrator instruction). When deployed with the flag off for guests, it checks that the page has no `#winter` link.

## Review
Round 1 (2026-12-18), reviewed main 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e..head eb3cbd7fed26f790c29d6dba7c1db1ef51870ed5 (merge-base = main).

Verdict: approve

Findings: none blocking.

Checked:
- AC1: `app/controllers/marketing_controller.rb:77` loads `Fish.where(name: WinterSpeciesNotes.names).ordered.to_a` only when `winter_species_content?`; `app/views/marketing/best_times_to_fish.html.erb:52-57` renders the `<p>` at the end of the solunar section, before the FAQ list, with the card's copy, `to_sentence` of `link_to(fish.name, fish_page_path(fish.slug, anchor: 'winter'))` and a final period. `marketing_spec.rb` asserts exact text, link order, hrefs and placement; `e2e/pages.spec.ts` follows the Walleye link to the visible "In winter and through the ice" heading.
- AC2: the catalog join drops Muskellunge; spec asserts no `/fish/muskellunge`.
- AC3: flag-off spec stubs `enabled?(:winter_species_content, anything)` and checks the page is otherwise intact (H1, section heading, FAQPage JSON-LD); admins-stage spec covers anonymous, member and admin.
- AC4: `winter_line_for_this_visitor_only?` (`marketing_controller.rb:89-91`) skips `cache_public` only when the line is shown and the flag is off for a nil user; `public_pages_http_cache_spec.rb` covers admin (not public), anonymous and member (`max-age=10800, public`), flag on and flag off.
- AC5: one `fishes` query asserted; examples run under prosopite with no opt-out.
- Red first: c3ca958 (specs + e2e only) precedes eb3cbd7 (code); `## Dev` has a Red-first line per new example. CI gate on eb3cbd7: completed/success (checked via the REST check-runs API).
- e2e departure from the Notes: the test uses S2F-086's no-skip pattern (hard-fails in CI when the line is missing, and against a deployed app with the flag off asserts no `#winter` link). That is stricter than the `test-off` skip the Notes asked for and adds no skip, so I accept it.
- Scope: no route, no `/fish` index change, `docs/feature_flags.yml` untouched (the S2F-086 entry already lists both code files). `docs/app_map.yml` public_seo summary updated truthfully; no new files. Idea I-052 is `Source: market`: no outbound host or call (the DNR URL appears only in spec fixture data), nothing copied from another app.
- Security: link text escaped by `link_to`, joined with ActionView's safe `to_sentence`; no `html_safe`, no params read.

Optional:
- `marketing_controller.rb:86-88` comment reads awkwardly ("shown to a visitor anonymous visitors would not see it for"); something like "shown to this visitor but not to anonymous ones" would be clearer.
- Kill-switch latency: once the flag is `on`, anonymous copies with the line can sit in a shared cache for up to 3 hours after it is turned off. That is harmless (the links still land on live species pages, only the `#winter` anchor goes), but worth noting in the flag-rollout step.

Review-only principles: 1 ok (no coordinates, only species slugs) · 2 n/a (no non-controller code feeds the page; no spots) · 3 n/a (no disabled checks) · 4 n/a (no AzureService) · 5 n/a (no forms) · 6 n/a (no feed code) · 7 n/a (no admin aggregation) · 8 n/a (no backfill or migration) · 9 ok (each new example failed or guarded as recorded; the YAML stub swaps the data file, not the code under test) · 10 n/a (no user content; species catalog only) · 11 ok (an inline paragraph in an existing responsive section; no new system spec) · 12 ok (no names, emails or account details in commits, comments or logs)

Catch-up check (2026-12-18, PR 340): Diff identity: same. Old base 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e, old head 16d0a853401c3d6529e220fd1550ae06f002fa74, new main c4cb0e46cdb5e3d752ffc7cfb3132e12a234b728, new head 3f00f9300e6b973fbbdc2fcb402e16195ac50845. `bin/catch-up-check` reports clean (`docs/app_map.yml` changed on both sides; the card's own added/removed lines are identical). Manual compare of the six changed files (marketing_controller.rb, best_times_to_fish.html.erb, docs/app_map.yml, e2e/pages.spec.ts, spec/requests/marketing_spec.rb, spec/requests/public_pages_http_cache_spec.rb) ignoring `index` lines also matches. Earlier verdict stands: Verdict: approve.

## QA
History: round 1 (2026-12-18) on eb3cbd7, QA test-only commit 16d0a85 pushed; CI gate on 16d0a85: completed success.

Proof plan (written before reading the code): AC1 text/order/hrefs from a fixed file plus the real `db/data/fish_winter.yml`, and a browser follow of Walleye; AC2 a note whose species is not in `fishes`; AC3 flag stubbed off and the admins stage for guest/member/admin; AC4 `Cache-Control` per visitor at admins, pct and on stages; AC5 query count under prosopite.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Line links each catalog species with a winter note, by name, ordered; Walleye lands on winter section | pass | `marketing_spec.rb` "best-times page links each species with winter notes to its #winter section" (fixed file in non-alphabetical order, so dropping `.ordered` fails it); QA added "links every catalog species that has a real winter note, by name, and nothing else" (real yml, 5 species) and "escapes a species name in the link text"; `bin/e2e e2e/pages.spec.ts -g winter` 4 passed; manual browser as admin, desktop 1280 and mobile 390: `/tmp/qa-s2f087/best-times-admin-{desktop,mobile}.png`, `/tmp/qa-s2f087/walleye-winter-{desktop,mobile}.png` (Walleye click lands on `/fish/walleye#winter`, heading visible) |
| 2 | Winter note for a species missing from the catalog gets no link | pass | `marketing_spec.rb` "best-times page skips winter notes for species missing from the catalog" (Muskellunge); "...shows no winter line when no winter species is in the catalog" (no dangling "for ." line) |
| 3 | Flag off: line absent, page otherwise unchanged; admins stage: admin only | pass | `marketing_spec.rb` "hides the winter line when winter_species_content is off", "shows the winter line only to admins at the admins stage"; manual: dev server with flag unset, 0 `#winter` links; `FEATURE_..=admins`, guest curl has no line |
| 4 | Admin-only view not `public`; anonymous keeps `public, max-age=10800` | pass | `public_pages_http_cache_spec.rb` "best-times page is not shared-cached when it shows the winter line to an admin only" (+ anonymous-on and flag-off examples); QA added "is not shared-cached for a member in the percentage bucket (QA)" (pct:100 member: private; guest: public) and "keeps its public cache for an admin once every visitor sees the line (QA)"; manual: admin got `max-age=0, private, must-revalidate`, guest `max-age=10800, public` |
| 5 | One query for the linked species, no N+1 | pass | `marketing_spec.rb` "builds the winter links with one query for the linked species" (exactly 1 `fishes` query); all examples run under prosopite with no `allow_n_plus_one` |

- Flag: on (test default) all criteria pass; stubbed off/`off`/unset, the line and every `#winter` link are absent and cache stays public.
- Unhappy paths: guest, signed-in non-admin member, admin, pct-bucket member, `:app` variant (Turbo Native UA, flag on: same 5 links, public cache), mobile width (line wraps inside the section, 303px at 390). No spots printed, no AI, no form input.
- Proven to fail without the change (app files reverted to origin/main): all 4 QA examples fail. Mutation in head: removing `unless winter_line_for_this_visitor_only?` fails the pct QA example (and the developer's admin example). `marketing_controller.rb` is not in `config/mutation.yml`.
- Clocks: `marketing_spec.rb` + `public_pages_http_cache_spec.rb` 88 examples, 0 failures at now, utc-midnight, month-end, year-end, leap-day.
- Gates: changed-lines 5/5 lines, 4/4 arms; tests-accompany-code ok; rubocop and `bin/test-hygiene` clean on the edited specs.
- Ran: `bin/verify --fast` (pass), `bin/spec-for --no-system` (2236 examples, 0 failures, 63 pending pre-existing). The card changes no system spec or JS. Did not run full `bin/verify` (CI gate green on 16d0a85).
- Test-only commit pushed: 16d0a85 (`spec/requests/marketing_spec.rb`, `spec/requests/public_pages_http_cache_spec.rb`). Re-score risk on the new head.
- Note (not this card): the Turbo Native `:app` variant of this page is shared-cached `public` like the web one, with no `Vary` on User-Agent. That was already true before this card and is unchanged by it.

Verdict: pass

## Visual
History: round 1 (2026-12-18) main 4c8d215 vs head 16d0a85: pass.

- Setup: own worktree `/home/user/wt/S2F-087-visual`, scratch DB `spot2fish_visual_s2f_087` (db:prepare + db:seed), one port (3191) for both runs, `FEATURE_WINTER_SPECIES_CONTENT=on` on both servers. Branch run: `db:migrate` (no migrations), assets rebuilt.
- Covered: the default visual pages (guest `/`, `/discover`; angler `/feed?seed=1&at=…`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`; admin `/admin`) plus `VISUAL_PATHS=/best-times-to-fish`. Viewports: desktop (Desktop Chrome 1280) and mobile (Pixel 7, 412), each in light and dark (`colorScheme: 'dark'` through a reviewer-only wrapper config in the worktree's `tmp/`; the app follows `prefers-color-scheme` when no theme is stored). 44 captures per run.
- Comparison run twice: in both runs, all 4 viewport/theme captures of `/best-times-to-fish` differed and nothing else did. The run 1 and run 2 actual images are byte-identical, so the diffs are not flaky.
- Differences:
  - `/best-times-to-fish`, all 4 (desktop light/dark, mobile light/dark): **intended**. AC1 / Design decisions: "a `<p>` at the end of the 'Understanding solunar fishing' section, before the FAQ list … 'Fishing this winter? Read our cold-water and ice tips for ' followed by the species links, joined with `to_sentence`". The new line shows "Black Crappie, Bluegill, Northern Pike, Walleye, and Yellow Perch." (Muskellunge is in the winter data but not in the catalog, so it has no link, as AC2 requires). Content below the line moves down by the line's height: 40px on desktop (1555→1595) and 88px on mobile (2260→2348, two wrapped lines). Nothing above the line changed. Width is unchanged (mobile 412, no horizontal scroll). The links use the same underlined link style as "find a fishing spot" in the paragraph above, and in dark mode they use the same light-blue link colour, so contrast is fine. The FAQ disclosures, the "Plan your next trip" card and its m3 buttons, and the footer look the same, just shifted.
  - Screenshots (expected/actual/diff): `/mnt/project-files/feature-loop-2026-12-18/S2F-087/visual-best-times-to-fish-{desktop,mobile}-{light,dark}-{expected,actual,diff}.png`
- No breakage, no noise.

Verdict: pass

## Risk
History: round 1 (2026-12-18), head 16d0a85: auto_merge/low, 100% coverage, no gaps.
Round 2 (2026-12-18), head 3f00f93 (catch-up merge of main c4cb0e4).
Verdict: auto_merge
- Tier low; 6 structural points (size only), 6 files, 259 lines. No hard stops (none from bin/risk-score; no migration, flag registry, workflow, AI, or skip changes).
- Changed-line coverage 100% (5/5) vs 80% needed for low. Coverage regenerated after the head commit (coverage/coverage.json, 05:22): not 0%.
- CI gate on 3f00f93: completed success; all check runs success (RSpec, RSpec (system), Playwright e2e, Brakeman, RuboCop, Tests accompany code, etc.).
- Sanity check: no raise (public page, species slugs only, no coordinates, no AI).
- Gaps: none.

## Privacy
privacy-auditor, PR 340 at 16d0a85 vs 4c8d215 (2026-12-18): 0 findings. Catalog-only query, escaped output, no params/coordinates/user data; the flagged line is never shared-cached for visitors anonymous users wouldn't see it for. Side note: after turning the flag off, anonymous copies may live up to 3 h in shared caches.

## Conflicts
History: round 1 (2026-12-18) merge of main c4cb0e4 (S2F-081, PR 339): no conflicts.

- Conflicted files: none. Only overlap was the shared registry `docs/app_map.yml` (main: `trips` feature gains TripForecast code/specs/route/notes; this card: `public_seo` summary). Git auto-merged both hunks; both sides' entries kept.
- Merge commit: `Merge origin/main into card/S2F-087-best-times-winter-tips-line` 3f00f93, pushed (no rebase, no force-push).
- Quick check: `bin/rspec spec/requests/marketing_spec.rb spec/requests/public_pages_http_cache_spec.rb` 88 examples, 0 failures; `bin/verify --fast` pass. No view/JS conflicted, so no `bin/lint`.
- Catch-up: clean (old base 4c8d215fd1b2c93400e98dbb2bc52a7fa73d314e, old head 16d0a853401c3d6529e220fd1550ae06f002fa74, new main c4cb0e46cdb5e3d752ffc7cfb3132e12a234b728, new head 3f00f9300e6b973fbbdc2fcb402e16195ac50845). `bin/catch-up-check` exit 0: "registry docs/app_map.yml changed on both sides: allowed".

- CI gate on 3f00f93: completed success (2026-12-18).

Verdict: resolved

## Release
- 2026-12-18: merged PR 340 as e5dd5467cb619928732696286fa16a2bca14377a (squash); previous release Heroku v212 (c4cb0e46); handed to release-watcher.
- Merge sha e5dd5467cb619928732696286fa16a2bca14377a; release Heroku v213 (previous v212, c4cb0e46), live 2026-12-18T06:01:49Z.
- Post-deploy gate: https://github.com/scottmascio2115/spot2fish_v7/actions/runs/50236748765 completed success.
- Sentry watch (foreground windows of 9 min, same --since 06:01:49Z): window 1 healthy (6 checks, to 06:12), window 2 healthy (6 checks, to 06:23), window 3 healthy (6 checks, to 06:34). No new issues, no uptime issue. monitor.yml latest run (2026-12-17) predates the release.
- Nothing undone, no fix idea.
- Status: released
