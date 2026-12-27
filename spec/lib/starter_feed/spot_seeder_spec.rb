# frozen_string_literal: true

require 'rails_helper'

# SpotSeeder turns the committed spots.yml into public, verified spots owned by
# the official personas. It reads the real data files (not stubbed), so this
# also proves they load. Seeded timestamps are fixed per row index.
RSpec.describe StarterFeed::SpotSeeder, :active_job do
  include ActiveSupport::Testing::TimeHelpers

  let(:data_dir) { described_class::DATA_DIR }
  let(:rows) { YAML.safe_load_file(data_dir.join('spots.yml')) }
  let(:emails) { YAML.safe_load_file(data_dir.join('accounts.yml')).map { |row| row.fetch('email') } }
  let(:accounts) { emails.map { |email| create(:user, :official, email: email) } }

  it 'seeds public verified spots idempotently with deterministic timestamps' do
    freeze_time do
      seeded = nil
      expect { seeded = described_class.new(accounts).run }
        .to change(Spot, :count).by(rows.size)
        .and change(UserSpot, :count).by(rows.size)
      # Every row carries its city, so LocationRefresh has nothing to look up.
      expect(GeocodeSpotJob).not_to have_been_enqueued

      expect(rows).not_to be_empty
      expect(seeded.map(&:seed_key)).to eq(rows.each_index.map { |index| "starter-spot-#{index}" })
      expect(seeded).to all(be_public_spot)
      expect(seeded).to all(be_verified)
      rows.zip(seeded).each do |row, spot|
        expect(spot.name).to eq(row.fetch('name'))
        expect(spot.users.map(&:email)).to eq([row.fetch('owner_email')])
      end

      first_times = seeded.map { |spot| spot.reload.created_at }
      expected = rows.each_index.map do |index|
        Time.current - Random.new(1_000 + index).rand(0...(described_class::SPREAD_DAYS * 86_400))
      end
      expect(first_times).to eq(expected)

      spot_rows = Spot.count
      user_spot_rows = UserSpot.count
      described_class.new(accounts).run
      expect([Spot.count, UserSpot.count]).to eq([spot_rows, user_spot_rows])
      expect(Spot.where(seed_key: seeded.map(&:seed_key)).order(:id).map(&:created_at)).to eq(first_times)
    end
  end

  it 'gives a spot to the first account when its owner persona is missing' do
    fallback = create(:user, :official)
    owners = [fallback] + accounts.reject { |user| user.email == rows.first.fetch('owner_email') }

    first = described_class.new(owners).run.first

    expect(first.users).to eq([fallback])
  end
end
