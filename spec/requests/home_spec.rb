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

    it 'embeds the public spots map in teaser mode' do
      get root_path

      expect(response.body).to include('Real spots, on a real map')
      expect(response.body).to include('data-controller="us-map"')
      expect(response.body).to include(%(data-us-map-url-value="#{public_spots_map_data_path}"))
      expect(response.body).to include('data-us-map-teaser-value="true"')
      expect(response.body).to include(public_spots_map_path)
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
