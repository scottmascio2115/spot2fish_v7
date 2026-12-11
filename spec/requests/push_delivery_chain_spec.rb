# frozen_string_literal: true

require 'rails_helper'

# The request specs for likes, recasts, comments and follows stub
# PushNotifier.notify, the PushNotifier spec stubs
# SendPushNotificationJob.perform_async, and the job spec is called with
# hand-written arguments — so no spec passed real arguments across
# controller/model -> PushNotifier -> SendPushNotificationJob. Here that whole
# chain runs (SuckerPunch's thread pool swapped for a same-thread call, since
# the pool can't see the example's transaction) and only the APNs connection
# itself is faked, so the assertions are on the notification Apple would get.
RSpec.describe 'Push delivery, action to APNs', type: :request do
  let(:actor) { create(:user, display_name: 'Reel Deal') }
  let(:owner) { create(:user) }
  let(:pushed) { [] }
  let(:connection) { instance_double(Apnotic::Connection, close: nil) }
  let(:apns_env) do
    { 'APNS_P8_KEY' => 'p8-key', 'APNS_KEY_ID' => 'key-id', 'APNS_TEAM_ID' => 'team-id',
      'APNS_BUNDLE_ID' => 'Spot2fish.Spot2fish', 'APNS_SANDBOX' => nil }
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    apns_env.each { |key, value| allow(ENV).to receive(:[]).with(key).and_return(value) }
    allow(SendPushNotificationJob).to receive(:perform_async) do |*args|
      SendPushNotificationJob.new.perform(*args)
    end
    allow(Apnotic::Connection).to receive(:new).and_return(connection)
    allow(connection).to receive(:push) do |notification|
      pushed << notification
      instance_double(Apnotic::Response, ok?: true)
    end
    sign_in actor
  end

  def payload(notification)
    { token: notification.token, topic: notification.topic, alert: notification.alert,
      custom: notification.custom_payload }
  end

  context 'when the recipient has the app installed' do
    let!(:device) { create(:device_token, user: owner) }

    it 'delivers a like on their post' do
      target = create(:post, user: owner)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }

      expect(pushed.map { |n| payload(n) }).to eq(
        [{ token: device.token, topic: 'Spot2fish.Spot2fish',
           alert: { title: 'New like', body: 'Reel Deal liked your post' },
           custom: { url: "/posts/#{target.id}" } }]
      )
      expect(connection).to have_received(:close).once
    end

    it 'delivers a recast of their post' do
      target = create(:post, user: owner)

      post recasts_path, params: { post_id: target.id }

      expect(pushed.map { |n| payload(n) }).to eq(
        [{ token: device.token, topic: 'Spot2fish.Spot2fish',
           alert: { title: 'New recast', body: 'Reel Deal recast your post' },
           custom: { url: "/posts/#{target.id}" } }]
      )
    end

    it 'delivers a comment on their post, without the comment text' do
      target = create(:post, user: owner)

      post post_comments_path(target), params: { comment: { body: 'Secret ledge off the north jetty' } }

      expect(pushed.map { |n| payload(n) }).to eq(
        [{ token: device.token, topic: 'Spot2fish.Spot2fish',
           alert: { title: 'New comment', body: 'Reel Deal commented on your post' },
           custom: { url: "/posts/#{target.id}" } }]
      )
    end

    it 'delivers a new follow' do
      post follow_profile_path(owner)

      expect(pushed.map { |n| payload(n) }).to eq(
        [{ token: device.token, topic: 'Spot2fish.Spot2fish',
           alert: { title: 'New follower', body: 'Reel Deal started following you' },
           custom: { url: "/profiles/#{actor.id}" } }]
      )
    end

    it 'reaches every device they registered, over one connection' do
      second = create(:device_token, user: owner)
      target = create(:post, user: owner)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }

      expect(pushed.map(&:token)).to match_array([device.token, second.token])
      expect(Apnotic::Connection).to have_received(:new).once
    end

    it 'talks to production APNs with token auth' do
      post follow_profile_path(owner)

      expect(Apnotic::Connection).to have_received(:new).with(
        hash_including(auth_method: :token, key_id: 'key-id', team_id: 'team-id',
                       url: Apnotic::APPLE_PRODUCTION_SERVER_URL)
      )
    end

    it 'sends nothing for your own content' do
      sign_in owner
      target = create(:post, user: owner)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }
      post post_comments_path(target), params: { comment: { body: 'Mine' } }

      expect(pushed).to be_empty
    end

    it 'sends nothing when the actor is blocked by the recipient' do
      target = create(:post, user: owner)
      Block.create!(blocker: owner, blocked: actor)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }
      post recasts_path, params: { post_id: target.id }
      post post_comments_path(target), params: { comment: { body: 'Sneaky' } }
      post follow_profile_path(owner)

      expect(pushed).to be_empty
    end

    it 'opens no connection when APNs credentials are not configured' do
      allow(ENV).to receive(:[]).with('APNS_P8_KEY').and_return(nil)
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:apns, :p8_key).and_return(nil)

      post follow_profile_path(owner)

      expect(Apnotic::Connection).not_to have_received(:new)
      expect(Follow.exists?(follower: actor, followed: owner)).to be(true)
    end
  end

  context 'when the recipient has no registered device' do
    it 'opens no connection' do
      target = create(:post, user: owner)

      post likes_path, params: { likeable_type: 'Post', likeable_id: target.id }
      post follow_profile_path(owner)

      expect(Apnotic::Connection).not_to have_received(:new)
    end

    it "does not push to the actor's own devices" do
      create(:device_token, user: actor)

      post follow_profile_path(owner)

      expect(pushed).to be_empty
    end
  end
end
