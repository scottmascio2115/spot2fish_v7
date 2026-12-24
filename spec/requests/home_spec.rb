# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Home', type: :request do
  describe 'GET /' do
    it 'renders the landing page for a guest' do
      get root_path
      expect(response).to have_http_status(:ok)
    end

    it 'calls out the social/community features' do
      get root_path

      expect(response.body).to include('a fishing crew')
      expect(response.body).to include('Follow your crew')
      expect(response.body).to include('Discover spots')
    end

    it 'renders for a signed-in user' do
      sign_in create(:user)
      get root_path
      expect(response).to have_http_status(:ok)
    end

    it 'links to the iOS App Store on the web' do
      get root_path

      expect(response.body).to include(AppStore::URL)
      expect(response.body).to include('Download on the App Store')
    end

    it 'hides the App Store link inside the native app' do
      native_ua = 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone'
      get root_path, headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(AppStore::URL)
    end

    it 'embeds the public spots map in teaser mode' do
      get root_path

      expect(response.body).to include('Real spots, on a real map')
      expect(response.body).to include('data-controller="us-map"')
      expect(response.body).to include(%(data-us-map-url-value="#{public_spots_map_data_path}"))
      expect(response.body).to include('data-us-map-teaser-value="true"')
      expect(response.body).to include(public_spots_map_path)
    end

    it "embeds the demo video from YouTube's no-cookie address" do
      get root_path

      frames = response.parsed_body.css('iframe').pluck('src')
      expect(frames).to eq(['https://www.youtube-nocookie.com/embed/VKieO1LZz6w?autoplay=0'])
    end

    it 'remembers a known ref for the sign-up that may follow, without changing the page' do
      get root_path(ref: 'catch_share')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('data-controller="auth-toggle"')
      expect(session[:signup_ref]).to eq('catch_share')
    end

    it 'renders for an unknown ref and remembers nothing' do
      get root_path(ref: 'newsletter')

      expect(response).to have_http_status(:ok)
      expect(session[:signup_ref]).to be_nil
    end

    it 'keeps the remembered ref when the visitor comes back without one' do
      get root_path(ref: 'catch_share')
      get root_path

      expect(session[:signup_ref]).to eq('catch_share')
    end

    # Runtime env (S2F-125): layouts/_meta reads ENV['GOOGLE_SITE_VERIFICATION'].
    it 'renders the google-site-verification meta tag only when GOOGLE_SITE_VERIFICATION is set' do
      allow(ENV).to receive(:[]).and_call_original
      verification_tags = lambda do |value|
        allow(ENV).to receive(:[]).with('GOOGLE_SITE_VERIFICATION').and_return(value)
        get root_path
        expect(response).to have_http_status(:ok)
        response.parsed_body.css('meta[name="google-site-verification"]')
      end

      set = verification_tags.call('test-verification-token')
      expect(set.size).to eq(1)
      expect(set.first['content']).to eq('test-verification-token')

      expect(verification_tags.call(nil)).to be_empty
      expect(verification_tags.call('')).to be_empty
    end
  end

  describe 'static pages' do
    it 'renders the terms and conditions' do
      get '/terms-and-conditions'
      expect(response).to have_http_status(:ok)
    end

    it 'renders the privacy policy' do
      get '/privacy-policy'
      expect(response).to have_http_status(:ok)
    end

    # Uploads are GPS-scrubbed on arrival (UploadedImage, PhotoLocationScrubber),
    # so the policy says so instead of asking anglers to strip it themselves.
    it 'says the app removes GPS location from uploaded photos' do
      get '/privacy-policy'
      expect(response.body).to include('removes the GPS location from its metadata')
      expect(response.body).not_to include('You are responsible for removing any metadata')
    end

    it 'renders the unsubscribe page' do
      get '/email_enroll'
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'POST /email (unsubscribe)' do
    context 'when the email belongs to an existing user' do
      let!(:user) { create(:user, email: 'angler@example.com', email_enrolled: true) }

      it 'unsubscribes the user and redirects home' do
        post '/email', params: { email: 'angler@example.com' }

        expect(response).to redirect_to(root_path)
        expect(user.reload.email_enrolled).to be(false)
      end
    end

    context 'when the email is not a known user' do
      it 'creates an unsubscribed email prospect' do
        expect do
          post '/email', params: { email: 'stranger@example.com' }
        end.to change(EmailProspect, :count).by(1)

        expect(EmailProspect.last).to have_attributes(email: 'stranger@example.com', email_enrolled: false)
        expect(response).to redirect_to(root_path)
      end
    end
  end
end
