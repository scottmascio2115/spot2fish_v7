# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'User sign-in Turnstile gate', type: :request do
  let!(:user) { create(:user, email: 'angler@example.com', password: 'password') }

  def login_params
    { user: { email: 'angler@example.com', password: 'password' } }
  end

  it 'signs the user in when Turnstile passes (fail-open without keys)' do
    post user_session_path, params: login_params

    expect(response).to redirect_to(feed_path)

    # Follow-up request confirms the session is authenticated.
    get feed_path
    expect(response).to have_http_status(:ok)
  end

  it 'rejects sign-in without authenticating when Turnstile fails' do
    allow(TurnstileVerifier).to receive(:verify).and_return(false)

    post user_session_path, params: login_params

    expect(response).to redirect_to(root_path(auth: 'login'))
    expect(flash[:alert]).to include('verification challenge')

    # Still anonymous: a protected page bounces to the sign-in page (plain
    # unauthenticated access falls through to Devise's default, not the
    # landing-page recall used for failed credentials).
    get feed_path
    expect(response).to redirect_to(new_user_session_path)
  end

  # The filter is declared `only: :create` on Devise's inherited action (the
  # Rails/LexicallyScopedActionFilter disable says why). It must gate that
  # action and no other: a failing challenge never blocks the sign-in page or
  # signing out, and neither of them calls Cloudflare.
  it 'checks Turnstile on create only, never on the sign-in page or on sign-out' do
    allow(TurnstileVerifier).to receive(:verify).and_return(false)

    get new_user_session_path
    expect(response).to have_http_status(:ok)

    sign_in user
    delete destroy_user_session_path
    expect(response).to have_http_status(:see_other)
    get feed_path
    expect(response).to redirect_to(new_user_session_path)

    expect(TurnstileVerifier).not_to have_received(:verify)
  end
end
