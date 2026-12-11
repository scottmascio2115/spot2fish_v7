# frozen_string_literal: true

module StarterFeed
  # Nightly reset of the official personas' feed presence: every persona post
  # is replaced by POSTS_PER_USER fresh YouTube video posts (title = video
  # title), sourced from the trusted channels in top_fishing_channels.yml.
  # Run by `rake starter_feed:refresh_video_posts` (Heroku Scheduler).
  #
  # All-or-nothing: when the fetch comes back short (YouTube outage, quota,
  # bad key), existing posts are left untouched so the feed never goes empty —
  # yesterday's videos simply live one more day.
  class VideoRefresh
    POSTS_PER_USER = 20
    SPREAD_SECONDS = 24 * 60 * 60 # scatter created_at over the past day
    LIKES_PER_POST = 3..7 # honest cap: a persona post can hold at most (personas - author) likes

    def initialize(videos:, posts_per_user: POSTS_PER_USER, logger: nil)
      @videos = Array(videos).uniq { |video| video['url'] }
      @posts_per_user = posts_per_user
      @logger = logger
    end

    def run
      accounts = personas
      needed = accounts.size * @posts_per_user
      if accounts.empty? || @videos.size < needed
        log("Aborting: need #{needed} videos for #{accounts.size} accounts, have #{@videos.size}; " \
            'existing posts left untouched')
        return false
      end

      replace_posts(accounts)
      true
    end

    private

    # The house personas whose posts are replaced. The founder's account is
    # flagged `official` too (so new anglers auto-follow it), but it belongs
    # to a real person: its posts — the curated `founder:backfill` videos and
    # anything the founder writes — and the comments on them must survive the
    # nightly reset.
    def personas
      User.official.where(founder: false).order(:id).to_a
    end

    def replace_posts(accounts)
      queue = @videos.shuffle
      now = Time.current

      Post.transaction do
        deleted = Post.where(user: accounts).destroy_all.size
        liked = accounts.sum { |account| seed_account_posts(account, accounts, queue, now) }
        log("Replaced persona posts: #{deleted} deleted, #{accounts.size * @posts_per_user} created, " \
            "#{liked} likes seeded")
      end
    end

    # Creates one account's fresh posts; returns how many likes were seeded on them.
    def seed_account_posts(account, accounts, queue, now)
      @posts_per_user.times.sum do
        post = create_post(account, queue.shift, now)
        seed_likes(post, accounts)
      end
    end

    def create_post(account, video, now)
      Post.create!(
        user: account,
        body: video['title'],
        link_url: video.fetch('url'),
        link_title: video['title'],
        link_image_url: video['link_image_url'],
        created_at: now - rand(0...SPREAD_SECONDS)
      )
    end

    # Official→official engagement only; `sample` keeps likers distinct and
    # caps the count when fewer personas exist than the range asks for.
    def seed_likes(post, accounts)
      likers = (accounts - [post.user]).sample(rand(LIKES_PER_POST))
      likers.each { |liker| Like.create!(user: liker, likeable: post) }
      likers.size
    end

    def log(message)
      @logger&.call(message)
    end
  end
end
