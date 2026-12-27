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

      # Anglers with too many reported items can't post, add spots or log
      # catches until an admin reviews them; commenting is closed the same way.
      context 'when the user is suspended from posting' do
        before { 3.times { create(:report, reportable: create(:post, user: user)) } }

        it 'does not create the comment and explains why' do
          expect do
            post post_comments_path(post_record), params: { comment: { body: 'Sneaky comment' } }
          end.not_to change(Comment, :count)
          expect(response).to redirect_to(feed_path)
          follow_redirect!
          expect(response.body).to include('under review')
        end

        it 'answers a turbo submit with a flash stream, never a redirect' do
          expect do
            post post_comments_path(post_record), params: { comment: { body: 'Sneaky comment' } },
                                                  headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }
          end.not_to change(Comment, :count)
          expect(response).not_to be_redirect
          expect(response.media_type).to eq('text/vnd.turbo-stream.html')
          expect(response.body).to include('target="flash"', 'under review')
        end

        it 'does not notify the post author' do
          allow(PushNotifier).to receive(:notify)

          post post_comments_path(post_record), params: { comment: { body: 'Sneaky comment' } }

          expect(PushNotifier).not_to have_received(:notify)
        end

        it 'does not create a comment on a spot or a trophy either' do
          spot = create(:spot, :public, users: [create(:user)])
          trophy = create(:catch, :public, :with_photo, fish: create(:fish)).trophies.first

          expect do
            post spot_comments_path(spot), params: { comment: { body: 'Sneaky comment' } }
            post trophy_comments_path(trophy), params: { comment: { body: 'Sneaky comment' } }
          end.not_to change(Comment, :count)
        end

        it 'can still read a thread and delete their own comment' do
          mine = create(:comment, commentable: post_record, user: user, body: 'Posted before the suspension')

          get post_comments_path(post_record), headers: { 'Accept' => 'text/vnd.turbo-stream.html' }
          expect(response.body).to include('Posted before the suspension')

          expect { delete post_comment_path(post_record, mine) }.to change(Comment, :count).by(-1)
        end

        it 'can comment again once the reports are resolved' do
          Report.update_all(status: Report.statuses[:dismissed])

          expect do
            post post_comments_path(post_record), params: { comment: { body: 'Back in good standing' } }
          end.to change(post_record.comments, :count).by(1)
        end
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

  # A private or shared spot's thread is only for people who can see the spot.
  describe 'comments on a spot the viewer cannot see' do
    let(:owner) { create(:user) }
    let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
    let(:private_spot) { create(:spot, users: [owner], visibility: :private_spot) }

    before do
      create(:comment, commentable: private_spot, user: owner, body: 'Launch is behind the green gate')
      sign_in user
    end

    it 'does not list the comments of a private spot' do
      get spot_comments_path(private_spot), headers: turbo

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('green gate')
    end

    it 'does not accept a comment on a private spot' do
      expect do
        post spot_comments_path(private_spot), params: { comment: { body: 'Found you' } }, headers: turbo
      end.not_to change(Comment, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'does not accept a comment on a spot shared with someone else' do
      shared = create(:spot, users: [owner], visibility: :shared)
      create(:spot_share, spot: shared, user: create(:user))

      expect do
        post spot_comments_path(shared), params: { comment: { body: 'Found you' } }, headers: turbo
      end.not_to change(Comment, :count)
    end

    it 'still lets the owner read and comment on their private spot' do
      sign_in owner

      get spot_comments_path(private_spot), headers: turbo
      expect(response.body).to include('green gate')

      expect do
        post spot_comments_path(private_spot), params: { comment: { body: 'Note to self' } }, headers: turbo
      end.to change(private_spot.comments, :count).by(1)
    end

    # find_commentable looks the spot up unscoped (Spot2fish/UnscopedParamsFinder
    # is disabled there) because set_commentable, its only caller, refuses what
    # the viewer cannot see. An id that is not a spot answers like a private one,
    # so probing ids cannot tell which exist.
    it 'answers a spot id that does not exist exactly like a private spot, and creates nothing' do
      missing_id = Spot.maximum(:id).to_i + 1

      expect do
        post spot_comments_path(spot_id: missing_id), params: { comment: { body: 'Hello?' } }, headers: turbo
      end.not_to change(Comment, :count)
      expect(response).to have_http_status(:not_found)

      get spot_comments_path(spot_id: missing_id), headers: turbo
      missing = [response.status, response.body]
      get spot_comments_path(private_spot), headers: turbo
      expect([response.status, response.body]).to eq(missing)
    end

    it 'still lets a shared-with angler comment' do
      shared = create(:spot, users: [owner], visibility: :shared)
      create(:spot_share, spot: shared, user: user)

      expect do
        post spot_comments_path(shared), params: { comment: { body: 'Thanks for sharing' } }, headers: turbo
      end.to change(shared.comments, :count).by(1)
    end
  end

  # A reported item is hidden from everyone but its author and admins until an
  # admin reviews it; so is its comment thread.
  describe 'comments on content that is under review' do
    let(:author) { create(:user) }
    let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
    let(:reported_post) { create(:post, user: author) }

    before do
      create(:comment, commentable: reported_post, user: author, body: 'Thread on a reported post')
      create(:report, reportable: reported_post, user: create(:user))
    end

    context 'when another angler' do
      before { sign_in user }

      it 'does not list the comments' do
        get post_comments_path(reported_post), headers: turbo

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include('Thread on a reported post')
      end

      it 'does not accept a new comment' do
        expect do
          post post_comments_path(reported_post), params: { comment: { body: 'Piling on' } }, headers: turbo
        end.not_to change(Comment, :count)
        expect(response).to have_http_status(:not_found)
      end

      it 'does not accept a comment on a reported public spot' do
        spot = create(:spot, :public, users: [author])
        create(:report, reportable: spot, user: create(:user))

        expect do
          post spot_comments_path(spot), params: { comment: { body: 'Piling on' } }, headers: turbo
        end.not_to change(Comment, :count)
      end

      it 'accepts comments again once the report is dismissed' do
        reported_post.reports.update_all(status: Report.statuses[:dismissed])

        expect do
          post post_comments_path(reported_post), params: { comment: { body: 'Welcome back' } }, headers: turbo
        end.to change(reported_post.comments, :count).by(1)
      end
    end

    it 'still lets the author read and reply on their own reported post' do
      sign_in author

      get post_comments_path(reported_post), headers: turbo
      expect(response.body).to include('Thread on a reported post')

      expect do
        post post_comments_path(reported_post), params: { comment: { body: 'Context from the author' } }, headers: turbo
      end.to change(reported_post.comments, :count).by(1)
    end

    it 'still lets an admin read the thread' do
      sign_in create(:user, :admin)

      get post_comments_path(reported_post), headers: turbo

      expect(response.body).to include('Thread on a reported post')
    end

    it 'still lets the owner of a reported spot read its thread' do
      spot = create(:spot, :public, users: [author])
      create(:comment, commentable: spot, user: author, body: 'Spot thread')
      create(:report, reportable: spot, user: create(:user))
      sign_in author

      get spot_comments_path(spot), headers: turbo

      expect(response.body).to include('Spot thread')
    end
  end
end
