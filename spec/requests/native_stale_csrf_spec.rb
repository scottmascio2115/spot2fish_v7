# frozen_string_literal: true

require 'rails_helper'

# Signed-in forms in the iOS shell after a cold start. WKWebView drops the
# session cookie when the app is killed; on relaunch the shell loads all five
# tabs at once, each request signs the angler back in from the remember-me
# cookie and starts its own session with its own CSRF token, and only the
# last Set-Cookie survives. A page from any other tab then carries a token the
# surviving session never issued, so its Like, Comment or Save would be
# refused as an expired session. Native requests the webview sends from our
# own pages (Origin or Sec-Fetch-Site says same origin) are accepted instead.
RSpec.describe 'Native forms with a token from a lost session', type: :request do
  let(:user) { create(:user) }
  let(:post_record) { create(:post) }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:origin) { 'http://www.example.com' }

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  def session_key = Rails.application.config.session_options[:key]

  RSpec::Matchers.define_negated_matcher :not_eq, :eq

  def csrf_token_from(body)
    body[/<meta name="csrf-token" content="([^"]+)"/, 1]
  end

  def native_sign_in(headers)
    post user_session_path,
         params: { user: { email: user.email, password: 'password', remember_me: '1' } },
         headers: headers
  end

  # A tab load with no session cookie: it signs in from remember-me and
  # starts a session (and CSRF token) of its own. Returns that token.
  def cold_tab_load(headers)
    cookies.delete(session_key)
    get feed_path, headers: headers
    csrf_token_from(response.body)
  end

  # Two tabs load in parallel after a cold start; the second tab's session
  # wins the cookie race. Returns the first (losing) tab's token.
  def race_two_tab_loads(headers)
    native_sign_in(headers)
    losing_token = cold_tab_load(headers)
    expect(cold_tab_load(headers)).to be_present.and(not_eq(losing_token))
    losing_token
  end

  def like(token, headers)
    post likes_path, params: { likeable_type: 'Post', likeable_id: post_record.id, authenticity_token: token },
                     headers: headers
  end

  it 'accepts a native same-origin form whose token came from the losing tab' do
    native = { 'User-Agent' => native_ua }
    token = race_two_tab_loads(native)

    expect { like(token, native.merge('Origin' => origin)) }.to change(Like, :count).by(1)
  end

  it 'accepts one marked same-origin by Sec-Fetch-Site when Origin is absent' do
    native = { 'User-Agent' => native_ua }
    token = race_two_tab_loads(native)

    expect { like(token, native.merge('Sec-Fetch-Site' => 'same-origin')) }.to change(Like, :count).by(1)
  end

  it 'refuses a native request from another origin' do
    native = { 'User-Agent' => native_ua }
    token = race_two_tab_loads(native)

    expect { like(token, native.merge('Origin' => 'https://evil.example')) }.not_to change(Like, :count)
    expect { like(token, native.merge('Sec-Fetch-Site' => 'cross-site')) }.not_to change(Like, :count)
    # An opaque origin (sandboxed frame, data: URL) is never ours.
    expect { like(token, native.merge('Origin' => 'null')) }.not_to change(Like, :count)
  end

  it 'refuses a native request that says nothing about its origin' do
    native = { 'User-Agent' => native_ua }
    token = race_two_tab_loads(native)

    expect { like(token, native) }.not_to change(Like, :count)
  end

  it 'still refuses a web request with a stale token, same origin or not' do
    sign_in user

    expect { like('stale-token', 'Origin' => origin, 'Sec-Fetch-Site' => 'same-origin') }.not_to change(Like, :count)
  end
end
