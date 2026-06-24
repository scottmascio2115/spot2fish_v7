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
end
