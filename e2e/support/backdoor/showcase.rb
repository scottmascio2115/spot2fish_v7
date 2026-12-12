# frozen_string_literal: true

module E2eBackdoor
  # A small, fixed world for the gates (e2e/gates/): one angler ("me") with a
  # spot, a trip, a catch and a post of their own, following a crew member whose
  # public spot, catches (one holding trophies), posts (text, photo, video link,
  # commented) fill the feed, plus a pending report for the admin queue. Every
  # page the gates open then has real content, and the same amount on every run.
  module Showcase
    PHOTO = Rails.root.join('app/assets/images/avatars/default-01.png')

    module_function

    # payload: { run:, me_id:, crew_id: }
    def create(payload)
      run = payload.fetch('run')
      me = User.find(payload.fetch('me_id'))
      crew = User.find(payload.fetch('crew_id'))
      fish = Fish.create!(name: "Gatefish #{run}", water_type: 'freshwater')

      public_spot = spot(crew, "Gate Pier #{run}", :public_spot)
      my_spot = spot(me, "Gate Cove #{run}", :private_spot)
      trophy_catch = angler_catch(crew, fish, public_spot, weight: 6.4, length: 22.5)
      angler_catch(crew, fish, nil, weight: 2.1, length: 14.0)
      my_catch = angler_catch(me, fish, my_spot, weight: 3.3, length: 17.0)
      posts = posts(crew, me, run)
      trip = trip(me, my_spot, run)
      Report.create!(user: me, reportable: posts[:reported], reason: 'Spam')

      { fish_slug: fish.try(:slug), public_spot: { id: public_spot.id, slug: public_spot.slug },
        my_spot_id: my_spot.id, my_catch_id: my_catch.id, trip_id: trip.id, post_id: posts[:commented].id,
        trophy_id: trophy_catch.trophies.first&.id }
    end

    def spot(owner, name, visibility)
      Spot.create!(name: name, lat: 27.7634, long: -82.6403, visibility: visibility, city: 'St. Petersburg',
                   state: 'Florida', country: 'United States', user_ids: [owner.id],
                   text: 'Works best on an incoming tide. Park at the north lot.')
    end

    def angler_catch(owner, fish, spot, weight:, length:)
      record = owner.catches.new(fish: fish, spot: spot, caught_at: 2.days.ago, weight: weight, length: length,
                                 public: true, bait_used: 'Live shrimp', weather_conditions: 'Overcast, light wind')
      attach(record)
      record.save!
      record
    end

    def posts(crew, viewer, run)
      commented = crew.posts.create!(body: "Slow morning, then the bite turned on. #{run}")
      commented.comments.create!(user: viewer, body: 'Nice work out there.')
      commented.likes.create!(user: viewer)
      with_photo = crew.posts.new(body: "Photo from the pier #{run}")
      attach(with_photo)
      with_photo.save!
      crew.posts.create!(body: "Worth a watch #{run}", link_url: 'https://www.youtube.com/watch?v=VKieO1LZz6w')
      viewer.posts.create!(body: "My own note #{run}")
      # Reported content is hidden from feeds until an admin reviews it.
      { commented: commented, reported: crew.posts.create!(body: "Buy cheap lures here #{run}") }
    end

    def trip(owner, spot, run)
      trip = Trip.create!(name: "Gate Trip #{run}", start_date: 3.days.from_now, end_date: 5.days.from_now,
                          creator: owner)
      trip.users << owner
      trip.spots << spot
      trip
    end

    # A committed house asset, flagged so no moderation job (and no call to the
    # screening stub) is involved.
    def attach(record)
      record.skip_photo_moderation = true
      record.photo.attach(io: PHOTO.open, filename: 'gate.png', content_type: 'image/png')
    end
  end
end
