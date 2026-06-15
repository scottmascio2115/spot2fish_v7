# frozen_string_literal: true

Rails.application.routes.draw do
  devise_for :users

  if Rails.env.development?
    post 'dev/login', to: 'dev_sessions#create', as: :dev_login
  end

  resources :spots

  resources :trips

  get 'discover', to: 'discover#index'
  resources :profiles, only: %i[index show]
  post   'profiles/:id/follow', to: 'follows#create',  as: :follow_profile
  delete 'profiles/:id/follow', to: 'follows#destroy', as: :unfollow_profile

  resources :blog_posts, only: [:index, :show], path: 'blog'

  root to: 'home#index'
  get '/users', to: redirect('/users/sign_up')
  get '/terms-and-conditions', to: 'home#terms_and_conditions'
  get '/terms-and-conditions', to: 'home#terms_and_conditions'
  get '/privacy-policy', to: 'home#privacy_policy'

  resources :admin, only: [:index]

  get 'admin/top_users', to: 'admin#top_users'
  get 'admin/new_users', to: 'admin#new_users'
  get 'admin/last_logged_in', to: 'admin#last_logged_in'
  get 'admin/messages', to: 'admin#messages'
  post 'admin/email_prospect', to: 'admin#create_email_prospect'
  get 'admin/email_prospects', to: 'admin#email_prospects_index'
  get 'ai/fishing_guide', to: 'ai#chat_index'
  post 'ai/fishing_guide', to: 'ai#chat_completions'
  post 'ai/bait_shops', to: 'ai#find_bait_shops'
  post 'admin/invoke_welcome_email', to: 'admin#send_welcome_email'
  get 'sentry_test', to: 'application#sentry_test'
  post 'email', to: 'home#email'
  get 'email_enroll', to: 'home#email_enroll'

  # Sitemap
  get 'sitemap.xml', to: 'sitemap#index', defaults: { format: 'xml' }
end
