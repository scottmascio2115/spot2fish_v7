# frozen_string_literal: true

require 'rails_helper'

# Attachment lookups (`avatar.attached?`, `photo.attached?`) are one query per
# record unless the list eager-loads them. Each example doubles the rows on
# the page and expects the statement count to stay flat.
RSpec.describe 'Attachment preloads on list pages: query growth', type: :request do
  let(:viewer) { create(:user) }

  before { sign_in viewer }

  def with_avatar(user)
    user.avatar.attach(io: StringIO.new('img'), filename: 'avatar.png', content_type: 'image/png')
    user
  end

  describe 'profile connections' do
    let(:star) { create(:user) }

    it "stays flat on an angler's followers list" do
      grow = -> { 3.times { with_avatar(create(:user)).follow(star) } }

      small, large = expect_flat_query_count(grow: grow) { get followers_profile_path(star) }

      expect(small.scan('m3-angler-card__avatar').size).to eq(3)
      expect(large.scan('m3-angler-card__avatar').size).to eq(6)
      expect(large.scan('<img class="m3-avatar"').size).to eq(6)
    end

    it "stays flat on an angler's following list" do
      grow = -> { 3.times { star.follow(with_avatar(create(:user))) } }

      small, large = expect_flat_query_count(grow: grow) { get following_profile_path(star) }

      expect(small.scan('m3-angler-card__avatar').size).to eq(3)
      expect(large.scan('m3-angler-card__avatar').size).to eq(6)
      expect(large.scan('<img class="m3-avatar"').size).to eq(6)
    end
  end

  describe 'the logbook' do
    it 'stays flat on the catches index, photos included' do
      spot = create(:spot, users: [viewer])
      fish = create(:fish)
      grow = lambda do
        2.times { create(:catch, :with_photo, user: viewer, spot: spot, fish: fish) }
        create(:catch, user: viewer, spot: spot, fish: fish)
      end

      small, large = expect_flat_query_count(grow: grow) { get catches_path }

      expect(small.scan('m3-zoomable').size).to eq(2)
      expect(large.scan('m3-zoomable').size).to eq(4)
      expect(large.scan(/id="edit_catch_\d+"/).size).to eq(6)
    end
  end
end
