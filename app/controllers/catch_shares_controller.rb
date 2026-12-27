# frozen_string_literal: true

# The page behind a shared catch link, /c/<token> (S2F-160): no sign-in, one
# public catch. CatchShare holds every rule; anything it refuses is one 404.
class CatchSharesController < BasePublicController
  include SignupRef

  # A closed link, or a photo that changed under the request: its file is gone,
  # ScrubPhotoLocationJob has rewritten the file but not yet its checksum, or its
  # record was deleted while the rendition was being made.
  NO_PHOTO_ERRORS = [ActiveRecord::RecordNotFound, ActiveStorage::FileNotFoundError,
                     ActiveStorage::IntegrityError, ActiveRecord::InvalidForeignKey].freeze
  private_constant :NO_PHOTO_ERRORS

  # A token that is not valid UTF-8 is one more bad link (404), not a 400.
  param_encoding :show, :token, Encoding::ASCII_8BIT
  param_encoding :photo, :token, Encoding::ASCII_8BIT

  before_action :keep_out_of_indexes_and_caches

  def show
    @share = CatchShare.find!(params[:token], viewer: current_user)
    remember_signup_ref('catch_share') unless user_signed_in?
  end

  # The bytes themselves, never a redirect: a storage URL is permanent, so it
  # would outlive the link, and it carries the uploaded file's name.
  def photo
    jpeg = CatchShare.find!(params[:token], viewer: current_user).photo_jpeg
    return head(:not_found) if jpeg.nil?

    send_data jpeg, type: 'image/jpeg', disposition: 'inline', filename: 'catch.jpg'
  rescue MiniMagick::Error => e
    # Screening decoded this file, so more likely a timeout or a full disk. The
    # class only: the message holds the command line.
    Rails.logger.warn("[catch_share] photo not readable: #{e.class}")
    head :not_found
  rescue *NO_PHOTO_ERRORS
    head :not_found
  end

  private

  # Before the lookup, so the 404 carries the headers too.
  #
  # strict-origin, not no-referrer: a policy of no-referrer survives a Turbo
  # visit to the landing page, whose sign-up form would then post
  # `Origin: null` and be refused.
  def keep_out_of_indexes_and_caches
    request.format = :html # there is no other version, whatever was asked for
    response.headers['X-Robots-Tag'] = 'noindex, noarchive'
    response.headers['Cache-Control'] = 'private, no-store'
    response.headers['Referrer-Policy'] = 'strict-origin'
  end

  # errors/not_found, without the analytics tag: a dead link's token works
  # again if the catch is made public again.
  def render_public_not_found
    render 'catch_shares/not_found', status: :not_found, layout: 'public'
  end
end
