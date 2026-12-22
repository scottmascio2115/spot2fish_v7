---
id: S2F-183
title: Every rubocop:disable must say why on the same line, and a house cop fails the build when one does not
status: in_checks
idea: I-115
branch: card/S2F-183-disable-needs-reason-cop
depends_on: []
touches_schema: false
ios: false
flag: none              # lint only, nothing user-visible
hard_stop: [gate_integrity]  # new house cop in lib/rubocop/ and .rubocop.yml; Scott approved 2026-12-22T14:34Z
overlaps: []            # touches 29 files across app/lib/script/spec, comment lines only; no other open card edits those lines
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [check, test]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: hard_stop/high
pr: 420
---

## Why
Principle 3 (`docs/engineering_principles.md`, review-only list) says every disabled check names
what makes the code safe, and the Ruby house style table says a cop is disabled "on that line with the
reason after `--`". Nothing checks it: on main ffd1bca8, 29 `rubocop:disable` comments give no
reason, among them `Rails/OutputSafety` on `raw(data.to_json)` (`app/helpers/seo_helper.rb:45`) and
the privacy cop `Spot2fish/UnscopedParamsFinder` (`app/controllers/comments_controller.rb:106`, whose
reason sits on the line above where no check sees it). An exemption with no stated reason cannot be
re-checked when the code around it changes. Scott approved making it a check 2026-12-22T14:34Z
("Require a written reason wherever a lint rule is switched off").

Evidence: work/ideas.md I-115.

## Acceptance criteria
Lint only: there is no browser or request level. Unit specs use RuboCop's `expect_offense` support
(`spec/lib/rubocop/cop/spot2fish/cop_helper.rb`).

1. A `rubocop:disable` or `rubocop:todo` comment with no ` -- ` reason is an offense of
   `Spot2fish/DisableNeedsReason`, both at the end of a code line and on a line of its own; the
   message says to add `-- <why this is safe>` on the same line.
   Verify: unit: `spec/lib/rubocop/cop/spot2fish/disable_needs_reason_spec.rb` "flags a trailing disable with no reason" · "flags a standalone disable with no reason" · "flags a todo with no reason"
2. A reason shorter than three words (`-- ok`, `-- fine here`, `--` alone) is an offense.
   Verify: unit: same spec, "flags a reason of fewer than three words"
3. A directive with a reason of three or more words after ` -- ` passes, including one that names
   several cops (`# rubocop:disable Metrics/AbcSize, Metrics/MethodLength -- builds the fixture in one place`).
   `rubocop:enable` is never flagged, and text that only looks like a directive inside a string or
   heredoc is not a comment and is not flagged.
   Verify: unit: same spec, "accepts a disable with a reason" · "accepts several cops with one reason" · "ignores rubocop:enable" · "ignores directive text inside a string"
4. A reason on the line above the directive does not count: the directive is still flagged.
   Verify: unit: same spec, "flags a disable whose reason is on the line above"
5. `.rubocop.yml` registers the cop (`Enabled: true`, no `Include`, so it covers every file RuboCop
   inspects: app, lib, config, db, spec, script, bin, `.erb_linters`), and `bin/rubocop` on the whole
   repository is clean: each of the 29 bare directives now carries a true reason on its own line.
   Verify: unit: same spec, "is enabled for every Ruby file in the repository" (loads the real `.rubocop.yml` through `RuboCop::ConfigLoader` and checks `app/x.rb`, `spec/x_spec.rb`, `script/x.rb`) · CI: job `RuboCop` green
6. No file disables the new cop itself, or all cops at once (`rubocop:disable all`), so it cannot be
   switched off quietly.
   Verify: unit: same spec, "is not disabled anywhere in the repository" (scans the files `git ls-files '*.rb' '*.rake' '*.builder' 'bin/*'` lists)
