# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# Rake tasks that write production data and had no spec invoking them:
# catches:seed_fishes, spots:backfill_slugs, spots:backfill_locations,
# throttle_logs:prune and us_fishing_spots:import. Each is run against test
# data, then run again to prove the re-run changes nothing.
RSpec.describe 'data backfill rake tasks' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  # Saving a spot enqueues a geocode on SuckerPunch's thread pool; keep that
  # background work out of these examples.
  before { allow(GeocodeSpotJob).to receive(:perform_async) }

  def invoke(name)
    task = Rake::Task[name]
    task.reenable
    task.invoke
  end

  describe 'catches:seed_fishes' do
    let(:species) { YAML.safe_load_file(Rails.root.join('db/data/fish_species.yml')) }

    it 'creates every species in the catalog file' do
      expect { invoke('catches:seed_fishes') }
        .to output(/#{species.size} created, 0 updated \(#{species.size} total\)/).to_stdout

      expect(Fish.pluck(:name)).to match_array(species.pluck('name'))
    end

    it 'updates in place on a re-run, keeping ids and any species added by hand' do
      custom = create(:fish, name: 'Zzz Test Fish')
      expect { invoke('catches:seed_fishes') }.to output(/created/).to_stdout
      ids = Fish.order(:id).pluck(:id)

      expect { invoke('catches:seed_fishes') }
        .to output(/0 created, #{species.size} updated \(#{species.size + 1} total\)/).to_stdout

      expect(Fish.order(:id).pluck(:id)).to eq(ids)
      expect(Fish.exists?(custom.id)).to be(true)
    end

    it 'restores catalog fields that drifted, without touching catches' do
      expect { invoke('catches:seed_fishes') }.to output(/created/).to_stdout
      fish = Fish.find_by!(name: species.first['name'])
      landed = create(:catch, fish: fish)
      fish.update_column(:water_type, Fish.water_types.keys.find { |type| type != species.first['water_type'] })

      expect { invoke('catches:seed_fishes') }.to output(/updated/).to_stdout

      expect(fish.reload.water_type).to eq(species.first['water_type'])
      expect(landed.reload.fish).to eq(fish)
    end
  end

  describe 'spots:backfill_slugs' do
    it 'slugs public spots that lack one and leaves everything else alone' do
      missing = create(:spot, :public, name: 'Pier Sixty')
      missing.update_column(:slug, nil)
      blank = create(:spot, :public, name: 'Jetty Park')
      blank.update_column(:slug, '')
      kept = create(:spot, :public, name: 'Skyway Pier')
      kept_slug = kept.slug
      private_spot = create(:spot, name: 'Honey Hole')

      expect { invoke('spots:backfill_slugs') }.to output(/Slugging 2 public spot\(s\)/).to_stdout

      expect(missing.reload.slug).to be_present
      expect(blank.reload.slug).to be_present
      expect(missing.slug).not_to eq(blank.slug)
      expect(kept.reload.slug).to eq(kept_slug)
      expect(private_spot.reload.slug).to be_blank
    end

    it 'never prints or slugs a private spot, and changes nothing on a re-run' do
      spot = create(:spot, :public, name: 'Pier Sixty')
      spot.update_column(:slug, nil)
      create(:spot, name: 'Honey Hole')
      expect { invoke('spots:backfill_slugs') }.to output(/Slugging 1 public/).to_stdout
      slug = spot.reload.slug

      expect { invoke('spots:backfill_slugs') }
        .to output(/Slugging 0 public spot\(s\)/).to_stdout

      expect(spot.reload.slug).to eq(slug)
    end
  end

  describe 'spots:backfill_locations' do
    around do |example|
      original = ENV.fetch('SLEEP', nil)
      ENV['SLEEP'] = '0'
      example.run
    ensure
      ENV['SLEEP'] = original
    end

    def clear_location(spot)
      spot.update_columns(city: nil, state: nil, country: nil)
      spot
    end

    it 'fills the region for spots missing a city, without moving their coordinates' do
      spot = clear_location(create(:spot, lat: 27.7712345, long: -82.6398765))

      expect { invoke('spots:backfill_locations') }.to output(/Geocoding 1 spot\(s\)/).to_stdout

      spot.reload
      expect(spot).to have_attributes(city: 'Testville', state: 'Test State', country: 'Testland')
      expect([spot.lat.to_f, spot.long.to_f]).to eq([27.7712345, -82.6398765])
    end

    it 'prints only the region label, never coordinates' do
      clear_location(create(:spot, lat: 27.7712345, long: -82.6398765))

      expect { invoke('spots:backfill_locations') }
        .to output(satisfy { |out| out.include?('Testville') && !out.include?('27.77') && !out.include?('82.63') })
        .to_stdout
    end

    it 'leaves already-located spots alone and does nothing on a re-run' do
      located = create(:spot)
      located.update_columns(city: 'Tampa', state: 'Florida', country: 'United States')
      clear_location(create(:spot))
      expect { invoke('spots:backfill_locations') }.to output(/Geocoding 1 spot\(s\)/).to_stdout

      expect { invoke('spots:backfill_locations') }.to output(/Geocoding 0 spot\(s\)/).to_stdout

      expect(located.reload).to have_attributes(city: 'Tampa', state: 'Florida', country: 'United States')
    end
  end

  describe 'throttle_logs:prune' do
    it 'deletes only rows older than the retention window' do
      old = create(:throttle_log, timestamp: (ThrottleLog::RETENTION + 1.day).ago)
      edge = create(:throttle_log, timestamp: (ThrottleLog::RETENTION - 1.hour).ago)
      today = create(:throttle_log, timestamp: 1.hour.ago)

      expect { invoke('throttle_logs:prune') }.to output(/Pruned 1 throttle log\(s\)/).to_stdout

      expect(ThrottleLog.exists?(old.id)).to be(false)
      expect(ThrottleLog.where(id: [edge.id, today.id]).count).to eq(2)
    end

    it 'keeps every row the daily Skipper limits still count, and is a no-op when re-run' do
      create_list(:throttle_log, 3, timestamp: 23.hours.ago)
      create(:throttle_log, timestamp: 2.months.ago)
      expect { invoke('throttle_logs:prune') }.to output(/Pruned 1/).to_stdout

      expect { invoke('throttle_logs:prune') }.to output(/Pruned 0 throttle log\(s\)/).to_stdout

      expect(ThrottleLog.where('timestamp >= ?', 1.day.ago).count).to eq(3)
    end
  end

  describe 'us_fishing_spots:import' do
    let(:rows) do
      CSV.read(Rails.root.join('db/data/us_fishing_spots.csv'), headers: true)
         .reject { |row| row['Name'].to_s.strip.empty? }
    end
    let(:keys) { rows.map { |row| "us-spot-#{row['Name'].strip.parameterize}" }.uniq }

    it 'aborts without writing anything when there is no founder account' do
      create(:user, email: 'someone.else@example.com')

      expect { invoke('us_fishing_spots:import') }
        .to raise_error(SystemExit).and output(/No founder account found/).to_stderr

      expect(Spot.count).to eq(0)
    end

    it 'imports each row as a verified public spot owned by the founder only' do
      founder = create(:user, email: 'scott@spot2fish.com')
      bystander = create(:user)

      expect { invoke('us_fishing_spots:import') }.to output(/US fishing spots import:/).to_stdout

      imported = Spot.where(seed_key: keys)
      expect(imported.count).to eq(keys.size)
      expect(Spot.count).to eq(keys.size)
      expect(imported.pluck(:visibility, :verified).uniq).to eq([['public_spot', true]])
      expect(UserSpot.where(spot: imported).distinct.pluck(:user_id)).to eq([founder.id])
      expect(bystander.spots).to be_empty
    end

    it 'creates nothing new on a re-run and keeps private spots private' do
      create(:user, email: 'scott@spot2fish.com')
      secret = create(:spot, name: rows.first['Name'].strip, users: [create(:user)])
      expect { invoke('us_fishing_spots:import') }.to output(/import/).to_stdout
      counts = [Spot.count, UserSpot.count]

      expect { invoke('us_fishing_spots:import') }
        .to output(/0 created, #{rows.size} updated/).to_stdout

      expect([Spot.count, UserSpot.count]).to eq(counts)
      expect(secret.reload).to be_private_spot
      expect(secret.verified).to be_falsey
    end
  end
end
