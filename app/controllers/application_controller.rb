# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include Turbo::Native::Navigation
  include RequestLogContext
  include PrivacySignal

  before_action :set_app_variant
  before_action :authenticate_user!, unless: :devise_controller?
  before_action :ensure_eula!
  before_action :configure_permitted_parameters, if: :devise_controller?
  rescue_from ActiveRecord::RecordNotFound, with: :record_not_found
  rescue_from ActionController::InvalidAuthenticityToken, with: :session_expired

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

  # The native shell lands on the sign-in screen after sign-out (its path
  # configuration presents /users/sign_in as replace_root, clearing the
  # navigation stack); web keeps the marketing root.
  def after_sign_out_path_for(resource_or_scope)
    turbo_native_app? ? new_user_session_path : super
  end

  # Deliberately raises so an admin can confirm errors reach Sentry. Admin-only:
  # otherwise any signed-in angler could flood Sentry with errors on demand.
  def sentry_test
    return head(:not_found) unless current_user&.admin?

    raise 'This is a test error for Sentry.'
  end

  protected

  # The iOS shell's stale-token case (spec/requests/native_stale_csrf_spec.rb).
  # After a cold start WKWebView has no session cookie, the shell loads its
  # five tabs at once, and each request signs the angler back in from the
  # remember-me cookie with a session (and CSRF token) of its own. Only the
  # last Set-Cookie survives, so forms on the other tabs carry a token the
  # session never issued and every Like, Comment or Save there would fail.
  # A native request is accepted without a matching token when the webview
  # itself says it comes from one of our pages: Origin is our own origin, or
  # Sec-Fetch-Site is same-origin. Neither header can be set by a page on
  # another site, and the webview's cookies are its own (not Safari's), so
  # this keeps what CSRF protects. Web requests are unchanged.
  def verified_request?
    super || (turbo_native_app? && native_same_origin_request?)
  end

  def native_same_origin_request?
    origin = request.origin
    return origin == request.base_url if origin.present? && origin != 'null'

    request.headers['Sec-Fetch-Site'] == 'same-origin'
  end

  # Hotwire Native clients identify themselves with "Turbo Native" in the
  # user agent (turbo_native_app? comes from Turbo::Native::Navigation).
  # The :app variant swaps in app-specific layouts/views (application.html+app.erb)
  # so the iOS shell can supply its own navigation chrome.
  def set_app_variant
    request.variant = :app if turbo_native_app?
  end

  # Success response for forms the iOS shell presents as modals: native gets
  # a refresh_historical_location redirect — Hotwire Native dismisses the
  # modal AND reloads the screen underneath, so the list shows the new record.
  # Web keeps its redirect / in-place turbo_stream flash.
  def refresh_or_respond_with_success(path, notice)
    if turbo_native_app?
      refresh_or_redirect_to path, notice: notice
    else
      respond_to do |format|
        format.html { redirect_to path, notice: notice }
        format.turbo_stream { flash.now[:notice] = notice }
      end
    end
  end

  # Flags a first-of-its-kind create (first spot, first catch) so the index can
  # surface a one-step "what's next" nudge. The app redirects (needs a persisted
  # flash); the web stays put on a turbo_stream (needs flash.now so it doesn't
  # leak into the next page). Read as flash[:first_create] in the views.
  def flag_first_create(kind)
    store = turbo_native_app? ? flash : flash.now
    store[:first_create] = kind.to_s
  end

  # For index actions that also have an infinite-scroll `index.turbo_stream.erb`.
  # Turbo sends "Accept: text/vnd.turbo-stream.html, text/html" with every form
  # submission and keeps it when it follows the redirect, so a form that
  # redirects here (a completed password reset lands on the feed) would be
  # answered with the append-a-page stream: nothing on the screen changes and
  # the angler is left looking at the form they just sent. Only the sentinel's
  # paged request is a stream request; anything else gets the page.
  def page_unless_paging
    request.format = :html if request.format.turbo_stream? && params[:page].blank?
  end

  def ensure_eula!
    return true if current_user.blank?
    return true if current_user.agreed_to_terms?

    sign_out(current_user)
    # Native lands on the sign-in screen (replace_root, matching
    # after_sign_out_path_for); web keeps the marketing root.
    redirect_to turbo_native_app? ? new_user_session_path : '/',
                alert: 'Please agree to terms and conditions.'
  end

  # A form arrived with a CSRF token its session does not vouch for. For a real
  # visitor that means the session behind the page is gone: the cookie expired
  # or was cleared, or they signed out in another tab and then clicked Like,
  # Comment or Save on a page that was still open. Rails' default answer is the
  # static 422 page, a dead end. Nothing is done with the request either way
  # (Devise has already dropped the session for it); send them to sign in.
  # A redirect is safe inside a turbo-frame: app/javascript/frame_missing.js
  # promotes it to a full-page visit.
  def session_expired
    return head(:unprocessable_content) unless request.format.html? || request.format.turbo_stream?

    redirect_to new_user_session_path, alert: I18n.t('devise.failure.timeout'), status: :see_other
  end

  # For turbo_stream requests a redirect would be followed inside whatever
  # turbo-frame submitted the form (native snapshots go stale often) and paint
  # "Content missing" — surface a flash instead and leave the page alone.
  def record_not_found
    respond_to do |format|
      format.turbo_stream do
        flash.now[:alert] = 'Record not found'
        render turbo_stream: turbo_stream.prepend('flash', partial: 'layouts/flash_messages'),
               status: :not_found
      end
      format.html { redirect_to spots_path, alert: 'Record not found' }
    end
  end

  # A block in either direction hides the pair's content from each other: a
  # permalink to a post, catch or spot owned by an angler on the other side of
  # a block answers exactly like a record that isn't there, so a block can't
  # be told apart from a deleted item. Admins keep full access (moderation).
  def hide_from_blocked!(owner_ids)
    return if current_user.admin?

    raise ActiveRecord::RecordNotFound if Array(owner_ids).intersect?(current_user.blocked_either_way_ids)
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
      format.html { redirect_back_or_to(feed_path, alert: message) }
    end
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: %i[agreed_to_terms birthdate])
  end
end
