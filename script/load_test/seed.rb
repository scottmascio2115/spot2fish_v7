# frozen_string_literal: true

# Fills an empty load-test database with the world in goals.yml. Run by
# script/load_test.rb through `rails runner`. Plain SQL, so 50,000 rows take
# seconds and no callback runs (no emails, no geocoding, no photo screening).

require 'yaml'

connection = ActiveRecord::Base.connection
unless connection.current_database.include?('load_test')
  abort 'The load-test seed only runs in a database named *load_test*.'
end

world = YAML.safe_load_file(File.join(__dir__, 'goals.yml')).fetch('world')
anglers, spots, catches, posts = world.values_at('anglers', 'spots', 'catches', 'posts')
password = connection.quote(User.new(password: ENV.fetch('LOAD_TEST_PASSWORD')).encrypted_password)

tables = connection.tables - %w[schema_migrations ar_internal_metadata]
connection.execute("TRUNCATE #{tables.map { |t| connection.quote_table_name(t) }.join(', ')} RESTART IDENTITY CASCADE")
connection.execute(<<~SQL)
  INSERT INTO users (email, encrypted_password, display_name, agreed_to_terms, confirmed_at, created_at, updated_at)
    SELECT 'angler' || n || '@example.test', #{password}, 'Angler ' || n, true, now(),
           now() - n * interval '1 hour', now() FROM generate_series(1, #{anglers}) n;
  INSERT INTO fishes (name, water_type, created_at, updated_at)
    SELECT 'Load fish ' || n, 'freshwater', now(), now() FROM generate_series(1, 60) n;
  INSERT INTO spots (name, lat, long, city, state, country, text, visibility, slug, created_at, updated_at)
    SELECT 'Load spot ' || n, 26 + (n * 7 % 2000) / 100.0, -120 + (n * 13 % 4500) / 100.0,
           'City ' || n % 300, (ARRAY['Florida','Ohio','Michigan','Texas','Maine'])[1 + n % 5], 'United States',
           'Works best on an incoming tide.', (n % 2) * 2, 'load-spot-' || n, now() - n * interval '9 minutes', now()
      FROM generate_series(1, #{spots}) n;
  INSERT INTO user_spots (user_id, spot_id, created_at, updated_at)
    SELECT 1 + n % #{anglers}, n, now(), now() FROM generate_series(1, #{spots}) n;
  INSERT INTO follows (follower_id, followed_id, created_at, updated_at)
    SELECT a, 1 + (a + f * 37) % #{anglers}, now(), now()
      FROM generate_series(1, #{anglers}) a, generate_series(1, 20) f
     WHERE a <> 1 + (a + f * 37) % #{anglers};
  INSERT INTO catches (user_id, spot_id, fish_id, weight, length, caught_at, public, created_at, updated_at)
    SELECT 1 + n % #{anglers}, CASE WHEN n <= #{spots} THEN n END, 1 + n % 60, 1 + n % 9, 10 + n % 20,
           now() - n * interval '7 minutes', n % 2 = 0, now() - n * interval '7 minutes', now()
      FROM generate_series(1, #{catches}) n;
  INSERT INTO posts (user_id, body, link_url, link_provider, link_title, created_at, updated_at)
    SELECT 1 + n % #{anglers}, 'Load post ' || n,
           CASE WHEN n % 3 = 0 THEN 'https://www.youtube.com/watch?v=VKieO1LZz6w' END,
           CASE WHEN n % 3 = 0 THEN 'youtube' END, CASE WHEN n % 3 = 0 THEN 'Video ' || n END,
           now() - n * interval '11 minutes', now()
      FROM generate_series(1, #{posts}) n;
  INSERT INTO likes (user_id, likeable_type, likeable_id, created_at, updated_at)
    SELECT 1 + n % #{anglers}, 'Post', 1 + n % #{posts}, now(), now() FROM generate_series(1, 20000) n
    ON CONFLICT DO NOTHING;
  INSERT INTO comments (user_id, body, commentable_type, commentable_id, created_at, updated_at)
    SELECT 1 + n % #{anglers}, 'Nice one', 'Post', 1 + n % #{posts}, now(), now() FROM generate_series(1, 10000) n;
SQL
%w[users spots user_spots follows catches posts likes comments].each { |t| connection.execute("ANALYZE #{t}") }

puts "Seeded #{User.count} anglers, #{Spot.count} spots, #{Catch.count} catches, #{Post.count} posts."
