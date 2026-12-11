# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comments', type: :request do
  let(:user) { create(:user) }
  let(:post_record) { create(:post) }

  describe 'POST /posts/:post_id/comments' do
    it 'requires authentication' do
      post post_comments_path(post_record), params: { comment: { body: 'Hi' } }
      expect(response).to redirect_to(new_user_session_path)
    end

    context 'when signed in' do
      before { sign_in user }

      it 'creates a comment for the current user on the post' do
        expect do
          post post_comments_path(post_record), params: { comment: { body: 'Great spot!' } }
        end.to change(post_record.comments, :count).by(1)
        expect(post_record.comments.last.user).to eq(user)
      end

      it 're-renders the form inline (422) when the body is blank on a turbo submit' do
        post post_comments_path(post_record), params: { comment: { body: '' } },
                                              headers: { 'Accept' => 'text/vnd.turbo-stream.html' }
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.media_type).to eq('text/vnd.turbo-stream.html')
        expect(response.body).to include(ActionController::Base.helpers.dom_id(post_record, :comment_form))
      end
    end
  end

  describe 'GET /posts/:post_id/comments' do
    before { sign_in user }

    it 'returns the requested page of comments as a turbo stream' do
      create_list(:comment, 3, commentable: post_record)
      get post_comments_path(post_record, page: 2),
          headers: { 'Accept' => 'text/vnd.turbo-stream.html' }
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include(ActionController::Base.helpers.dom_id(post_record, :comments_list))
    end
  end

  describe 'DELETE /posts/:post_id/comments/:id' do
    before { sign_in user }

    it "lets the comment's author delete it" do
      comment = create(:comment, commentable: post_record, user: user)
      expect do
        delete post_comment_path(post_record, comment)
      end.to change(Comment, :count).by(-1)
    end

    it 'lets the post owner moderate a comment by someone else' do
      owned_post = create(:post, user: user)
      comment = create(:comment, commentable: owned_post)
      expect do
        delete post_comment_path(owned_post, comment)
      end.to change(Comment, :count).by(-1)
    end

    it 'forbids an unrelated user from deleting a comment' do
      comment = create(:comment, commentable: post_record)
      expect do
        delete post_comment_path(post_record, comment)
      end.not_to change(Comment, :count)
      expect(response).to have_http_status(:forbidden)
    end

    # Pins ApplicationController#record_not_found's turbo_stream branch: a
    # stale id (deleted elsewhere while a native tab held an old snapshot) must
    # get a flash stream, not a redirect the comment frame would swallow as
    # "Content missing".
    it 'responds to a stale comment id with a flash turbo_stream, not a redirect' do
      delete post_comment_path(post_record, id: -1), as: :turbo_stream

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('target="flash"')
    end
  end

  describe 'comments on a spot' do
    let(:owner) { create(:user) }
    let(:spot) { create(:spot, :public, users: [owner]) }

    it 'creates a comment on the spot for the current user' do
      sign_in user
      expect do
        post spot_comments_path(spot), params: { comment: { body: 'Nice honey hole!' } }
      end.to change(spot.comments, :count).by(1)
      expect(spot.comments.last.user).to eq(user)
    end

    it 'lets the spot owner moderate a comment by someone else' do
      sign_in owner
      comment = create(:comment, commentable: spot, user: user)
      expect do
        delete spot_comment_path(spot, comment)
      end.to change(Comment, :count).by(-1)
    end

    it 'forbids an unrelated user from deleting a spot comment' do
      sign_in user
      comment = create(:comment, commentable: spot, user: owner)
      expect do
        delete spot_comment_path(spot, comment)
      end.not_to change(Comment, :count)
      expect(response).to have_http_status(:forbidden)
    end
  end
end
