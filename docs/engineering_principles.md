# Engineering principles

This repo is developed by AI agents and no human reads every diff. A principle
counts here only if a machine fails the build when it is broken. Each entry
below gives the rule, the reason, and the check that fails.

The few rules a machine cannot check are in [Review-only principles](#review-only-principles).
Each of those is a numbered item on the reviewer agent's checklist
(`.claude/agents/reviewer.md`).

## Where the checks run

| Command | What it runs | In CI |
| --- | --- | --- |
| `bin/rubocop` | RuboCop with `rubocop-rails`, `-rspec`, `-performance`, `-capybara`, `-factory_bot` and the house cops in `lib/rubocop/cop/spot2fish/` | `ci.yml`, job `RuboCop` |
| `bin/lint` | `erb_lint` (with the house linters in `.erb_linters/`), ESLint, `tsc --noEmit` over `e2e/`, `bin/migration-guard`, `bin/voice-check` | `lint.yml`, jobs `ERB lint + migration guard + test hygiene` and `ESLint + tsc` |
| `bin/rspec` | The Ruby suite: behaviour specs, the N+1 guard, the coverage floor | `ci.yml`, jobs `RSpec (…)` and `RSpec` |
| `yarn test` | Vitest | `ci.yml`, job `Vitest` |
| `bundle exec brakeman` | Static security scan | `ci.yml`, job `Brakeman + bundle-audit` |
| `bin/app-map --check` | Every file belongs to a feature in `docs/app_map.yml` | `ci.yml`, job `RuboCop` |
| gitleaks | Secrets and deployed hostnames in the commits being pushed | pre-push hook and `secrets.yml` |

`bin/verify` runs the first six. gitleaks runs on every push, and `bin/bundle-audit` in CI.

## Location privacy

| Principle | Why | Check |
| --- | --- | --- |
| Code that leaves the server reads a spot's coordinates through `Spot#display_lat(viewer)` / `display_long(viewer)`, never raw `lat` / `long`. | Exact coordinates are the owner's secret. The display methods round them for everyone else. | `Spot2fish/RawSpotCoordinates` in controllers, helpers, mailers and channels (RuboCop) and in views (`erb_lint`: `Rubocop` and `BlockTagCode`). |
| No page shows exact coordinates or private spot text to someone with no right to them. | The cop above reads code; this reads what every GET route actually renders. | `spec/routing/location_privacy_sweep_spec.rb`, which also fails when a new GET route is missing from the sweep. |
| The rounding precision does not change by accident. | A larger precision silently makes every public pin more exact. | `spec/config/pinned_values_spec.rb` pins `Spot::APPROX_LOCATION_PRECISION` as a literal. `spec/models/spot_spec.rb` covers the behaviour. |
| A controller that answers signed-out visitors reaches spots only through `Spot.publicly_listed`. | Any other entry point can put a private, reported or smoke-test spot on a crawlable page. | `Spot2fish/PublicSpotScope` (controllers that inherit `BasePublicController` or skip `authenticate_user!`). |
| A `spot_id` or `user_id` from the request is never used to look up a record on the bare model. | The id names a record the caller may not own. | `Spot2fish/UnscopedParamsFinder`. |
| `:user_id` is never a permitted param. `:spot_id` is permitted only by a method that checks it against `current_user.spots`. | Strong parameters say which keys may be assigned, not whose records they point at. | `Spot2fish/UnverifiedOwnerParam`. |

## Access control

| Principle | Why | Check |
| --- | --- | --- |
| Every controller inherits `ApplicationController`, which requires sign-in and accepted terms. A controller that does not says why on the line. | One place holds the gate; a new controller cannot forget it. | `Rails/ApplicationController`. |
| Every route is closed to signed-out visitors unless it is listed as public, and admin routes are closed to members. | A new route is checked without anyone writing a spec for it. | `spec/routing/route_safety_net_spec.rb` with `spec/support/route_access.rb`. |
| Every state-changing route accepts an iOS-app request whose CSRF token is stale but whose `Origin` is ours, and still refuses the same request from a browser. Specs that test CSRF turn forgery protection on; the test environment has it off. | The app loads its tabs in parallel with no session cookie (signed out, every cold start), so most of its pages carry a token from a session that lost the cookie race. | `spec/routing/native_csrf_sweep_spec.rb` with `spec/support/csrf_probe.rb`. |
| Every route that takes a record id has an ownership rule. | Another angler's record is treated like one that does not exist. | `spec/routing/ownership_sweep_spec.rb`. |
| After a block, neither angler sees the other on any listing page. | App Store requirement for user-generated content. | `spec/requests/block_sweep_spec.rb`, `spec/requests/block_visibility_spec.rb`. |
| Every controller under `Admin::` inherits `Admin::BaseController`. | It holds the only admin check. | `Spot2fish/AdminBaseController`. |
| Models inherit `ApplicationRecord`, jobs `ApplicationJob`, mailers `ApplicationMailer`. | Shared behaviour (engagement-mail switch, retry policy, sender) lives there. | `Rails/ApplicationRecord`, `Rails/ApplicationJob`, `Rails/ApplicationMailer`. |

## Skipper cost controls

| Principle | Why | Check |
| --- | --- | --- |
| The guest, user and global prompt caps and the history bound keep their values. | They bound what the app can spend on Azure OpenAI. | `spec/config/pinned_values_spec.rb` pins the four constants as literals; `spec/requests/ai_spec.rb` covers the behaviour. Changing a cap means editing the pin in the same diff. |
| The Skipper controller and `lib/azure_service.rb` are linted and measured like any other file. | They used to be excluded from RuboCop. | `.rubocop.yml` no longer excludes them; both are critical files in `spec/coverage/floor.rb`. |

## Speed and capacity

| Principle | Why | Check |
| --- | --- | --- |
| A page builds only the records it shows. | Discover built all 5,000 public spots for a page of 20, which nobody notices until the table is big. | `spec/requests/listing_page_size_spec.rb` (Discover, Anglers directory); the nightly load test for the rest. Exception: the Anglers name search still builds every angler, because its fuzzy matching runs in Ruby. |
| One process carries the goal: 10 pages a second with 5,000 anglers and 10,000 spots, 95 of 100 within 500 ms, inside 512 MB. | It is the size we're building for, on the dyno we pay for. | `script/load_test.rb evening`, goals in `script/load_test/goals.yml` (`load-test.yml`). |
| A slow or refusing Azure never holds up pages that don't use it. | Three Skipper questions used to take all three web threads. | `script/load_test.rb azure_slow azure_throttled`; `spec/lib/skipper_slots_spec.rb`, `spec/requests/skipper_slots_spec.rb`. |

## Views and frontend

| Principle | Why | Check |
| --- | --- | --- |
| No unescaped output in a template: no `html_safe`, `raw` or `<%==`, and no ERB value written into a `<script>` body. | Cross-site scripting. | `erb_lint`: `ErbSafety` and `Rails/OutputSafety`. Brakeman covers controllers and helpers. |
| Buttons use `m3-btn m3-btn--{filled,outlined,tonal,text}`. No Bootstrap button class, no modifier the stylesheet does not define, no button without a class. | One design system. A mistyped modifier renders an unstyled button. | `erb_lint`: `HouseButtons`. |
| `data-action` on an `md-*` web component names its event (`click->menu#open`). | Stimulus knows no default event for a custom element, so the shorthand binds nothing and fails silently. | `erb_lint`: `MaterialActionEvent`. |
| Every Stimulus controller file is registered in `controllers/index.js`. | An unregistered controller is bundled but never connects. | `spec/javascript/controllers_manifest.test.js`. |
| Form inputs carry an `autocomplete` attribute; void elements are written as void elements. | Password managers and screen readers depend on the first; the second is valid HTML. | `erb_lint` default linters (`RequireInputAutocomplete`, `SelfClosingTag` and the rest). |
| A redirect answered into a turbo-frame becomes a full-page visit. | Otherwise Turbo paints "Content missing" over the card. | `spec/javascript/frame_missing.test.js`, `spec/requests/likes_spec.rb`. |
| Every layout switches Turbo hover prefetch off. | Prefetch issues expensive GETs. | `spec/requests/turbo_prefetch_spec.rb`. |
| The path configuration the iOS app bundles matches the one the server sends. | The app uses the bundled copy when it starts offline. | `spec/requests/hotwire_native_spec.rb`. |

## JavaScript and the Playwright suite

| Principle | Why | Check |
| --- | --- | --- |
| No undefined names, unused variables, `var`, loose equality or `eval`. | Each is a common source of bugs that only show in the browser. | ESLint (`eslint.config.mjs`): `no-undef`, `no-unused-vars`, `no-var`, `prefer-const`, `eqeqeq`, `no-eval`. |
| Shipped code does not write debug output. | `console.log` in a controller is leftover debugging. `warn` and `error` are allowed. | ESLint: `no-console` in `app/javascript`. |
| Every page the app serves (every GET route) is opened by an end-to-end spec, and every public page by a read-safe one that also runs against production after each deploy. | A page can render in CI and still be broken once deployed; only a spec that runs against production catches that. | `spec/routing/e2e_route_coverage_spec.rb` with `e2e/route_coverage.yml`; the sweep itself is `e2e/pages.spec.ts`. |
| The Playwright suite type-checks. | A type error there is found at run time, in the smoke run against production. | `yarn typecheck` (`tsc --noEmit -p e2e/tsconfig.json`). |

## Tests

| Principle | Why | Check |
| --- | --- | --- |
| No skipped, pending or focused test is committed. | The suite is the reviewer; a skipped test is a weakened review. | `RSpec/Pending` and `RSpec/Focus` (Ruby); ESLint `no-restricted-syntax` on `.only`, `.skip`, `xit` (Vitest and Playwright). |
| No N+1 query in a controller action. | Card lists run once per item. | Prosopite raises in every request and system spec (`spec/support/prosopite.rb`). |
| Tests make no real network call. | A test that needs the network is not a test of this code. | WebMock blocks it (`spec/support/webmock.rb`). |
| Coverage does not fall. | A file no test runs has no reviewer. | `spec/coverage/floor.rb` (Ruby, per-file floors for critical files) and `vitest.config.js` thresholds (JS). |
| App code has no test-only branch (`Rails.env.test?`). | A branch only the suite runs means a green suite proves less about production. Switches belong in `config/environments/test.rb` as `config.x` settings. | `Spot2fish/RailsEnvTest` (RuboCop for `app/`, `BlockTagCode` for views). |
| Every factory builds a valid record. | A broken factory fails every spec that uses it, far from the cause. | `spec/factories_spec.rb`. |

## Feed

| Principle | Why | Check |
| --- | --- | --- |
| One load's pages never repeat or drop an item: the order is a pure function of seed, anchor and pools, and pagination links carry `:seed` and `:at`. | Infinite scroll shows duplicates or holes otherwise. | `spec/services/feed_composer_spec.rb` (determinism), `spec/requests/feed_spec.rb` (links carry both; no dupes or drops across pages). |

## Migrations

| Principle | Why | Check |
| --- | --- | --- |
| A new migration is reversible. | A bad deploy is rolled back. | `bin/migration-guard`: `irreversible`. |
| A new migration does not block a live table: concurrent indexes, no `NOT NULL` without a default, no constraint validated in one step. | The table is serving traffic while the migration runs. | `bin/migration-guard`: `blocking_index`, `concurrent_in_transaction`, `not_null_without_default`, `blocking_not_null`, `validating_check`. |
| A new migration does not break the code still running during the deploy: no rename, no retype. | Old code runs against the new schema for a while. | `bin/migration-guard`: `breaks_old_code`. |
| A migration that drops or deletes data fails the build. | Deleting user data is the owner's decision (`docs/agent_workflow.md`, hard stops). | `bin/migration-guard`: `data_deletion` (exit 2). A plain `drop_table` passes only when it is all the migration does on the way up and `script/agent_loop/approved_table_drops.yml` on the base branch names that migration file and table (`approved_table_drop`); only Scott merges an edit to that list. |
| A shipped migration is never edited. `db/schema.rb` is committed with the migration and its version matches. | Production already ran the old text. | `bin/migration-guard`: `edited_old_migration`, `schema_not_updated`, `schema_version`, `out_of_order`. |
| Migrations start with `# frozen_string_literal: true`. | Same rule as every Ruby file; RuboCop does not lint `db/migrate`. | `bin/migration-guard`: `frozen_string_literal`. |

## Ruby house style

| Principle | Why | Check |
| --- | --- | --- |
| `# frozen_string_literal: true` at the top of every Ruby file. | No accidental string mutation. | `Style/FrozenStringLiteralComment`. |
| Rails, RSpec, Capybara, FactoryBot and performance idioms follow the RuboCop plugins. | One spelling per idiom, and several of these cops catch real bugs (`Rails/HasManyOrHasOneDependent`, `Rails/InverseOf`, `Rails/UniqueValidationWithoutIndex`). | `bin/rubocop`. Cops left off each have a one-line reason in `.rubocop.yml`. |
| No generated RuboCop todo file. A finding is fixed, or the cop is disabled on that line with the reason after `--`. | A todo file hides findings in bulk. | There is no `.rubocop_todo.yml`; `Spot2fish/DisableNeedsReason` fails a `rubocop:disable` or `rubocop:todo` without a reason of three words or more after ` -- ` on its own line; `Lint/RedundantCopDisableDirective` fails a disable that no longer applies. |

## Repository hygiene

| Principle | Why | Check |
| --- | --- | --- |
| No secret is committed. | The repository is public. | gitleaks, in the pre-push hook and `secrets.yml`. |
| No hostname of a deployed app is committed. | Same reason. Read the host from ENV. | gitleaks rule `deployed-hostname` (`.gitleaks.toml`). |
| Every file belongs to a feature in `docs/app_map.yml`. | Agents find code and its tests through the map. | `bin/app-map --check`. |
| A blog or LinkedIn post sounds like the ones Scott approved (`work/announcements/voice_reference.yml`). | They go out under his name. | `bin/voice-check` in `lint.yml` and `bin/linkedin-post`; `spec/models/blog_post_spec.rb`. It measures word and sentence habits, so the blind read in `work/announcements/voice.md` covers what it can't. |
| A blog or LinkedIn post names no specific date or holiday; its own date is the only one. | Scott's rule (2026-12-31). | `bin/voice-check` for posts from 2027 on, and `bin/linkedin-post check`. Pictures are read by `blog-critic`. |
| No known-vulnerable gem. | Supply chain. | `bin/bundle-audit` in `ci.yml`. |

## Agent prompts

| Principle | Why | Check |
| --- | --- | --- |
| An agent's tools, safety rules, handoffs and the numbers it quotes change only together with their spec. | A prompt edit has no compiler: a dropped rule or a renamed verdict fails silently, in production. | `spec/agent_loop/contracts/` (`docs/agent_specs.md`), run by `lint.yml` on every pull request, prompt-only ones included. |

## Review-only principles

A machine cannot decide these. The reviewer agent checks each one on every
diff; the numbers match the checklist in `.claude/agents/reviewer.md`.

1. **Location leaks that are not a `lat` / `long` read.** Coordinates inside a URL, a bounding box, a distance, photo metadata, or street-level text in a shared view. Only region-level text (`Spot#location_label`) is shown to non-owners.
2. **Spots reaching signed-out visitors outside a controller.** A helper, service, job, mailer or sitemap builder that feeds a public surface starts from `Spot.publicly_listed`.
3. **Every disabled check has a true reason.** An inline `rubocop:disable`, `erblint:disable`, `eslint-disable`, `simplecov:disable`, `allow_n_plus_one: true`, a prosopite allowlist entry, an `exclude` in a lint config or a gitleaks allowlist entry names what makes the code safe, and that is true. For inline `rubocop:disable` and `rubocop:todo` the reason is required on the directive's own line by `Spot2fish/DisableNeedsReason` (RuboCop, every file); the reviewer still checks that the reason is true, and the other kinds stay review-only.
4. **New Skipper entry points pass through the caps.** Any new path that calls `AzureService` counts against the guest, user and global limits and rescues `AzureServiceError`.
5. **Forms inside a turbo-frame.** Every failure path of a frame-embedded form answers with a turbo stream, not a bare redirect, including new `rescue_from` handlers.
6. **Feed recency uses the anchor.** New feed code never derives weights or pool membership from the wall clock; a new paginated surface threads its seed the same way.
7. **Admin aggregation lives in `AdminMetrics`.** No `.group(...).count` in an admin controller or view.
8. **Backfills.** Idempotent, `find_each`, throttled when they call out, and no callbacks, mail, moderation or geocoding fired from a migration.
9. **Tests prove the change.** Each new test fails without the change. A stub does not replace the thing under test.
10. **New interactions respect blocks and reports.** A new way to see or act on content honours `Block` and `Reportable` (`not_under_review`).
11. **Phone width.** New UI works on a phone, and its system spec uses `across_viewports`.
12. **Nothing personal in what gets published.** Commit messages, PR text, code comments and logs carry no names, emails or account details. gitleaks only knows secrets and the deployed-hostname pattern.

## Changing a rule

A principle is added here together with its check, in the same pull request.
Prove a new check before relying on it: introduce a violation, watch the
check fail, remove it. House cops and linters each have a spec
(`spec/lib/rubocop/`, `spec/lib/erb_linters/`). Turning a check off needs a
one-line reason next to the setting.
