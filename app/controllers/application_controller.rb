# frozen_string_literal: true

class ApplicationController < ActionController::Base
  before_action :authenticate_user!, unless: :devise_controller?
  before_action :ensure_eula!
  before_action :configure_permitted_parameters, if: :devise_controller?
  rescue_from ActiveRecord::RecordNotFound, with: :record_not_found

  # N+1 query detection, scanned per controller action so test setup (factories,
  # model callbacks) stays out of scope. Development logs to log/prosopite.log
  # and the Rails log; specs raise — see spec/support/prosopite.rb.
  if Rails.env.local?
    around_action do |_controller, action|
      Prosopite.scan
      action.call
    ensure
      Prosopite.finish
    end
  end

  def after_database_authentication(resource)
    # This code will be executed after the user has been authenticated
    # and signed in.
  end

  def after_sign_in_path_for(_resource)
    feed_path
  end

  def sentry_test
    raise 'This is a test error for Sentry.'
  end

  protected

  def ensure_eula!
    return true unless current_user.present?
    return true if current_user.agreed_to_terms?

    sign_out(current_user)
    redirect_to '/', alert: 'Please agree to terms and conditions.'
  end

  def record_not_found
    redirect_to spots_path, alert: 'Record not found'
  end

  # Shared guard for create actions: anglers with too many reported items are
  # blocked from posting new content or spots until an admin reviews them.
  def block_suspended_poster
    return unless current_user&.posting_suspended?

    message = 'Your account is under review while reported content is checked. ' \
              "You can't post new content right now."
    respond_to do |format|
      format.turbo_stream do
        flash.now[:alert] = message
        render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash_messages')
      end
      format.html { redirect_back fallback_location: feed_path, alert: message }
    end
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: %i[agreed_to_terms birthdate])
  end
end
