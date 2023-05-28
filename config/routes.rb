# frozen_string_literal: true

Rails.application.routes.draw do
  devise_for :users

  namespace :users do
    resources :labels
  end
  resources :spots do
    resources :labels
  end

  root to: 'home#index'
  get '/users', to: redirect('/users/sign_up')
end
