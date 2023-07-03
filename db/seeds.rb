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
