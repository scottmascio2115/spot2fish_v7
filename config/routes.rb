# frozen_string_literal: true

Rails.application.routes.draw do
  devise_for :users
  resources :spots

  root to: 'home#index'
  get '/users', to: redirect('/users/sign_up')
end
