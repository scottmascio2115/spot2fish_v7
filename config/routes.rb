# frozen_string_literal: true

Rails.application.routes.draw do
  devise_for :users, controllers: { registrations: 'users/registrations', sessions: 'users/sessions' }

  if Rails.env.development?
    post 'dev/login', to: 'dev_sessions#create', as: :dev_login
  end

  resources :spots do
    resources :comments, only: %i[index create destroy]
  end

  resources :catches

  resources :trophies, only: %i[index show] do
    resources :comments, only: %i[index create destroy]
  end

  resources :trips

  get 'feed', to: 'feed#index'
  resources :posts, only: %i[show create destroy] do
    resources :comments, only: %i[index create destroy]
  end
  resources :likes, only: %i[create destroy]
  resources :reports, only: %i[create]

  get 'discover', to: 'discover#index'
  resource  :profile, only: %i[edit update], as: :my_profile, path: 'me'
  resources :profiles, only: %i[index show] do
    member do
      get :followers
      get :following
    end
  end
  post   'profiles/:id/follow', to: 'follows#create',  as: :follow_profile
  delete 'profiles/:id/follow', to: 'follows#destroy', as: :unfollow_profile

  resources :blog_posts, only: [:index, :show], path: 'blog'

  authenticated :user do
    root to: 'feed#index', as: :authenticated_root
  end
  root to: 'home#index'
  get '/users', to: redirect('/users/sign_up')
  get '/terms-and-conditions', to: 'home#terms_and_conditions'
  get '/terms-and-conditions', to: 'home#terms_and_conditions'
  get '/privacy-policy', to: 'home#privacy_policy'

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
  end

  get 'ai/fishing_guide', to: 'ai#chat_index'
  post 'ai/fishing_guide', to: 'ai#chat_completions'
  get 'sentry_test', to: 'application#sentry_test'
  post 'email', to: 'home#email'
  get 'email_enroll', to: 'home#email_enroll'

  # Sitemap
  get 'sitemap.xml', to: 'sitemap#index', defaults: { format: 'xml' }
end
