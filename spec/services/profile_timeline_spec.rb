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
    let!(:trophy) do
      create(:catch, :with_photo, user: user, spot: create(:spot, users: [user]),
                                  length: 44, weight: nil).trophies.first
    end

    before do
      # Content that must never surface on a public timeline.
      create(:spot, users: [user])                    # private spot
      create(:catch, user: user, public: false)       # private catch
      create(:post, user: create(:user))              # someone else's post
    end

    it 'returns posts, public spots, public catches, and trophies newest-first' do
      items = described_class.new(user, type: 'all').items

      expect(items).to contain_exactly(post, public_spot, public_catch, trophy)
      expect(items).to eq(items.sort_by(&:created_at).reverse)
    end

    it 'narrows to posts only' do
      expect(described_class.new(user, type: 'posts').items).to contain_exactly(post)
    end

    it 'narrows to public spots only' do
      expect(described_class.new(user, type: 'spots').items).to contain_exactly(public_spot)
    end

    it 'groups trophies with catches' do
      expect(described_class.new(user, type: 'catches').items).to contain_exactly(public_catch, trophy)
    end
  end
end
