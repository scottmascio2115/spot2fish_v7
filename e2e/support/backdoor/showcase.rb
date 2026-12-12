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

      mine = own_content(me, fish, run)
      theirs = crew_content(crew, me, fish, run)
      Report.create!(user: me, reportable: theirs[:reported], reason: 'Spam')
      describe(fish, mine, theirs)
    end

    def describe(fish, mine, theirs)
      { fish_slug: fish.try(:slug), public_spot: theirs[:spot].slice(:id, :slug),
        my_spot_id: mine[:spot].id, my_catch_id: mine[:catch].id, trip_id: mine[:trip].id,
        post_id: theirs[:commented].id, trophy_id: theirs[:catch].trophies.first&.id }
    end

    def own_content(owner, fish, run)
      spot = spot(owner, "Gate Cove #{run}", :private_spot)
      owner.posts.create!(body: "My own note #{run}")
      { spot: spot, catch: angler_catch(owner, fish, spot, weight: 3.3, length: 17.0), trip: trip(owner, spot, run) }
    end

    def crew_content(crew, viewer, fish, run)
      spot = spot(crew, "Gate Pier #{run}", :public_spot)
      trophy_catch = angler_catch(crew, fish, spot, weight: 6.4, length: 22.5)
      angler_catch(crew, fish, nil, weight: 2.1, length: 14.0)
      { spot: spot, catch: trophy_catch }.merge(posts(crew, viewer, run))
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
