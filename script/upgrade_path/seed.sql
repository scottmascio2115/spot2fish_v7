-- Data for the upgrade-path check (bin/ci-upgrade-path).
--
-- Written as raw SQL against the schema of the DEPLOYED commit, so it depends
-- on no model and no factory of today's code. It is loaded before the release
-- command runs, i.e. into a database that looks like production did before the
-- first deploy of main: the old tables, the old columns, no constraints on the
-- join tables.
--
-- Two kinds of rows:
--   * ordinary content, including rows at the edges of what the old schema
--     allowed (NULLs in optional columns, legacy two-letter state codes,
--     unconfirmed and pre-terms users, a soft-deleted spot, polymorphic rows
--     whose target is gone). ALL of it must come out of the migrations
--     byte-for-byte unchanged, with one documented exception: a spot's legacy
--     two-letter state code becomes the full state name (and its updated_at
--     moves forward).
--   * deliberately dirty join rows and prospects, which the constraint
--     migrations must delete or merge: exactly these and nothing else.
--     script/upgrade_path/verify_data.rb holds the expected outcome.
--
-- Every address is on the reserved example.test domain; nothing here is real.
-- :pw_hash is a bcrypt hash of a throwaway password, passed in by the caller
-- (psql -v), so the page check can sign in through the real form.

\set ON_ERROR_STOP on
BEGIN;

