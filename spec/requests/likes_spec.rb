# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Likes', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it 'likes a post' do
    target = create(:post)
    expect do
      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }
    end.to change(target.likes, :count).by(1)
  end

  it 'is idempotent — liking twice keeps a single like' do
    target = create(:post)
    2.times { post likes_path, params: { likeable_type: 'Post', likeable_id: target.id } }
    expect(target.likes.count).to eq(1)
  end

  it 'unlikes via the like id' do
    like = create(:like, user: user)
    expect do
      delete like_path(like)
    end.to change(Like, :count).by(-1)
  end

  it 'likes a public spot' do
    spot = create(:spot, :public)
    expect do
      post likes_path, params: { likeable_type: 'Spot', likeable_id: spot.id }
    end.to change(spot.likes, :count).by(1)
  end

  it 'refuses to like a spot the user cannot view' do
    hidden = create(:spot, name: 'Private Reef')
    expect do
      post likes_path, params: { likeable_type: 'Spot', likeable_id: hidden.id }
    end.not_to change(Like, :count)
    expect(hidden.likes.count).to eq(0)
  end

  it 'likes a comment' do
    comment = create(:comment)
    expect do
      post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }
    end.to change(comment.likes, :count).by(1)
  end

  # A comment is only as visible as its parent: without this, anyone could like
  # (and push-notify the author of) a comment on a private spot by guessing ids.
  describe 'a comment on a spot the user cannot see' do
    let(:owner) { create(:user) }
    let(:private_spot) { create(:spot, users: [owner], visibility: :private_spot) }
    let(:comment) { create(:comment, commentable: private_spot, user: owner) }

    it 'refuses the like and sends no push' do
      allow(PushNotifier).to receive(:notify)

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id },
                         headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }
      end.not_to change(Like, :count)
      expect(response).to have_http_status(:not_found)
      expect(PushNotifier).not_to have_received(:notify)
    end

    it 'still lets the spot owner like it' do
      sign_in owner

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }
      end.to change(comment.likes, :count).by(1)
    end

    it 'still lets an angler the spot is shared with like it' do
      private_spot.update!(visibility: :shared)
      create(:spot_share, spot: private_spot, user: user)

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }
      end.to change(comment.likes, :count).by(1)
    end
  end

  # A reported post, spot or trophy is hidden (thread included) from everyone
  # but its author and admins until it is reviewed; the comments left on it
  # can't be liked from a stale card in the meantime.
  describe 'a comment on content that is under review' do
    let(:author) { create(:user) }
    let(:commenter) { create(:user) }
    let(:reported_post) { create(:post, user: author) }
    let(:comment) { create(:comment, commentable: reported_post, user: commenter) }
    let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }

    before { create(:report, reportable: reported_post, user: create(:user)) }

    it 'refuses the like with a 404 and sends no push' do
      comment
      allow(PushNotifier).to receive(:notify)

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }, headers: turbo
      end.not_to change(Like, :count)
      expect(response).to have_http_status(:not_found)
      expect(PushNotifier).not_to have_received(:notify)
    end

    it 'refuses the like on a comment under a reported public spot' do
      spot = create(:spot, :public, users: [author])
      spot_comment = create(:comment, commentable: spot, user: commenter)
      create(:report, reportable: spot, user: create(:user))

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: spot_comment.id }, headers: turbo
      end.not_to change(Like, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'refuses the like on a comment under a trophy whose catch is reported' do
      catch = create(:catch, :public, :with_photo, user: author, fish: create(:fish))
      trophy_comment = create(:comment, commentable: catch.trophies.first, user: commenter)
      create(:report, reportable: catch, user: create(:user))

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: trophy_comment.id }, headers: turbo
      end.not_to change(Like, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'still lets an existing like be removed' do
      like = create(:like, user: user, likeable: comment)

      expect { delete like_path(like), headers: turbo }.to change(Like, :count).by(-1)
      expect(response).to have_http_status(:ok)
    end

    it 'still lets the author of the reported post like it' do
      sign_in author

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }
      end.to change(comment.likes, :count).by(1)
    end

    it 'still lets an admin like it' do
      sign_in create(:user, :admin)

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }
      end.to change(comment.likes, :count).by(1)
    end

    it 'accepts the like again once the report is dismissed' do
      reported_post.reports.update_all(status: Report.statuses[:dismissed])

      expect do
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }
      end.to change(comment.likes, :count).by(1)
    end
  end

  it 'is idempotent — liking a comment twice keeps a single like' do
    comment = create(:comment)
    2.times { post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id } }
    expect(comment.likes.count).to eq(1)
  end

  it 'likes a public catch' do
    catch = create(:catch, :public)
    expect do
      post likes_path, params: { likeable_type: 'Catch', likeable_id: catch.id }
    end.to change(catch.likes, :count).by(1)
  end

  it 'lets the owner like their own private catch' do
    catch = create(:catch, user: user)
    expect do
      post likes_path, params: { likeable_type: 'Catch', likeable_id: catch.id }
    end.to change(catch.likes, :count).by(1)
  end

  it 'refuses to like another angler\'s private catch' do
    hidden = create(:catch)
    expect do
      post likes_path, params: { likeable_type: 'Catch', likeable_id: hidden.id }
    end.not_to change(Like, :count)
  end

  it 'likes a trophy' do
    create(:catch, :public, :with_photo, fish: create(:fish), spot: create(:spot, :public), length: 30.0,
                                         weight: nil)
    trophy = Trophy.find_by!(category: :length)
    expect do
      post likes_path, params: { likeable_type: 'Trophy', likeable_id: trophy.id }
    end.to change(trophy.likes, :count).by(1)
  end

  it 'rejects an unsupported likeable type' do
    expect do
      post likes_path, params: { likeable_type: 'User', likeable_id: user.id }
    end.not_to change(Like, :count)
  end

  describe 'push notifications' do
    before { allow(PushNotifier).to receive(:notify) }

    it 'notifies the owner when someone likes their post' do
      target = create(:post)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }

      expect(PushNotifier).to have_received(:notify)
        .with(target.user, title: 'New like', body: "#{user.name} liked your post", url: "/posts/#{target.id}")
    end

    it 'does not notify when liking your own content' do
      target = create(:post, user: user)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }

      expect(PushNotifier).not_to have_received(:notify)
    end

    it 'notifies once even when the like is submitted twice' do
      target = create(:post)

      2.times { post likes_path, params: { likeable_type: 'Post', likeable_id: target.id } }

      expect(PushNotifier).to have_received(:notify).once
    end

    it 'deep-links a comment like to the thing the comment was left on' do
      comment = create(:comment)

      post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }

      expect(PushNotifier).to have_received(:notify)
        .with(comment.user, title: 'New like', body: "#{user.name} liked your comment",
                            url: "/posts/#{comment.commentable.id}")
    end
  end

  # The heart lives inside `turbo_frame_tag dom_id(likeable, :like)`, so every
  # response must be a turbo_stream that hits that frame (or the flash) — a
  # redirect would be followed inside the frame and paint "Content missing"
  # (seen in the iOS shell, whose tabs keep long-lived page snapshots).
  describe 'turbo_stream responses' do
    let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

    it 'replaces the like frame when liking' do
      target = create(:post)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('action="replace"')
      expect(response.body).to include(%(target="like_post_#{target.id}"))
    end

    it 'replaces the like frame when unliking' do
      target = create(:post)
      like = create(:like, user: user, likeable: target)

      delete like_path(like), params: { likeable_type: 'Post', likeable_id: target.id }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include(%(target="like_post_#{target.id}"))
    end

    it 'replaces the like frame for the Turbo Native user agent' do
      target = create(:post)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id },
                       headers: { 'User-Agent' => native_ua }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include(%(target="like_post_#{target.id}"))
    end
  end

  describe 'stale state (long-lived native page snapshots)' do
    it 'gracefully re-renders the button when the like is already gone' do
      target = create(:post)
      like = create(:like, user: user, likeable: target)
      like.destroy

      delete like_path(like), params: { likeable_type: 'Post', likeable_id: target.id }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('action="replace"')
      expect(response.body).to include(%(target="like_post_#{target.id}"))
      expect(Like.count).to eq(0)
    end

    it 'responds with a flash-only stream to an old cached form carrying no likeable params' do
      delete like_path(id: -1), as: :turbo_stream

      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('target="flash"')
      expect(response.body).not_to include('action="remove"')
    end

    it 'removes the stale card when liking content that has been deleted' do
      target = create(:post)
      target_id = target.id
      target.destroy

      expect do
        post likes_path, params: { likeable_type: 'Post', likeable_id: target_id }, as: :turbo_stream
      end.not_to change(Like, :count)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('action="remove"')
      expect(response.body).to include(%(target="post_#{target_id}"))
      expect(response.body).to include('target="flash"')
    end

    it 'removes the stale card when liking content hidden by a pending report' do
      target = create(:post)
      create(:report, reportable: target)

      expect do
        post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }, as: :turbo_stream
      end.not_to change(Like, :count)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('action="remove"')
      expect(response.body).to include(%(target="post_#{target.id}"))
    end

    it 'still lets you retract a like on content hidden after you liked it' do
      target = create(:post)
      like = create(:like, user: user, likeable: target)
      create(:report, reportable: target)

      delete like_path(like), params: { likeable_type: 'Post', likeable_id: target.id }, as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('action="replace"')
      expect(Like.count).to eq(0)
    end

    it 'falls back to a redirect with an alert for a plain html request' do
      delete like_path(id: -1)

      expect(response).to redirect_to(feed_path)
      expect(flash[:alert]).to be_present
    end
  end

  describe 'when signed out' do
    before { sign_out user }

    it 'redirects a turbo_stream like to sign-in (Devise treats turbo_stream as navigational)' do
      target = create(:post)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }, as: :turbo_stream

      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
