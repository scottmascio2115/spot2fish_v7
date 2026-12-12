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

  describe 'User#blocked_either_way_ids' do
    # Pinned directly: the request specs only see these ids through
    # where.not(id: ...), which a list of Block records can satisfy by
    # coincidence of row ids (a surviving mutant in the mutation gate).
    it 'lists the ids of anglers blocked by and blocking this user, as integers' do
      blocked_by = create(:user)
      blocker.block(blocked)
      blocked_by.block(blocker)
      create(:user).block(create(:user))

      expect(blocker.blocked_either_way_ids).to contain_exactly(blocked.id, blocked_by.id)
      expect(blocked.blocked_either_way_ids).to eq([blocker.id])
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

  describe '.between? with a missing side' do
    include QueryCounter

    it 'is false, without asking the database, when either angler is nil' do
      described_class.create!(blocker: blocker, blocked: blocked)

      expect(count_queries { expect(described_class.between?(nil, blocked)).to be(false) }).to eq(0)
      expect(count_queries { expect(described_class.between?(blocker, nil)).to be(false) }).to eq(0)
      expect(count_queries { expect(described_class.between?(nil, nil)).to be(false) }).to eq(0)
    end
  end

  it 'does not call an empty block a self-block' do
    block = described_class.new
    block.valid?

    expect(block.errors[:blocked_id]).not_to include("can't be yourself")
  end

  # A shared spot hands over exact coordinates: a block has to take them back.
  describe 'severing spot shares on create' do
    # Gives the ownership row an id different from the spot's, so a share
    # looked up by the wrong column cannot match by coincidence.
    def spot_owned_by(user)
      spot = create(:spot, :shared)
      ownership = UserSpot.create!(user: user, spot: spot)
      if ownership.id == spot.id
        ownership.destroy!
        UserSpot.create!(user: user, spot: spot)
      end
      spot
    end

    it "removes the blocked angler's access to the blocker's spots and the reverse, and nothing else" do
      bystander = create(:user)
      mine = spot_owned_by(blocker)
      theirs = spot_owned_by(blocked)
      unrelated = spot_owned_by(bystander)
      given = create(:spot_share, spot: mine, user: blocked)
      received = create(:spot_share, spot: theirs, user: blocker)
      kept = [create(:spot_share, spot: mine, user: bystander), create(:spot_share, spot: unrelated, user: blocked),
              create(:spot_share, spot: unrelated, user: blocker)]

      described_class.create!(blocker: blocker, blocked: blocked)

      expect(SpotShare.where(id: [given.id, received.id])).to be_empty
      expect(SpotShare.where(id: kept.map(&:id)).count).to eq(3)
    end
  end

  describe 'User#unblock' do
    it 'lifts only the block on that angler' do
      other = create(:user)
      blocker.block(blocked)
      blocker.block(other)

      blocker.unblock(blocked)

      expect(blocker.blocked_users).to contain_exactly(other)
    end
  end

  # The ids feed where.not(id: ...) on user queries. A list of Block records
  # would be read as block ids there, and only hide the right anglers when a
  # block's id happens to equal its blocker's: so assert the ids themselves.
  describe 'User#blocked_either_way_ids' do
    it 'lists the user ids on both sides of every block, as integers' do
      create_list(:user, 3) # keep user ids and block ids apart
      they_blocked_me = create(:user)
      i_blocked = create(:user)
      they_blocked_me.block(blocker)
      blocker.block(i_blocked)

      ids = User.find(blocker.id).blocked_either_way_ids

      expect(ids).to all(be_an(Integer))
      expect(ids).to contain_exactly(they_blocked_me.id, i_blocked.id)
    end
  end
end
