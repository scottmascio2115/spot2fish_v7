# frozen_string_literal: true

puts "\n== Seeding the database =="

# Create 10 regular users using Factory Bot
10.times do
  FactoryBot.create(:user, encrypted_password: Devise::Encryptor.digest(User, 'password'))
end

# Create an admin user using Factory Bot
admin = FactoryBot.create(:user, :admin, encrypted_password: Devise::Encryptor.digest(User, 'password'))

# Create 25 spots for each user
User.all.each do |user|
  25.times do
    user.spots << FactoryBot.create(:spot)
  end
end
