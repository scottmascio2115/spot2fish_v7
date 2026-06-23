# frozen_string_literal: true

module StarterFeed
  # Idempotent backfill: seeds curated official accounts (named house anglers),
  # starter-feed posts (reports, tips, real fishing YouTube videos), and real
  # public fishing spots owned by those accounts — so every user opens the app to
  # a populated, varied feed. Safe to run repeatedly: every row is keyed by a
  # stable seed_key and only official accounts engage official posts.
  class Backfill
    DATA_DIR = Rails.root.join('db/data/starter_feed')
    DEFAULT_COUNT = 2_000
    LINK_EVERY = 4    # ~25% of posts carry an attribution link
    VIDEO_EVERY = 6   # of the rest, ~1 in 6 shares a real fishing video
    TIP_EVERY = 5     # ~20% of posts are standalone tips
    SPREAD_DAYS = 365 # spread timestamps across the past year
    LIKE_STRIDE = 7   # official accounts like a modest sample of each other's posts

    def self.run(...)
      new(...).run
    end

    def initialize(count: DEFAULT_COUNT, logger: nil)
      @count = count
      @logger = logger
    end

    def run
      accounts = upsert_accounts
      posts = upsert_posts(accounts)
      spots = SpotSeeder.new(accounts).run
      seed_official_likes(accounts, posts)
      log "Starter feed ready: #{accounts.size} accounts, #{posts.size} posts, " \
          "#{spots.size} spots, #{Like.count} likes"
      posts
    end

    private

    def upsert_accounts
      load_yaml('accounts.yml').map do |attrs|
        user = User.find_or_initialize_by(email: attrs.fetch('email'))
        assign_new_credentials(user) if user.new_record?
        user.update!(profile_attributes(attrs))
        AvatarFetcher.attach_to(user)
        user
      end
    end

    def profile_attributes(attrs)
      { official: true, display_name: attrs['display_name'], bio: attrs['bio'],
        experience_level: attrs['experience_level'],
        favorite_species: attrs['favorite_species'],
        home_water: attrs['home_water'],
        fishing_styles: Array(attrs['fishing_styles']) }
    end

    def assign_new_credentials(user)
      password = SecureRandom.hex(16)
      user.password = password
      user.password_confirmation = password
      user.agreed_to_terms = true
      user.skip_confirmation! # seeded official personas are pre-verified
    end

    def upsert_posts(accounts)
      @content = load_yaml('content.yml')
      @links = @content.fetch('links', [])
      @videos = load_yaml('videos.yml')
      now = Time.current

      Post.transaction do
        Array.new(@count) { |i| build_post(i, accounts, now) }
      end
    end

    def build_post(index, accounts, now)
      rng = Random.new(index)
      post = Post.find_or_initialize_by(seed_key: "starter-feed-#{index}")
      post.user = accounts[index % accounts.size]
      post.body = compose_body(rng)
      post.created_at = now - rng.rand(0...(SPREAD_DAYS * 86_400))
      attach_media(post, index)
      post.save!
      post
    end

    # ~25% of posts link to a resource; of the remainder, a slice share a real
    # fishing video. link_provider is derived by Post's assign_link_provider
    # callback (YouTube auto-embeds; web links unfurl into a card).
    def attach_media(post, index)
      if @links.any? && (index % LINK_EVERY).zero?
        link = @links[index % @links.size]
        post.assign_attributes(link_url: link.fetch('url'), link_title: link['title'])
      elsif @videos.any? && (index % VIDEO_EVERY).zero?
        attach_video(post, @videos[index % @videos.size])
      end
    end

    def attach_video(post, video)
      post.assign_attributes(link_url: video.fetch('url'), link_title: video['title'],
                             link_image_url: video['link_image_url'])
    end

    def compose_body(rng)
      return @content.fetch('tips').sample(random: rng) if rng.rand(TIP_EVERY).zero?

      bait = @content.fetch('baits').sample(random: rng)
      format(@content.fetch('reports').sample(random: rng),
             species: @content.fetch('species').sample(random: rng),
             location: @content.fetch('locations').sample(random: rng),
             bait: bait, bait_cap: bait.capitalize)
    end

    # Modest, honest engagement: official accounts liking each other's posts.
    def seed_official_likes(accounts, posts)
      posts.each_with_index do |post, i|
        next unless (i % LIKE_STRIDE).zero?

        liker = accounts[(i + 1) % accounts.size]
        next if liker == post.user

        Like.find_or_create_by(user: liker, likeable: post)
      end
    end

    def load_yaml(name)
      YAML.safe_load_file(DATA_DIR.join(name)) || []
    end

    def log(message)
      @logger&.call(message)
    end
  end
end
