# frozen_string_literal: true

require 'rails_helper'

# The rules for a catch the phone named (S2F-200).
RSpec.describe ClientCatch do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 6, 1, 6, 0, 0) }
  let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }

  def refusal
    yield
    nil
  rescue described_class::Refused => e
    [e.code, e.messages]
  end

  describe 'time rules' do
    around { |example| travel_to(now) { example.run } }

    it 'missing means now' do
      expect([nil, '', '  '].map { |raw| described_class.caught_at(raw) }).to eq([now, now, now])
    end

    it 'keeps a time in the last 7 days, to the fraction of a second and in any zone' do
      expect(described_class.caught_at('2026-06-01T05:59:59.123Z')).to eq(now - 0.877r)
      expect(described_class.caught_at('2026-06-01T01:00:00-04:00')).to eq(now - 1.hour)
      expect(described_class.caught_at('2026-06-01T05:00')).to eq(now - 1.hour)
      expect(described_class.caught_at(now.iso8601)).to eq(now)
    end

    it 'a future time becomes now' do
      expect(described_class.caught_at((now + 1.second).iso8601)).to eq(now)
      expect(described_class.caught_at('9999-12-31T00:00:00Z')).to eq(now)
    end

    it 'exactly 7 days is kept, a moment older is refused' do
      expect(described_class.caught_at((now - 7.days).iso8601)).to eq(now - 7.days)
      expect(refusal { described_class.caught_at((now - 7.days - 0.001).iso8601(3)) }).to eq([:too_old, nil])
    end

    it 'an unreadable time is refused as invalid' do
      ['yesterday', '1780293600', '12:30', '2026-13-01T00:00:00Z', '2026-06-01T25:00:00Z', ['2026-06-01'], 5]
        .each do |raw|
        expect(refusal { described_class.caught_at(raw) })
          .to eq([:invalid, ['Caught at is not a time we can read']]), raw.inspect
      end
    end
  end

  describe '.uuid' do
    it 'takes a UUID in either case and answers in lower case' do
      expect([uuid, uuid.upcase].map { |raw| described_class.uuid(raw) }).to eq([uuid, uuid])
    end

    it 'answers nil for anything else' do
      [nil, '', 'fish', uuid.delete('-'), "{#{uuid}}", "#{uuid}\n", "x#{uuid}", [uuid], { a: uuid }].each do |raw|
        expect(described_class.uuid(raw)).to be_nil, raw.inspect
      end
    end
  end

  describe '.find' do
    let(:user) { create(:user) }

    it "finds only the angler's own catch with that UUID" do
      create(:catch, user: create(:user), client_uuid: uuid)
      expect(described_class.find(user, uuid)).to be_nil

      own = create(:catch, user: user, client_uuid: uuid)
      expect(described_class.find(user, uuid)).to eq(own)
    end

    it 'finds nothing without a UUID, though many catches have none' do
      create(:catch, user: user)

      expect(described_class.find(user, nil)).to be_nil
    end
  end

  describe '.spot! and .fish!' do
    let(:user) { create(:user) }

    it "answers the angler's own spot and an existing species" do
      spot = create(:spot, users: [user])
      fish = create(:fish)

      expect(described_class.spot!(user, spot.id.to_s)).to eq(spot)
      expect(described_class.fish!(fish.id.to_s)).to eq(fish)
    end

    it "refuses another angler's spot and an id that does not exist" do
      theirs = create(:spot, :public, users: [create(:user)])

      [theirs.id, nil, '', '0', '9' * 30, [theirs.id]].each do |id|
        expect(refusal { described_class.spot!(user, id) }).to eq([:spot_gone, nil]), id.inspect
      end
      [nil, '', '0', '9' * 30, { a: 1 }].each do |id|
        expect(refusal { described_class.fish!(id) }).to eq([:species_gone, nil]), id.inspect
      end
    end
  end
end
