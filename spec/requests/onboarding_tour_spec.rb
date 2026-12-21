# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Onboarding tour', type: :request do
  let(:user) { create(:user) }

  describe 'rendering the tour into the feed' do
    context 'when signed in and the tour is enabled' do
      before { sign_in user }

      it 'injects the Skipper intro tour script' do
        get feed_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Abraham.tours["skipper_intro"]')
        expect(response.body).to include('new Shepherd.Tour')
        expect(response.body).to include('Welcome aboard!')
        expect(response.body).to include('Mark a spot in one tap')
      end

      it 'queues the tour to auto-start when the angler has not completed it' do
        get feed_path
        expect(response.body).to include('Abraham.incompleteTours.push("skipper_intro")')
      end

      # abraham.js is not turbo-tracked, so a Turbo visit from a layout without it
      # runs this script before the runtime has loaded (S2F-136): everything it
      # does sits behind one check, so it skips the tour instead of throwing.
      it 'runs the whole tour script only once the tour runtime is loaded' do
        get feed_path

        script = Nokogiri::HTML(response.body).css('body script').map(&:text)
                         .find { |text| text.include?('Abraham.tours["skipper_intro"]') }
        body = script.strip
        expect(body).to start_with('if (window.Abraham && window.Shepherd) {')
        expect(body).to end_with('}')
        expect(body.scan(/^if \(window\.Abraham && window\.Shepherd\) \{$/).size).to eq(1)
      end

      it 'also renders the tour in the native app variant for first-run installers' do
        get feed_path, headers: { 'User-Agent' => 'Turbo Native iOS' }

        # The :app variant drops the web nav chrome (the header element)...
        expect(response.body).not_to include('class="m3-app-bar"')
        # ...but now still ships the onboarding tour runtime + script.
        expect(response.body).to include('Abraham.tours["skipper_intro"]')
      end

      # The production smoke suite (e2e/) signs in as this account and must stay
      # read-only: the tour's overlay would intercept its clicks, and finishing
      # the tour writes an AbrahamHistory row.
      it 'renders no tour at all for the automated smoke-test account' do
        sign_in create(:user, :smoke_test)

        get feed_path

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('Abraham.tours')
        expect(response.body).not_to include('new Shepherd.Tour')

        get feed_path, headers: { 'User-Agent' => 'Turbo Native iOS' }
        expect(response.body).not_to include('Abraham.tours')
      end

      it 'defines but does not auto-start the tour once it has been completed' do
        AbrahamHistory.create!(creator_id: user.id, controller_name: 'feed',
                               action_name: 'index', tour_name: 'skipper_intro')

        get feed_path

        # The tour is still defined (so a manual replay could start it)...
        expect(response.body).to include('Abraham.tours["skipper_intro"]')
        # ...but it is no longer queued for auto-start.
        expect(response.body).not_to include('Abraham.incompleteTours.push("skipper_intro")')
      end
    end

    it 'omits the tour when the master switch is off' do
      sign_in user
      original = Rails.configuration.x.onboarding_tour_enabled
      Rails.configuration.x.onboarding_tour_enabled = false

      get feed_path

      expect(response.body).not_to include('Abraham.tours["skipper_intro"]')
    ensure
      Rails.configuration.x.onboarding_tour_enabled = original
    end

    it 'is not rendered for guests' do
      # The landing page uses the same application layout but has no signed-in user.
      get root_path
      expect(response.body).not_to include('Abraham.tours[')
    end
  end

  describe 'POST /abraham_histories' do
    let(:params) do
      { controller_name: 'feed', action_name: 'index', tour_name: 'skipper_intro' }
    end

    it 'records completion for the signed-in angler' do
      sign_in user

      expect do
        post abraham_histories_path, params: params, as: :json
      end.to change(AbrahamHistory, :count).by(1)

      expect(response).to have_http_status(:created)
      history = AbrahamHistory.last
      expect(history).to have_attributes(
        creator_id: user.id,
        controller_name: 'feed',
        action_name: 'index',
        tour_name: 'skipper_intro'
      )
    end

    it 'rejects unauthenticated requests without recording anything' do
      expect do
        post abraham_histories_path, params: params, as: :json
      end.not_to change(AbrahamHistory, :count)

      expect(response).not_to have_http_status(:created)
    end
  end
end
