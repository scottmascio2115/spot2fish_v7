# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::DeviceTokens', type: :request do
  include ActiveSupport::Testing::TimeHelpers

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

    # params.require treats a missing, empty or whitespace-only value as
    # missing; ParameterMissing is rendered as 400 (show_exceptions :rescuable).
    it 'refuses a request with no token' do
      expect do
        post api_v1_device_tokens_path, params: {}
      end.not_to change(DeviceToken, :count)

      expect(response).to have_http_status(:bad_request)
      expect(session[:push_device_token_id]).to be_nil
    end

    it 'refuses a blank token' do
      expect do
        post api_v1_device_tokens_path, params: { token: '' }
      end.not_to change(DeviceToken, :count)

      expect(response).to have_http_status(:bad_request)
      expect(session[:push_device_token_id]).to be_nil
    end

    it 'refuses a whitespace-only token' do
      expect do
        post api_v1_device_tokens_path, params: { token: '   ' }
      end.not_to change(DeviceToken, :count)

      expect(response).to have_http_status(:bad_request)
      expect(session[:push_device_token_id]).to be_nil
    end

    # S2F-141: a token longer than DeviceToken::MAX_TOKEN_LENGTH (200, the hex
    # form of APNs' 100-byte maximum) is a handled 422, not an exception.
    describe 'with a token longer than 200 characters' do
      let(:overlong) { 'a' * 1000 }

      before { allow(Sentry).to receive(:capture_exception) }

      def expect_refused_quietly
        expect(response).to have_http_status(:unprocessable_content)
        expect(Sentry).not_to have_received(:capture_exception)
      end

      [['form params', {}], ['a JSON body', { as: :json }]].each do |label, options|
        it "refuses an overlong token without saving or remembering it (#{label})" do
          expect do
            post api_v1_device_tokens_path, params: { token: overlong }, **options
          end.not_to change(DeviceToken, :count)

          expect_refused_quietly
          expect(session[:push_device_token_id]).to be_nil
        end

        it "refuses an overlong token without saving or remembering it, keeping an earlier token (#{label})" do
          post api_v1_device_tokens_path, params: { token: 'abc123' }
          remembered = session[:push_device_token_id]

          expect do
            post api_v1_device_tokens_path, params: { token: overlong }, **options
          end.not_to change(DeviceToken, :count)

          expect_refused_quietly
          expect(session[:push_device_token_id]).to eq(remembered)
        end
      end
    end

    # QA (S2F-141): the boundary at the endpoint, not only in the model.
    it 'refuses a token of 201 characters with a 422' do
      expect do
        post api_v1_device_tokens_path, params: { token: 'f' * 201 }, as: :json
      end.not_to change(DeviceToken, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(session[:push_device_token_id]).to be_nil
    end

    # QA (S2F-141): rows stored before the cap are left alone (card design
    # decision); re-posting one must not hand it to the poster.
    describe 'with an overlong token stored before the cap' do
      let(:other) { create(:user) }
      let!(:legacy) do
        create(:device_token, user: other, token: 'b' * 64, last_seen_at: Time.zone.local(2026, 1, 2, 3, 4, 5))
          .tap { |row| row.update_column(:token, 'b' * 300) }
      end

      it 'refuses to re-register it to someone else and leaves the row as it was' do
        expect do
          post api_v1_device_tokens_path, params: { token: 'b' * 300 }, as: :json
        end.not_to change(DeviceToken, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(legacy.reload).to have_attributes(user: other, last_seen_at: Time.zone.local(2026, 1, 2, 3, 4, 5))
        expect(session[:push_device_token_id]).to be_nil
      end

      it 'can still be removed by its owner' do
        sign_in other

        delete api_v1_device_token_path('b' * 300)

        expect(response).to have_http_status(:no_content)
        expect(DeviceToken.exists?(legacy.id)).to be(false)
      end
    end

    it 'stores a token of exactly 200 characters' do
      longest = 'f' * 200

      expect do
        post api_v1_device_tokens_path, params: { token: longest }
      end.to change(user.device_tokens, :count).by(1)

      expect(response).to have_http_status(:no_content)
      stored = user.device_tokens.sole
      expect(stored).to have_attributes(token: longest, platform: 'ios')
      expect(session[:push_device_token_id]).to eq(stored.id)
    end

    it 'leaves existing tokens alone when a blank token is refused' do
      freeze_time do
        seen_at = 3.days.ago
        existing = create(:device_token, user: user, token: 'abc123', last_seen_at: seen_at)

        expect do
          post api_v1_device_tokens_path, params: { token: '' }
        end.not_to change(DeviceToken, :count)

        expect(response).to have_http_status(:bad_request)
        expect(existing.reload).to have_attributes(user: user, token: 'abc123', last_seen_at: seen_at)
      end
    end
  end

  # QA (S2F-133): the iOS bridge posts JSON (bridge/push_token_controller.js),
  # not form params, so the refusals are checked on that path too.
  describe 'POST /api/v1/device_tokens as JSON, the way the iOS bridge sends it' do
    it 'registers a token sent as a JSON body' do
      post api_v1_device_tokens_path, params: { token: 'json-token' }, as: :json

      expect(response).to have_http_status(:no_content)
      expect(user.device_tokens.sole).to have_attributes(token: 'json-token', platform: 'ios')
    end

    [
      ['missing', {}],
      ['null', { token: nil }],
      ['empty', { token: '' }],
      ['whitespace-only', { token: " \t\n " }]
    ].each do |label, body|
      it "refuses a #{label} token in a JSON body without saving or remembering anything" do
        expect do
          post api_v1_device_tokens_path, params: body, as: :json
        end.not_to change(DeviceToken, :count)

        expect(response).to have_http_status(:bad_request)
        expect(session[:push_device_token_id]).to be_nil
      end
    end
  end

  describe 'a refused token after one was already registered on this device' do
    it 'keeps the remembered token id in the session so sign-out still stops its pushes' do
      post api_v1_device_tokens_path, params: { token: 'abc123' }
      remembered = session[:push_device_token_id]
      expect(remembered).to eq(DeviceToken.find_by!(token: 'abc123').id)

      expect do
        post api_v1_device_tokens_path, params: { token: '   ' }
      end.not_to change(DeviceToken, :count)

      expect(response).to have_http_status(:bad_request)
      expect(session[:push_device_token_id]).to eq(remembered)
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

    it 'answers an unknown token on delete with the not-found redirect' do
      create(:device_token, user: user, token: 'abc123')

      expect do
        delete api_v1_device_token_path('no-such-token')
      end.not_to change(DeviceToken, :count)

      # ApplicationController#record_not_found redirects HTML requests to spots.
      expect(response).to have_http_status(:found)
      expect(response).to redirect_to(spots_path)
      expect(DeviceToken.exists?(token: 'abc123')).to be(true)
    end
  end
end
