# frozen_string_literal: true

require 'rails_helper'

# The UUIDs of catches an angler deleted or undid (S2F-205).
RSpec.describe DeletedCatchUuid, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 6, 1, 6, 0, 0) }
  let(:user) { create(:user) }
  let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }

  around { |example| travel_to(now) { example.run } }

  it 'holds only the angler, the uuid and the time' do
    ClientCatch.remember_deleted(user.id, uuid)

    expect(described_class.sole.attributes.except('id'))
      .to eq('user_id' => user.id, 'client_uuid' => uuid, 'deleted_at' => now)
  end

  it 'remembering twice keeps one record' do
    ClientCatch.remember_deleted(user.id, uuid)
    travel 1.hour

    expect { ClientCatch.remember_deleted(user.id, uuid) }.not_to change(described_class, :count)
    expect(described_class.sole.deleted_at).to eq(now)
  end

  it 'one uuid may be remembered for two anglers' do
    [user, create(:user)].each { |angler| ClientCatch.remember_deleted(angler.id, uuid) }

    expect(described_class.where(client_uuid: uuid).count).to eq(2)
  end

  it 'outlives every catch the phone may still send (the 7-day limit and a day)' do
    expect(described_class::KEEP_FOR).to eq(8.days)
  end

  it 'prune! keeps a record exactly 8 days old and deletes one a second older' do
    kept = described_class.create!(user:, client_uuid: uuid, deleted_at: now - 8.days)
    described_class.create!(user:, client_uuid: SecureRandom.uuid, deleted_at: now - 8.days - 1.second)

    expect(described_class.prune!).to eq(1)
    expect(described_class.sole).to eq(kept)
  end
end
