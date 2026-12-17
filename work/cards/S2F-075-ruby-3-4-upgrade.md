---
id: S2F-075
title: The app runs on Ruby 3.4.13, so the runtime keeps getting security fixes until 2028
status: in_checks        # proposed | approved | in_dev | in_review | in_qa | in_checks | ready_to_release | deploying | released | rolled_back | blocked | needs_scott | rejected
idea: I-042
branch: card/S2F-075-ruby-3-4-upgrade
depends_on: []
touches_schema: false
ios: false              # nothing under ios/
flag: none              # runtime upgrade, no user-visible change; a Ruby version cannot sit behind FeatureFlag
hard_stop: [gate_integrity]  # approved by Scott 2026-12-17 ("ok do those too"; hard-stop parts approved): CLAUDE.md, .claude/hooks/session-start.sh (only if it needs an edit), CI workflow Ruby versions if any (none are pinned today). Nothing else under .github/, bin/verify, .rubocop.yml or lint/security config is in this approval.
overlaps: [S2F-071, S2F-072, S2F-074, S2F-062]   # judge: docs/app_map.yml is shared with all four; hot files: Gemfile, Gemfile.lock, CLAUDE.md. No open card touches them at refining time; the orchestrator must serialize this against any card that changes Gemfile/Gemfile.lock (incl. S2F-071..074 if they do). A major runtime upgrade ships alone.
fixes_release: null
release_attempt: 0
sentry_issues: []
skills: [check, test, run-app]
attempts: { review: 0, qa: 0, tests: 0, conflicts: 0, refine: 0 }
risk: null
pr: 327
---

## Why
The app runs Ruby 3.3.14 (`.ruby-version`, `Gemfile` line 6 `ruby '3.3.14'`, `Gemfile.lock`
RUBY VERSION). Ruby 3.3 security support ends 2027-03-31 (I-042, endoflife.date checked
2026-12-16). After that a Ruby CVE gets no 3.3 release, and Heroku drops EOL Rubies from new
builds on its own schedule, which would block auto-deploys on merge. Ruby 3.4 is supported until
2028-03-31; Rails 8.1 supports it. This is the smallest step that buys a year (4.0 is a later card).

Version check (refiner, 2026-12-17): ruby-lang.org's release list shows **Ruby 3.4.13**
(2026-11-18) as the latest 3.4 patch. Heroku's Dev Center Ruby support page could not be
reached from the refining session (host not allowed), so Heroku support for exactly 3.4.13 is
not yet confirmed: see Design decision 1 and criterion 2.

## Acceptance criteria
1. `.ruby-version`, the `Gemfile` `ruby` line and `Gemfile.lock` RUBY VERSION all name the same
   exact 3.4.x version (3.4.13 unless Design decision 1 says otherwise), and the suite runs on it;
   libraries that stopped being default gems in 3.4 and that our code requires directly load under
   Bundler: `csv` (`lib/tasks/us_fishing_spots.rake`) and `base64`
   (`app/services/content_moderation_service.rb`, `spec/support/azurite.rb`); and CLAUDE.md's Stack
   line names the new Ruby version.
   Verify: unit: `spec/config/ruby_version_spec.rb` "pins one exact Ruby 3.4 patch in .ruby-version, Gemfile and Gemfile.lock", "runs the suite on the pinned Ruby" (`RUBY_VERSION == File.read('.ruby-version').strip`), "declares csv and base64 in the Gemfile" (`Bundler.definition.dependencies` names both) and "CLAUDE.md names the pinned Ruby" (reads CLAUDE.md, expects `Ruby <.ruby-version>`) · CI: rspec loads all rake tasks (existing `spec/tasks/*`) without LoadError
2. That exact version is on Heroku's supported Ruby list for the app's stack, and the Heroku build
   installs it and builds the slug (native gems pg, nokogiri, google-protobuf, bootsnap compile).
   Verify: CI: `Heroku build` workflow green on the PR head, its log showing the buildpack installing Ruby 3.4.13 · manual: the Dev line in this card quotes the Heroku Dev Center Ruby support page listing the version and the date checked (developer before the first push; QA re-checks)
