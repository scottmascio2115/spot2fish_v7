# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StarterFeed::Backfill do
  subject(:backfill) { described_class.new(count: 12) }

  it 'creates the named official accounts from the data file' do
    backfill.run

    accounts = User.official
    expect(accounts.count).to eq(8)
    expect(accounts.pluck(:email)).to include('jake.marsh@spot2fish.com')
    expect(accounts.pluck(:display_name)).to include('Captain Jake Marsh')
    expect(accounts).to all(be_official)
  end

  it 'creates the requested number of seeded, attributed posts' do
    backfill.run

    seeded = Post.where.not(seed_key: nil)
    expect(seeded.count).to eq(12)
    expect(seeded.where.not(link_url: nil)).to be_any
    expect(seeded.pluck(:body)).to all(be_present)
  end

  it 'shares real fishing videos that the feed can embed' do
    backfill.run

    video_posts = Post.where.not(seed_key: nil).where(link_provider: 'youtube')
    expect(video_posts).to be_any
    expect(video_posts.first.video_embed_url).to be_present
  end

  it 'seeds real public spots owned by the official accounts' do
    backfill.run

    spots = Spot.where.not(seed_key: nil)
    expect(spots).to be_any
    expect(spots).to all(be_public_spot)
    spots.each do |spot|
      expect(spot.users).to be_any
      expect(spot.users).to all(be_official)
    end
  end

  it 'is idempotent — re-running does not duplicate posts, accounts, spots, or likes' do
    backfill.run
    counts = -> { [Post.count, User.count, Spot.count, UserSpot.count, Like.count] }
    before = counts.call

    described_class.new(count: 12).run

    expect(counts.call).to eq(before)
  end

  it 'attaches each persona their committed avatar' do
    backfill.run

    accounts = User.official
    expect(accounts).to all(satisfy { |user| user.avatar.attached? })
  end

  it 'does not re-attach or duplicate avatars on a re-run' do
    backfill.run
    avatar_count = -> { ActiveStorage::Attachment.where(record_type: 'User', name: 'avatar').count }
    before = avatar_count.call
    expect(before).to be_positive

    described_class.new(count: 12).run

    expect(avatar_count.call).to eq(before)
  end

  it 'skips photo moderation for the trusted seed avatars', :active_job, :photo_moderation do
    expect { backfill.run }.not_to have_enqueued_job(ModeratePhotoJob)
  end

  it 'only seeds likes from official accounts onto official posts' do
    backfill.run

    Like.find_each do |like|
      expect(like.user).to be_official
      expect(like.likeable.user).to be_official
    end
  end
end