7. `docs/engineering_principles.md` names the check: principle 3 says inline `rubocop:disable`
   reasons are required by `Spot2fish/DisableNeedsReason` and the reviewer still checks the reason is
   true; the Ruby house style row "No generated RuboCop todo file..." lists the cop in its Check column.
   Verify: review: the docs diff (no spec reads this text)

## Design decisions
- Name `Spot2fish/DisableNeedsReason`; file `lib/rubocop/cop/spot2fish/disable_needs_reason.rb`
  (loaded by the existing glob in `lib/rubocop/spot2fish.rb`); spec
  `spec/lib/rubocop/cop/spot2fish/disable_needs_reason_spec.rb`. Same shape and doc comment style as
  `rails_env_test.rb` (bad/good example in the class comment).
- Implement with `on_new_investigation` over `processed_source.comments`, matching
  `/\A#\s*rubocop\s*:\s*(disable|todo)\b/`; the reason is the text after the first ` -- `, and it needs
  at least three whitespace-separated words. Register the offense on the comment.
- `.rubocop.yml`: add the block under "House cops" after `Spot2fish/RailsEnvTest`, with a one-line
  comment pointing at principle 3. Not added to `.erb_lint.yml` (the two ERB directives already have
  reasons; ERB is out of scope).
- The 29 directives keep their cops; each gets a true reason written from reading the code, not a
  generic phrase. ClassLength/ModuleLength reasons name the follow-up where one exists (AdminMetrics
  is I-045). For `comments_controller.rb:106`, move the reason from the line above onto the directive
  line and delete the old comment line. No code is refactored to drop a disable in this card.
- `spec/agent_loop/tests_accompany_code_spec.rb:103` holds `'# rubocop:disable Metrics/AbcSize'` as a
  string fixture, not a comment: leave it.
- Prove the cop before relying on it (principles, "Changing a rule"): the spec commit lands first and
  fails; `## Dev` records `bin/rubocop` listing the 29 offenses before the reasons were added.

## Out of scope
- `erblint:disable`, `eslint-disable`, `simplecov:disable`, `allow_n_plus_one`, prosopite and gitleaks
  allowlists (principle 3 covers them; review-only for now).
- Changing `.claude/agents/reviewer.md` (gate_integrity, not part of this approval).
- Removing or refactoring any disabled site (e.g. `Lint/UnusedMethodArgument` -> `_returning`).

## Notes for the developer
- The 29 sites on main ffd1bca8: `app/controllers/comments_controller.rb:106`,
  `spots_controller.rb:3`, `users/sessions_controller.rb:22,25`; `app/helpers/seo_helper.rb:6,45`;
  `app/mailers/welcome_emailer.rb:4`; `app/services/admin_metrics.rb:11`;
  `app/views/sitemap/index.xml.builder:4`; `lib/cache_error_reporter.rb:28`;
  `lib/db_integrity/safe_constraints.rb:25,73`; `lib/tasks/founder.rake:15`;
  `script/agent_loop/changed_lines_coverage.rb:243,474`; `script/agent_loop/mutation_runner.rb:28`;
  `script/agent_loop/mutation_worker.rb:74`; `script/heroku_image/image_processing_check.rb:91`;
  `script/post_deploy_check_test.rb:163`; `spec/lib/azure_healthcheck_spec.rb:35`;
  `spec/migrations/join_table_constraints_spec.rb:192,529`;
  `spec/requests/azure_storage_flow_spec.rb:163`; `spec/storage/azure_legacy_compatibility_spec.rb:89`;
  `spec/support/route_coverage.rb:236,237`; `spec/support/self_signed_tls_relay.rb:37,44,45`.
  Re-list on your base with `bin/rubocop --only Spot2fish/DisableNeedsReason` once the cop exists.
- Editing `script/agent_loop/mutation_runner.rb` and `mutation_worker.rb` (comment only) triggers the
  mutation workflow; that is expected.
- Files: the cop, its spec, `.rubocop.yml`, `docs/engineering_principles.md`, and the 29 sites.
  `lib/rubocop/**` and `spec/lib/rubocop/**` are mapped to `platform`; run `bin/app-map --check`.
