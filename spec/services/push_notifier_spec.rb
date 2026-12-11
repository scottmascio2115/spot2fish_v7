# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PushNotifier, :active_job do
  let(:user) { create(:user) }

  it 'enqueues a push for a user with device tokens' do
    create(:device_token, user: user)

    described_class.notify(user, title: 'New like', body: 'Someone liked your catch', url: '/catches/1')

    expect(SendPushNotificationJob).to have_been_enqueued
      .with(user.id, 'New like', 'Someone liked your catch', '/catches/1')
  end

  it 'is a no-op for users without device tokens' do
    described_class.notify(user, title: 'New like', body: 'x')

    expect(SendPushNotificationJob).not_to have_been_enqueued
  end

  it 'is a no-op for nil users' do
    expect { described_class.notify(nil, title: 't', body: 'b') }.not_to raise_error
  end

  describe 'triggers' do
    it 'pushes to a post author when someone comments' do
      author = create(:user)
      create(:device_token, user: author)
      post = create(:post, user: author)

      create(:comment, commentable: post, user: user)

      expect(SendPushNotificationJob).to have_been_enqueued
        .with(author.id, 'New comment', "#{user.name} commented on your post", "/posts/#{post.id}")
    end

    it 'does not push when authors comment on their own posts' do
      author = create(:user)
      create(:device_token, user: author)
      post = create(:post, user: author)

      create(:comment, commentable: post, user: author)

      expect(SendPushNotificationJob).not_to have_been_enqueued
    end

    it 'pushes to the followed user on a new follow' do
      followed = create(:user)
      create(:device_token, user: followed)

      user.follow(followed)

      expect(SendPushNotificationJob).to have_been_enqueued
        .with(followed.id, 'New follower', "#{user.name} started following you", "/profiles/#{user.id}")
    end
  end
end
