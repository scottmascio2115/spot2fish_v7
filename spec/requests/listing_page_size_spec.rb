# frozen_string_literal: true

require 'rails_helper'

# Found by the load test (script/load_test.rb): with 5,000 anglers and 10,000
# spots, Discover and the Anglers directory loaded every one of them to show a
# page of 20 or 30. A page may only build the records it shows.
RSpec.describe 'Listing pages load a page, not the table', type: :request do
  let(:viewer) { create(:user) }

  before { sign_in viewer }

  # How many records of `model` the block builds.
  def built(model, &)
    count = 0
    counter = ->(*, payload) { count += payload[:record_count] if payload[:class_name] == model.name }
    ActiveSupport::Notifications.subscribed(counter, 'instantiation.active_record', &)
    count
  end

  def names_on(path, prefix, **params)
    get path, params: params, as: :turbo_stream
    response.body.scan(/#{prefix} \d+/).uniq
  end

  describe 'GET /discover' do
    let(:owner) { create(:user) }

    before { Array.new(45) { |i| create(:spot, :public, users: [owner], name: format('Reef %02d', i)) } }

    it 'builds only the spots it shows' do
      expect(built(Spot) { get discover_path }).to be <= 20
    end

    it 'still reaches every spot, newest first, none twice' do
      pages = [1, 2, 3].map { |page| names_on(discover_path, 'Reef', page: page) }

      expect(pages.map(&:size)).to eq([20, 20, 5])
      expect(pages.flatten).to eq(Array.new(45) { |i| format('Reef %02d', i) }.reverse)
    end

    it 'mixes official posts in by date' do
      official = create(:user, :official)
      create(:post, user: official, body: 'Newest tip')
      create(:post, user: official, body: 'Oldest tip', created_at: 1.year.ago)

      get discover_path
      expect(response.body).to include('Newest tip')
      expect(response.body).not_to include('Oldest tip')
      get discover_path(page: 3), as: :turbo_stream
      expect(response.body).to include('Oldest tip')
    end
  end

  describe 'anglers' do
    before do
      stub_const('AnglerCandidates::WINDOW', 10)
      Array.new(60) { |i| create(:user, display_name: "Angler #{i + 100}", last_sign_in_at: (60 - i).days.ago) }
    end

    it 'ranks a window of anglers for the Discover suggestions' do
      expect(built(User) { get discover_path }).to be <= 15
      expect(response.body).to include('Suggested anglers')
    end

    it 'builds the ranked window plus one page for the directory' do
      expect(built(User) { get profiles_path }).to be <= 45
    end

    it 'still lists every angler in the directory once' do
      pages = [1, 2].map { |page| names_on(profiles_path, 'Angler', page: page) }

      expect(pages.map(&:size)).to eq([30, 30])
      expect(pages.flatten.sort).to eq(Array.new(60) { |i| "Angler #{i + 100}" })
    end

    it 'puts the ranked window, the most recently active anglers, first' do
      expect(names_on(profiles_path, 'Angler').first(10)).to match_array(Array.new(10) { |i| "Angler #{150 + i}" })
    end
  end
end