- Invariants: none apply (comments only outside the cop); `Lint/RedundantCopDisableDirective` must
  stay clean.
- Hard stop note: gate_integrity, Scott approved 2026-12-22T14:34Z.

## Log
- 2026-12-22 refiner: created from I-115 (Scott approved 2026-12-22T14:34Z); bare directives counted on origin/main ffd1bca8 (30 matches, one a string fixture: 29). Status approved per orchestrator.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/420 (branch `card/S2F-183-disable-needs-reason-cop`, worktree `/home/user/wt/S2F-183`)
- Quick checks passed 2026-12-22: `bin/verify --fast` (3793 examples, 0 failures), `bin/lint`, `bin/tests-accompany-code --base origin/main` (ok), `bin/app-map --check`, full `bin/rubocop` (804 files, no offenses), `bin/test-hygiene`, `bin/changed-lines-coverage --only ruby` on a targeted run (29/29 lines, 5/5 arms). Cop spec under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day: 12 examples, 0 failures each. No `app/javascript` change, so no `yarn test`.
- CI gate: green on head 0df3cc2d (2026-12-22 15:46 UTC); every workflow that applies succeeded, including RuboCop, RSpec (both legs + aggregate with changed-lines coverage), Playwright e2e and the 4 mutation shards.
- Red first:
  - `bin/rspec -r rails_helper spec/lib/rubocop/cop/spot2fish/disable_needs_reason_spec.rb` at 30b0be5b (inert cop shell, so the failures are the missing behaviour, not a NameError): 11 examples, 6 failures.
    - "flags a trailing disable with no reason": diff `-  ^^^^ Add \`-- <why this is safe>\` on the same line ...` (no offense registered)
    - "flags a standalone disable with no reason": same (no offense)
    - "flags a todo with no reason": same, for `rubocop:todo` and `rubocop:todo-next`
    - "flags a reason of fewer than three words": same, for `-- ok`, `-- fine here`, `--`
    - "flags a disable whose reason is on the line above": same
    - "is enabled for every Ruby file in the repository": `expected: {"Enabled" => true} got: nil` (no block in `.rubocop.yml`)
    - The 4 "accepts/ignores" examples and "is not disabled anywhere" passed against the shell, as expected for negative examples. I probed the scan with a temporary tracked file (`disable all`, a disable of the cop, `push -Spot2fish`): it reported all three.
  - `... -e "follows other text"` at 3d7e71d6: "flags a directive that follows other text in the same comment" failed (no offense: the anchored regex missed `# note # rubocop:disable X`).
  - `bin/rubocop --only Spot2fish/DisableNeedsReason` at aafc7986 (before the reasons): 29 offenses, exactly the 29 sites the card lists.
- bin/e2e: n/a (lint only, no browser surface).
- Files: `lib/rubocop/cop/spot2fish/disable_needs_reason.rb`, `spec/lib/rubocop/cop/spot2fish/disable_needs_reason_spec.rb`, `.rubocop.yml`, `docs/engineering_principles.md`, and comments on the 29 sites in 21 files.
- For the reviewer:
  1. Deviation from the design note's regex: RuboCop's directive regexp is not anchored, so `# text # rubocop:disable X` is a live directive the anchored regex would miss (my own class-comment examples showed it). The cop uses `RuboCop::DirectiveComment#disabled?` (disable, todo, and their -next forms), and only text after the directive counts as the reason. A red spec covers it. The class-comment examples leave out the directive's `#` so RuboCop does not read them as directives.
  2. Line-above comments that were not true were corrected (comment only): `welcome_emailer.rb` (said a rename orphans queued deliveries; `UserWelcomeJob` queues a user id and calls `deliver_now`), `self_signed_tls_relay.rb` ("OpenSSL wants a plain Time"; OpenSSL accepts a TimeWithZone, checked), `route_coverage.rb` (said both classes are already loaded; `ActionController::API` is not, checked with `rails runner` in test). `comments_controller.rb`: the reason moved onto the directive line and the old line was deleted, as the card asked.
  3. Criterion 5's "Enabled" check reads the raw `.rubocop.yml` block too: a cop with no block still loads as `Enabled: true` through `NewCops: enable`, so checking the loaded config alone would pass even with the block missing.
  4. Criterion 6's scan parses comments with RuboCop, so the spec's own heredoc fixtures do not trip it. It also catches the `Spot2fish` department and `push`/`next` with `-` arguments.

