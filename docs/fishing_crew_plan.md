# Fishing Crew — Follow Anglers & Share Spots

## Context

Spot2Fish today is single-player: every spot is implicitly private (scoped to
`current_user.spots`), there are no relationships between users, and the unused
`spots.private` / `spots.public` boolean columns are never enforced. The goal of
this feature is to turn the app into a social fishing network — the "Fishing
Crew" — where anglers follow each other, choose how widely each spot is shared,
and discover public spots from people they follow.

Decisions locked in with the user:

- **Three visibility levels per spot:** `private` (owner only), `shared` (only
  specific people the owner picks), `public` (everyone / Discover feed).
- **Connections are one-way follows** (Twitter-style, no approval).
- **"Shared" spots can only be granted to people you follow** (the follow graph
  gates the share picker).
- **Discover is a feed list** (spot cards), not an embedded map — reuses the
  existing card pattern, no new Maps JS.
- **Public spots show an approximate location** to non-owners (rounded coords);
  the owner always sees exact. Shared spots show exact coords to granted users.
- **Skipper AI network context is deferred to v2** (AI cost controls in
  `AiController` are deliberate — see `CLAUDE.md`). No `AiController` changes.

## Data Model Changes

### 1. Spot visibility (replace the two booleans with one enum)
Migration: add `spots.visibility` (integer, default 0, not null), backfill from
existing flags (all current rows → `private`), then **drop** `spots.private` and
`spots.public` (grep first to confirm no references — the exploration found none
in controllers/views).

```ruby
# app/models/spot.rb
enum :visibility, { private_spot: 0, shared: 1, public_spot: 2 }
# (use non-reserved names; `private`/`public` are Ruby keywords)
```
Add scopes/helpers:
- `scope :public_spots, -> { where(visibility: :public_spot) }`
- `scope :visible_to(user)` — owned ∪ shared-to-user ∪ public.
- `viewable_by?(user)` — used by `SpotsController#show`.
- `display_lat(viewer)` / `display_long(viewer)` — return exact coords for the
  owner or a granted-shared viewer; for a non-owner viewing a `public_spot`,
  return coords rounded to ~0.01° (≈1 mi). Used in the card/show partials and
  the "View on Map" link.

### 2. Follow model (`app/models/follow.rb` + migration `follows`)
Columns: `follower_id`, `followed_id`, timestamps. Unique index on
`[follower_id, followed_id]`; validation preventing self-follow.

### 3. SpotShare model (`app/models/spot_share.rb` + migration `spot_shares`)
Columns: `spot_id`, `user_id` (recipient), timestamps. Unique index on
`[spot_id, user_id]`.

### 4. Associations
```ruby
# app/models/user.rb
has_many :active_follows,  class_name: 'Follow', foreign_key: :follower_id, dependent: :destroy
has_many :passive_follows, class_name: 'Follow', foreign_key: :followed_id, dependent: :destroy
has_many :following, through: :active_follows,  source: :followed
has_many :followers, through: :passive_follows, source: :follower
has_many :spot_shares, dependent: :destroy          # spots shared *with* me
has_many :shared_spots, through: :spot_shares, source: :spot
# helpers: follow(user), unfollow(user), following?(user)

# app/models/spot.rb
has_many :spot_shares, dependent: :destroy
has_many :shared_with_users, through: :spot_shares, source: :user
```

## Controllers

- **`SpotsController`** (`app/controllers/spots_controller.rb`):
  - Permit `:visibility` and `shared_user_ids: []` in `spot_params`. The
    `shared_user_ids` setter (via `has_many :shared_with_users`) creates/destroys
    `SpotShare` rows automatically. Guard server-side that every submitted id is
    in `current_user.following` (reject others — don't trust the form).
  - Split `set_spot`: keep owner-only scope (`current_user.spots.find`) for
    `edit`/`update`/`destroy`; make `show` use a viewability check
    (`Spot.find` + `redirect` unless `@spot.viewable_by?(current_user)`).
- **`DiscoverController#index`** (new, `get '/discover'`): public spots from
  anglers `current_user` follows, newest first, excluding own, paginated
  (`.page(...).per(...)` — Kaminari already in use). Optional `lat`/`lng` query
  params (from browser geolocation) switch to distance-sorted nearby public
  spots from anyone, reusing the `activerecord-postgres-earthdistance` gem
  (`acts_as_geolocated` is already on `Spot`). Distance label shown only when a
  reference point is present. Followed-feed default needs no location.
- **`FollowsController`** (new): `create`/`destroy` (follow/unfollow), Turbo
  Stream responses to swap the follow button in place.
- **`ProfilesController`** (new): `index` — browse/search anglers to follow;
  `show` — a user's public profile (their `public_spots` + follow button +
  follower/following counts). Reuse `User#name`.

## Routes (`config/routes.rb`)
```ruby
get 'discover', to: 'discover#index'
resources :profiles, only: [:index, :show]      # anglers directory + profile
post   'profiles/:id/follow',  to: 'follows#create',  as: :follow_profile
delete 'profiles/:id/follow',  to: 'follows#destroy', as: :unfollow_profile
```

