# frozen_string_literal: true

require 'rails_helper'

# The database, not the models, is what stops a duplicate join row: none of
# these models validates uniqueness, and a double-submit can beat a validation
# anyway. These examples pin the constraints the rest of the app now relies on.
RSpec.describe 'join-table constraints' do
  let!(:user) { create(:user) }
  let!(:spot) { create(:spot, users: [user]) }
  let!(:trip) { create(:trip, users: [user], spots: [spot]) }

  # A savepoint, so the failed insert does not poison the example's transaction.
  def attempt(&)
    ActiveRecord::Base.transaction(requires_new: true, &)
  end

  it 'refuses a second user_spots row for the same user and spot' do
    expect { attempt { UserSpot.create!(user: user, spot: spot) } }.to raise_error(ActiveRecord::RecordNotUnique)
    expect(UserSpot.where(user: user, spot: spot).count).to eq(1)
  end

  it 'refuses a second spot_trips row for the same trip and spot' do
    expect { attempt { trip.spots << spot } }.to raise_error(ActiveRecord::RecordNotUnique)
    expect(SpotTrip.where(trip_id: trip.id, spot_id: spot.id).count).to eq(1)
  end

  it 'refuses a second trip_users row for the same trip and user' do
    expect { attempt { trip.users << user } }.to raise_error(ActiveRecord::RecordNotUnique)
    expect(TripUser.where(trip_id: trip.id, user_id: user.id).count).to eq(1)
  end

  it 'refuses a second prospect with the same email even when validation is skipped' do
    create(:email_prospect, email: 'lead@example.com')

    expect { attempt { EmailProspect.new(email: 'lead@example.com').save!(validate: false) } }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end

  it 'refuses a join row that points at nothing' do
    expect { attempt { SpotTrip.insert_all!([{ trip_id: trip.id, spot_id: 0 }]) } }
      .to raise_error(ActiveRecord::InvalidForeignKey)
    expect { attempt { TripUser.insert_all!([{ trip_id: nil, user_id: user.id }]) } }
      .to raise_error(ActiveRecord::NotNullViolation)
  end

  it 'removes the join rows when a trip is deleted, and never the spots or anglers on it' do
    trip_id = trip.id

    expect { trip.destroy }.not_to(change { [Spot.count, User.count] })

    expect(SpotTrip.where(trip_id: trip_id)).to be_empty
    expect(TripUser.where(trip_id: trip_id)).to be_empty
  end

  it 'removes a spot from its trips when the spot is deleted, and keeps the trips' do
    expect { spot.destroy }.not_to change(Trip, :count)

    expect(SpotTrip.where(spot_id: spot.id)).to be_empty
    expect(trip.reload.users).to contain_exactly(user)
  end
end
