# frozen_string_literal: true

require 'rails_helper'

# The trips index renders every trip with a full spot card per attached spot.
# The cards' owners, likes and comment threads are batched for the page, so the
# statement count must not grow with the number of trips or spots.
RSpec.describe 'Trips index: query growth', type: :request do
  let(:viewer) { create(:user) }
  let(:buddy) { create(:user) }

  before { sign_in viewer }

  def trip_for(members, spots)
    create(:trip).tap do |trip|
      trip.users << members
      trip.spots << spots
    end
  end

  def engaged_spot
    create(:spot, users: [viewer]).tap do |spot|
      create(:like, likeable: spot, user: buddy)
      create(:comment, commentable: spot, user: viewer, body: 'Bring the net')
    end
  end

  # Two trips: one with two of the viewer's spots (liked and commented on),
  # one with a spot a trip buddy owns.
  def plan_trips
    trip_for([viewer], [engaged_spot, engaged_spot])
    trip_for([viewer, buddy], [create(:spot, users: [buddy])])
  end

  it 'stays flat as trips and their spots double' do
    small, large = expect_flat_query_count(grow: -> { plan_trips }) { get trips_path }

    expect(small.scan('m3-comments__count').size).to eq(3)
    expect(large.scan('m3-comments__count').size).to eq(6)
    expect(large.scan('Bring the net').size).to eq(4)
  end

  it 'keeps a buddy-owned private spot fuzzed for the viewer' do
    spot = create(:spot, users: [buddy], lat: 27.123456, long: -82.654321, city: nil, state: nil,
                         location: nil, address: nil)
    trip_for([viewer, buddy], [spot])

    get trips_path

    expect(response.body).to include('27.12', '-82.65')
    expect(response.body).not_to include('27.123456', '-82.654321')
  end

  it 'still shows the empty state for a trip with no spots' do
    trip_for([viewer], [])

    get trips_path

    expect(response.body).to include("You don't have attached to this trip!")
  end
end
