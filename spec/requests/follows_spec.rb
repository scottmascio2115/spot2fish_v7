# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Follows', type: :request do
  let(:user)   { create(:user) }
  let(:target) { create(:user) }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      post follow_profile_path(target)
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    describe 'POST /profiles/:id/follow' do
      it 'follows the target' do
        expect { post follow_profile_path(target) }
          .to change { user.following.count }.by(1)
      end

      it 'is idempotent on repeated follows' do
        post follow_profile_path(target)
        expect { post follow_profile_path(target) }.not_to change(Follow, :count)
      end

      it 'responds with a turbo stream that swaps the follow button' do
        post follow_profile_path(target), headers: { 'Accept' => 'text/vnd.turbo-stream.html' }

        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include("follow_button_#{target.id}")
        expect(response.body).to include('Following')
      end

      it 'redirects back for a plain HTML request' do
        post follow_profile_path(target), headers: { 'Referer' => profile_path(target) }
        expect(response).to redirect_to(profile_path(target))
      end
    end

    describe 'DELETE /profiles/:id/follow' do
      it 'unfollows the target' do
        user.follow(target)

        expect { delete unfollow_profile_path(target) }
          .to change { user.following.count }.by(-1)
      end
    end

    it 'will not let a user follow themselves' do
      expect { post follow_profile_path(user) }.not_to change(Follow, :count)
    end
  end
end