## Views (Material Design 3 — reuse `m3-btn`, `m3-spot-card`, `m3-chip`, `card`)
- **`spots/_form.html.erb`**: add a visibility selector (radio group or
  `md_select`: Private / Shared / Public). When "Shared" is chosen, reveal a
  checkbox list of followed anglers (`current_user.following`) bound to
  `shared_user_ids[]`. Use a small Stimulus controller to show/hide the list
  (mirror the existing `spot-search` Stimulus pattern).
- **`spots/_spot.html.erb` & `spots/show.html.erb`**: show a visibility badge
  (chip); use `spot.display_lat(current_user)` / `display_long` for the coords
  line and the "View on Map" link so non-owners of public spots only get the
  approximate location.
- **`discover/index.html.erb`**: header + feed of spot cards showing owner
  (`link_to spot.users.first... profile`), distance when available, and "View on
  Map". Empty state ("Follow some anglers to see their spots") reusing
  `_empty_state`.
- **`profiles/index.html.erb`** & **`profiles/show.html.erb`**: angler cards
  with Follow/Unfollow (`button_to`) + the user's public spots.
- **`layouts/nav_bar`** (partial referenced from `application.html.erb:31`): add
  "Discover" and "Anglers" links.

## Reuse Notes
- Distance/geolocation: `acts_as_geolocated` (gem
  `activerecord-postgres-earthdistance`, already in `Gemfile`) on `Spot` —
  `within_radius` / `order_by_distance`. No new dependency.
- Pagination: Kaminari (`.page.per`) as in `SpotsController#index`.
- Turbo Streams + Stimulus already power in-place UI updates — follow buttons
  and the share-list toggle follow the same pattern.
- `User#name` derives a display name from email — reuse for profiles/cards.

## Verification
1. **Specs (RSpec + FactoryBot):** add factories for `Follow` and `SpotShare`;
   model specs for `User#follow/unfollow/following?`, `Spot.visible_to`,
   `viewable_by?`, and `display_lat/long` rounding. Request specs:
   `DiscoverController` shows only followed anglers' public spots and excludes
   private/own; `FollowsController` create/destroy; `SpotsController#show`
   forbids a private spot owned by someone else; updating a spot to "shared"
   only accepts `shared_user_ids` that the owner follows. Run `bin/rspec`.
2. **Lint/security:** `bin/rubocop` and `bin/brakeman` (new controllers/params).
3. **Manual (dev passwordless login):** `bin/dev`, then at `/users/sign_in` use
   "Log in as admin" and (separate browser/incognito) "Log in as user".
   - As user A: create a spot, set it Public; create another, set it Shared with
     B (B must be followed first).
   - As B: follow A from `/profiles`; open `/discover` → A's public spot appears
     with approximate coords; A's shared spot is reachable via its show page
     with exact coords; A's private spot 404s/redirects for B.
   - Confirm A still sees exact coords on the public spot.

## Implementation Checklist (resume here)

> Mark each `[ ]` → `[x]` as completed so a future session can pick up mid-stream.

**Migrations & schema**
- [x] Add `spots.visibility` (integer, default 0, not null); backfill all rows → `private_spot`
- [x] Grep for `spot.private` / `spot.public` references; drop the two boolean columns
- [x] Create `follows` table (`follower_id`, `followed_id`, timestamps, unique + self-follow guard index)
- [x] Create `spot_shares` table (`spot_id`, `user_id`, timestamps, unique index)
- [x] `bin/rails db:migrate` (and update `db/seeds.rb` if useful for dev)

**Models**
- [x] `Spot`: `enum :visibility`, scopes (`public_spots`, `visible_to`), `viewable_by?`, `display_lat/long`
- [x] `Follow` model (validations: presence, uniqueness, no self-follow)
- [x] `SpotShare` model
- [x] `User`: follow associations + `following`/`followers` + `follow`/`unfollow`/`following?`; `spot_shares`/`shared_spots`
- [x] `Spot`: `spot_shares` / `shared_with_users` associations

**Controllers & routes**
- [x] Routes: `discover`, `resources :profiles`, follow/unfollow member routes
- [x] `SpotsController`: permit `visibility` + `shared_user_ids`; validate ids ⊆ following; split `set_spot` (show = viewability check)
- [x] `DiscoverController#index`
- [x] `FollowsController` (create/destroy, Turbo Stream)
- [x] `ProfilesController` (index + show)

**Views**
- [x] `spots/_form`: visibility selector + share checkbox list (Stimulus toggle)
- [x] `spots/_spot` + `spots/show`: visibility badge + `display_lat/long`
- [x] `discover/index` (feed + empty state)
- [x] `profiles/index` + `profiles/show` (follow button)
- [x] `layouts/nav_bar`: Discover + Anglers links

**Verification**
- [x] Factories + model specs (follow, visibility, display rounding)
- [x] Request specs (discover scoping, follows, show authorization, share-id guard)
- [x] `bin/rspec`, `bin/rubocop`, `bin/brakeman` all green
- [x] Manual dev-login walkthrough (see Verification section)

## Out of Scope (v2 candidates)
- Embedded interactive Discover map.
- Skipper AI using network spots as context.
- Comments / likes / notifications / activity feed.
- Activating the dormant `catches`/`fishes` tables (separate feature).
