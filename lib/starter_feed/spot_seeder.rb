# frozen_string_literal: true

module StarterFeed
  # Seeds real public fishing spots (piers, jetties, lakes, rivers) from
  # spots.yml as public_spot Spots owned by the matching official persona, so
  # they surface on Discover and in followers' feeds. Idempotent via seed_key.
  class SpotSeeder
    DATA_DIR = Rails.root.join('db/data/starter_feed')
    SPREAD_DAYS = 365

    def initialize(accounts)
      @by_email = accounts.index_by(&:email)
      @default_owner = accounts.first
    end

    def run
      now = Time.current
      Spot.transaction do
        rows.each_with_index.map { |attrs, index| build(attrs, index, now) }
      end
    end

    private

    def build(attrs, index, now)
      owner = @by_email[attrs['owner_email']] || @default_owner
      spot = Spot.find_or_initialize_by(seed_key: "starter-spot-#{index}")
      spot.assign_attributes(spot_attributes(attrs, index, now))
      spot.save!
      UserSpot.find_or_create_by!(user: owner, spot: spot)
      spot
    end

    def spot_attributes(attrs, index, now)
      rng = Random.new(1_000 + index)
      {
        name: attrs.fetch('name'), lat: attrs.fetch('lat'), long: attrs.fetch('long'),
        city: attrs['city'], state: attrs['state'], country: attrs['country'],
        saltwater: attrs['saltwater'], freshwater: attrs['freshwater'],
        strategy: attrs['strategy'], visibility: :public_spot, verified: true,
        created_at: now - rng.rand(0...(SPREAD_DAYS * 86_400))
      }
    end

    def rows
      YAML.safe_load_file(DATA_DIR.join('spots.yml')) || []
    end
  end
end
