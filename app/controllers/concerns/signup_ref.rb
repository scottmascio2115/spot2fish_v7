# frozen_string_literal: true

# Carries where a visitor came from (S2F-163), one word of
# User::SIGNUP_SOURCES, in the session from the page that brought them to the
# account they create. Only the word: never a referrer, a path, or who shared.
module SignupRef
  extend ActiveSupport::Concern

  private

  # Keeps a known word, the last one winning, and ignores anything else.
  # A browser asking not to be tracked is not (the privacy policy honours Do
  # Not Track and Global Privacy Control; same test as BlogController).
  def remember_signup_ref(value)
    return if request.headers['DNT'] == '1' || request.headers['Sec-GPC'] == '1'

    session[:signup_ref] = value if User::SIGNUP_SOURCES.include?(value)
  end

  # The remembered word, left in place. Checked again because a session can
  # outlive the release that wrote it, and a word this one does not know would
  # fail the User validation and refuse the sign-up.
  def signup_ref
    session[:signup_ref].presence_in(User::SIGNUP_SOURCES)
  end

  # The remembered word, used up.
  def take_signup_ref
    signup_ref.tap { session.delete(:signup_ref) }
  end
end
