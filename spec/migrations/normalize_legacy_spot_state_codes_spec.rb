# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261212003000_normalize_legacy_spot_state_codes.rb')

# The migration runs unattended in the release. Legacy codes cannot be written
# through the model any more (Spot normalizes state on every write, and in
# `where`), so they are planted with raw SQL, as the old rows are stored.
RSpec.describe NormalizeLegacySpotStateCodes do
  def plant_state(spot, state)
    Spot.connection.execute(
      Spot.sanitize_sql(['UPDATE spots SET state = ?, updated_at = ? WHERE id = ?', state, 1.week.ago, spot.id])
    )
    spot
  end

  def stored_state(spot)
    Spot.connection.select_value("SELECT state FROM spots WHERE id = #{spot.id}")
  end

  def migrate
    # `verbose` is one setting for every migration in the process; switching it
    # off here would silence the migrations other specs read the output of.
    migration = described_class.new
    migration.suppress_messages { migration.up }
  end

  let!(:public_dock) { plant_state(create(:spot, :public, name: 'Legacydock', city: 'San Diego'), 'CA') }

  it 'rewrites two-letter US codes, in any case and with spaces around them, to full names' do
    lower = plant_state(create(:spot), 'tx')
    padded = plant_state(create(:spot), ' fl ')
    mixed = plant_state(create(:spot), "Ny\n")

    migrate

    expect([public_dock, lower, padded, mixed].map { |spot| stored_state(spot) })
      .to eq(['California', 'Texas', 'Florida', 'New York'])
  end

  it 'leaves full names, other two-letter values, blanks and NULLs exactly as they are' do
    untouched = {
      create(:spot, state: 'Ontario') => 'Ontario',
      plant_state(create(:spot), 'QC') => 'QC',
      plant_state(create(:spot), 'ZZ') => 'ZZ',
      plant_state(create(:spot), 'N/A') => 'N/A',
      plant_state(create(:spot), '') => '',
      plant_state(create(:spot), nil) => nil
    }
    before = untouched.keys.map { |spot| spot.reload.attributes }

    migrate

    expect(untouched.keys.map { |spot| stored_state(spot) }).to eq(untouched.values)
    expect(untouched.keys.map { |spot| spot.reload.attributes }).to eq(before)
  end

  it 'changes nothing on a rewritten row but state and updated_at' do
    before = public_dock.reload.attributes

    migrate

    after = public_dock.reload.attributes
    expect(after.except('state', 'updated_at')).to eq(before.except('state', 'updated_at'))
    expect(after['slug']).to be_present
    # The migration stamps rows with the database's clock, so that is the clock
    # to compare against.
    database_now = Spot.connection.select_value('SELECT NOW()')
    expect(after['updated_at']).to be_within(1.minute).of(database_now)
  end

  it 'works through more rows than one batch, a batch per statement' do
    stub_const("#{described_class}::BATCH_SIZE", 2)
    spots = Array.new(5) { plant_state(create(:spot), 'wa') }
    updates = []
    callback = ->(*, payload) { updates << payload[:sql] if payload[:sql].start_with?('UPDATE spots SET state') }

    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { migrate }

    expect(spots.map { |spot| stored_state(spot) }).to all(eq('Washington'))
    expect(stored_state(public_dock)).to eq('California')
    expect(updates.size).to eq(4) # 2 + 2 + 2 rows, then the short batch that ends the loop
    expect(updates).to all(include('LIMIT 2'))
  end

  it 'is idempotent: a second run rewrites nothing' do
    migrate
    settled = public_dock.reload.attributes

    expect { migrate }.not_to(change { Spot.order(:id).map(&:attributes) })
    expect(public_dock.reload.attributes).to eq(settled)
  end

  it 'rolls back without touching a row' do
    migrate

    expect { described_class.new.down }.not_to(change { Spot.order(:id).map(&:attributes) })
  end

  describe 'the public pages', type: :request do
    around do |example|
      store = ActionController::Base.cache_store
      caching = ActionController::Base.perform_caching
      ActionController::Base.cache_store = ActiveSupport::Cache::MemoryStore.new
      ActionController::Base.perform_caching = true
      example.run
    ensure
      ActionController::Base.cache_store = store
      ActionController::Base.perform_caching = caching
    end

    let!(:named) { create(:spot, :public, name: 'Namedpier', state: 'California', city: 'Monterey') }

    it 'has the defect before the migration: the spot is missing from its state hub' do
      get public_spots_state_path('california')

      expect(response.body).to include('Namedpier')
      expect(response.body).not_to include('Legacydock')
    end

    it 'lists the spot under its state hub afterwards' do
      migrate

      get public_spots_state_path('california')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Namedpier', 'Legacydock')
    end

    it 'busts the cached directory: one California group, and no "CA" group left' do
      get public_spots_path
      expect(response.body).to include('id="state-ca"', 'id="state-california"')
      etag = response.headers['ETag']

      migrate
      get public_spots_path, headers: { 'If-None-Match' => etag }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('id="state-california"', 'Legacydock')
      expect(response.body).not_to include('id="state-ca"')
      expect(response.body).to include('California Fishing Spots</a>').once
    end

    it 'keeps the spot page at the same URL' do
      slug = public_dock.reload.slug

      migrate

      get public_spot_path(slug)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('California')
    end
  end
end
