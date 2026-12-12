# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Spot, 'SEO (slugs & public listing)', type: :model do
  describe '.publicly_listed' do
    it 'includes only public, non-reported, non-deleted spots' do
      public_spot = create(:spot, :public)
      create(:spot) # private
      create(:spot, :shared)
      create(:spot, :public, deleted_at: Time.current)
      reported = create(:spot, :public)
      create(:report, reportable: reported)

      expect(Spot.publicly_listed).to contain_exactly(public_spot)
    end
  end

  describe 'slug generation' do
    it 'generates a slug from name and state for public spots' do
      spot = create(:spot, :public, name: 'Santa Monica Pier', state: 'California')

      expect(spot.slug).to eq('santa-monica-pier-california')
    end

    it 'does not generate a slug for private spots' do
      expect(create(:spot, name: 'Secret').slug).to be_nil
    end

    it 'falls back to the name when state is missing' do
      spot = create(:spot, :public, name: 'Lonely Rock', state: nil)

      expect(spot.slug).to eq('lonely-rock')
    end

    it 'suffixes on collision to stay unique' do
      first = create(:spot, :public, name: 'Twin Lakes', state: 'Ohio')
      second = create(:spot, :public, name: 'Twin Lakes', state: 'Ohio')

      expect(second.slug).to eq("#{first.slug}-2")
    end

    it 'keeps the slug stable across updates (immutable once set)' do
      spot = create(:spot, :public, name: 'Original Name', state: 'Texas')
      original = spot.slug

      spot.update!(name: 'Renamed Spot')

      expect(spot.reload.slug).to eq(original)
    end

    it 'assigns a slug when a private spot becomes public' do
      spot = create(:spot, name: 'Now Public', state: 'Utah')
      expect(spot.slug).to be_nil

      spot.update!(visibility: :public_spot)

      expect(spot.slug).to eq('now-public-utah')
    end
  end

  describe '.publicly_listed and smoke-test accounts' do
    it 'leaves out a public spot owned by a smoke account and keeps one owned by a member' do
      smoke_owned = create(:spot, :public, users: [create(:user, smoke_test: true)])
      member_owned = create(:spot, :public, users: [create(:user)])
      unowned = create(:spot, :public)

      expect(Spot.publicly_listed).to contain_exactly(member_owned, unowned)
      expect(Spot.not_smoke_owned).not_to include(smoke_owned)
    end
  end
end
