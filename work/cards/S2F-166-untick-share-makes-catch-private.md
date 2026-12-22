---
id: S2F-166
title: Unticking "Share this catch with your crew" makes the catch private
status: released
idea: I-120
branch: card/S2F-166-untick-share-makes-catch-private
depends_on: []
touches_schema: false
ios: false
flag: none
hard_stop: []
overlaps: [S2F-160]   # PR 408 carries the same form lines and request spec; this card merges first
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [spot-privacy, frontend, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: auto_merge/low
pr: 409
---

## Why
I-120, a privacy bug live in production. An angler edits a shared catch, unticks "Share this catch
with your crew" and saves. The page says "Catch was successfully updated." but the catch stays
public: an unticked `md-checkbox` sends nothing, so `CatchesController#update` keeps the old value.

## Acceptance criteria
Each one is observable and has a Verify line naming the test that proves it.

1. Given my shared catch, when I open its edit form, untick "Share this catch with your crew" and save, the catch is private: a follower no longer sees it in their feed, and its page answers them like a catch that does not exist.
   Verify: e2e: `e2e/journeys.spec.ts` "logbook: unticking share makes a shared catch private" · integration: `spec/requests/catches_spec.rb` "turns a shared catch private when the box is unticked on the edit form" (fails before the fix)
2. Nothing else changes who can see a catch: a new catch saved with the box untouched is private, one saved with it ticked is shared, and an update that sends no `public` value (bite mode, other partial updates) leaves a shared catch shared.
   Verify: e2e: the existing journey "logbook: a private catch stays private, a public one reaches the feed and Trophy Case, photos are moderated" stays green · integration: `spec/requests/catches_spec.rb` "logs a private catch when the share box is left unticked", "shares a catch when the box is ticked", "keeps a shared catch shared when an update sends no public value"

## Design decisions
Fixed choices the developer must follow. Do not invent alternatives.

- The whole app change is these two lines in `app/views/catches/_form.html.erb`, directly before `f.md_checkbox :public`, byte for byte as on PR 408 (same pattern as `want_to_try` in `app/views/spots/_form.html.erb`):
  ```erb
        <%# An unticked box sends nothing; without this 0 a shared catch could never be made private. %>
        <%= hidden_field_tag 'catch[public]', '0', id: nil %>
  ```
- Copy the request spec for criterion 1 from branch `card/S2F-160-public-catch-share-page` byte for byte too, comment included, at the same place (first in `describe 'PATCH /catches/:id'`), so PR 408 merges cleanly. Put the criterion 2 specs elsewhere, not next to it.
- No change to `CatchesController`, `MaterialFormBuilder` or the model. A missing `public` must keep meaning "leave it alone", so do not default it on the server.
- Judge: `flag: none` stands, an exception to "every user-visible change behind a flag": the form looks the same, and a flag starting off would keep the privacy bug live. Undo is a rollback.

## Out of scope
- Catches that stayed public because of this bug: we cannot tell them from ones shared on purpose, and changing production data is Scott's call.
- Other checkboxes, and anything else from PR 408 (share links, helpers, journeys).

## Notes for the developer
- Branch from current `origin/main`.
- Order matters: the hidden 0 comes before the box, so a ticked box's value wins.
- Invariants: spot privacy (a shared catch shows more than a private one). Feed seed/anchor, Skipper caps, `ensure_eula!` and queries are untouched.
- In the journey, do the unticking in a real browser on the edit form; the request spec cannot prove what `md-checkbox` sends.

## Log
- 2026-12-22 refiner: created
- 2026-12-22 judge: approve (gate 1 round 1). Cause and fix confirmed in the code; the two form lines and the request spec match PR 408; flag none is a recorded exception. No tests were run.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
PR: https://github.com/scottmascio2115/spot2fish_v7/pull/409, head `21949ca2`, cut from `f5ff5f3b` (origin/main at push).

Quick checks, 2026-12-22: `bin/verify --fast`, `bin/lint` and `bin/tests-accompany-code --base origin/main` pass. `bin/rspec spec/requests/catches_spec.rb`: 134 examples, 0 failures. The new specs pass with `SPEC_CLOCK` utc-midnight, month-end, year-end and leap-day.
`CI gate`: still running at hand-off (not waited for, as asked); gate 2 needs it green.

Red first:
- `bin/rspec spec/requests/catches_spec.rb -e 'turns a shared catch private'`: `expected: ["input", "md-checkbox"] got: ["md-checkbox"]`
- `bin/e2e --no-build e2e/journeys.spec.ts -g "unticking share"`, both viewports: `expect(locator).toHaveCount(expected) failed ... Expected: 0 Received: 1` (the catch was still in the follower's feed after unticking and saving)
- The three criterion 2 request specs passed before the fix too: they guard behaviour that already worked, so they have no red.

bin/e2e after the fix: `-g "unticking share|a private catch stays private"`: 4 passed (both journeys, desktop and mobile). Local only: Playwright's expected browser build 1255 was symlinked to the installed 1243 in /tmp/s166-pw.

Files: `app/views/catches/_form.html.erb`, `spec/requests/catches_spec.rb`, `e2e/journeys.spec.ts`, `docs/app_map.yml` (catches notes).

For the reviewer:
- The two form lines and the criterion 1 spec are byte for byte those of PR 408; `git merge-tree` with that branch has no conflicts.
- The "ticked" request spec posts the hidden 0 and the box's 1 in page order, so it fails if the hidden field moves after the box.
- After the last `bin/e2e` run only the request spec helper and the app map changed.

## Review
Verdict: approve

Round 1, 2026-12-22. Range `f5ff5f3b..21949ca2` (PR 409, base is current origin/main).

Findings: none.

CI: `CI gate` was still in progress on `21949ca2` when this was written, so it is not a pass yet. The releaser needs it green on this sha.

Every way `public` reaches a catch:
- `catches/_form.html.erb` is the only form that posts to `CatchesController#create` or `#update` (rendered by `new` and `edit`, and again after a failed save). The hidden 0 comes before the box, whose value is `1`, so ticked wins and unticked is private. A failed save shows the box as it was sent.
- Bite mode has its own controller, creates with `public: false` and never updates a catch. No JavaScript or Swift code builds a `catch[...]` request; the iOS app opens the same web form.
- An update without `public` still leaves the value alone. Controller, builder and model are untouched, and `set_catch` stays owner-scoped.

Run by the reviewer in a separate worktree:
- `bin/rspec spec/requests/catches_spec.rb`: 134 examples, 0 failures.
- Hidden field removed: the criterion 1 spec fails. The criterion 2 specs pass, as the card expects: they guard existing behaviour.
- Hidden field moved after the box: the criterion 1 spec and both new-form specs fail.
- Not run: the Playwright journey, only read. It unticks the real box, then checks the follower's feed and the catch's page.

Form lines and criterion 1 spec match PR 408; a trial merge with that branch has no conflicts. The failing tests (`f5ec975d`) are committed before the fix (`9ddd0c76`). No gate was skipped or loosened.

Optional:
- `spec/requests/catches_spec.rb:898`: the new block was inserted between the S2F-150 comment ("the PB chip on the owner's own cards...") and the `describe 'personal bests'` it belongs to, so that comment now sits on the wrong block. Move it back down when the file is next touched.

Review-only principles: 1 n/a, 2 n/a, 3 n/a (no disabled checks), 4 n/a, 5 ok (no failure path changed), 6 n/a, 7 n/a, 8 n/a, 9 ok (criterion 1 tests cover the change; criterion 2 specs are guards), 10 ok (no new way to see content; visibility only narrows), 11 ok (no visible UI change; the journey is collected for desktop and mobile), 12 ok (diff and commits; the PR body has the standard requester line)

## Visual
2026-12-22, head `21949ca2` against origin/main `f5ff5f3b`, same seeded database.

Covered, as scoped by the orchestrator (the default page list was not run): `/catches/new`, `/catches/1/edit` (shared, box ticked) and `/catches/2/edit` (private, box unticked), each at desktop (1280 wide) and mobile (Pixel 7, 412 wide).

- `playwright.visual.config.ts` comparison, run twice: 6 of 6 passed both times.
- Exact comparison (stricter than the config's 1%): both edit pages are byte-identical to main at both viewports.
- `/catches/new`, both viewports: **noise**. The only differing pixels are one digit in "When?" (10:32 on main, 10:33 on the branch): the field defaults to the current time.
- Branch screenshots of the form: the hidden field takes no space, the share row, buttons and card keep their Material styling, no sideways scroll on mobile.
- Already on main, not this card: the trophy hint under the share box splits into three narrow columns ("Add a photo..." / "Trophy Case" / "only catches..."), most visible on mobile.

Screenshots (local, temporary): `/tmp/S2F-166-visual-shots/{main,branch}/{desktop,mobile}/`, time digit in `new-{desktop,mobile}-crop.png` there.

Verdict: pass

## QA
Head tested: `21949ca2`. No tests added, nothing pushed.
History: 2026-12-22 round 1 pass.

| Criterion | Result | Evidence |
| --- | --- | --- |
| 1. Unticking makes a shared catch private | pass | Journey "logbook: unticking share makes a shared catch private" passes on desktop and mobile. Request spec "turns a shared catch private..." passes, and fails with the form reverted to main (134 examples, 1 failure). QA's scratch browser journey (not committed): after untick and save the species is gone for the follower from `/feed`, `/discover`, `/trophies` and the profile's catches, and the catch URL gives the same final status, redirect and "Record not found" as a missing id. |
| 2. Nothing else changes who sees a catch | pass | Existing journey "a private catch stays private..." passes on desktop and mobile, as do the three named request specs; moving the hidden field after the box makes 3 specs fail. Scratch journey: create untouched = private; ticked then unticked = private; ticked = shared; edit without touching the box = still shared; re-tick = shared again. |

Refused save (weight 0), in the browser: on create a ticked box stays ticked and the corrected save shares; on edit an unticked box stays unticked, the catch stays shared until the corrected save, then goes private. Screenshots, local only: `/tmp/qa166-journeys-{desktop,mobile}-refused.png`.
Another angler's catch: covered by the existing "does not update another angler's catch". No flag, no iOS criteria; the iOS shell itself was not run.
Clock: `spec/requests/catches_spec.rb` 134/0 at utc-midnight, month-end, year-end and leap-day.
CI on this head: `CI gate`, RSpec (system and non-system), Playwright e2e and Tests accompany code all green.

Local gates, both run and both red here, neither traced to this change:
- `bin/verify --fast`: 2570 examples, 1 failure, `spec/sentry/error_context_spec.rb:84`. Passes alone (17/0) and in CI; it failed once in the large run, cause not found, so possibly order-dependent.
- `bin/spec-for` on the changed files: the system specs could not start a browser (local ChromeDriver 147, Chrome 158). The same specs pass in CI.

Not from this card (the form's two lines do not cause it): opening `/catches/new` directly and saving shows the success message but leaves a page with only the "Log a Catch" heading, no form or list.

Verdict: pass

## Risk
Verdict: auto_merge

History: 2026-12-22 round 1 auto_merge/low on `21949ca2`.

Head `21949ca2cd797f2b1b325419f780dcbbc0087e3f` against origin/main `f5ff5f3b` (PR 409: mergeable, clean, base is current main).

- Tier low, 0 structural points, no factors. 4 files, 106 lines.
- Changed-line coverage 100% (0 of 0 executable lines; tier needs 80%). The app change is ERB, which SimpleCov does not measure, so the ratio says nothing about it. Its proof is the request spec "turns a shared catch private..." (Dev and Review saw it fail without the fix) and the journey "logbook: unticking share makes a shared catch private" (CI `Playwright e2e` green).
- Gaps: none.
- Hard stops: none.
- Local run: non-system specs in 3 parallel groups (own test database and SimpleCov command name each, results merged; `spec/redis` in group 1): 5808 examples, 0 failures, 63 pending. System specs were left out locally (cloud session) and rest on CI: `RSpec (system)` green.
- CI on this head: `CI gate` success; no failed check (the skipped "Already passed on its pull request?" jobs are expected).
- Sanity check: diff read; the change only narrows who can see a catch. No raise.

## Privacy
Verdict: pass (privacy-auditor, 2026-12-22, f5ff5f3b...21949ca2). HIGH 0 / MEDIUM 0 / LOW 0.
- The hidden 0 comes before the box, so ticked still wins; unticked sends only 0. `catch_params`, owner scoping and partial updates are unchanged.
- Turning a catch private now reaches TrophyAwarder and TrophyBeatenNotice as designed.
- Outside the diff: catches owners tried to unshare before this fix are still public and cannot be told apart from ones shared on purpose. Scott's call whether to tell anglers.

## Release
Before merge (2026-12-22): live is Heroku v267, commit f5ff5f3b681201018b1ea96ef9b90713f18943f9 (rollback target). `bin/release-watch slot` free; 6th of 6 code releases today.
2026-12-22: PR 409 squash-merged as `32868fd34af35c3f2d7f2049b9a4a2ede212a5ab` (10:49:06Z), head `21949ca2`; re-checked on that sha: hard stops none, `CI gate` success, base was current main. Release pending (release-watcher).
2026-12-22 release-watcher:
- Released: Heroku v268, commit 32868fd34af35c3f2d7f2049b9a4a2ede212a5ab, live 10:52:54Z (previous v267, f5ff5f3b).
- Post-deploy gate: success, https://github.com/scottmascio2115/spot2fish_v7/actions/runs/51039091479 (finished 10:55:48Z).
- Sentry watch: healthy, no regression reasons. Windows with --since 10:52:54Z ended 11:04:10Z (6 checks), 11:13:14Z (5), 11:21:21Z (5), 11:25:28Z (3); the 30 minutes are covered.
- Production monitor: no run since the release (latest 2026-12-21, success).
- Undone: nothing. Fix idea: none.
Status: released