3. `CI gate` is green on the PR head: CI (rspec, rubocop, lint, brakeman, vitest, app map),
   Heroku build, Runtime smoke, Queue in Puma, Upgrade path, Rollback safety and Storage (Azurite)
   all ran and passed on Ruby 3.4; in particular the app boots in production mode behind real Puma
   on Ruby 3.4 and its HTTP assertions pass, including the Solid Queue supervisor inside Puma.
   Verify: CI: `CI gate` check on the PR head (each workflow above listed as passed, none as not applicable except by its own path filter), including `Runtime smoke` (`script/runtime_smoke.rb`) and `Queue in Puma`
4. No new Ruby deprecation warnings: with `Warning[:deprecated]` on, no deprecation warning whose
   location is our code (`app/`, `lib/`, `config/`, `db/`, `spec/`, `script/`, `bin/`; not
   `vendor/` or gem paths) is emitted anywhere in the suite, and Rails deprecations still raise
   as today (`config/environments/test.rb`).
   Verify: unit: `spec/config/ruby_deprecation_guard_spec.rb` "raises on a deprecated-category warning located in app code" and "ignores one located in a gem path" · CI: full rspec run in `CI` green with the guard loaded (`spec/support/ruby_deprecation_guard.rb`)
5. The cloud session-start hook builds and activates the new Ruby from `.ruby-version` in a fresh
   cloud session, and the suite then runs there.
   Verify: manual: in a fresh cloud session on the branch, `.claude/hooks/session-start.sh` logs "installed Ruby 3.4.13" (or finds it already present), `ruby -v` prints 3.4.13 and `bin/spec-for spec/config/ruby_version_spec.rb` passes; the developer pastes those three lines into the card's Dev section and QA repeats it

## Design decisions
1. Version: the newest 3.4 patch that is both on ruby-lang.org and on Heroku's supported Ruby
   list for the app's stack. Today that should be 3.4.13. The developer checks the Heroku Dev
   Center Ruby support page before changing anything; if 3.4.13 is not listed, use the newest
   3.4.x it does list, and record which and why in the card. Do not go to 4.0.
2. Pin in exactly three places: `.ruby-version`, `Gemfile` (`ruby '3.4.13'`), `Gemfile.lock`
   (regenerated with `bundle lock` / `bundle install` on the new Ruby, not hand-edited). Keep the
   lock's PLATFORMS as they are. Gem version bumps only where a gem fails to install or run on 3.4;
   each such bump is named in the PR body with the reason.
3. CI picks up Ruby through `ruby/setup-ruby` reading `.ruby-version`; no workflow pins a Ruby
   version today (checked: none of the 13 `setup-ruby` steps sets `ruby-version`). Do not edit any
   file under `.github/`. If a workflow turns out to need a change, stop and set the card to
   `needs_scott`: the approval covers Ruby version strings only.