-- ---------------------------------------------------------------- users
INSERT INTO users (id, email, encrypted_password, admin, created_at, updated_at, sign_in_count,
                   current_sign_in_at, last_sign_in_at, current_sign_in_ip, last_sign_in_ip,
                   agreed_to_terms, email_enrolled, display_name, bio, birthdate, official,
                   experience_level, favorite_species, home_water, fishing_styles,
                   confirmation_token, confirmed_at, confirmation_sent_at, unconfirmed_email,
                   founder, smoke_test, reset_password_token, reset_password_sent_at,
                   feature_announcement_sent_at, ios_announcement_sent_at) VALUES
  -- 1: admin, founder
  (1, 'admin@example.test', :'pw_hash', true, now() - interval '400 days', now() - interval '2 days', 57,
   now() - interval '2 days', now() - interval '9 days', '203.0.113.10', '203.0.113.11',
   true, true, 'Harbor Master', 'Runs the dock.', '1980-04-02', false,
   'Pro / Guide', 'Snook', 'Tampa Bay', '{Fly,Saltwater}',
   NULL, now() - interval '399 days', now() - interval '400 days', NULL,
   true, false, NULL, NULL, now() - interval '100 days', now() - interval '30 days'),
  -- 2: an ordinary, active angler (the signed-in user of the page check)
  (2, 'angler@example.test', :'pw_hash', false, now() - interval '300 days', now() - interval '1 day', 12,
   now() - interval '1 day', now() - interval '3 days', '198.51.100.7', '198.51.100.7',
   true, true, 'Reel Deal', 'Bass before breakfast.', '1991-09-17', false,
   'Intermediate', 'Largemouth Bass', 'Lake Fork', '{Bass,Kayak,Freshwater}',
   NULL, now() - interval '299 days', now() - interval '300 days', NULL,
   false, false, NULL, NULL, NULL, NULL),
  -- 3: a second ordinary angler
  (3, 'crew@example.test', :'pw_hash', false, now() - interval '200 days', now() - interval '20 days', 3,
   now() - interval '20 days', now() - interval '21 days', '198.51.100.8', '198.51.100.9',
   true, true, 'Tide Chaser', NULL, '1975-01-30', false,
   'Advanced', NULL, NULL, '{Surf}',
   NULL, now() - interval '199 days', now() - interval '200 days', NULL,
   false, false, NULL, NULL, NULL, NULL),
  -- 4: signed up, never confirmed, never signed in
  (4, 'unconfirmed@example.test', :'pw_hash', false, now() - interval '5 days', now() - interval '5 days', 0,
   NULL, NULL, NULL, NULL,
   true, true, NULL, NULL, '2001-06-06', false,
   NULL, NULL, NULL, '{}',
   'upgrade-path-confirmation-token', NULL, now() - interval '5 days', NULL,
   false, false, NULL, NULL, NULL, NULL),
  -- 5: from before the terms gate: never agreed, opted out of email
  (5, 'preterms@example.test', :'pw_hash', false, now() - interval '900 days', now() - interval '800 days', 1,
   now() - interval '800 days', now() - interval '800 days', '192.0.2.1', '192.0.2.1',
   false, false, NULL, NULL, NULL, false,
   NULL, NULL, NULL, '{}',
   NULL, now() - interval '900 days', NULL, NULL,
   false, false, NULL, NULL, NULL, NULL),
  -- 6: official house persona
  (6, 'persona@example.test', :'pw_hash', false, now() - interval '150 days', now() - interval '150 days', 0,
   NULL, NULL, NULL, NULL,
   true, false, 'Captain Example', 'House account.', NULL, true,
   'Pro / Guide', 'Redfish', 'Gulf Coast', '{Saltwater,Trolling}',
   NULL, now() - interval '150 days', NULL, NULL,
   false, false, NULL, NULL, NULL, NULL),
  -- 7: the smoke-test account
  (7, 'smoke@example.test', :'pw_hash', false, now() - interval '60 days', now() - interval '60 days', 400,
   now() - interval '1 hour', now() - interval '7 hours', '192.0.2.50', '192.0.2.50',
   true, false, 'Smoke Test', NULL, '1990-01-01', false,
   NULL, NULL, NULL, '{}',
   NULL, now() - interval '60 days', NULL, NULL,
   false, true, NULL, NULL, NULL, NULL),
  -- 8: every nullable flag NULL, a pending password reset and email change,
  --    a mixed-case address written before emails were downcased, non-ASCII text
  (8, 'Mixed.Case+tag@Example.test', '', false, now() - interval '1000 days', now() - interval '1000 days', 0,
   NULL, NULL, NULL, NULL,
   NULL, NULL, 'Åsa "the Pike" O''Fisher 🎣', repeat('Long bio. ', 400), '1969-12-31', false,
   'Beginner', 'Pike', 'Mälaren', '{Ice,Tenkara,Centerpin}',
   NULL, now() - interval '999 days', NULL, 'changing@example.test',
   false, false, 'upgrade-path-reset-token', now() - interval '1 hour', NULL, NULL),
  -- 9: an angler whose content is reported and who is blocked by user 2
  (9, 'reported@example.test', :'pw_hash', false, now() - interval '40 days', now() - interval '39 days', 2,
   now() - interval '39 days', now() - interval '40 days', '192.0.2.77', '192.0.2.77',
   true, true, 'Loud Larry', NULL, '1988-08-08', false,
   NULL, NULL, NULL, '{}',
   NULL, now() - interval '40 days', NULL, NULL,
   false, false, NULL, NULL, NULL, NULL),
  -- 10: confirmed, owns nothing at all
  (10, 'empty@example.test', :'pw_hash', false, now() - interval '10 days', now() - interval '10 days', 1,
   now() - interval '10 days', now() - interval '10 days', '192.0.2.99', '192.0.2.99',
   true, true, NULL, NULL, '1999-03-03', false,
   NULL, NULL, NULL, '{}',
   NULL, now() - interval '10 days', NULL, NULL,
   false, false, NULL, NULL, NULL, NULL);

-- ---------------------------------------------------------------- catalog
INSERT INTO fishes (id, name, scientific_name, water_type, description, created_at, updated_at) VALUES
  (1, 'Largemouth Bass', 'Micropterus salmoides', 'freshwater', 'A popular game fish.', now(), now()),
  (2, 'Snook', 'Centropomus undecimalis', 'saltwater', NULL, now(), now()),
  (3, 'Northern Pike', NULL, 'freshwater', NULL, now(), now());

