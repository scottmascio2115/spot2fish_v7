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
    create(:catch, :with_photo, fish: create(:fish), spot: create(:spot, :public), length: 30.0, weight: nil)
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
end