## Review
History: round 1 (this one).

Verdict: approve

Reviewed PR 420 at head 0df3cc2d against merge-base ffd1bca8 (origin/main 95300df5). CI gate on 0df3cc2d: success (RuboCop, RSpec both legs, 4 mutation shards, Playwright, all applicable workflows green). gate_integrity: `.rubocop.yml` plus a new house cop; Scott approved 2026-12-22T14:34Z; no `.github/`, `script/ci/` or `bin/ci-*` change. This stays a hard stop whatever the verdict.

What I checked:
- Criteria 1-6: each has a named example in `spec/lib/rubocop/cop/spot2fish/disable_needs_reason_spec.rb`. Run locally with `-r rails_helper`: 12 examples, 0 failures. Full `bin/rubocop`: 804 files, no offenses. `bin/app-map --check` OK. Criterion 7: both docs edits are present and say what the card asks.
- Deviation 1 (`RuboCop::DirectiveComment` instead of the anchored regex): accepted. It uses RuboCop's own definition of a live directive (disable/todo and their `-next` forms, even after other comment text). The anchored regex would have missed `# note # rubocop:disable X`, and a red spec (3d7e71d6, before dd47ad65) covers that case. Only text after the directive counts as the reason, which is stricter than the card.
- No behaviour change: for all 21 edited Ruby/rake/builder files, the parsed AST at ffd1bca8 is identical to the one at 0df3cc2d. Only comments changed.
- All 29 reasons are true, each checked against the code: `set_commentable` raises RecordNotFound unless `viewable_commentable?` (comments_controller:88). `create`/`destroy` are Devise's inherited actions. `to_json` escaping is the Rails default and is not overridden in config. I-045 is the AdminMetrics split. No split idea exists for SpotsController, SeoHelper or SafeConstraints. RedisCacheStore calls `error_handler&.call(method:, exception:, returning:)`. `coverages` returns `{ruby:, js:}`. The MutationRunner defaults (jobs 4, budget 780) match its CLI options. `rescue Exception` sits in the forked child that ends in `exit!`. `on(...)` is called with both String paths and `ANY = //`. WelcomeEmailer is used by `UserWelcomeJob`, the admin `PREVIEWS` hash and `app/views/welcome_emailer/`. The remaining reasons describe the code they sit on accurately.
- Deviation 2 (four line-above comments): comments_controller was moved as the card asked. The other three were wrong, and I confirmed each: `UserWelcomeJob` queues a user id and calls `deliver_now`, so a rename orphans no queued delivery. OpenSSL accepts a TimeWithZone for `not_before` (checked in test). `ActionController::API` is not loaded at that point in a non-eager test boot (`ActionController.autoload?(:API)` returns its path). Rewriting the reason comments for directives the card asked to reason is within scope.
- Test-first: 30b0be5b (specs plus an inert cop shell) comes before aafc7986, and 3d7e71d6 comes before dd47ad65. `## Dev` has `Red first:` lines. e2e and request specs do not apply (lint only, no route or UI). No spec was deleted, skipped or loosened. The string fixture in `tests_accompany_code_spec.rb:103` is left alone.

Findings: none.

Optional:
- `script/heroku_image/image_processing_check.rb:90` and `spec/lib/azure_healthcheck_spec.rb:32-33` keep the comment above the directive, which now repeats the reason on the directive line. It could be dropped in a later touch.
- `spec/support/route_coverage.rb:237`: "this reference loads API" holds only when eager_load is off. CI eager-loads (`SmokeSignupsController < ActionController::API`), so there the reference is a no-op. The disable is still safe either way.
- The cop spec, like its sibling `rails_env_test_spec.rb`, fails at `before(:suite)` when run alone without `-r rails_helper`. This predates the card.

