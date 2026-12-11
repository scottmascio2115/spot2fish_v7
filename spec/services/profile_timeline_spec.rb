# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProfileTimeline do
  let(:user) { create(:user) }

  describe '.normalize_type' do
    it 'passes through an allow-listed type' do
      expect(described_class.normalize_type('catches')).to eq('catches')
    end

    it 'falls back to "all" for an unknown or blank type' do
      expect(described_class.normalize_type('bogus')).to eq('all')
      expect(described_class.normalize_type(nil)).to eq('all')
    end
  end

  describe '#items' do
    let!(:post)        { create(:post, user: user) }
    let!(:public_spot) { create(:spot, :public, users: [user]) }
    let!(:public_catch) { create(:catch, :public, user: user) }
    # Only a public catch can win a trophy, so the winning catch is on the
    # timeline in its own right too.
    let!(:trophy_catch) do
      create(:catch, :public, :with_photo, user: user, spot: create(:spot, users: [user]), length: 44, weight: nil)
    end
    let!(:trophy) { trophy_catch.trophies.first }
    # A post this user reposted — surfaces on their timeline as a recast.
    let!(:recast) { create(:recast, user: user, post: create(:post, user: create(:user))) }

    before do
      # Content that must never surface on a public timeline.
      create(:spot, users: [user])                    # private spot
      create(:catch, user: user, public: false)       # private catch
      create(:post, user: create(:user))              # someone else's post
      create(:recast, post: create(:post, user: create(:user))) # someone else's recast
    end

    it 'returns posts, recasts, public spots, public catches, and trophies newest-first' do
      items = described_class.new(user, type: 'all').items

      expect(items).to contain_exactly(post, recast, public_spot, public_catch, trophy_catch, trophy)
      expect(items).to eq(items.sort_by(&:created_at).reverse)
    end

    it 'narrows to posts (including recasts) only' do
      expect(described_class.new(user, type: 'posts').items).to contain_exactly(post, recast)
    end

    it 'excludes a recast of the user\'s own post to avoid a duplicate card' do
      self_recast = create(:recast, user: user, post: create(:post, user: user))

      expect(described_class.new(user, type: 'posts').items).not_to include(self_recast)
    end

    it 'narrows to public spots only' do
      expect(described_class.new(user, type: 'spots').items).to contain_exactly(public_spot)
    end

    it 'groups trophies with catches' do
      expect(described_class.new(user, type: 'catches').items).to contain_exactly(public_catch, trophy_catch, trophy)
    end

    it 'never returns a trophy whose winning catch is private' do
      create(:catch, :with_photo, user: user, length: 50, weight: nil, public: false)
      trophy_catch.update_column(:public, false) # a leftover row the awarder has not re-evaluated

      expect(described_class.new(user, type: 'catches').items).to contain_exactly(public_catch)
    end
  end
end
