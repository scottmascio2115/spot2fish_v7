---
id: S2F-024
title: Anglers can dismiss the welcome-back card on the feed with a close button
status: released        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-008             # the work/ideas.md entry this came from
branch: card/S2F-024-welcome-back-dismiss
depends_on: [S2F-021]   # adds the close button to its partial
touches_schema: false   # true if it adds a migration (only one in flight at a time; additive only)
ios: false              # web view rendered by the iOS shell too; no Swift
flag: welcome_back      # same flag as the card (the partial only renders when it is on)
hard_stop: []           # categories only Scott decides: secrets, billing, user_data_deletion, app_store, gate_integrity, product
overlaps: [S2F-021]     # app/views/feed/_welcome_back.html.erb; hot file app/javascript/controllers/index.js (serialize with any other card adding a Stimulus controller)
fixes_release: null     # for a fix card: the card whose release was rolled back (idea Source: release)
release_attempt: 0      # 0 for a normal card; a fix card counts its round (cap: Settings "Release fix attempts")
sentry_issues: []       # Sentry issue ids this card fixes (from the idea's `- Sentry:` line); the PR body repeats each as `Sentry-Issue: <id>`
skills: [frontend, feed, test, check]
attempts: { review: 1, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/medium     # last bin/risk-score verdict/tier, set by the risk scorer
pr: 276
---

## Why
Idea I-008 asks for a dismissible welcome-back card. S2F-021 renders the card (marked seen on render, so it never
comes back on reload); this card lets the angler close it on the spot instead of scrolling past it. Split from
S2F-021 at gate 1.

## Acceptance criteria

1. In a browser, an angler back after 30 quiet days sees the welcome-back card on `/feed`, clicks its close
   button (labelled "Dismiss welcome back") and the card disappears without a page load; in a second run,
   clicking "Log a catch" on the card opens the new-catch form.
   Verify: spec/system/feed_welcome_back_spec.rb "an angler back from a break dismisses the card or taps log a catch"
2. The dismiss behaviour is a reusable Stimulus controller: `dismissible#close` removes its element.
   Verify: spec/javascript/controllers/dismissible_controller.test.js "close removes the controller element"

## Design decisions

- **JS:** new `app/javascript/controllers/dismissible_controller.js` (`close() { this.element.remove() }`), no
  targets or values, registered via `bin/rails stimulus:manifest:update` (updates `controllers/index.js`).
- **Partial** `app/views/feed/_welcome_back.html.erb`: add `data-controller="dismissible"` to the wrapper and a
  close button `m3-btn m3-btn--text`, icon `close`, `type="button"`, `aria-label="Dismiss welcome back"`,
  `data-action="dismissible#close"`, placed at the card's top-right using the existing `m3-next-step` layout
  (no new SCSS file).
- Dismiss is purely client-side: no route, no request, nothing stored. The card was already marked seen when
  rendered (S2F-021).

## Out of scope
- Server-side "dismissed" state or a "don't show again" setting.
- Any change to when the card shows, its copy, counts or the controller (S2F-021, S2F-023).
- Native Swift changes.

## Notes for the developer
- Files: `app/views/feed/_welcome_back.html.erb`, new `app/javascript/controllers/dismissible_controller.js`,
  `app/javascript/controllers/index.js`, new `spec/system/feed_welcome_back_spec.rb` (matches the feed
  `spec/system/feed_*_spec.rb` glob), new `spec/javascript/controllers/dismissible_controller.test.js`. Add the
  new files to `docs/app_map.yml` (the Stimulus controller to `ui_shell` if that is where shared controllers
  live; `bin/app-map --check` tells you).
- System spec: set up eligibility with `travel_to`/explicit `created_at` as in S2F-021's request spec; the
  onboarding tour is off in system specs (no `:onboarding` tag needed).
- Invariants: feed seed/anchor untouched (no controller change); `ensure_eula!` untouched; Turbo hover prefetch
  stays off.

## Log
- 2026-12-12 refiner: created (split from S2F-021 per judge fix 1, its criteria 7-8)
- 2026-12-12 judge: approve (round 2, new card from the S2F-021 split). 2 criteria, system + Vitest specs; client-side only, no route.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/276 (branch `claude/s2f-024-welcome-back-dismiss`, head 0a71714). Stacked on #273 (S2F-021), which is stacked on #268. Base is main; this branch gets caught up by merging main after those two merge.
- bin/verify: not run as a whole (2026-12-13, cloud session, so system specs cannot start Chrome). These stages were run by hand and all passed:
  - `bin/app-map --check`
  - `bin/rspec` without spec/system: 4194 examples, 0 failures, 62 pending
  - `bin/rubocop`: 692 files, no offenses
  - `bin/lint`: erb_lint, ESLint, tsc, migration guard
  - `bundle exec brakeman -q`
  - `yarn test`: 293 passed
  - `yarn test:coverage`
  - `bin/tests-accompany-code` and `bin/changed-lines-coverage --only js` against the S2F-021 branch: ok (JS 1/1 changed line run)
  - `spec/requests/feed_welcome_back_spec.rb` under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: green
  - The new system spec `spec/system/feed_welcome_back_spec.rb` (both viewports) has not run locally. `CI gate` is the proof for it and for Playwright.
- Files: `app/javascript/controllers/dismissible_controller.js` (new), `app/javascript/controllers/index.js` (manifest regenerated), `app/views/feed/_welcome_back.html.erb`, `app/assets/stylesheets/components/_card.scss`, `docs/app_map.yml`, `spec/javascript/controllers/dismissible_controller.test.js` (new), `spec/system/feed_welcome_back_spec.rb` (new), `spec/requests/feed_welcome_back_spec.rb`.
- For the reviewer:
  - S2F-021's request spec asserted `card.css('button')` is empty. I replaced that with assertions on the single close button (type, aria-label, action, classes, icon) and that the card has no form. This changes the assertion to the new behaviour; it does not weaken it.
  - The top-right placement needed a few lines of SCSS: a `m3-next-step--dismissible` modifier and a `m3-next-step__close` element added to the existing `.m3-next-step` block. There is no new file.
  - The system spec freezes the clock only while it creates the dated records. It does not freeze the browser run, because the browser keeps real time. The 15-day margin over the 30-day threshold keeps the angler eligible.
  - The flag-off case is unchanged: the partial only renders with `welcome_back` on, and S2F-021's flag-off example covers that.
  - There are no routes, so nothing changes for route_coverage.yml.
- Review round 1 fixes (2026-12-13, new head 0a71714):
  1. `spec/system/feed_welcome_back_spec.rb:32` now uses `find("button[aria-label='Dismiss welcome back']").click`, the same pattern as `spec/system/comments_spec.rb:89`. `enable_aria_label` is still off globally. Checked locally: rubocop on the spec is clean, `spec/requests/feed_welcome_back_spec.rb` passes (10 examples, 0 failures) and the dismissible Vitest passes. On 0a71714, `CI gate` is green: `RSpec (system)` passed at both viewports, and `Heroku buildpacks build, release and web` also passed, so the I-012 flake did not come back.
  - Optional a11y note (focus after removal, button inside the live region): not changed. The review suggests a later card for it.

## Review
History: round 1 at 9fe6bd2, changes (1 finding: the system spec could not find the button by its aria-label, so CI was red). Round 2 is this one.

Range reviewed: `git diff 9fe6bd2 0a71714`. Rounds 1 and 2 together cover `e814617..0a71714`. PR 276 head is 0a71714cee4b9871d50480ae960f12f4525a966e.

Verdict: approve

Round-1 finding 1 is resolved. `spec/system/feed_welcome_back_spec.rb:32` now uses `find("button[aria-label='Dismiss welcome back']").click`, which is the house pattern. `enable_aria_label` was not switched on globally. Nothing else in the diff changed.

CI: checked through the REST API (`commits/0a71714…/check-runs`). `CI gate` is success, and so are all 30 check runs. That includes `RSpec (system)` and `Heroku buildpacks build, release and web`, which was red at 9fe6bd2 and is green now.

Findings: none.

Optional (carried over from round 1):
- `app/assets/stylesheets/components/_card.scss`: these are modifiers of `.m3-next-step`, so it is acceptable for them to stay in the existing partial.
- `app/views/feed/_welcome_back.html.erb:11`: the button sits inside a `role="status"` region, and focus is lost after the card closes. This is a11y polish for a later card.

Review-only principles: 1 ok; 2 n/a; 3 n/a (no disables added); 4 n/a; 5 n/a (no form; the button is type=button); 6 n/a (no feed code changed); 7 n/a; 8 n/a; 9 ok (the system spec now clicks the real button and asserts the card is gone; it would fail without the controller); 10 n/a (it only removes the viewer's own card on the client); 11 ok (uses `across_viewports`, green at desktop and mobile); 12 ok.

## QA
History: round 1 at 0a71714 (2026-12-13), pass.

Head tested: 0a71714 in /home/user/wt/S2F-024. QA pushed no commits; the existing specs already prove both criteria.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Angler back after 30 quiet days clicks "Dismiss welcome back": the card goes with no page load. In a second run, "Log a catch" opens the new-catch form | pass | `spec/system/feed_welcome_back_spec.rb` "an angler back from a break dismisses the card or taps log a catch" (desktop + mobile). It asserts the card and text are gone, that a window marker survives (so no page load), that the path is still /feed, and then that `new_catch_path` shows h1 "Log a Catch". It is green in CI (`RSpec (system)` on 0a71714). It cannot run locally: chromedriver here is 147, Chrome is 158, and Selenium Manager's download is blocked by the proxy. Manual (Playwright Chromium, PORT 3024, FEATURE_WELCOME_BACK=on, throwaway eligible angler): the click at 1400px and at 390px removes exactly the card's 13-element subtree and nothing else on the feed. No request fires after the click, the window marker survives, the URL stays /feed. Keyboard: Tab reaches the button (20 tabs at 1400px, 13 at 390px), it shows a visible focus ring, and Enter closes the card. "Log a catch" goes to /catches/new at both widths. The `:app` variant (Turbo Native UA) behaves the same. Screenshots: /tmp/qa024/click-{1400,390}-{before,after}.png, /tmp/qa024/keyboard-{1400,390}-focused.png, /tmp/qa024/logcatch-{1400,390}.png. |
| 2 | `dismissible#close` removes its element | pass | `spec/javascript/controllers/dismissible_controller.test.js` "close removes the controller element" passes. Mutants: a no-op `close` fails the test ("expected <div id=card> to be null"), and `parentElement.remove()` fails it too (the sibling assertion). |

Guards broken (each was restored afterwards):
- Dropping `data-controller="dismissible"` from the partial fails `spec/requests/feed_welcome_back_spec.rb` (1 failure).
- Dropping `data-action="dismissible#close"` fails it too (1 failure).
- Removing the `index.js` registration is caught only by the system spec: the click would leave the card and fail `have_no_css('#welcome-back-card')`. I worked this out by reading the spec; I could not run it locally.

Flag: with FEATURE_WELCOME_BACK=off, `/feed` renders no card and `welcome_back_seen_at` stays nil. The request spec's flag-off example also covers this.

Clock: the request, concern and service specs (41 examples) are green with no SPEC_CLOCK and with utc-midnight, month-end, year-end and leap-day. The system spec freezes time while it creates the dated records.

PR gates on 0a71714: all 30 check runs succeed, including `CI gate`, `Tests accompany code`, `Changed JS lines are tested`, `Vitest`, `Playwright e2e` and the mutation shards. No file in `config/mutation.yml` is touched.

bin/verify: run by hand because this is a cloud session. Every stage except system specs passed:
- `bin/app-map --check`
- `bin/rubocop` (692 files, no offenses)
- `bin/lint`
- `bundle exec brakeman -q`
- `yarn test` (293 passed)
- `yarn test:coverage`
- `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (4194 examples, 0 failures, 62 pending)

System specs were not run locally (driver/browser version mismatch); CI `RSpec (system)` is green.

Non-blocking observation, already noted in review: after closing, focus falls to BODY, and the button sits inside `role="status"`. This is a11y polish for a later card.

Dev data: the throwaway user qa-welcomeback@spot2fish.test was created and then destroyed, and `bin/rails db:seed` was re-run.

Verdict: pass

## Risk

Verdict: auto_merge
Tier: medium (16 structural points: feed +10, size +6; 8 files, 140 lines). Scored with `--base e814617` (PR 273 / S2F-021 head), because PR 276 is stacked on it; against origin/main it would also include S2F-021.
Head: 0a71714. `CI gate`: success. Local: `bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"` (no Chrome in this session) 4194 examples, 0 failures, 62 pending; system specs rely on `CI gate`. `yarn test:coverage` green: 100% lines, 99.08% branches.
Changed-line coverage: 100.0% (0/0 measurable Ruby lines, since the change is ERB, JS and SCSS); tier needs 90%. The new JS (`dismissible_controller.js`) is covered 100% by its Vitest spec, and the request and system specs cover the view.
Hard stops: none.
Gaps: 0. Sanity check: the change is client-side only (the button removes the element, nothing is requested or stored) and the card still shows counts only, so I found nothing to raise.
History: round 1, auto_merge/medium.

## Visual
History: round 1 at 0a71714 vs e814617 (2026-12-13), pass.

Setup: my own worktree at e814617 (S2F-021 head, the PR base), then 0a71714 checked out in it. Scratch DB `spot2fish_visual_s2f_024` (seeded), port 3124, Playwright Chromium, projects desktop (1280) and mobile (Pixel 7, 412). The DB was dropped and the worktree removed afterwards.

Coverage:
- Flag off (`playwright.visual.config.ts` default list): `/`, `/discover`, `/feed?seed=1&at=1767225600`, `/spots`, `/catches`, `/trophies`, `/trips`, `/profiles`, `/me/edit`, `/admin`, at both viewports. Baseline on e814617, then 2 comparison runs on 0a71714: 20/20 passed both times, no diffs.
- Compiled CSS (`application.css`) e814617 vs 0a71714: the only change is 2 added rules, `.m3-next-step--dismissible{position:relative;padding-right:3.5rem}` and `.m3-next-step__close{position:absolute;top:.25rem;right:.25rem}`. No existing `.m3-next-step` rule changed.
- First-catch nudge (`shared/_next_step`, created by submitting a first catch on `/catches`): pixel-identical on base and branch at both viewports, for both the card crop and the page (position static, padding 16px, same rect).
- Flag on (`FEATURE_WELCOME_BACK=on`), scratch eligible anglers: one with crew counts 1/1, and one with a quiet crew (0/0, for the other copy). `/feed?seed=1&at=…` card crop, full page, hover, keyboard focus, and the page after dismiss, at both viewports, base vs branch. Scratch users were deleted before the flag-off reruns.

Differences:
1. intended: the close "x" (`m3-btn--text`, primary colour, pill state layer, 41.5x40) is at the card's top-right. Criterion 1 ("clicks its close button (labelled "Dismiss welcome back")") and the design decision ("placed at the card's top-right using the existing m3-next-step layout"). The button rect doesn't intersect the title, text, icon or actions at either viewport:
   - Desktop: button x 1133-1174.5; text ends at 544; actions end at 1122.5.
   - Mobile: button x 350.5-392, y 234-274; title/text end at x 340.
   - No horizontal scroll (mobile scrollWidth 412 = clientWidth).
   - Focus ring fully visible inside the card.
   - After the click the card is gone and the composer moves up, with nothing left behind.
   Evidence: /tmp/v024/branch/{desktop,mobile}-visual-wb{,-quiet}-card.png, -card-focus.png, -card-hover.png, -page.png, -after-dismiss.png. Base: /tmp/v024/base/ (same names).
2. intended side effect, not breakage: the 3.5rem right padding that clears the button also moves the content.
   - Desktop: "Log a catch / Save a spot" moves 40px left.
   - Mobile: the text column narrows from 310px to 270px. The quiet-crew copy now wraps to two lines, with "one." alone on the second line, and the card grows from 127px to 148px.
   It stays readable, and the card asks for the padding to keep the text clear of the button. Copy polish is optional.
3. noise (first comparison only, `/profiles` both viewports): new "Visual Returner/Quiet/Nudge" rows in the directory. These were my scratch fixture users, created after the baseline. After they were deleted, two reruns were clean. Not code.

Material 3: a text-button icon close, on-brand primary colour, state layer on hover, 2px primary focus outline. Same treatment as other in-card dismiss affordances. Nothing off-system.

Verdict: pass

## Privacy
- 2026-12-13 privacy-auditor at 0a71714 (diff e814617..0a71714): clean, no findings.

## Conflicts
History: round 1 (2026-12-13), merged origin/main a5d4a7b (squash of #273 / S2F-021) into the branch: resolved.

Files:
- `app/views/feed/_welcome_back.html.erb` (add/add): main wanted S2F-021's card; the branch wanted that card plus the dismiss controller and close button. Main's file is byte-identical to e814617 (the S2F-021 head this branch was built on), so I took the branch's version.
- `spec/requests/feed_welcome_back_spec.rb` (add/add): same situation. Main's copy equals e814617's, so I took the branch's version, which keeps every S2F-021 example and replaces the "no button" assertion with the close-button assertions (as already reviewed).
- `docs/app_map.yml` (content): main added the profiles/moderation/admin/email/ops notes and globs; the branch added the dismissible controller, its Vitest spec and the feed system spec. I took main's file and applied the branch's own diff (e814617..0a71714) on top. It applied cleanly, so both sides' entries are kept.

Diff identity: 0a71714 does not descend from 43ef229 (#273's final head); it was built on e814617. `git diff e814617 0a71714` and `git diff origin/main e48ce2a` are identical apart from `index` lines and three hunk-header line offsets in docs/app_map.yml (8 files, +135/-5).

Checks (cloud session, so not the whole of bin/verify): `bin/app-map --check` ok; `bin/rubocop` on the changed Ruby specs: no offenses; `bin/spec-for --no-system` on the changed files: 204 RSpec examples, 0 failures, and 79 Vitest tests passed (including dismissible_controller.test.js). System specs were not run locally. `CI gate` on e48ce2a: success (all 30 check runs succeeded, including RSpec (system) and Playwright e2e).

Catch-up: not clean. The merge had conflicts, and main changed 11 files since the old base that are also in this branch's diff from that base (these come from the S2F-021 squash). Old base b0ac961, old head 0a71714, new main a5d4a7b, new head e48ce2a. The card's own diff (against e814617) is unchanged.

Verdict: resolved

## Review
History: earlier round approved 0a71714 (diff e814617..0a71714).

Re-review after conflicted catch-up merge (2026-12-13). Verdict: approve
Diff identity: same (old base e814617, old head 0a71714, new main a5d4a7b, new head e48ce2a). Apart from `index` lines, `git diff e814617 0a71714` and `git diff a5d4a7b e48ce2a` differ only in three hunk-header line offsets in docs/app_map.yml. Hunk bodies are identical: 8 files, +135/-5.
- No main content lost. a5d4a7b's `_welcome_back.html.erb` and `spec/requests/feed_welcome_back_spec.rb` are byte-identical to e814617. e48ce2a's copies equal 0a71714's. The `docs/app_map.yml` delta from main is only the branch's own hunks, so all of main's entries remain.
- The feature stays behind FEATURE_WELCOME_BACK: `FeatureFlag.enabled?(:welcome_back, current_user)` in app/controllers/concerns/welcome_back_card.rb:20 gates the card, so the dismiss button renders only when the flag is on.
- `CI gate` on e48ce2a: success.
Findings: none.

## Release
- 2026-12-13 releaser: merged PR 276 as 15f014443593c20a35c70fd41a43b2640842e1d0 (squash, pinned to e48ce2a), last PR of release batch A (273 + 276). Live before merge: Heroku v147, a5d4a7b (S2F-021); batch rollback target v146 (63b5b60). Hard stops: none (bin/risk-score at e48ce2a), CI gate success, mergeable clean. No schema, no flag change. Status: deploying.
- 2026-12-13 release-watcher: Heroku v148 (15f0144) released 2026-12-13T21:01:37Z, previous v147 (a5d4a7b); gate run 49163358513 (Post-deploy gate 15f0144) success; Sentry watch healthy (16 checks, 30 min, ended 21:38:06Z); monitor.yml no red run after release. Covers batch A (S2F-021 + S2F-024). Status: released.