-- ---------------------------------------------------------------- spots
-- visibility: 0 private, 1 shared, 2 public
INSERT INTO spots (id, name, created_at, updated_at, lat, long, city, state, country, address, visibility,
                   seed_key, slug, saltwater, freshwater, strategy, verified, deleted_at, text, location,
                   social_media, social_media_id, social_media_id_str, image, picture, avatar, extlocation,
                   date, rank, picture_file_name, picture_content_type, picture_file_size, picture_updated_at) VALUES
  (1, 'Example Pier', now() - interval '250 days', now() - interval '3 days', 27.7634, -82.6301,
   'St. Petersburg', 'Florida', 'United States', NULL, 2,
   NULL, 'example-pier-st-petersburg-florida', true, false, 'Live shrimp on the outgoing tide.', true, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- legacy two-letter state code, private
  (2, 'Secret Cove', now() - interval '240 days', now() - interval '240 days', 27.123456789, -82.987654321,
   'Sarasota', 'FL', 'United States', NULL, 0,
   NULL, NULL, true, false, NULL, NULL, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- legacy lower-case code, shared
  (3, 'Shared Jetty', now() - interval '180 days', now() - interval '180 days', 29.3013, -94.7977,
   'Galveston', 'tx', 'United States', NULL, 1,
   NULL, NULL, true, false, NULL, false, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- legacy code on a PUBLIC spot with a slug: reachable from the public pages
  (4, 'Public Dock', now() - interval '170 days', now() - interval '170 days', 32.7157, -117.1611,
   'San Diego', 'CA', 'United States', '1 Example Way', 2,
   NULL, 'public-dock-san-diego-ca', true, false, NULL, true, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- soft-deleted, still on a trip
  (5, 'Gone Fishing Hole', now() - interval '500 days', now() - interval '90 days', 44.9778, -93.2650,
   'Minneapolis', 'Minnesota', 'United States', NULL, 0,
   NULL, NULL, false, true, NULL, NULL, now() - interval '90 days',
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- seeded starter-feed spot owned by the house persona
  (6, 'Starter Ramp', now() - interval '150 days', now() - interval '150 days', 30.2672, -97.7431,
   'Austin', 'Texas', 'United States', NULL, 2,
   'upgrade-path-starter-spot', 'starter-ramp-austin-texas', false, true, NULL, true, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- never geocoded; the long-dead import columns are all populated
  (7, 'Imported Spot', now() - interval '2000 days', now() - interval '2000 days', -33.8688, 151.2093,
   NULL, NULL, NULL, NULL, 0,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL,
   'caught a big one here', 'Sydney Harbour', 'instagram', 12345678901234567890, '12345678901234567890',
   'https://images.example.test/a.jpg', 'https://images.example.test/b.jpg',
   'https://images.example.test/c.jpg', 'Circular Quay', '2021-02-03', 4,
   'old.jpg', 'image/jpeg', 12345, now() - interval '2000 days'),
  -- co-owned by two anglers (two user_spots rows that are NOT duplicates)
  (8, 'Shared Honey Hole', now() - interval '120 days', now() - interval '120 days', 35.0, -85.3,
   'Chattanooga', 'Tennessee', 'United States', NULL, 0,
   NULL, NULL, false, true, NULL, NULL, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- has no owner row at all
  (9, 'Ownerless Bank', now() - interval '700 days', now() - interval '700 days', 0, 0,
   NULL, 'N/A', NULL, NULL, 0,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
  -- public, with a report on it
  (10, 'Reported Reef', now() - interval '39 days', now() - interval '39 days', 25.7617, -80.1918,
   'Miami', 'Florida', 'United States', NULL, 2,
   NULL, 'reported-reef-miami-florida', true, false, NULL, false, NULL,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);

-- Spots carrying a state in every spelling old imports left behind, in more
-- rows than two batches of NormalizeLegacySpotStateCodes (1,000 a statement):
-- four legacy two-letter US codes that must become full names, and four
-- look-alikes that must not change (a Canadian province code, a two-letter
-- value that is no state, a full name, a blank). Private and owned by nobody,
-- so no page lists them.
INSERT INTO spots (id, name, created_at, updated_at, lat, long, city, state, country, visibility)
SELECT 200000 + n, 'Legacy import ' || n, now() - interval '900 days', now() - interval '900 days',
       30 + (n % 100) / 100.0, -90 - (n % 100) / 100.0, 'Somewhere',
       (ARRAY['NY', 'wa', ' or ', 'Nc', 'QC', 'ZZ', 'Georgia', ''])[1 + n % 8], 'United States', 0
FROM generate_series(1, 4800) AS n;

-- user_spots has had foreign keys from the start, so it can hold duplicates
-- but no orphans. DIRTY: ids 5, 6 (copies of 4) and 13 (a later copy of 1).
INSERT INTO user_spots (id, spot_id, user_id, created_at, updated_at) VALUES
  (1, 1, 2, now() - interval '250 days', now() - interval '250 days'),
  (2, 2, 2, now() - interval '240 days', now() - interval '240 days'),
  (3, 3, 3, now() - interval '180 days', now() - interval '180 days'),
  (4, 4, 3, now() - interval '170 days', now() - interval '170 days'),
  (5, 4, 3, now() - interval '170 days', now() - interval '170 days'),
  (6, 4, 3, now() - interval '100 days', now() - interval '99 days'),
  (7, 5, 2, now() - interval '500 days', now() - interval '500 days'),
  (8, 6, 6, now() - interval '150 days', now() - interval '150 days'),
  (9, 7, 2, now() - interval '2000 days', now() - interval '2000 days'),
  (10, 8, 2, now() - interval '120 days', now() - interval '120 days'),
  (11, 8, 3, now() - interval '119 days', now() - interval '119 days'),
  (12, 10, 9, now() - interval '39 days', now() - interval '39 days'),
  (13, 1, 2, now() - interval '1 day', now() - interval '1 day');
-- DIRTY, in bulk: more copies of one pair than a delete batch holds (5,000),
-- so the batch loop has to go round more than once. All but id 10 go.
INSERT INTO user_spots (id, spot_id, user_id, created_at, updated_at)
SELECT 100000 + g, 8, 2, now() - interval '1 day', now() - interval '1 day' FROM generate_series(1, 5200) g;

INSERT INTO spot_shares (id, spot_id, user_id, created_at, updated_at) VALUES
  (1, 3, 2, now() - interval '100 days', now() - interval '100 days');

-- ---------------------------------------------------------------- trips
INSERT INTO trips (id, name, start_date, end_date, created_at, updated_at) VALUES
  (1, 'Solo dawn patrol', now() + interval '10 days', now() + interval '11 days', now() - interval '30 days', now() - interval '30 days'),
  (2, 'Crew weekend', now() + interval '20 days', now() + interval '23 days', now() - interval '29 days', now() - interval '2 days'),
  (3, 'Nobody came', now() - interval '300 days', now() - interval '299 days', now() - interval '310 days', now() - interval '310 days'),
  (4, 'Invited twice', now() + interval '5 days', now() + interval '6 days', now() - interval '20 days', now() - interval '20 days'),
  (5, 'One member left', now() - interval '60 days', now() - interval '58 days', now() - interval '70 days', now() - interval '70 days'),
  (6, 'Only broken rows', now() - interval '600 days', now() - interval '599 days', now() - interval '610 days', now() - interval '610 days'),
  (7, 'Old trip, deleted spot', now() - interval '400 days', now() - interval '399 days', now() - interval '410 days', now() - interval '410 days');

-- Clean rows: these are the ONLY spot_trips / trip_users rows that may exist
-- after the migrations (one of each).
INSERT INTO spot_trips (spot_id, trip_id) VALUES
  (1, 1), (2, 1), (1, 2), (3, 2), (8, 4), (1, 5),
  (5, 7), (4, 7);  -- spot 5 is soft-deleted: the row still exists, so this is not an orphan
INSERT INTO trip_users (trip_id, user_id) VALUES
  (1, 2),                  -- one member
  (2, 2), (2, 3), (2, 1),  -- several members
  (4, 3),                  -- one member once its copy below is gone
  (5, 2),                  -- one member once its orphan below is gone
  (7, 2), (7, 3);

-- DIRTY spot_trips rows, one of every kind.
INSERT INTO spot_trips (spot_id, trip_id) VALUES
  (1, 1), (1, 1),          -- duplicates (two extra copies)
  (5, 7),                  -- duplicate of a row whose spot is soft-deleted
  (NULL, 1), (1, NULL),    -- a NULL on either side
  (NULL, NULL),            -- and on both
  (9998, 1),               -- spot deleted
  (9998, 1),               -- ... and duplicated
  (1, 9999),               -- trip deleted
  (9998, 9999),            -- both deleted
  (NULL, 9999),            -- NULL and orphaned
  (9998, NULL);
-- DIRTY trip_users rows, one of every kind.
INSERT INTO trip_users (trip_id, user_id) VALUES
  (4, 3),                  -- the repeat invite: an exact copy
  (2, 2), (2, 2),          -- two extra copies
  (NULL, 2), (1, NULL),    -- a NULL on either side
  (6, NULL),               -- trip 6's only member row is broken
  (NULL, NULL),
  (5, 9997),               -- user deleted
  (5, 9997),               -- ... and duplicated
  (9999, 2),               -- trip deleted
  (9999, 9997),            -- both deleted
  (NULL, 9997),
  (9999, NULL);
-- DIRTY, in bulk: each kind of broken row outnumbers one delete batch (5,000).
INSERT INTO spot_trips (spot_id, trip_id) SELECT NULL, 2 FROM generate_series(1, 5100);
INSERT INTO spot_trips (spot_id, trip_id) SELECT 1, NULL FROM generate_series(1, 5100);
INSERT INTO spot_trips (spot_id, trip_id) SELECT 900000 + g, 2 FROM generate_series(1, 5100) g;
INSERT INTO spot_trips (spot_id, trip_id) SELECT 3, 900000 + g FROM generate_series(1, 5100) g;
INSERT INTO spot_trips (spot_id, trip_id) SELECT 3, 2 FROM generate_series(1, 5100);
INSERT INTO trip_users (trip_id, user_id) SELECT NULL, 3 FROM generate_series(1, 5100);
INSERT INTO trip_users (trip_id, user_id) SELECT 2, NULL FROM generate_series(1, 5100);
INSERT INTO trip_users (trip_id, user_id) SELECT 900000 + g, 3 FROM generate_series(1, 5100) g;
INSERT INTO trip_users (trip_id, user_id) SELECT 2, 900000 + g FROM generate_series(1, 5100) g;
INSERT INTO trip_users (trip_id, user_id) SELECT 2, 3 FROM generate_series(1, 5100);

-- trip_emails are invitations, not join rows: the migrations must leave all of
-- them alone, including the one with no trip and the repeated address.
INSERT INTO trip_emails (id, email, created_at, updated_at, trip_id) VALUES
  (1, 'invitee@example.test', now() - interval '29 days', now() - interval '29 days', 2),
  (2, 'invitee@example.test', now() - interval '20 days', now() - interval '20 days', 4),
  (3, 'nobody@example.test', now() - interval '600 days', now() - interval '600 days', NULL);

-- ---------------------------------------------------------------- catches and trophies
INSERT INTO catches (id, user_id, spot_id, fish_id, weight, length, bait_used, caught_at,
                     weather_conditions, notes, public, created_at, updated_at) VALUES
  (1, 2, 1, 1, 8.25, 23.5, 'Plastic worm', now() - interval '50 days', 'Overcast', 'Personal best.', true,
   now() - interval '50 days', now() - interval '50 days'),
  -- private, yet holding a trophy (what trophies:reevaluate_private exists for)
  (2, 2, 2, 2, 14.0, 34.0, NULL, now() - interval '45 days', NULL, NULL, false,
   now() - interval '45 days', now() - interval '45 days'),
  -- the public catch that trophy should pass to
  (3, 3, 3, 2, 9.5, 29.0, 'Live shrimp', now() - interval '44 days', 'Sunny', NULL, true,
   now() - interval '44 days', now() - interval '44 days'),
  -- private, no spot, no measurements, "public" left NULL
  (4, 2, NULL, 3, NULL, NULL, NULL, now() - interval '400 days', NULL, NULL, NULL,
   now() - interval '400 days', now() - interval '400 days'),
  -- public, reported
  (5, 9, 10, 1, 2.0, 12.0, NULL, now() - interval '39 days', NULL, 'Look at this!!!', true,
   now() - interval '39 days', now() - interval '39 days'),
  (6, 3, 4, 3, 11.0, 38.5, 'Spoon', now() - interval '10 days', NULL, NULL, true,
   now() - interval '10 days', now() - interval '10 days');

-- category: 0 length, 1 weight
INSERT INTO trophies (id, fish_id, catch_id, category, created_at, updated_at) VALUES
  (1, 1, 1, 0, now() - interval '50 days', now() - interval '50 days'),
  (2, 1, 1, 1, now() - interval '50 days', now() - interval '50 days'),
  (3, 2, 2, 1, now() - interval '45 days', now() - interval '45 days'),
  (4, 3, 6, 0, now() - interval '10 days', now() - interval '10 days');

-- ---------------------------------------------------------------- social
INSERT INTO posts (id, user_id, body, created_at, updated_at, link_url, link_provider, link_title,
                   link_description, link_image_url, seed_key) VALUES
  (1, 2, 'First light on the flats. 🌅', now() - interval '12 days', now() - interval '12 days',
   NULL, NULL, NULL, NULL, NULL, NULL),
  (2, 6, 'How to rig a Texas rig', now() - interval '11 days', now() - interval '11 days',
   'https://www.youtube.com/watch?v=aaaaaaaaaaa', 'youtube', 'Texas rig basics', 'A short how-to.',
   'https://i.ytimg.com/vi/aaaaaaaaaaa/hqdefault.jpg', 'upgrade-path-starter-post'),
  (3, 9, 'BUY CHEAP LURES', now() - interval '39 days', now() - interval '39 days',
   NULL, NULL, NULL, NULL, NULL, NULL),
  -- link only, no body
  (4, 3, NULL, now() - interval '8 days', now() - interval '8 days',
   'https://news.example.test/tides', 'link', NULL, NULL, NULL, NULL),
  (5, 3, repeat('A long post. ', 300), now() - interval '700 days', now() - interval '650 days',
   NULL, NULL, NULL, NULL, NULL, NULL);

INSERT INTO comments (id, user_id, body, created_at, updated_at, commentable_type, commentable_id) VALUES
  (1, 3, 'Nice one!', now() - interval '12 days', now() - interval '12 days', 'Post', 1),
  (2, 2, 'Fishes best at dusk.', now() - interval '100 days', now() - interval '100 days', 'Spot', 1),
  (3, 9, 'spam spam spam', now() - interval '39 days', now() - interval '39 days', 'Post', 2),
  -- its post was deleted long ago; no migration may tidy this away
  (4, 2, 'Comment on a post that is gone.', now() - interval '800 days', now() - interval '800 days', 'Post', 9999),
  (5, 1, 'Welcome aboard.', now() - interval '11 days', now() - interval '11 days', 'Post', 2);

INSERT INTO likes (id, user_id, likeable_type, likeable_id, created_at, updated_at) VALUES
  (1, 3, 'Post', 1, now() - interval '12 days', now() - interval '12 days'),
  (2, 2, 'Post', 2, now() - interval '11 days', now() - interval '11 days'),
  (3, 1, 'Post', 1, now() - interval '10 days', now() - interval '10 days'),
  (4, 2, 'Catch', 3, now() - interval '44 days', now() - interval '44 days'),
  (5, 3, 'Post', 9999, now() - interval '800 days', now() - interval '800 days');

INSERT INTO recasts (id, user_id, post_id, created_at, updated_at) VALUES
  (1, 3, 1, now() - interval '12 days', now() - interval '12 days');

INSERT INTO follows (id, follower_id, followed_id, created_at, updated_at) VALUES
  (1, 2, 3, now() - interval '190 days', now() - interval '190 days'),
  (2, 3, 2, now() - interval '189 days', now() - interval '189 days'),
  (3, 2, 6, now() - interval '140 days', now() - interval '140 days'),
  (4, 10, 2, now() - interval '9 days', now() - interval '9 days'),
  (5, 2, 1, now() - interval '9 days', now() - interval '9 days');

INSERT INTO blocks (id, blocker_id, blocked_id, created_at, updated_at) VALUES
  (1, 2, 9, now() - interval '38 days', now() - interval '38 days');

-- status: 0 pending, 1 reviewed, 2 dismissed
INSERT INTO reports (id, user_id, reportable_type, reportable_id, reason, status, created_at, updated_at) VALUES
  (1, 2, 'Post', 3, 'Spam', 0, now() - interval '38 days', now() - interval '38 days'),
  (2, 3, 'Spot', 10, 'Not a real place', 1, now() - interval '38 days', now() - interval '30 days'),
  (3, 2, 'Comment', 3, NULL, 2, now() - interval '38 days', now() - interval '30 days'),
  (4, 3, 'Catch', 5, 'Not a fish', 0, now() - interval '37 days', now() - interval '37 days'),
  (5, 1, 'Post', 9999, 'Its post is gone', 1, now() - interval '800 days', now() - interval '800 days');

-- ---------------------------------------------------------------- Skipper chats
INSERT INTO chats (id, user_id, created_at, updated_at) VALUES
  (1, 2, now() - interval '20 days', now() - interval '20 days'),
  (2, 3, now() - interval '2 days', now() - interval '2 days'),
  (3, 10, now() - interval '9 days', now() - interval '9 days');  -- no messages

INSERT INTO messages (id, chat_id, role, content, created_at, updated_at) VALUES
  (1, 1, 'user', 'What bait for snook at night?', now() - interval '20 days', now() - interval '20 days'),
  (2, 1, 'assistant', E'Try a live pilchard.\n\n* free-lined\n* near the **lights**', now() - interval '20 days', now() - interval '20 days'),
  (3, 1, 'system', 'You are Skipper.', now() - interval '20 days', now() - interval '20 days'),
  (4, 2, 'user', repeat('Tell me more. ', 500), now() - interval '2 days', now() - interval '2 days'),
  (5, 2, 'assistant', 'Vädret är bra för gädda. 天気がいい。', now() - interval '2 days', now() - interval '2 days');

-- ---------------------------------------------------------------- throttle logs
-- The migrations must keep every row. `rake throttle_logs:prune`, run by the
-- check afterwards, must delete exactly ids 4, 5 and 6 (older than 31 days).
INSERT INTO throttle_logs (id, ip, path, request_method, "timestamp", created_at, updated_at, user_id) VALUES
  (1, '198.51.100.7', '/ai/chat', 'POST', now() - interval '1 hour', now() - interval '1 hour', now() - interval '1 hour', 2),
  (2, '192.0.2.200', '/ai/chat', 'POST', now() - interval '2 hours', now() - interval '2 hours', now() - interval '2 hours', NULL),
  (3, '198.51.100.8', '/ai/chat', 'POST', now() - interval '30 days', now() - interval '30 days', now() - interval '30 days', 3),
  (4, '198.51.100.8', '/ai/chat', 'POST', now() - interval '32 days', now() - interval '32 days', now() - interval '32 days', 3),
  (5, '192.0.2.201', '/ai/chat', 'POST', now() - interval '400 days', now() - interval '400 days', now() - interval '400 days', NULL),
  (6, NULL, NULL, NULL, now() - interval '90 days', now() - interval '90 days', now() - interval '90 days', 9996),
  -- no timestamp at all: never matches the prune's range, so it stays
  (7, '192.0.2.202', '/ai/chat', 'POST', NULL, now() - interval '500 days', now() - interval '500 days', NULL);

-- ---------------------------------------------------------------- email prospects
-- DIRTY: 3 and 4 duplicate 2; 5 has no address; 8 duplicates 7; 10 duplicates 9.
-- The survivor of a group takes "unsubscribed if any copy was" and the earliest
-- announcement time, so row 2 must end up unsubscribed and marked as sent.
INSERT INTO email_prospects (id, email, created_at, updated_at, email_enrolled, ios_announcement_sent_at) VALUES
  (1, 'single@example.test', now() - interval '300 days', now() - interval '300 days', true, NULL),
  (2, 'twice@example.test', now() - interval '290 days', now() - interval '290 days', true, NULL),
  (3, 'twice@example.test', now() - interval '280 days', now() - interval '270 days', false, '2026-06-02 10:00:00'),
  (4, 'twice@example.test', now() - interval '260 days', now() - interval '260 days', true, '2026-06-01 09:00:00'),
  (5, NULL, now() - interval '250 days', now() - interval '250 days', true, NULL),
  -- differs from 2 only in case: the index compares exactly, so this one stays
  (6, 'Twice@Example.test', now() - interval '240 days', now() - interval '240 days', true, NULL),
  (7, '', now() - interval '230 days', now() - interval '230 days', true, NULL),
  (8, '', now() - interval '220 days', now() - interval '220 days', true, NULL),
  -- identical in every flag: the survivor must be left exactly as it was
  (9, 'same@example.test', now() - interval '210 days', now() - interval '210 days', false, '2026-06-03 08:00:00'),
  (10, 'same@example.test', now() - interval '200 days', now() - interval '200 days', false, '2026-06-03 08:00:00'),
  (11, 'unsubscribed@example.test', now() - interval '190 days', now() - interval '190 days', false, NULL);
-- DIRTY, in bulk: more duplicated addresses than one merge batch (5,000). The
-- second copy of each is unsubscribed, so every survivor must flip.
INSERT INTO email_prospects (id, email, created_at, updated_at, email_enrolled, ios_announcement_sent_at)
SELECT 100000 + g, 'bulk' || g || '@example.test', now() - interval '50 days', now() - interval '50 days', true, NULL
FROM generate_series(1, 5100) g;
INSERT INTO email_prospects (id, email, created_at, updated_at, email_enrolled, ios_announcement_sent_at)
SELECT 200000 + g, 'bulk' || g || '@example.test', now() - interval '40 days', now() - interval '40 days', false, NULL
FROM generate_series(1, 5100) g;
INSERT INTO email_prospects (id, email, created_at, updated_at, email_enrolled, ios_announcement_sent_at)
SELECT 300000 + g, NULL, now() - interval '40 days', now() - interval '40 days', true, NULL
FROM generate_series(1, 5100) g;

-- ---------------------------------------------------------------- the rest
INSERT INTO device_tokens (id, user_id, token, platform, last_seen_at, created_at, updated_at) VALUES
  (1, 2, 'upgrade-path-device-token', 'ios', now() - interval '1 day', now() - interval '30 days', now() - interval '1 day');

INSERT INTO abraham_histories (id, controller_name, action_name, tour_name, creator_id, created_at, updated_at) VALUES
  (1, 'feed', 'index', 'intro', 2, now() - interval '299 days', now() - interval '299 days'),
  (2, 'feed', 'index', 'intro', 1, now() - interval '399 days', now() - interval '399 days');

-- Explicit ids were used above, so move every sequence past them, as it would
-- be on a database that had handed those ids out itself.
DO $$
DECLARE
  name text;
BEGIN
  FOR name IN
    SELECT table_name FROM information_schema.columns
    WHERE table_schema = 'public' AND column_name = 'id' ORDER BY table_name
  LOOP
    IF pg_get_serial_sequence(quote_ident(name), 'id') IS NOT NULL THEN
      EXECUTE format('SELECT setval(pg_get_serial_sequence(%L, ''id''), GREATEST((SELECT COALESCE(MAX(id), 0) FROM %I), 1))',
                     quote_ident(name), name);
    END IF;
  END LOOP;
END $$;

COMMIT;
