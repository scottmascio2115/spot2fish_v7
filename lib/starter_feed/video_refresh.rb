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

    def initialize(videos:, posts_per_user: POSTS_PER_USER, logger: nil)
      @videos = Array(videos).uniq { |video| video['url'] }
      @posts_per_user = posts_per_user
      @logger = logger
    end

    def run
      accounts = User.official.order(:id).to_a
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

    def replace_posts(accounts)
      queue = @videos.shuffle
      now = Time.current

      Post.transaction do
        deleted = Post.where(user: accounts).destroy_all.size
        created = accounts.sum do |account|
          @posts_per_user.times { create_post(account, queue.shift, now) }
          @posts_per_user
        end
        log("Replaced persona posts: #{deleted} deleted, #{created} created")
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

    def log(message)
      @logger&.call(message)
    end
  end
end