Review-only principles: 1 n/a · 2 n/a · 3 ok (all 29 new reasons true; no new disable without one) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok (each new example failed on the inert shell or before dd47ad65; no stubs) · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1, head 0df3cc2d (pass); risk gaps round (this update), QA pushed test-only commit 6d273c07 (re-score risk on the new head).

Tested PR 420 at head 0df3cc2d in `/home/user/wt/S2F-183` (test DB `spot2fish_test_s2f183`). Lint only: no UI, no flag, `ios: false`.

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Bare disable/todo flagged (trailing + standalone), message asks for `-- <why this is safe>` | pass | Spec examples "flags a trailing / standalone disable with no reason", "flags a todo with no reason" green. Scratch `lib/qa_scratch_s2f183.rb` (deleted): `bin/rubocop --only Spot2fish/DisableNeedsReason` flagged the bare trailing, bare standalone, `todo` and `disable-next` lines and the `# rubocop : disable` spacing variant. |
| 2 | Reason under three words flagged | pass | "flags a reason of fewer than three words" green. Scratch: `-- ok`, `-- fine here`, `--` all flagged. `--fine here and there` (no space after `--`) is also flagged, as the ` -- ` separator requires. |
| 3 | Three+ word reason passes, multi-cop passes, enable ignored, strings/heredocs ignored | pass | Named examples green. Scratch: a spaced 4-word reason and `Style/MutableConstant, Style/NumericLiterals -- builds the fixture in one place` were accepted; string and heredoc not flagged. |
| 4 | Reason on the line above does not count | pass | "flags a disable whose reason is on the line above" green; scratch line with a `# Safe:` comment above was flagged. |
| 5 | Registered for every file; whole repo clean | pass | "is enabled for every Ruby file in the repository" green; `.rubocop.yml` has `Enabled: true`, no `Include`. Full `bin/rubocop`: 804 files, no offenses (also covers `Lint/RedundantCopDisableDirective`). CI `RuboCop` green on 0df3cc2d per Review. |
| 6 | Cop / `disable all` not switched off anywhere | pass | "is not disabled anywhere in the repository" green; `git grep` finds no `rubocop:push`/`next` directives in the repo. |
| 7 | Docs name the cop | pass | Docs diff: principle 3 names `Spot2fish/DisableNeedsReason` (RuboCop, every file) and says the reviewer still checks the reason is true; the house-style row's Check column lists the cop. |

Clock: cop spec green under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day (12/12 each; no dated records).

Mutation (by hand; cop not in `config/mutation.yml`): with the branch spec, `MIN_REASON_WORDS = 4` and `> MIN_REASON_WORDS` both SURVIVED (no accepted example has exactly three words), and so did separator `'--'`. Added three examples to `spec/lib/rubocop/cop/spot2fish/disable_needs_reason_spec.rb`: "accepts a reason of exactly three words", "flags disable-next and a spaced directive marker with no reason", "needs a space on both sides of the separator". 15/15 green on the branch. Each was proven to kill its mutant (temporary edit to the cop, reverted): `>= 4` / `> 3` -> fails "exactly three words"; separator `--` -> fails "needs a space"; mode-only `disable|todo` -> fails "todo" and "disable-next". **Not committed: auto mode blocked the commit and push. The change sits uncommitted in the worktree for the orchestrator to commit.**

Finding (non-blocking; card scope, not a bug): RuboCop 1.93's `# rubocop:push -Cop` and `# rubocop:next -Cop` switch a cop off without a reason, and the cop does not flag them (scratch lines confirmed). Criterion 1 names only disable/todo, so this is a follow-up idea, not a failure. Nothing in the repo uses them today. Criterion 6's scan already catches them for the cop itself.

