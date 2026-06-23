# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProfilesHelper, type: :helper do
  describe '#angler_stat' do
    let(:angler) { create(:user) }

    context 'when a prefetched @angler_stats bundle is present' do
      it 'reads the count from the bundle without touching the DB' do
        assign(:angler_stats, { followers: { angler.id => 7 } })

        expect(helper.angler_stat(angler, :followers)).to eq(7)
      end

      it 'returns 0 for an angler missing from the bundle' do
        assign(:angler_stats, { followers: {} })

        expect(helper.angler_stat(angler, :followers)).to eq(0)
      end
    end

    context 'without a prefetch (e.g. the Discover suggestions rail)' do
      it 'falls back to live association counts' do
        create_list(:user, 2).each { |fan| fan.follow(angler) }
        create(:spot, :public, users: [angler])
        create(:catch, :public, user: angler)

        expect(helper.angler_stat(angler, :followers)).to eq(2)
        expect(helper.angler_stat(angler, :public_spots)).to eq(1)
        expect(helper.angler_stat(angler, :public_catches)).to eq(1)
      end
    end
  end
end
