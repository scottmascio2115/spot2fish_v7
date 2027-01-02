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

    # The wording Scott approved for S2F-165, compared as a reader sees it: the
    # template wraps lines, so whitespace is collapsed.
    describe 'the privacy policy on shared catch links and sign-ups' do
      let(:shared_links) do
        'If you share one of your public catches, we create a link that anyone can open, including people ' \
          'without a Spot2fish account. The page behind the link shows the species, size, date and your ' \
          'display name, and the city and state only if the spot is public. It never shows the spot\'s name, ' \
          'coordinates or map. If the birth date on your account shows that you are under 18, you cannot ' \
          'create these links. The page and its link preview show the catch\'s photo only after the photo has ' \
          'passed an automated check. That applies to the shared page and its preview only: elsewhere in ' \
          'Spot2fish, photos appear without waiting for a check, as described in "How content is moderated" ' \
          'and "Images and Photos" below. The link stops working if you make the catch private, if it is ' \
          'reported and under review, or if it is deleted. Apps that already loaded a preview may keep their ' \
          'own copy.'
      end
      let(:signup_word) do
        'When you create an account, we may record one word for how you found us, such as a shared catch ' \
          'link. We do not store the address of the page you came from with your account, and we do not record ' \
          'this word when your browser sends a Do Not Track or Global Privacy Control signal. We keep this ' \
          'word with your account until the account is deleted.'
      end
      let(:google_analytics) do
        'We use Google Analytics to understand how people find and use Spot2fish. It sets cookies and ' \
          'receives the address of the page you came from. We do not load it when your browser sends a Do ' \
          'Not Track or Global Privacy Control signal.'
      end
      let(:policy) { response.parsed_body }

      before { get '/privacy-policy' }

      # The text of each paragraph under a heading, up to the next heading.
      def section(title)
        heading = policy.css('h4').find { |node| node.text.squish == title }
        paragraphs = []
        node = heading
        while (node = node.next_element) && node.name != 'h4'
          paragraphs << node.text.squish if node.name == 'p'
        end
        paragraphs.compact_blank
      end

      it 'privacy policy explains shared catch links' do
        expect(section('Information You Share Publicly or With Other Users').last).to eq(shared_links)
      end

      it 'privacy policy limits the photo check to shared pages' do
        expect(section('Information You Share Publicly or With Other Users').last)
          .to include('That applies to the shared page and its preview only')
        expect(section('How content is moderated').first).to start_with(
          'We do not proactively screen, pre-approve or review posts, photos, spots or other User Content ' \
          'before they appear.'
        )
        expect(section('Images and Photos').last)
          .to start_with('We do not proactively review images before they appear.')
      end

      it 'privacy policy states the age rule for shared links' do
        text = policy.text.squish
        expect(text).to include(
          'If the birth date on your account shows that you are under 18, you cannot create these links.'
        )
        expect(text).not_to include('Anglers aged 13 to 17 can create these links too.')
        expect(text).not_to include('You can create these links only if')
      end

      it 'privacy policy explains the signup source' do
        expect(section('Automatically Collected Information')[-2]).to eq(signup_word)
      end

      it 'privacy policy explains Google Analytics right after the signup source' do
        expect(section('Automatically Collected Information').last).to eq(google_analytics)
      end

      it 'privacy policy says which third parties a visit reaches' do
        expect(section('Does our site allow third-party behavioral tracking?')).to eq(
          ['We do not allow third-party advertising on Spot2fish. We use Google Analytics, described under ' \
           '"Automatically Collected Information" above. Embedded videos, maps and link preview images load ' \
           'from other companies, such as YouTube, Vimeo and Google Maps, which may receive your IP address ' \
           'and set their own cookies.']
        )
      end

      it 'privacy policy says cookies are also used through Google Analytics' do
        expect(section("Do we use 'cookies'?").first).to start_with(
          'We use cookies and similar technologies to operate the service, such as keeping you signed in, and, ' \
          'through Google Analytics, to see how people use it. You can choose to have your computer warn you'
        )
        expect(policy.text).not_to include('technologies that are necessary to operate the service')
      end

      it 'privacy policy lists Google Analytics among the service providers' do
        providers = policy.css('li').map { |item| item.text.squish }
        sentry = providers.index('Sentry, which we use for error monitoring and diagnostics; and')

        expect(providers[sentry - 1]).to eq('Google Analytics, which measures how people find and use Spot2fish;')
        expect(providers[sentry - 2]).to start_with('Our cloud file-storage provider')
        expect(providers[sentry + 1]).to start_with('Our email delivery provider')
      end

      it 'privacy policy says a catch keeps the time zone of the phone or computer' do
        expect(section('Automatically Collected Information')).to include(
          'When you log a catch, we save the time zone of your phone or computer with it, so its date and time ' \
          'show correctly. We never show that time zone to anyone else.'
        )
      end

      it 'privacy policy shows the new last edited date' do
        expect(policy.text.squish).to include('Last Edited on 2027-01-01')
        %w[2026-06-15 2026-12-23 2026-12-26].each { |old| expect(policy.text).not_to include(old) }
        expect(section('Contacting Us').last).to end_with('Last Edited on 2027-01-01')
      end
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
