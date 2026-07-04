# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Block, type: :model do
  let(:blocker) { create(:user) }
  let(:blocked) { create(:user) }

  it 'is unique per blocker/blocked pair' do
    described_class.create!(blocker: blocker, blocked: blocked)
    duplicate = described_class.new(blocker: blocker, blocked: blocked)

    expect(duplicate).not_to be_valid
  end

  it 'rejects blocking yourself' do
    expect(described_class.new(blocker: blocker, blocked: blocker)).not_to be_valid
  end

  it 'severs follows in both directions on create' do
    blocker.follow(blocked)
    blocked.follow(blocker)

    blocker.block(blocked)

    expect(blocker.following?(blocked)).to be(false)
    expect(blocked.following?(blocker)).to be(false)
  end

  describe '.between?' do
    it 'is true in either direction and false otherwise' do
      blocker.block(blocked)

      expect(described_class.between?(blocker, blocked)).to be(true)
      expect(described_class.between?(blocked, blocker)).to be(true)
      expect(described_class.between?(blocker, create(:user))).to be(false)
    end
  end

  describe 'follow prevention' do
    it 'bars new follows in both directions while the block stands' do
      blocker.block(blocked)

      expect(blocked.follow(blocker)).not_to be_persisted
      expect(blocker.follow(blocked)).not_to be_persisted

      blocker.unblock(blocked)

      expect(blocked.follow(blocker)).to be_persisted
    end
  end

  describe 'User#block / #unblock / #blocked?' do
    it 'round-trips and is idempotent' do
      expect(blocker.block(blocked)).to be_persisted
      expect(blocker.block(blocked)).to be_persisted # find_or_create
      expect(blocker.blocked?(blocked)).to be(true)

      blocker.unblock(blocked)

      expect(blocker.blocked?(blocked)).to be(false)
    end

    it 'no-ops on self and blank' do
      expect(blocker.block(blocker)).to be_nil
      expect(blocker.block(nil)).to be_nil
    end
  end
end