4. `.claude/hooks/session-start.sh` already reads `.ruby-version` and falls back to a fresh
   ruby-build; leave it unedited unless criterion 5 fails. If it needs a change, only the Ruby
   install block may change (covered by Scott's 2026-12-17 approval).
5. Add `gem 'csv'` and `gem 'base64'` to the Gemfile (top-level group, no version constraint
   beyond what the lock already resolves). They are already in the lock as transitive deps; the
   explicit line keeps our direct `require`s working if those deps drop them.
6. Deprecation guard: `spec/support/ruby_deprecation_guard.rb` sets `Warning[:deprecated] = true`
   and prepends a `Warning.warn(message, category: nil)` override that raises when
   `category == :deprecated` and the message's leading path is under `Rails.root` but not under
   `vendor/` (CI may install gems under `vendor/bundle`). Everything else passes through to the
   original `Warning.warn`. Gem warnings are not ours to fix in this card; list any noisy ones in
   the PR body.
7. Known 3.4 differences to fix where they bite, not preemptively: error messages quote with
   `'foo'` not `` `foo' ``, `Hash#inspect` prints `{"a" => 1}` / `{a: 1}`; chilled string literals
   warn on mutation in files without the magic comment. Fix the spec or code that depends on the
   old text; do not loosen an assertion to a regex that accepts both unless the code under test
   runs on both Rubies (the Rollback safety old release does: it runs 3.3.14 on its own).
8. RuboCop's target Ruby follows the lockfile; do not edit `.rubocop.yml`. If new cops fire on
   3.4, fix the code; a config change is a separate gate_integrity card.
9. `docs/test_reliability.md` line 142 is a historical incident row ("Fixed on main (Ruby 3.3.14)")
   and stays as written. Update only CLAUDE.md's Stack line, plus any other current-state mention
   `grep -rn "3\.3\.14"` finds outside `work/`, `docs/history/` and that row.
10. New spec files are added to the `platform` feature in `docs/app_map.yml` in the same PR.

## Out of scope
- Ruby 4.0 (later card, before 2028-03-31).
- Upgrading Rails or unrelated gems "while we're here".
- Any edit to `.github/workflows/*`, `bin/verify`, `.rubocop.yml`, brakeman/bundle-audit config (needs its own approval; see decision 3).
- Bumping `DEPLOYED_SHA` (`bin/ci-upgrade-path`) and `db/rollback_safety.yml`: done after the deploy stays, per `docs/deploy_runbook.md`, as usual.
- iOS (no change; the shell does not care about the server's Ruby).
- DEFERRED: the Heroku app's stack/buildpack settings are Heroku configuration, not repo code; if the Heroku build shows the stack itself must change, that is a separate `needs_scott` card.

## Notes for the developer
- Files: `.ruby-version`, `Gemfile`, `Gemfile.lock`, `CLAUDE.md`, new `spec/config/ruby_version_spec.rb`, `spec/config/ruby_deprecation_guard_spec.rb`, `spec/support/ruby_deprecation_guard.rb`, `docs/app_map.yml` (platform feature). Feature: `platform` (`bin/app-map for Gemfile`), skills `check`, `test`.
- Tests first: write `ruby_version_spec.rb` and the guard spec, see them fail on 3.3.14, then bump.
- Run once locally with `RUBYOPT=-W:deprecated bin/rspec` before relying on the guard, so its first CI run is not a surprise.
- Specs likely sensitive to message/inspect text: grep spec/ for `` undefined method ` `` and `=>` inside expected strings; `spec/services/failed_job_sweep_spec.rb` matches a hash (structural, fine), `app/services/failed_job_sweep.rb` logs `counts.inspect` (text changes, nothing asserts on it today).
- Native gems (pg, nokogiri, google-protobuf, bootsnap) must build: the Heroku build workflow is the proof; bootsnap caches are keyed by Ruby version so a stale `tmp/cache` locally is harmless but delete it if boot is odd.
- Rollback across the Ruby change is safe: a Heroku rollback brings back the old slug with its own Ruby. The Rollback safety workflow already runs the deployed release on its own `.ruby-version`.
- Invariants: none of spot privacy, feed seed/anchor, Skipper prompt caps or `ensure_eula!` change; the pinned-values spec (`spec/config/pinned_values_spec.rb`) must stay untouched and green. Prosopite still raises in test.
- No migration, no data change, no flag.
- Release step (was criterion 9; not a PR criterion): the post-deploy gate and the 30-minute Sentry watch must pass for the release that carries it (release-watcher: `bin/release-watch watch <sha>` clean, `bin/post-deploy-check` + smoke.yml Playwright green).

## Log
- 2026-12-17 refiner: created from I-042 (one card; major runtime upgrade ships alone). gate_integrity approved by Scott 2026-12-17 for CLAUDE.md, the session-start hook and CI workflow Ruby versions. Latest 3.4 patch per ruby-lang.org: 3.4.13 (2026-11-18). Heroku Dev Center was unreachable from the refining session, so Heroku support for 3.4.13 is left to criterion 2 / decision 1.
- 2026-12-17 judge: revise (round 1): 9 criteria, cap 6. Fixes: (1) merge criteria 1, 6 and 8 into one criterion verified by spec/config/ruby_version_spec.rb (pins, csv/base64 declared, CLAUDE.md names the Ruby); (2) merge criterion 4 into 3 (Runtime smoke and Queue in Puma are part of CI gate); (3) move criterion 9 (post-deploy gate and Sentry watch) to Notes as the release step it is. Judge filled overlaps (docs/app_map.yml). Ships alone, serialized against S2F-071..074 merges.
- 2026-12-17 refiner: applied judge round 1 fixes: (1) merged criteria 1, 6 and 8 into criterion 1 (spec/config/ruby_version_spec.rb); (2) merged criterion 4 into 3 (CI gate incl. Runtime smoke and Queue in Puma); (3) moved criterion 9 (post-deploy gate and Sentry watch) to Notes as the release step; renumbered (deprecation guard is 4, hook is 5). 5 criteria.
- 2026-12-17 judge: approve (round 2): 5 criteria, all round-1 fixes applied. Judge notes: criterion 5 is manual because the cloud hook cannot run in CI (accepted, its edit is approved by Scott); criterion 2: if the Heroku Dev Center page cannot be reached, the green Heroku build log installing the exact version is the proof, record that in Dev; the deprecation guard loads via the existing spec/support glob, so spec/rails_helper.rb must not be edited (gate_integrity, not approved). Ships alone, serialized against S2F-071/072/074 merges.

<!-- Agents append sections below this line: ## Dev, ## Review, ## QA, ## Risk, ## Tests, ## Migrations, ## Visual, ## Privacy, ## Conflicts, ## Release -->

## Dev
- PR: https://github.com/scottmascio2115/spot2fish_v7/pull/327 (branch `card/S2F-075-ruby-3-4-upgrade`, worktree `/home/user/wt/S2F-075`).
- Version (decision 1 / criterion 2): 3.4.13. The Heroku Dev Center Ruby support page was unreachable from this session (proxy 403, 2026-12-17). As an official Heroku source I used the buildpack changelog, `heroku/heroku-buildpack-ruby` CHANGELOG.md (checked 2026-12-17), which says: "## [v368] - 2026-11-19 · Default Ruby version now 3.4.13 [#1790]". Per the judge's note, the `Heroku build` workflow log on the PR head is the remaining proof. QA should re-check the Dev Center page.
- Quick checks passed on Ruby 3.4.13 (2026-12-17): `bin/verify --fast`, `bin/lint`, `bin/tests-accompany-code --base origin/main`, `bin/changed-lines-coverage --only ruby` (3/3 lines, 2/2 arms), `bin/app-map --check`, full `bin/rubocop`, `bundle exec brakeman` (no warnings) and `bundle-audit` (no vulnerabilities). The full non-system rspec run (`RUBYOPT=-W:deprecated bin/rspec --exclude-pattern "spec/system/**/*_spec.rb"`) gave 4787 examples, 0 failures, 63 pending. The new specs pass under SPEC_CLOCK utc-midnight, month-end, year-end and leap-day.
- CI gate on head 470389f0: **green** (2026-12-17). All 13 workflows passed on the first attempt: CI, Heroku build, Lint, Mutation testing, PR gates, Post-deploy gate test, Queue in Puma, Rollback safety, Runtime smoke, Secret scan, Storage (Azurite), Upgrade path and iOS UI. The Heroku build log shows `Ruby version 3.4.13 from Gemfile.lock`, `Clearing cache due to change: Ruby version (3.3.14 to 3.4.13)` and `ok Ruby 3.4.13 from .ruby-version was installed` (criterion 2).
- Red first (Ruby 3.3.14, commit 10452837):
  - `bin/rspec spec/config/ruby_version_spec.rb` "pins one exact Ruby 3.4 patch…" failed with `expected "3.3.14" to match /\A3\.4\.\d+\z/`.
  - Same file, "declares csv and base64 in the Gemfile" failed with `expected ["rails", ...] to include "csv" and "base64"`.
  - Same file, "runs the suite on the pinned Ruby" and "CLAUDE.md names the pinned Ruby" were already green on 3.3.14. They are consistency checks (the pin, the running Ruby and CLAUDE.md agree), so they cannot go red before the bump.
  - `bin/rspec spec/config/ruby_deprecation_guard_spec.rb`: all 6 examples failed. The four that use the guard's constant failed with `uninitialized constant RubyDeprecationGuard`. "is loaded with deprecation warnings switched on" failed with `expected true, got false`. "ignores one located in a gem path" and "ignores one located under vendor/" failed with `expected block to output /old API/ to stderr, but output nothing` (deprecation warnings were off).
- e2e: none added. No page or flow changes, and Playwright cannot run in this session; the CI e2e jobs on 3.4 are the proof.
- Criterion 5 (hook unedited):
  - The image's rbenv/ruby-build does not know 3.4.13 (its newest 3.4 definition is 3.4.10), so in a fresh session the hook takes its fresh-ruby-build branch. I ran that branch by hand with the same commands (`git clone --depth 1 rbenv/ruby-build`, then `MAKE_OPTS=-j$(nproc) <dir>/bin/ruby-build 3.4.13 $(rbenv root)/versions/3.4.13`), and it printed `==> Installed ruby-3.4.13 to /opt/rbenv/versions/3.4.13`.
  - I then ran the hook itself (`CLAUDE_CODE_REMOTE=true .claude/hooks/session-start.sh`). It found the Ruby already present and logged only `[session-start] ready: bin/spec-for for the inner loop, bin/verify before hand-off`.
  - `ruby -v` printed `ruby 3.4.13 (2026-11-19 revision 48857d6f2e) +PRISM [x86_64-linux]`.
  - `bin/spec-for spec/config/ruby_version_spec.rb` gave `2005 examples, 0 failures, 63 pending` (it runs every spec mapped to the platform feature).
  - A truly fresh session, where the hook logs "installed Ruby 3.4.13 with a fresh ruby-build", is left to QA.
- Files changed:
  - `.ruby-version`, `Gemfile` (ruby line, `gem 'base64'`, `gem 'csv'`), `Gemfile.lock` (`bundle install` on 3.4.13 with Bundler 2.5.18: two DEPENDENCIES lines and `ruby 3.4.13p195`; no gem bumps, PLATFORMS unchanged), `CLAUDE.md` (Stack line), `docs/app_map.yml` (platform notes).
  - New: `spec/config/ruby_version_spec.rb`, `spec/config/ruby_deprecation_guard_spec.rb`, `spec/support/ruby_deprecation_guard.rb`.
  - RuboCop 3.4-target autocorrections: `app/services/agent_catalog.rb` (`_1` to `it`), `app/services/stored_photo_location_scrub.rb` (anonymous `&` inside a block), and `spec/support/viewports.rb`, `spec/agent_loop/{changed_lines_coverage,sentry_sync,tests_accompany_code}_spec.rb`, `spec/queue/solid_queue_end_to_end_spec.rb`, `spec/requests/{comment_preload_query_growth,reports_limit,trophy_card_query_growth}_spec.rb`, `spec/services/feed_ranker_spec.rb`.
- For the reviewer:
  - (a) Bundler writes `ruby 3.4.13p195` in the lock (the old lock had no patchlevel), so the pin spec strips a trailing `pNNN` before comparing. The exact X.Y.Z must still match.
  - (b) The RuboCop autocorrections use syntax that only parses on 3.4 (anonymous `&` inside a block). That is fine because nothing runs this branch's code on 3.3; Rollback safety runs the old release's own code on its own Ruby.
  - (c) `spec/rails_helper.rb` is unedited; the guard loads through the existing `spec/support/**` glob.
  - (d) Gem warnings seen on 3.4, not fixed here: activesupport json/encoding.rb "detected duplicate key priority" (job payloads) and the parser gem's "parser/ruby34 … running 3.4.13". Both are listed in the PR body.

## Review
History: round 1 (this one), no earlier rounds.

Verdict: approve

Range: base 4f3575419b36f56c66db866f6c013f8a1d10b280 (origin/main = merge-base) .. head 470389f085c9d07a1db5455c6d7f665bac04fd84, 19 files. `CI gate` on the head: success (all workflows ran, including RSpec non-system/system, Heroku build, Runtime smoke, all three Queue in Puma jobs, Old release on the new schema, Deployed schema migrates, Storage (Azurite), Playwright e2e, mutation 1-4/4).

Findings: none blocking.

Criteria:
1. ok. The three pins agree on 3.4.13. Bundler wrote the lock as `ruby 3.4.13p195`, and the spec strips only a trailing `pNNN`, so X.Y.Z must still match exactly. `base64`/`csv` are declared in the Gemfile; both were already resolved in the lock (0.3.0, 3.3.7), so no gem version moved. CLAUDE.md Stack line updated. Outside `work/` and `docs/history/`, `grep 3.3.14` finds only the historical `docs/test_reliability.md:142` row (kept on purpose, decision 9) and `parser (3.3.14.0)`, which is a gem version and not a Ruby pin. The "pins" and "declares csv and base64" examples are recorded red on 3.3.14. The other two are consistency checks that fail if the pin moves without CLAUDE.md or the running Ruby, which is acceptable.
2. ok for the PR. The Heroku build is green and the Dev line quotes the log installing 3.4.13. Dev Center was unreachable, and the buildpack changelog (v368 makes 3.4.13 the default) is recorded as the substitute, as the judge allowed. QA re-checks Dev Center.
3. ok. `CI gate` is green on 470389f0.
4. ok. The guard is loaded through the existing `spec/support` glob (`spec/rails_helper.rb` is untouched). It raises only for `category == :deprecated` at a path under `Rails.root` and not under `/vendor/`; the `start_with?('/')` check stops a sibling directory that only shares the root's name prefix from counting as ours. Everything else goes to `super` with the original keywords. The 6 guard examples cover raise, gem path, vendor, other categories and a real chilled-string mutation; all 6 are recorded red before the guard existed. `config/environments/test.rb` is unchanged, so Rails deprecations still raise as before.
5. manual. The hook is unedited. Dev ran its fresh-ruby-build branch by hand and then the hook itself (found Ruby already present). A truly fresh session is left to QA, as the criterion says.

Scope: the 2 app files and 9 spec files are RuboCop autocorrections that the 3.4 target triggers (anonymous `*`/`**`/`&` forwarding, `it`). Decision 8 asks for exactly this ("If new cops fire on 3.4, fix the code"). Every one preserves behaviour, and `.rubocop.yml` is unchanged. Nothing touches `.github/`, `bin/verify`, `script/ci/`, `bin/ci-*`, the session-start hook, `config/mutation.yml`, `spec/config/pinned_values_spec.rb` or `spec/rails_helper.rb`. The gate_integrity part is CLAUDE.md only, which Scott approved. The hard stop stands whatever the verdict.
App map: `spec/config/**` is already in `platform`'s specs, and the notes now describe the pin and the guard.
Test-first: 10452837 (specs only) comes before 2fead31a (pin and guard), and `## Dev` has a Red first entry for each example.
e2e: none needed (no user-visible change, no route).

Optional:
- `spec/support/ruby_deprecation_guard.rb`: bundles installed under `Rails.root` somewhere other than `vendor/` (for example a local `BUNDLE_PATH=.bundle`) would be treated as ours. That is harmless in CI, and a comment naming the assumption would help.
- Because of the anonymous `&` inside a block (`app/services/stored_photo_location_scrub.rb:27`), this branch's code no longer parses on 3.3. That is fine as the Dev section explains (a Heroku rollback brings back the old slug and its own Ruby), but any future cherry-pick onto a 3.3 branch would fail to load.

Review-only principles: 1 ok · 2 n/a · 3 n/a (no disables added) · 4 n/a · 5 n/a · 6 n/a · 7 n/a · 8 n/a · 9 ok · 10 n/a · 11 n/a · 12 ok

## QA
History: round 1 (this one), no earlier rounds.

Proof plan written before reading the implementation: (1) read the three pins and CLAUDE.md, run the version spec, add a fresh-process load of csv/base64 and the csv rake task under Bundler; (2) re-try Dev Center, else read the Heroku build job log for the Ruby install and native gem builds; (3) read every check run on the head through the REST API; (4) run the guard spec, add boundary examples (other dirs of ours, sibling path prefix, no location) and mutate the guard to prove one kills a mutant; (5) confirm the image's ruby-build lacks 3.4.13, run the hook's fresh-ruby-build commands into a temp dir, run the hook.

Head tested: 470389f0 (dev) + 1dd5ed01 (QA, tests only, pushed; the orchestrator re-scores risk on it).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Pins agree on 3.4.13, suite runs on it, csv/base64 load, CLAUDE.md | pass | `.ruby-version` 3.4.13, Gemfile `ruby '3.4.13'`, lock `ruby 3.4.13p195`, CLAUDE.md Stack line "Ruby 3.4.13". `spec/config/ruby_version_spec.rb` 4 dev examples green. QA added "loads csv, base64 and the csv rake task in a fresh process under Bundler" (subprocess `ruby -rbundler/setup`, asserts `a,b\|aGk=\|true`): green. `spec/tasks/*` green. |
| 2 | Heroku supports 3.4.13 and builds the slug | pass (Dev Center unreachable) | `curl https://devcenter.heroku.com/articles/ruby-support-reference` on 2026-12-17: proxy 403 (host not allowed). Accepted proof per judge: job "Heroku buildpacks build, release and web" on 470389f0 logs ``Ruby version `3.4.13` from `Gemfile.lock` ``, the cache clear from 3.3.14 to 3.4.13, `Installing pg 1.7.1`, `Installing nokogiri 1.19.7`, `Installing bootsnap 1.26.2 with native extensions`, `Installing puma 8.2.0 with native extensions`, `Bundle complete! ... 127 gems`, `ok the image runs the Ruby in .ruby-version (3.4.13)`. Note: google-protobuf is not in the slug at all (only pg_query/prosopite pulls it in, test group); it compiles in CI's RSpec jobs on 3.4, which are green. The criterion's gem list is slightly wrong, but this does not block. |
| 3 | `CI gate` green on the head, all named workflows ran | pass | REST check-runs on 470389f0: CI gate success; RSpec (non-system, system), RuboCop, Lint, Brakeman + bundle-audit, Vitest, Heroku build, Runtime smoke (`Runtime smoke passed: puma/redis/sentry`, `ok the Solid Queue supervisor and its worker start inside Puma`), Jobs run inside Puma (single, cluster, supervisor off must fail), Deployed schema migrates, Old release on the new schema, Storage (Azurite) x2, Playwright e2e, mutation 1-4/4, Tests accompany code: all success. The new head 1dd5ed01: see the CI line below. |
| 4 | No Ruby deprecation warnings from our code; Rails deprecations still raise | pass | `spec/config/ruby_deprecation_guard_spec.rb` 6 dev examples green, including the real chilled-string case. QA added 3 examples: "raises for our other directories too (spec/, script/, bin/)", "ignores a sibling directory that only shares the root path as a prefix" and "passes through a deprecated warning that names no file location". Mutation proof: dropping `relative.start_with?('/')` from the guard made the sibling example fail (9 examples, 1 failure); the guard was then restored and nothing about it was committed. `config/environments/test.rb` is unchanged (`deprecation = :raise`). The full CI rspec ran with the guard loaded and was green. |
| 5 | Session-start hook builds/activates 3.4.13 in a fresh session | pass (closest available) | No truly fresh container here. What I did: `rbenv install --list-all` shows the image's newest 3.4 is 3.4.10 (no 3.4.13), so a fresh session takes the hook's fresh-ruby-build branch. Ran that branch's exact commands (`git clone --depth 1 rbenv/ruby-build`, `MAKE_OPTS=-j$(nproc) <fresh>/bin/ruby-build 3.4.13 /tmp/s2f075qa/versions/3.4.13`, a temp prefix so the shared rbenv is not touched): `==> Installed ruby-3.4.13 to /tmp/s2f075qa/versions/3.4.13`, and that binary's `ruby -v` printed `ruby 3.4.13 (2026-11-19 revision 48857d6f2e) +PRISM`. Then `CLAUDE_CODE_REMOTE=true .claude/hooks/session-start.sh` found it present: `[session-start] ready: ...`; `ruby -v` printed 3.4.13; `bin/spec-for` (below) passed. Hook unedited. |

Other checks: SPEC_CLOCK utc-midnight, month-end, year-end and leap-day on both card specs: 10/10 each (the specs create no dated records). Invariants: `pinned_values_spec.rb`, `rails_helper.rb`, `.github/`, the hook and `config/mutation.yml` are untouched by the diff. No UI, flag or iOS surface (flag: none, ios: false), so no app run or unhappy-path browsing applies. Proved red: for the new examples, only the sibling-prefix one (mutation above); the csv/base64 load example cannot be made red without breaking the lockfile, so it is a load proof, not red-first.

Ran: `bin/verify --fast` (passed), `bin/spec-for --no-system <card files>` (2553 examples, 0 failures, 63 pending), card specs (14 examples, 0 failures). Full `bin/verify` not run (CI gate is the full run).

CI on 1dd5ed01 (QA head): `CI gate` **red**, but not because of a test. Its only failing input is "Mutants of the critical files are killed (4/4)" (job 153965123378): the mutation run itself passed ("ok: every mutant is killed or listed as equivalent. Score 100.0%", 0 survivors). The job went red at the artifact upload step: `Failed to CreateArtifact: Unable to make request: ECONNRESET`. Every other check on 1dd5ed01 passed (RSpec, Heroku build, Runtime smoke, Queue in Puma, Rollback safety, Upgrade path, Storage, Playwright, XCUITest, mutation 1-3/4). QA cannot re-run jobs (REST rerun-failed-jobs returns 403): the orchestrator must re-run Mutation testing run 49951758188 and then CI gate run 49951758063. 470389f0 had a green gate.

Verdict: pass
