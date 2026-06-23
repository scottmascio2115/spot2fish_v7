# frozen_string_literal: true

module StarterFeed
  # Generates a deterministic illustrated avatar for each official persona and
  # caches it to db/data/starter_feed/avatars/<seed>.png. The seed is the email
  # local-part (jake.marsh@spot2fish.com -> jake.marsh.png), so the committed
  # filenames stay in lockstep with accounts.yml and the backfill can attach them
  # without a live network call.
  #
  # Images come from DiceBear (https://dicebear.com) as PNGs — illustrated,
  # human-ish avatars that are not real-person likenesses. We request PNG (not
  # SVG) so ActiveStorage variants via mini_magick work on the attached blob.
  # Driven by the `starter_feed:fetch_avatars` rake task; the committed PNGs are
  # the human-review gate, exactly like videos.yml.
  class AvatarFetcher
    DATA_DIR = Rails.root.join('db/data/starter_feed')
    AVATARS_DIR = DATA_DIR.join('avatars')
    BASE_URL = 'https://api.dicebear.com/9.x'
    STYLE = 'adventurer' # illustrated portraits, consistent across the cast
    SIZE = 256
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 5

    def self.run(...)
      new(...).run
    end

    def self.seed_for(email)
      email.to_s.split('@').first
    end

    def self.path_for(email)
      AVATARS_DIR.join("#{seed_for(email)}.png")
    end

    # Attach the committed avatar for `user`, but only if a file exists and they
    # don't already have one — keeps backfill re-runs no-ops and never clobbers a
    # hand-changed avatar. Trusted house asset, so skip async photo moderation.
    def self.attach_to(user)
      return if user.avatar.attached?

      path = path_for(user.email)
      return unless path.exist?

      user.skip_photo_moderation = true
      user.avatar.attach(io: path.open, filename: path.basename.to_s, content_type: 'image/png')
    end

    # force: re-download even if the PNG already exists on disk.
    def initialize(force: false, logger: nil)
      @force = force
      @logger = logger
    end

    def run
      FileUtils.mkdir_p(AVATARS_DIR)
      accounts.filter_map { |account| fetch(account.fetch('email')) }
    end

    private

    def accounts
      YAML.safe_load_file(DATA_DIR.join('accounts.yml')) || []
    end

    def fetch(email)
      seed = self.class.seed_for(email)
      path = self.class.path_for(email)
      return keep_existing(path, seed) if path.exist? && !@force

      log("Fetching avatar: #{seed}")
      body = download(seed)
      return if body.nil?

      path.binwrite(body)
      path
    end

    def keep_existing(path, seed)
      log("  Keeping existing avatar for #{seed}")
      path
    end

    def download(seed)
      response = HTTParty.get("#{BASE_URL}/#{STYLE}/png", query: { seed: seed, size: SIZE },
                                                          open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT)
      return response.body if response.success?

      log("  DiceBear returned #{response.code} for #{seed}; skipping")
      nil
    end

    def log(message)
      @logger&.call(message)
    end
  end
end
