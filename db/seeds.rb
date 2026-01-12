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
    user.labels << FactoryBot.create(:label)
  end
end

puts "\n== Seeding blog posts =="

blog_posts_data = [
  {
    title: 'Best Fishing Ponds in Tampa Bay: A Local Angler\'s Guide',
    slug: 'best-fishing-ponds-tampa-bay',
    published_date: Date.new(2026, 1, 15),
    content: File.read(Rails.root.join('docs', 'spot2fish_blog_post.md'))
  },
  {
    title: 'Fishing Resources for Tampa Bay Anglers',
    slug: 'fishing-resources-tampa-bay',
    published_date: Date.new(2026, 1, 10),
    content: File.read(Rails.root.join('docs', 'spot2fish_resources_page.md'))
  },
  {
    title: 'Understanding Pond Ecosystems: What Every Angler Should Know',
    slug: 'understanding-pond-ecosystems',
    published_date: Date.new(2026, 1, 5),
    content: File.read(Rails.root.join('docs', 'spot2fish_ecosystem_guide.md'))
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
