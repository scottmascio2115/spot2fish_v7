# frozen_string_literal: true

# Idempotent setup for the founder's account (scott@spot2fish.com). Safe to run
# repeatedly in any environment:
#   - finds/creates the account and flags it founder + official
#   - upserts the founder's video posts (keyed by stable seed_key)
#   - makes the founder the first account to follow every existing user
#
#   bundle exec rake founder:backfill
namespace :founder do
  def founder_email
    'scott@spot2fish.com'
  end

  def founder_posts # rubocop:disable Metrics/MethodLength -- a literal list of the founder's video posts, no logic
    [
      { title: "MONSTER REDFISH ON TOPWATER + Shattering TWO PB's in Under an Hour!",
        url: 'https://www.youtube.com/watch?v=M06Xyf1oTp0' },
      { title: 'Roadside Fishing Florida Everglades For Big Snook',
        url: 'https://www.youtube.com/watch?v=lFmnQxgrPYY' },
      { title: '16-Pound Bass Caught on the Panorama',
        url: 'https://www.youtube.com/shorts/nTgYt0gKy2U' },
      { title: 'TOP 3 HUGE LARGEMOUTH BASS CAUGHT ON CAMERA! (compilation)',
        url: 'https://www.youtube.com/watch?v=n_rAGL_W1bo' },
      { title: 'Am I Dreaming?? -- Hooked Up To a True MONSTER Bass!',
        url: 'https://www.youtube.com/watch?v=4RfJKj-6toI' }
    ]
  end

  def founder_bio
    'Founder of Spot2Fish. Building the home for anglers to log spots, ' \
      'share catches, and swap fishing reports. Tight lines! 🎣'
  end

  desc 'Set up the founder account, its video posts, and follow every user (idempotent)'
  task backfill: :environment do
    ActiveRecord::Base.transaction do
      founder = upsert_founder
      posts = upsert_founder_posts(founder)
      followed = follow_all_users(founder)

      puts "Founder ready: #{founder.email} (founder=#{founder.founder?}, official=#{founder.official?}), " \
           "#{posts.size} posts, now following #{followed} user(s)."
    end
  end

  def upsert_founder
    user = User.find_or_initialize_by(email: founder_email)

    if user.new_record?
      password = SecureRandom.hex(16)
      user.password = password
      user.password_confirmation = password
      user.agreed_to_terms = true
      user.skip_confirmation!
    end

    user.update!(founder: true, official: true, display_name: 'Captain Scott', bio: founder_bio)
    user
  end

  def upsert_founder_posts(founder)
    founder_posts.each_with_index.map do |attrs, index|
      post = Post.find_or_initialize_by(seed_key: "founder-post-#{index + 1}")
      post.user = founder
      post.body = attrs[:title]
      post.link_url = attrs[:url]
      post.save!
      post
    end
  end

  def follow_all_users(founder)
    followed = 0
    User.where.not(id: founder.id).find_each do |user|
      follow = founder.follow(user)
      followed += 1 if follow&.persisted?
    end
    followed
  end
end
