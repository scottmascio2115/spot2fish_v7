# frozen_string_literal: true

class ApplicationController < ActionController::Base
  before_action :authenticate_user!, unless: :devise_controller?
  before_action :configure_permitted_parameters, if: :devise_controller?
  rescue_from ActiveRecord::RecordNotFound, with: :record_not_found

  def after_database_authentication(resource)
    # This code will be executed after the user has been authenticated
    # and signed in.
  end

  def after_sign_in_path_for(_resource)
    spots_path
  end

  def sentry_test
    raise 'This is a test error for Sentry.'
  end

  protected

  def record_not_found
    redirect_to spots_path, alert: 'Record not found'
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: [:agreed_to_terms])
  end
end
