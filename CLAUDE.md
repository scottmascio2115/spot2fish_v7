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
rake starter_feed:fetch_avatars # (re)generate the committed persona avatar PNGs (DiceBear); FORCE=1 to overwrite
rake default_avatars:fetch      # (re)generate the committed preset avatars users can pick (app/assets/images/avatars); FORCE=1 to overwrite
# Editing/refreshing starter-feed content: docs/starter_feed.md
```

## Layout

- `app/models/` — core: `User`, `Spot`, `Trip`, `Label`, `Chat`/`Message` (AI); catch log: `Catch` (a landed fish at one of your spots), `Fish` (seeded/admin species catalog, table `fishes`); social: `Post`, `Like`, `Comment`, `Report`, `Follow`, `SpotShare`; join models (`user_spot`, `spot_trip`, `label_spot`, `trip_user`). `Post`, `Spot`, `Catch`, and `Comment` share the `Reportable` concern — any feed-visible content is flag-able and auto-hidden the moment it's reported until an admin reviews it (see `Admin::ReportsController` queue + `app/helpers/reports_helper.rb`)
- `app/controllers/catches_controller.rb` — angler logbook; catches are private by default, marking one `public` surfaces it in the feed (like/flag like posts & spots). Owner-scoped edits; `catch_params` never trusts a `spot_id` you don't own
- `app/controllers/feed_controller.rb` — home "Fishing Crew" feed (public posts + spots + catches from anglers you follow); `discover_controller.rb` is the public/chronological surface
- `app/controllers/ai_controller.rb` — Skipper chat; prompt limits as constants (guest/user/global daily caps)
- `Comment` is polymorphic (`belongs_to :commentable`) — used by both `Post` and `Spot`; routes nest `comments` under each. The shared comment UI lives in `app/views/comments/*` (locals use a `commentable`); render it with `render 'comments/section', commentable: <record>`. `CommentsController#set_commentable` resolves the parent from `params[:post_id]`/`params[:spot_id]`; `CommentsHelper#can_delete_comment?` lets the author or the parent's owner moderate
- Spot cards show a human-readable location (`Spot#location_label` → city/state) and an embedded Leaflet mini-map (`map_controller.js`, OSM tiles, no API key). Coords/maps always use `Spot#display_lat/display_long` so public "honey holes" stay rounded for non-owners. `city`/`state`/`country` are reverse-geocoded from coordinates by `GeocodeSpotJob` (geocoder gem + Nominatim; `config/initializers/geocoder.rb`), enqueued on save and backfillable via `rake spots:backfill_locations`
- Avatars: `User has_one_attached :avatar`, rendered via `avatar_tag` (silhouette fallback when none). On profile edit (`ProfilesController#update`, `PATCH /me`), a user with no avatar can either upload one or pick from a 10-image preset gallery (`DefaultAvatars`, PNGs in `app/assets/images/avatars/`, regen via `rake default_avatars:fetch`). Uploaded files run async safety moderation (`moderates_photo`/`ModeratePhotoJob`); trusted house assets (presets, seeded persona avatars) set `skip_photo_moderation` to bypass it
- `app/jobs/` — trip summary kickoff, welcome email, add-user-to-trip, link unfurl, geocode spot
- `app/services/feed_ranker.rb` — scores feed items by recency + engagement + per-login jitter; `lib/azure_service.rb` (`AzureService`) — AI calls (hard spend caps in Azure, see `docs/azure_cost_controls.md`)
- `app/controllers/admin/` — admin dashboard, namespaced under `Admin::` and gated by `Admin::BaseController` (admin auth + `layout "admin"`): `dashboard` (KPIs/charts + user-list & message utility pages), `analytics` (AI usage, engagement, funnel/retention, growth/moderation), `reports` (moderation queue), `email_prospects`. `app/services/admin_metrics.rb` holds every aggregation (Chartkick-ready). Charts use the `chartkick` gem + Chart.js (imported in `application.js`); AI-usage trends read `ThrottleLog`, bounded by its prune window
- Onboarding tour — `abraham` gem (Shepherd.js) shows a guided feed walkthrough once per user. Steps live in `config/tours/feed/index.en.yml`; completion is tracked in `abraham_histories` (`AbrahamHistory`, `creator_id`). The gem's Sprockets/Turbolinks runtime is replaced by a Turbo-aware esbuild bundle (`app/javascript/abraham.js`, loaded non-deferred so the `Shepherd`/`Abraham`/`Cookies` globals exist before the body-end `abraham_tour` scripts). `app/views/application/_abraham.html.erb` overrides the gem partial to skip steps whose target isn't visible (mobile). MD3 skin in `components/_tour.scss`. Gated by `config.x.onboarding_tour_enabled` (off in system specs except `:onboarding`)

## Conventions

- `# frozen_string_literal: true` at the top of every Ruby file
- Match existing Material `m3-btn m3-btn--{filled,outlined,tonal,text}` classes in views
- `ApplicationController` enforces `authenticate_user!` + `ensure_eula!` (terms agreement) globally; skip explicitly when needed
- AI cost controls are deliberate — preserve guest/user/global prompt limits when touching `AiController`
- The home feed reshuffles on each fresh load: `FeedController` generates a random `feed_seed` per request and threads it through pagination via the `:seed` param, so a given load's Kaminari pages stay consistent (no dupes/drops) while a refresh gets a new mix. Feed order must stay deterministic for a given seed — never ignore the `:seed` param on paged requests. The per-login `RankingSeed` (from `current_sign_in_at`) still backs `AnglerRanker` (discover/profiles suggestions), which stays stable within a session

## Dev login

In development only, `/users/sign_in` shows "Log in as admin / user" buttons
(passwordless) → `DevSessionsController` via `POST /dev/login`. Not mounted in production.
