# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Posts', type: :request do
  let(:user) { create(:user) }

  describe 'POST /posts' do
    it 'requires authentication' do
      post posts_path, params: { post: { body: 'Hi' } }
      expect(response).to redirect_to(new_user_session_path)
    end

    context 'when signed in' do
      before { sign_in user }

      it 'creates a post for the current user' do
        expect do
          post posts_path, params: { post: { body: 'Tight lines!' } }
        end.to change(user.posts, :count).by(1)
        expect(response).to redirect_to(feed_path)
      end

      it 'rejects an empty post' do
        expect do
          post posts_path, params: { post: { body: '' } }
        end.not_to change(Post, :count)
      end

      it 're-renders the composer inline (422) with the error when a turbo submit is empty' do
        post posts_path, params: { post: { body: '' } },
                         headers: { 'Accept' => 'text/vnd.turbo-stream.html' }
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include('post_composer')
        expect(response.body).to include('Post must have text or a photo')
      end
    end
  end

  describe 'DELETE /posts/:id' do
    before { sign_in user }

    it 'deletes the owner own post' do
      own = create(:post, user: user)
      expect do
        delete post_path(own)
      end.to change(Post, :count).by(-1)
    end

    it 'does not delete another user post' do
      other = create(:post)
      expect do
        delete post_path(other)
      end.not_to change(Post, :count)
    end
  end
end
