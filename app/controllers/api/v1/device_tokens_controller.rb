# frozen_string_literal: true

module Api
  module V1
    # Registers/unregisters APNs device tokens for the signed-in user. Called
    # by the iOS shell's bridge--push-token controller via fetch from the
    # webview, so the session cookie and CSRF meta token apply as usual.
    class DeviceTokensController < ApplicationController
      def create
        device_token = DeviceToken.find_or_initialize_by(token: params.require(:token))
        # A refused token (e.g. longer than DeviceToken::MAX_TOKEN_LENGTH) is an
        # answer, not an error: 422, nothing saved, the session left as it was.
        unless device_token.update(user: current_user, platform: 'ios', last_seen_at: Time.current)
          return head :unprocessable_content
        end

        # Remembered so that signing out on this device stops its pushes
        # (Users::SessionsController#forget_push_device).
        session[:push_device_token_id] = device_token.id
        head :no_content
      end

      def destroy
        current_user.device_tokens.find_by!(token: params[:id]).destroy
        head :no_content
      end
    end
  end
end
