# frozen_string_literal: true

Rails.application.routes.draw do
  # Liveness probe for uptime monitors and the platform: 200 when the app boots,
  # 500 when it does not. Served by Rails::HealthController (ActionController::Base),
  # so it needs no session and is not behind sign-in or the terms gate.
  get 'up' => 'rails/health#show', as: :rails_health_check

  # Which commit is answering (lib/app_revision.rb). The post-deploy gate reads
  # it to tell the new release from the old one. Covered by robots.txt's
  # `Disallow: /up`.
  get 'up/revision' => 'revisions#show', as: :app_revision

  # Whether every dependency is working (lib/readiness.rb): database, Redis,
  # the job queue, storage. Status words only, no data. Read by the post-deploy
  # gate and the production monitor. Covered by `Disallow: /up` too.
  get 'up/ready' => 'readiness#show', as: :app_readiness

  # Token-authenticated steps for the production smoke suite's sign-up check
  # (SmokeSignupsController): 404 for anyone without the smoke token.
  post 'smoke_test/signups/confirm', to: 'smoke_signups#confirm'
  delete 'smoke_test/signups', to: 'smoke_signups#destroy'

  # :lockable unlocks by time only, so its email-unlock endpoints stay unmounted:
  # POST /users/unlock would mail an unlock link (and say whether an address is
  # locked) no matter which unlock strategy is configured.
  devise_for :users, skip: [:unlocks],
                     controllers: { registrations: 'users/registrations', sessions: 'users/sessions',
                                    passwords: 'users/passwords', confirmations: 'users/confirmations' }

  post 'dev/login', to: 'dev_sessions#create', as: :dev_login if Rails.env.development?

  resources :spots do
    collection do
      post :quick # POST /spots/quick — one-tap create from GPS coordinates (iOS app)
    end
    resources :comments, only: %i[index create destroy]
    # Bite reports (S2F-090, flag spot_bite_reports): no GET, the spot page is the screen.
    resources :bite_reports, only: %i[create destroy], controller: 'spot_reports'
  end

  resources :catches do
    # Bite mode (S2F-039, flag bite_mode): one tap per fish at an own spot.
    # Collection routes, so "bite" never resolves as a catch id.
    collection do
      get :bite, to: 'bite_mode#show'
      post :bite, to: 'bite_mode#create'
      delete 'bite/last', to: 'bite_mode#undo', as: :bite_last
    end
  end

  # "Your 2026 on the water" (S2F-240, flag season_review): the angler's own year.
  get 'logbook/:year', to: 'season_reviews#show', as: :season_review, constraints: { year: /\d{4}/ }
  # Its Log a catch buttons (S2F-241): the plain form at a second address, never a query string, because the iOS
  # app's path rules ('/catches/new$') match path plus query and would not open the form as a modal.
  get 'logbook/catches/new', to: 'catches#new', as: :new_season_catch, defaults: { from: 'season_review' }
  # What each bait in the signed-in angler's own logbook has caught (S2F-250).
  get 'logbook/baits', to: 'my_baits#show', as: :my_baits

  resources :trophies, only: %i[index show] do
    resources :comments, only: %i[index create destroy]
  end

  # A trip is created, shown and deleted; there is no edit form. Its page
  # lazy-loads the members-only Forecast card from GET /trips/:id/forecast.
  resources :trips, except: %i[edit update] do
    get :forecast, on: :member
  end

  get 'feed', to: 'feed#index'
  resources :posts, only: %i[show create destroy] do
    resources :comments, only: %i[index create destroy]
  end
  resources :likes, only: %i[create destroy]
  resources :recasts, only: %i[create destroy]
  resources :reports, only: %i[create]

  get 'discover', to: 'discover#index'

  # Hotwire Native (iOS shell) support: the More-tab menu page and the path
  # configuration the app fetches at launch.
  get 'menu', to: 'menu#show'
  get 'configurations/ios_v1', to: 'configurations#ios_v1', defaults: { format: :json }

  namespace :api do
    namespace :v1 do
      resources :device_tokens, only: %i[create destroy]
    end
  end

  get '/.well-known/apple-app-site-association', to: 'well_known#aasa', defaults: { format: :json }

  resource  :profile, only: %i[edit update], as: :my_profile, path: 'me'
  resources :profiles, only: %i[index show] do
    member do
      get :followers
      get :following
    end
  end
  post   'profiles/:id/follow', to: 'follows#create',  as: :follow_profile
  delete 'profiles/:id/follow', to: 'follows#destroy', as: :unfollow_profile
  post   'profiles/:id/block',  to: 'blocks#create',   as: :block_profile
  delete 'profiles/:id/block',  to: 'blocks#destroy',  as: :unblock_profile

  authenticated :user do
    root to: 'feed#index', as: :authenticated_root
  end
  root to: 'home#index'
  get '/users', to: redirect('/users/sign_up')
  get '/terms-and-conditions', to: 'home#terms_and_conditions'
  get '/privacy-policy', to: 'home#privacy_policy'

  # Public, crawlable SEO surface (no auth). Static hub routes precede the
  # :slug catch-all so /fishing-spots/state/... never resolves to a spot.
  get 'fishing-spots',                   to: 'public_spots#index', as: :public_spots
  get 'fishing-spots/map',               to: 'public_spots#map',   as: :public_spots_map
  get 'fishing-spots/map_data',          to: 'public_spots#map_data', as: :public_spots_map_data,
                                         defaults: { format: :json }
  get 'fishing-spots/state/:state',      to: 'public_spots#state', as: :public_spots_state
  get 'fishing-spots/city/:state/:city', to: 'public_spots#city',  as: :public_spots_city
  get 'fishing-spots/:slug',             to: 'public_spots#show',  as: :public_spot

  # Public species pages (no auth).
  get 'fish',       to: 'fish#index', as: :fish_index
  get 'fish/:slug', to: 'fish#show',  as: :fish_page

  # The page behind a shared catch link (no auth, not crawlable; S2F-160).
  get 'c/:token', to: 'catch_shares#show', as: :catch_share
  get 'c/:token/photo', to: 'catch_shares#photo', as: :catch_share_photo

  # Keyword landing, FAQ hub, and solunar tool (no auth).
  get 'fishing-spot-finder', to: 'marketing#fishing_spot_finder'
  get 'faq',                 to: 'marketing#faq'
  get 'best-times-to-fish',  to: 'marketing#best_times_to_fish'

  # Public engineering page: the multi-agent workflow that builds and runs this app.
  get 'agentic-flow', to: 'agentic_flows#show', as: :agentic_flow
  # Its view-count beacon, counted like the blog's below.
  post 'agentic-flow/views', to: 'agentic_flows#view', as: :agentic_flow_views

  # Public engineering blog: Scott's short "problem solved" posts (content/blog/).
  get 'blog', to: 'blog#index', as: :blog
  # Scott's story, its posts (CareerChangePost) and his own pages from 2014, a week
  # at a time (CareerChangeEntry). Before
  # blog/:slug, which would take the section for a post.
  get 'blog/career-change', to: 'career_change#index', as: :career_change
  get 'blog/career-change/:slug', to: 'career_change#show', as: :career_change_entry,
                                  constraints: { slug: /[a-z0-9-]+/ }
  post 'blog/career-change/views', to: 'career_change#view', as: :career_change_views
  post 'blog/career-change/:slug/views', to: 'career_change#view', as: :career_change_entry_views,
                                         constraints: { slug: /[a-z0-9-]+/ }
  get 'blog/:slug', to: 'blog#show', as: :blog_post, constraints: { slug: /[a-z0-9-]+/ }
  # A learning path: posts on one topic in reading order (content/blog/paths.yml).
  get 'blog/paths/:slug', to: 'blog#path', as: :blog_learning_path, constraints: { slug: /[a-z0-9-]+/ }
  # View-count beacons (BlogPageView), sent by blog_view_controller.js.
  post 'blog/views',       to: 'blog#view', as: :blog_views
  post 'blog/:slug/views', to: 'blog#view', as: :blog_post_views, constraints: { slug: /[a-z0-9-]+/ }

  namespace :admin do
    root to: 'dashboard#index'

    # Analytics surfaces
    get :ai_usage, to: 'analytics#ai_usage'
    get :engagement, to: 'analytics#engagement'
    get :funnel, to: 'analytics#funnel'
    get :growth, to: 'analytics#growth'

    # Utility / user-list pages
    get :top_users, to: 'dashboard#top_users'
    get :new_users, to: 'dashboard#new_users'
    get :last_logged_in, to: 'dashboard#last_logged_in'
    get :messages, to: 'dashboard#messages'

    resources :email_prospects, only: %i[index create]

    resources :reports, only: [:index] do
      collection do
        post :allow
        post :remove
      end
    end

    post :invoke_welcome_email, to: 'dashboard#send_welcome_email'

    # Raises on purpose so an admin can confirm errors reach Sentry.
    get :sentry_test, to: 'sentry_tests#show'
  end

  get 'ai/fishing_guide', to: 'ai#chat_index'
  post 'ai/fishing_guide', to: 'ai#chat_completions'
  # Old address of the Sentry test endpoint (S2F-184): 301, query string dropped.
  get 'sentry_test', to: redirect('/admin/sentry_test')
  post 'email', to: 'home#email'
  get 'email_enroll', to: 'home#email_enroll'
  # Signed one-click unsubscribe; the token travels in the query string (?token=&type=)
  # where Sentry and the request log already drop it.
  get 'unsubscribe', to: 'unsubscribes#show', as: :unsubscribe
  post 'unsubscribe', to: 'unsubscribes#create'

  # Sitemap
  get 'sitemap.xml', to: 'sitemap#index', defaults: { format: 'xml' }
end
