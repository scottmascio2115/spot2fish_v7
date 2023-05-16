# frozen_string_literal: true

class ApplicationController < ActionController::Base
  before_action :authenticate_user!, unless: :devise_controller?

  def after_database_authentication(resource)
    # This code will be executed after the user has been authenticated
    # and signed in.
  end

  def after_sign_in_path_for(_resource)
    spots_path
  end
end
