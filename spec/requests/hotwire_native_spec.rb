# frozen_string_literal: true

require 'rails_helper'

# Hotwire Native (iOS shell) support: requests whose user agent contains
# "Turbo Native" get the :app variant — a layout without the web nav chrome —
# plus the public path-configuration endpoint and the More-tab menu page.
RSpec.describe 'Hotwire Native support', type: :request do
  let(:user) { create(:user) }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

  before { sign_in user }

  describe 'app variant layout' do
    it 'omits the web nav bar but ships the first-run onboarding tour for native user agents' do
      get feed_path, headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/<body[^>]*class="[^"]*\bhotwire-native\b/)
      # No web nav chrome in the app variant (native tabs replace it)...
      expect(response.body).not_to include('class="m3-app-bar"')
      # ...but the onboarding tour now runs in-app; its nav-chrome steps auto-skip.
      expect(response.body).to include('Abraham.tours["skipper_intro"]')
    end

    it 'keeps the web nav bar for browser user agents' do
      get feed_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('m3-app-bar')
      expect(response.body).not_to match(/<body[^>]*class="[^"]*\bhotwire-native\b/)
    end

    # Runtime env (S2F-125): application.html+app.erb reads ENV['GOOGLE_KEY'];
    # google_maps_needed? keeps the tag off /spots in the app.
    it "puts GOOGLE_KEY into the native layout's Maps tag on the public-spots feed and skips it on /spots" do
      create(:spot, users: [user], name: 'Native Maps Lake')
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with('GOOGLE_KEY').and_return('test-maps-key')
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:GOOGLE_KEY).and_return('test-credential-maps-key')
      maps_tags = lambda do |path|
        get path, headers: { 'User-Agent' => native_ua }
        expect(response).to have_http_status(:ok)
        expect(response.body).to match(/<body[^>]*class="[^"]*\bhotwire-native\b/)
        response.parsed_body.css('script[src*="maps.googleapis.com"]')
      end

      feed_tags = maps_tags.call(feed_path(type: 'public_spots'))
      expect(feed_tags.size).to eq(1)
      expect(feed_tags.first['src']).to include('key=test-maps-key&')

      expect(maps_tags.call(spots_path)).to be_empty

      # S2F-139: a blank variable counts as unset and falls back to the credential.
      allow(ENV).to receive(:[]).with('GOOGLE_KEY').and_return('')
      blank_tags = maps_tags.call(feed_path(type: 'public_spots'))
      expect(blank_tags.size).to eq(1)
      expect(blank_tags.first['src']).to include('key=test-credential-maps-key&')
    end
  end

  describe 'public pages in the app variant' do
    before { sign_out user }

    it 'drops the marketing topbar and footer for native user agents' do
      get public_spots_path, headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/<body[^>]*class="[^"]*\bhotwire-native\b/)
      expect(response.body).to include('bridge--session')
      expect(response.body).not_to include('m3-public-nav')
      expect(response.body).not_to include('m3-public-footer')
    end

    it 'covers marketing pages like the FAQ' do
      get faq_path, headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('m3-public-nav')
    end

    it 'keeps the marketing chrome on the web' do
      get public_spots_path

      expect(response.body).to include('m3-public-nav')
      expect(response.body).to include('m3-public-footer')
    end

    it 'renders the public 404 without web chrome for native user agents' do
      get '/fishing-spots/no-such-slug', headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('m3-public-nav')
    end
  end

  describe 'native sign-up failure' do
    before { sign_out user }

    def sign_up_params
      {
        user: {
          email: 'angler@example.com',
          password: 'password',
          password_confirmation: 'different',
          agreed_to_terms: '1',
          birthdate: 20.years.ago.to_date.to_s
        }
      }
    end

    it 're-renders the standalone Devise form inside the modal, not the landing page' do
      post user_registration_path, params: sign_up_params, headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('match Password')
      expect(response.body).to match(/<body[^>]*class="[^"]*\bhotwire-native\b/)
      # The marketing landing page must not paint inside the native modal.
      expect(response.body).not_to include('data-controller="auth-toggle"')
    end
  end

  describe 'EULA gate' do
    # Acceptance is validated on create, so flip the column after the fact to
    # model a user whose agreement was revoked (e.g. new terms version).
    let(:user) { create(:user).tap { |u| u.update_column(:agreed_to_terms, false) } }

    it 'sends native users to the sign-in screen' do
      get feed_path, headers: { 'User-Agent' => native_ua }

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'sends web users to the marketing root' do
      get feed_path

      expect(response).to redirect_to('/')
    end
  end

  describe 'GET /configurations/ios_v1' do
    it 'serves the path configuration without authentication' do
      sign_out user

      get '/configurations/ios_v1'

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/json')
      rules = response.parsed_body.fetch('rules')
      expect(rules).to be_an(Array)
      modal_patterns = rules.flat_map do |rule|
        rule['patterns'] if rule.dig('properties', 'context') == 'modal'
      end.compact
      expect(modal_patterns).to include('/spots/new$')
    end

    # The shell falls back to its bundled copy when it starts offline; the two
    # must say the same thing (docs/engineering_principles.md).
    it 'matches the copy bundled in the iOS app' do
      get '/configurations/ios_v1'

      bundled = Rails.root.join('ios/Spot2fish/Spot2fish/Resources/path-configuration.json').read
      expect(response.parsed_body).to eq(JSON.parse(bundled))
    end

    it 'disables pull-to-refresh on the public spots map so map drag wins' do
      get '/configurations/ios_v1'

      map_rule = response.parsed_body.fetch('rules').find { |rule| rule['patterns'] == ['^/fishing-spots/map$'] }
      expect(map_rule).to be_present
      expect(map_rule.dig('properties', 'pull_to_refresh_enabled')).to be(false)
    end
  end

  describe 'native session behavior' do
    it 'forces remember_me on the app-variant sign-in form' do
      sign_out user

      get new_user_session_path, headers: { 'User-Agent' => native_ua }

      field = response.body[/<input[^>]*name="user\[remember_me\]"[^>]*>/]
      expect(field).to include('type="hidden"').and include('value="1"')
      expect(response.body).not_to match(/<md-checkbox[^>]*name="user\[remember_me\]"/)
    end

    it 'keeps the remember_me checkbox on the web sign-in form' do
      sign_out user

      get new_user_session_path

      expect(response.body).to match(/<md-checkbox[^>]*name="user\[remember_me\]"/)
    end

    it 'returns to the sign-in screen after native sign-out' do
      delete destroy_user_session_path, headers: { 'User-Agent' => native_ua }

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'session persistence across app cold starts' do
    before { sign_out user }

    def native_sign_in
      post user_session_path,
           params: { user: { email: user.email, password: 'password', remember_me: '1' } },
           headers: { 'User-Agent' => native_ua }
    end

    # WKWebView drops session-scoped cookies when the app is killed; only
    # cookies with an explicit expiry (the remember token) survive.
    def simulate_cold_start
      session_key = Rails.application.config.session_options[:key]
      expect(cookies[session_key]).to be_present
      cookies.delete(session_key)
    end

    it 'keeps the user signed in after the app is killed and relaunched' do
      native_sign_in
      expect(cookies['remember_user_token']).to be_present

      simulate_cold_start
      get feed_path, headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
    end

    it 'invalidates the remember token server-side on explicit sign-out' do
      native_sign_in
      remember_token = cookies['remember_user_token']
      expect(remember_token).to be_present

      delete destroy_user_session_path, headers: { 'User-Agent' => native_ua }

      # Even if a stale copy of the cookie survived on-device, it must no
      # longer authenticate after an explicit sign-out.
      simulate_cold_start
      cookies['remember_user_token'] = remember_token
      get feed_path, headers: { 'User-Agent' => native_ua }

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'remembers long enough that only explicit sign-out ends the session' do
      expect(Devise.remember_for).to be >= 1.year
      expect(Devise.extend_remember_period).to be(true)
      expect(Devise.expire_all_remember_me_on_sign_out).to be(true)
    end
  end

  describe 'native login CSRF carve-out' do
    # The shell's parallel tab loads race session cookies at launch, so the
    # sign-in form's CSRF token is unreliable in the app; the POST skips
    # verification for native UAs only.
    around do |example|
      original = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      example.run
    ensure
      ActionController::Base.allow_forgery_protection = original
    end

    before { sign_out user }

    it 'accepts a native sign-in POST without a CSRF token' do
      post user_session_path,
           params: { user: { email: user.email, password: 'password' } },
           headers: { 'User-Agent' => native_ua }

      expect(response).to redirect_to(feed_path)
    end

    it 'still rejects web sign-in POSTs without a CSRF token' do
      post user_session_path, params: { user: { email: user.email, password: 'password' } }

      # InvalidAuthenticityToken: nothing is done with the request, and the
      # visitor is sent back to sign in (ApplicationController#session_expired).
      expect(response).to redirect_to(new_user_session_path)

      get feed_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'native modal form pages' do
    it 'renders the new-spot page without a turbo frame so the recede happens at page level' do
      get new_spot_path, headers: { 'User-Agent' => native_ua }

      expect(response.body).not_to include('<turbo-frame')
      expect(response.body).to include('Pick location on map')
      expect(response.body).not_to include('pac-input')
    end

    it 'links New Spot as a page visit (no frame target) for the native app' do
      get spots_path, headers: { 'User-Agent' => native_ua }

      expect(response.body).not_to include('data-turbo-frame="new_spot"')
    end

    it 'keeps the inline frame flow on web' do
      get spots_path

      expect(response.body).to include('data-turbo-frame="new_spot"')

      get new_spot_path

      expect(response.body).to include('<turbo-frame id="new_spot"')
      expect(response.body).to include('pac-input')
    end
  end

  describe 'native modal form submissions' do
    it 'refreshes after creating a spot so the iOS shell dismisses the modal and reloads the list' do
      post spots_path,
           params: { spot: { name: 'Secret Cove', lat: '26.7', long: '-82.2', visibility: 'private_spot' } },
           headers: { 'User-Agent' => native_ua }

      expect(response.headers['Location']).to include('refresh_historical_location')
      expect(Spot.exists?(name: 'Secret Cove')).to be(true)
    end

    it 'refreshes after destroying a spot so the shell reloads the stale list' do
      spot = create(:spot)
      user.spots << spot

      delete spot_path(spot), headers: { 'User-Agent' => native_ua }

      expect(response.headers['Location']).to include('refresh_historical_location')
      expect(Spot.exists?(spot.id)).to be(false)
    end

    it 'keeps the turbo_stream response for web spot creation' do
      post spots_path,
           params: { spot: { name: 'Web Cove', lat: '26.7', long: '-82.2', visibility: 'private_spot' } },
           headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }

      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
    end
  end

  describe 'GET /menu' do
    it 'lists the More-tab destinations with a sign-out control' do
      get menu_path, headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(catches_path, trophies_path, trips_path, profiles_path, edit_my_profile_path)
      # Account settings surfaces the in-app account-deletion path (App Store 5.1.1(v)).
      expect(response.body).to include(edit_user_registration_path)
      expect(response.body).to include('Sign Out')
      expect(response.body).not_to include('shield_person')
    end

    it 'includes the admin link for admins' do
      sign_out user
      sign_in create(:user, admin: true)

      get menu_path, headers: { 'User-Agent' => native_ua }

      expect(response.body).to include('shield_person')
    end

    it 'requires authentication' do
      sign_out user

      get menu_path

      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
