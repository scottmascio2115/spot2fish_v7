# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConnectNewAnglerJob do
  let!(:founder) { create(:user, :founder) }
  let!(:guide) { create(:user, :official) }
  let!(:other_guide) { create(:user, :official) }
  let(:angler) { create(:user) }

  before { allow(Sentry).to receive(:capture_exception) }

  it 'makes the new angler follow the official accounts and the founder follow back' do
    create(:user) # not official: never auto-followed

    described_class.perform_now(angler.id)

    expect(angler.following).to contain_exactly(founder, guide, other_guide)
    expect(angler.followers).to contain_exactly(founder)
  end

  it 'leaves a smoke_test account out of the social graph' do
    robot = create(:user, :smoke_test)

    expect { described_class.perform_now(robot.id) }.not_to change(Follow, :count)
    expect(robot.following).to be_empty
    expect(robot.followers).to be_empty
  end

  it 'does nothing when the user no longer exists' do
    gone_id = angler.id
    angler.destroy!

    expect { described_class.perform_now(gone_id) }.not_to change(Follow, :count)
    expect(Sentry).not_to have_received(:capture_exception)
  end

  it 'is idempotent: a second run creates no follows and fires no callbacks' do
    allow(ApplicationRecord).to receive(:engagement_mail_enabled?).and_return(true)
    angler.update!(email_enrolled: true)
    create(:device_token, user: angler)

    described_class.perform_now(angler.id)
    follow_back = Follow.find_by!(follower: founder, followed: angler)
    expect(FirstFollowerEmailJob).to have_been_enqueued.with(follow_back.id).exactly(:once)
    expect(SendPushNotificationJob).to have_been_enqueued
      .with(angler.id, 'New follower', anything, "/profiles/#{founder.id}").exactly(:once)

    follows = Follow.count
    expect { described_class.perform_now(angler.id) }.not_to have_enqueued_job
    expect(Follow.count).to eq(follows)
    expect(FirstFollowerEmailJob).to have_been_enqueued.with(follow_back.id).exactly(:once)
    expect(SendPushNotificationJob).to have_been_enqueued.exactly(:once)
  end

  it 'skips an official account blocked in either direction' do
    blocked_by_angler = create(:user, :official)
    blocking_angler = create(:user, :official)
    Block.create!(blocker: angler, blocked: blocked_by_angler)
    Block.create!(blocker: blocking_angler, blocked: angler)

    described_class.perform_now(angler.id)

    expect(angler.following).to contain_exactly(founder, guide, other_guide)
    expect(Sentry).not_to have_received(:capture_exception)
  end

  it 'retries when a concurrent run created the same follow' do
    allow(User).to receive(:find_by).and_call_original
    allow(User).to receive(:find_by).with(id: angler.id).and_return(angler)
    allow(angler).to receive(:follow_official_accounts).and_raise(ActiveRecord::RecordNotUnique)

    expect { described_class.perform_now(angler.id) }.to have_enqueued_job(described_class).with(angler.id)
    expect(Sentry).not_to have_received(:capture_exception)
  end

  it 'reports once and gives up when the conflict outlasts its retries' do
    allow(User).to receive(:find_by).and_call_original
    allow(User).to receive(:find_by).with(id: angler.id).and_return(angler)
    allow(angler).to receive(:follow_official_accounts).and_raise(ActiveRecord::RecordNotUnique)

    perform_enqueued_jobs { described_class.perform_later(angler.id) }

    expect(enqueued_jobs).to be_empty
    expect(Sentry).to have_received(:capture_exception)
      .with(an_instance_of(ActiveRecord::RecordNotUnique),
            extra: hash_including(dropped_job: described_class.name, executions: 3)).once
  end
end
