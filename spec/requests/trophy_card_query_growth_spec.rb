# frozen_string_literal: true

require 'rails_helper'

# Trophy cards carry a like button, which reads `trophy.likes`. The feed and
# profile sources eager-load it; without that every trophy card costs its own
# likes query. Each example doubles the trophies on the page and expects the
# statement count to stay flat.
RSpec.describe 'Trophy cards on list pages: query growth', type: :request do
  let(:viewer) { create(:user) }
  let(:angler) { create(:user) }

  before do
    sign_in viewer
    viewer.follow(angler)
  end

  # Two photographed public catches of new species: each wins both of its
  # species' trophies (length + weight), so one batch is 2 catches + 4 trophies.
  def land_trophy_catches
    2.times do
      catch = create(:catch, :public, :with_photo, user: angler, fish: create(:fish))
      catch.trophies.each { |trophy| create(:like, likeable: trophy, user: viewer) }
    end
  end

  def trophy_cards(body)
    body.scan('<article class="m3-trophy-card').size
  end

  def expect_flat_and_doubled(&request)
    small, large = expect_flat_query_count(grow: -> { land_trophy_catches }, &request)

    expect(trophy_cards(small)).to eq(4)
    expect(trophy_cards(large)).to eq(8)
  end

  it 'stays flat on the feed blend' do
    expect_flat_and_doubled { get feed_path(seed: 7) }
  end

  it "stays flat on the feed's Catches tab" do
    expect_flat_and_doubled { get feed_path(type: 'catches') }
  end

  it 'stays flat on a profile timeline' do
    expect_flat_and_doubled { get profile_path(angler) }
  end

  it 'still shows each trophy card its own like state' do
    land_trophy_catches
    liked, unliked = Trophy.order(:id).first(2)
    unliked.likes.destroy_all

    get feed_path(type: 'catches')

    expect(response.body).to include(like_path(liked.likes.first))
    expect(response.body).to include(CGI.escapeHTML(likes_path(likeable_type: 'Trophy', likeable_id: unliked.id)))
  end
end
