# frozen_string_literal: true

namespace :default_avatars do
  desc 'Generate the committed preset avatar PNGs users can pick from (DiceBear). ' \
       'Skips files that already exist; set FORCE=1 to regenerate.'
  task fetch: :environment do
    style = StarterFeed::AvatarFetcher::STYLE # same illustrated style as the persona avatars
    size = StarterFeed::AvatarFetcher::SIZE
    base = StarterFeed::AvatarFetcher::BASE_URL
    force = ENV['FORCE'].present?

    # Fishing-flavored seeds, one per DefaultAvatars::KEYS entry. The seed only
    # picks the deterministic DiceBear face; it never collides with persona seeds.
    seeds = %w[bass trout marlin pike walleye tarpon snapper bluegill mahi snook]
    raise "Need #{DefaultAvatars::KEYS.size} seeds, have #{seeds.size}" unless seeds.size == DefaultAvatars::KEYS.size

    FileUtils.mkdir_p(DefaultAvatars::DIR)

    written = DefaultAvatars::KEYS.zip(seeds).map do |key, seed|
      path = DefaultAvatars::DIR.join("#{key}.png")
      if path.exist? && !force
        puts "  Keeping existing #{key}.png"
        next path
      end

      puts "Fetching #{key}.png (seed: #{seed})"
      response = HTTParty.get("#{base}/#{style}/png", query: { seed: seed, size: size },
                                                      open_timeout: 5, read_timeout: 5)
      raise "DiceBear returned #{response.code} for #{seed}" unless response.success?

      path.binwrite(response.body)
      path
    end

    puts "Wrote #{written.size} preset avatars to #{DefaultAvatars::DIR}"
  end
end
