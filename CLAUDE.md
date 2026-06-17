# Spot2Fish

Rails app for anglers: save fishing spots, group them into trips, and chat with "Skipper" — an AI fishing guide backed by Azure OpenAI.

## Stack

- Ruby 3.3.2, Rails (edge), PostgreSQL
- Auth: Devise (`User#admin` boolean gates admin features)
- Frontend: ERB + Material Design 3 SCSS, esbuild + Sass (no Node framework)
- Background: ActiveJob, Redis
- AI: `AzureService` (Azure OpenAI) — see `app/controllers/ai_controller.rb`
- Errors: Sentry. Tests: RSpec + FactoryBot. Throttling: rack-attack

## Commands

```bash
bin/dev            # run app (web + js/css watchers, see Procfile.dev)
bin/rspec          # run tests
bin/rubocop        # lint
bin/brakeman       # security scan
bin/rails db:seed  # seed dev data (users below, all password "password")
yarn build         # bundle JS;  yarn build:css for SCSS

rake starter_feed:backfill      # (re)seed official personas, posts & public spots — idempotent
rake starter_feed:fetch_videos  # refresh the YouTube video cache (needs YOUTUBE_API_KEY)
# Editing/refreshing starter-feed content: docs/starter_feed.md
```

## Layout

- `app/models/` — core: `User`, `Spot`, `Trip`, `Label`, `Chat`/`Message` (AI); social: `Post`, `Like`, `Report`, `Follow`, `SpotShare`; join models (`user_spot`, `spot_trip`, `label_spot`, `trip_user`)
- `app/controllers/feed_controller.rb` — home "Fishing Crew" feed (posts + spots from anglers you follow); `discover_controller.rb` is the public/chronological surface
- `app/controllers/ai_controller.rb` — Skipper chat + bait-shop lookup; prompt limits as constants (guest/user/global daily caps)
- `app/jobs/` — trip summary kickoff, welcome email, add-user-to-trip
- `app/services/feed_ranker.rb` — scores feed items by recency + engagement + per-login jitter; `azure_service.rb` — AI calls (hard spend caps in Azure, see `docs/azure_cost_controls.md`)
- `app/controllers/admin/` — admin dashboard, namespaced under `Admin::` and gated by `Admin::BaseController` (admin auth + `layout "admin"`): `dashboard` (KPIs/charts + user-list & message utility pages), `analytics` (AI usage, engagement, funnel/retention, growth/moderation), `reports` (moderation queue), `email_prospects`. `app/services/admin_metrics.rb` holds every aggregation (Chartkick-ready). Charts use the `chartkick` gem + Chart.js (imported in `application.js`); AI-usage trends read `ThrottleLog`, bounded by its prune window
- Onboarding tour — `abraham` gem (Shepherd.js) shows a guided feed walkthrough once per user. Steps live in `config/tours/feed/index.en.yml`; completion is tracked in `abraham_histories` (`AbrahamHistory`, `creator_id`). The gem's Sprockets/Turbolinks runtime is replaced by a Turbo-aware esbuild bundle (`app/javascript/abraham.js`, loaded non-deferred so the `Shepherd`/`Abraham`/`Cookies` globals exist before the body-end `abraham_tour` scripts). `app/views/application/_abraham.html.erb` overrides the gem partial to skip steps whose target isn't visible (mobile). MD3 skin in `components/_tour.scss`. Gated by `config.x.onboarding_tour_enabled` (off in system specs except `:onboarding`)

## Conventions

- `# frozen_string_literal: true` at the top of every Ruby file
- Match existing Material `m3-btn m3-btn--{filled,outlined,tonal,text}` classes in views
- `ApplicationController` enforces `authenticate_user!` + `ensure_eula!` (terms agreement) globally; skip explicitly when needed
- AI cost controls are deliberate — preserve guest/user/global prompt limits when touching `AiController`
- Feed order must be deterministic per (user, login) — `FeedRanker`'s seed comes from `current_sign_in_at` so it rotates each login but stays stable across the session's in-memory Kaminari pages; don't reseed per request

## Dev login

In development only, `/users/sign_in` shows "Log in as admin / user" buttons
(passwordless) → `DevSessionsController` via `POST /dev/login`. Not mounted in production.
