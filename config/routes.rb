# frozen_string_literal: true

Rails.application.routes.draw do
  devise_for :users

  namespace :users do
    resources :labels
  end
  resources :spots do
    resources :labels
  end

  resources :trips

  root to: 'home#index'
  get '/users', to: redirect('/users/sign_up')
  get '/terms-and-conditions', to: 'home#terms_and_conditions'
  get '/terms-and-conditions', to: 'home#terms_and_conditions'
  get '/privacy-policy', to: 'home#privacy_policy'

  authenticate :user, ->(u) { u.admin? } do
    resources :admin, only: [:index]
  end
end
