# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::DeviceTokens', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  describe 'POST /api/v1/device_tokens' do
    it 'registers a token for the signed-in user' do
      expect do
        post api_v1_device_tokens_path, params: { token: 'abc123' }
      end.to change(user.device_tokens, :count).by(1)

      expect(response).to have_http_status(:no_content)
      expect(user.device_tokens.last).to have_attributes(token: 'abc123', platform: 'ios')
      expect(user.device_tokens.last.last_seen_at).to be_present
    end

    it 'is idempotent for the same token' do
      post api_v1_device_tokens_path, params: { token: 'abc123' }

      expect do
        post api_v1_device_tokens_path, params: { token: 'abc123' }
      end.not_to change(DeviceToken, :count)

      expect(response).to have_http_status(:no_content)
    end

    it 'reassigns a token when a different user signs in on the same device' do
      other = create(:user)
      create(:device_token, user: other, token: 'abc123')

      post api_v1_device_tokens_path, params: { token: 'abc123' }

      expect(DeviceToken.find_by(token: 'abc123').user).to eq(user)
      expect(other.device_tokens.count).to eq(0)
    end

    it 'requires authentication' do
      sign_out user

      post api_v1_device_tokens_path, params: { token: 'abc123' }

      expect(response).to redirect_to(new_user_session_path)
      expect(DeviceToken.count).to eq(0)
    end
  end

  describe 'DELETE /api/v1/device_tokens/:id' do
    it 'removes the given token for the signed-in user' do
      create(:device_token, user: user, token: 'abc123')

      delete api_v1_device_token_path('abc123')

      expect(response).to have_http_status(:no_content)
      expect(DeviceToken.exists?(token: 'abc123')).to be(false)
    end

    it "cannot remove another user's token" do
      create(:device_token, user: create(:user), token: 'abc123')

      delete api_v1_device_token_path('abc123')

      # ApplicationController rescues RecordNotFound with a redirect.
      expect(response).to have_http_status(:found)
      expect(DeviceToken.exists?(token: 'abc123')).to be(true)
    end
  end
end