Ran: `bin/verify --fast` (passed). `bin/spec-for` plan (25 changed files -> 222 RSpec files), run in 4 chunks: 3,796 non-browser examples, 0 failures. The 76 `spec/system` failures here are all local ChromeDriver/Chrome version mismatch ("This version of ChromeDriver only supports Chrome version 147"; driver download blocked by proxy), not the card; CI gate covers them. Full `bin/verify` not run (CI gate on head).

Risk gaps (2026-12-22, head 6e84919c -> 6d273c07, test-only commit pushed): the scorer's three `request_spec_not_updated` gaps are closed. Each new example pins the behaviour the disabled cop's reason relies on:
- `spec/requests/comments_spec.rb` "answers a spot id that does not exist exactly like a private spot, and creates nothing" (UnscopedParamsFinder in `find_commentable`: 404, same status and body as a private spot, no Comment).
- `spec/requests/sessions_spec.rb` "checks Turnstile on create only, never on the sign-in page or on sign-out" (LexicallyScopedActionFilter on Devise's inherited create/destroy: with Turnstile failing, the sign-in page renders, sign-out works, and Turnstile is never called).
- `spec/requests/spots_spec.rb` "another angler's public spot can be viewed but not edited, updated or destroyed" (the owner-CRUD half of the ClassLength reason: `set_spot` scope).
Proven: the app change is comment-only, so a revert to main changes nothing. Instead each example was run against a hand mutation and failed (3/3): `only: :create` removed, `set_spot` -> `Spot.find`, `viewable_commentable?` check removed. Green under SPEC_CLOCK utc-midnight and leap-day. `bin/spec-for --no-system`: 3799 examples, 0 failures, 63 pending; Vitest 91/91. Gap check (the scorer's `confidence_gaps`, run past the hard-stop short-circuit): 3 gaps on 6e84919c, 0 on 6d273c07. `bin/risk-score` still says `hard_stop` because of the card's own gate_integrity files (pre-existing, for Scott). Changed-line coverage is 100%.

Verdict: pass

## Risk
Verdict: hard_stop (only the gate_integrity stops Scott approved). Apart from them: auto_merge.
History: round 1, head 6e84919c: hard_stop, 3 gaps behind the stop. Round 2 (this one), head 6d273c07 scored against origin/main 5fca45fa: hard_stop, 0 gaps.

- Tier high, 67 structural points: auth +20 (`app/controllers/users/sessions_controller.rb`), spot_privacy +20 (`app/controllers/spots_controller.rb`, `app/views/sitemap/index.xml.builder`), jobs_mail +5, admin +5, size +17 (28 files, 356 lines). Script exit 2.
- Changed-line coverage 100% (28/28), tier needs 95%.
- Gaps: none. The script computes no gaps once a stop is found; its gap checks, run separately on this head, return 0.
- Hard stops, gate_integrity only. Scott approved 2026-12-22T14:34Z:
  - `.rubocop.yml`, `lib/rubocop/cop/spot2fish/disable_needs_reason.rb`, `docs/engineering_principles.md`
  - `script/agent_loop/changed_lines_coverage.rb`, `script/agent_loop/mutation_runner.rb`, `script/agent_loop/mutation_worker.rb`
  - `spec/requests/azure_storage_flow_spec.rb`, `spec/storage/azure_legacy_compatibility_spec.rb` ("disables or focuses a test": each existing `skip` line only gained a reason in its trailing comment; no test is newly disabled)
- CI: `CI gate` success on 6d273c07 (no failed check). PR 420 is mergeable and clean against main 5fca45fa. That gate run predates #416 on main; a search of #416's added lines found no new `rubocop:` directive.
- Coverage run: `bin/rspec` without system specs (no Chrome in a cloud session), 5838 examples, 0 failures, 63 pending. System specs rest on `CI gate`. Own SimpleCov name (`risk-s2f183-6d273c07`), only that entry scored.
