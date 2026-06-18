# frozen_string_literal: true

puts "\n== Seeding the database =="

# Create 10 regular users using Factory Bot
10.times do
  FactoryBot.create(:user, encrypted_password: Devise::Encryptor.digest(User, 'password'))
end

# Create an admin user using Factory Bot
FactoryBot.create(:user, :admin, encrypted_password: Devise::Encryptor.digest(User, 'password'))
FactoryBot.create(:user, email: 'fisherman@spot2fish.com',
                         encrypted_password: Devise::Encryptor.digest(User, 'password'))
FactoryBot.create(:user, email: 'fisherwoman@spot2fish.com',
                         encrypted_password: Devise::Encryptor.digest(User, 'password'))
FactoryBot.create(:user, email: 'admin@spot2fish.com', encrypted_password: Devise::Encryptor.digest(User, 'password'))
FactoryBot.create(:user, email: 'local@spot2fish.com', encrypted_password: Devise::Encryptor.digest(User, 'password'))

t = FactoryBot.create(:trip, name: 'Everglades Trip')

FactoryBot.create_list(:trip_email, 5, trip_id: t.id)
t.spots << FactoryBot.create_list(:spot, 5)
t.users << FactoryBot.create_list(:user, 5)

# Create 25 spots for each user
User.all.each do |user|
  25.times do
    user.spots << FactoryBot.create(:spot)
  end
end

# == Fishing Crew demo data ==
# Build a small social graph so Discover, profiles, and spot sharing all have
# something to show in development.
puts "\n== Seeding Fishing Crew (follows, public & shared spots) =="

FLAGSHIP_EMAILS = %w[fisherman@spot2fish.com fisherwoman@spot2fish.com].freeze

named = User.where(email: FLAGSHIP_EMAILS + %w[admin@spot2fish.com local@spot2fish.com]).to_a
extras = User.where.not(id: named.map(&:id)).limit(6).to_a
crew = named + extras
flagships = User.where(email: FLAGSHIP_EMAILS).to_a

# Mutual follows between every crew member and the two flagship anglers (and the
# flagships with each other). "Follow" surfaces the followed angler's public
# spots in Discover; following back lets the flagship share private spots.
flagships.each do |star|
  crew.each do |user|
    next if user == star

    user.follow(star)
    star.follow(user)
  end
end

# Make roughly a third of each crew member's spots public so they appear in the
# Discover feed of their followers.
crew.each do |user|
  user.spots.order(:id).each_with_index do |spot, index|
    spot.update!(visibility: :public_spot) if (index % 3).zero?
  end
end

# Each flagship shares a couple of "honey hole" spots with anglers it follows,
# exercising the shared visibility level and the SpotShare grants.
flagships.each do |star|
  recipients = star.following.limit(3).pluck(:id)
  next if recipients.empty?

  star.spots.order(:id).offset(8).limit(2).each do |spot|
    spot.update!(visibility: :shared, shared_user_ids: recipients)
  end
end

# A couple of clearly-named public spots for tidy demos.
User.find_by(email: 'fisherman@spot2fish.com')
    &.spots&.<<(FactoryBot.create(:spot, :public, name: 'Mangrove Flats'))
User.find_by(email: 'fisherwoman@spot2fish.com')
    &.spots&.<<(FactoryBot.create(:spot, :public, name: 'Sunset Pier'))

puts "  Follows: #{Follow.count} · " \
     "public spots: #{Spot.public_spots.count} · " \
     "shared grants: #{SpotShare.count}"

puts "\n== Seeding feed posts, profiles & likes =="

# Give the flagship anglers a display name + bio so profiles read nicely.
{
  'fisherman@spot2fish.com' => ['Captain Joe', 'Inshore guide chasing snook and redfish on the flats.'],
  'fisherwoman@spot2fish.com' => ['Marina Reyes', 'Offshore junkie. Will trade reef coordinates for coffee.']
}.each do |email, (display_name, bio)|
  User.find_by(email: email)&.update!(display_name: display_name, bio: bio)
end

POST_BODIES = [
  'Tight lines this morning — the bite was on before sunrise. 🎣',
  'Anyone else having luck with live shrimp this week?',
  'Found a new honey hole. Sharing the spot with my crew only. 🤫',
  'Released a beautiful 32" redfish today. Catch and release, folks!',
  'Wind finally laid down. Heading offshore tomorrow — who is in?'
].freeze

crew.each_with_index do |user, index|
  body = POST_BODIES[index % POST_BODIES.length]
  user.posts.create!(body: body, created_at: index.hours.ago)
end

# Sprinkle a few likes across the seeded posts.
Post.order(:id).each do |post|
  crew.first(3).each do |liker|
    next if liker == post.user

    liker.likes.find_or_create_by(likeable: post)
  end
end

puts "  Posts: #{Post.count} · likes: #{Like.count}"

puts "\n== Seeding blog posts =="

# Long-form blog content lives in docs/*.md. Those files may be absent in some
# checkouts, so fall back to a placeholder rather than crashing the seed.
read_doc = lambda do |filename, title|
  path = Rails.root.join('docs', filename)
  File.exist?(path) ? File.read(path) : "# #{title}\n\n_Full article coming soon._"
end

blog_posts_data = [
  {
    title: 'Best Fishing Ponds in Tampa Bay: A Local Angler\'s Guide',
    slug: 'best-fishing-ponds-tampa-bay',
    published_date: Date.new(2026, 1, 1),
    content: read_doc.call('spot2fish_blog_post.md', 'Best Fishing Ponds in Tampa Bay')
  },
  {
    title: 'Fishing Resources for Tampa Bay Anglers',
    slug: 'fishing-resources-tampa-bay',
    published_date: Date.new(2026, 1, 10),
    content: read_doc.call('spot2fish_resources_page.md', 'Fishing Resources for Tampa Bay Anglers')
  },
  {
    title: 'Understanding Pond Ecosystems: What Every Angler Should Know',
    slug: 'understanding-pond-ecosystems',
    published_date: Date.new(2026, 1, 5),
    content: read_doc.call('spot2fish_ecosystem_guide.md', 'Understanding Pond Ecosystems')
  }
]

blog_posts_data.each do |data|
  BlogPost.find_or_create_by!(slug: data[:slug]) do |post|
    post.title = data[:title]
    post.content = data[:content]
    post.published_date = data[:published_date]
  end
end

puts "Created #{BlogPost.count} blog posts"

# == Fish species catalog + demo catches ==
puts "\n== Seeding fish species & demo catches =="

YAML.safe_load_file(Rails.root.join('db/data/fish_species.yml')).each do |attrs|
  Fish.find_or_initialize_by(name: attrs['name']).update!(attrs.except('name'))
end
puts "Seeded #{Fish.count} fish species"

# Give anglers who own spots a handful of catches so the logbook and feed have
# something to show. A couple are public so they surface in the Fishing Crew feed.
baits = ['Spinnerbait', 'Live shrimp', 'Crankbait', 'Plastic worm', 'Topwater plug']
User.joins(:spots).distinct.find_each do |angler|
  next if angler.catches.exists?

  angler.spots.limit(3).each_with_index do |spot, i|
    angler.catches.create!(
      spot: spot,
      fish: Fish.order('RANDOM()').first,
      weight: (1.0 + (rand * 8)).round(1),
      length: rand(8..31).to_f,
      bait_used: baits.sample,
      caught_at: rand(60).days.ago,
      weather_conditions: ['Sunny, light wind', 'Overcast', 'Falling pressure after rain'].sample,
      public: i.zero?
    )
  end
end
puts "Seeded #{Catch.count} demo catches"
