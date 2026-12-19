# frozen_string_literal: true

require 'rails_helper'

# Blocking, checked page by page. After one angler blocks another, neither may
# see the other's name or content anywhere content is listed, in either
# direction (an App Store requirement for user-generated content).
# spec/requests/block_visibility_spec.rb covers the profile and the permalinks
# in depth; this sweeps the listing pages with marker text, so a new listing
# that forgets the block filter shows up here.
RSpec.describe 'Blocked anglers on every listing page', type: :request do
  let(:blocker) { create(:user, display_name: 'Blocker Bea') }
  let(:blocked) { create(:user, display_name: 'Blocked Bob') }
  let(:pages) do
    [feed_path, feed_path(type: 'posts'), feed_path(type: 'catches'), feed_path(type: 'public_spots'),
     discover_path, spots_path(tab: 'public'), trophies_path, profiles_path, profiles_path(q: 'Bea'),
     profiles_path(q: 'Bob'), catches_path, menu_path]
  end

  def content_for(user, tag)
    # A species each, so each of them holds a trophy.
    species = create(:fish, name: "#{tag.capitalize}fish")
    spot = create(:spot, :public, users: [user], name: "#{tag.capitalize}spot", city: 'Tampa', state: 'Florida')
    create(:post, user: user, body: "#{tag}-POST")
    create(:catch, :public, :with_photo, user: user, fish: species, spot: spot, notes: "#{tag}-CATCH")
    create(:spot_report, user: user, spot: spot, note: "#{tag}-BITE")
    create(:comment, commentable: create(:post, user: create(:user), body: 'Neutral post'), user: user,
                     body: "#{tag}-COMMENT")
  end

  before do
    content_for(blocker, 'BEA')
    content_for(blocked, 'BOB')
    # They followed each other before the block, so each was in the other's feed.
    blocker.follow(blocked)
    blocked.follow(blocker)
    blocker.block(blocked)
  end

  def markers_in(body, tag, name)
    # Case-insensitive: spot cards titleize the name.
    ["#{tag}spot", "#{tag}-POST", "#{tag}-CATCH", "#{tag}-COMMENT", "#{tag}-BITE", name]
      .select { |marker| body.downcase.include?(marker.downcase) }
  end

  it 'shows the blocked angler nothing of the blocker' do
    sign_in blocked

    pages.each do |path|
      get path

      expect(response).to have_http_status(:ok), "GET #{path} answered #{response.status}"
      shown = markers_in(response.body, 'BEA', 'Blocker Bea')
      expect(shown).to be_empty, "GET #{path} shows the blocker: #{shown}"
    end
  end

  it 'shows the blocker nothing of the blocked angler' do
    sign_in blocker

    pages.each do |path|
      get path

      expect(response).to have_http_status(:ok), "GET #{path} answered #{response.status}"
      shown = markers_in(response.body, 'BOB', 'Blocked Bob')
      expect(shown).to be_empty, "GET #{path} shows the blocked angler: #{shown}"
    end
  end

  it "hides each one's trophy page from the other" do
    trophy = Trophy.joins(:catch).find_by!(catches: { user_id: blocker.id })

    sign_in blocked
    get trophy_path(trophy)

    expect(response).to redirect_to(spots_path)
    expect(flash[:alert]).to eq('Record not found')

    sign_in blocker
    get trophy_path(Trophy.joins(:catch).find_by!(catches: { user_id: blocked.id }))

    expect(flash[:alert]).to eq('Record not found')
  end

  it 'still shows the trophy to an admin, who moderates it' do
    sign_in create(:user, :admin)
    get trophy_path(Trophy.joins(:catch).find_by!(catches: { user_id: blocker.id }))

    expect(response).to have_http_status(:ok)
  end

  it 'still shows an angler their own content, and a bystander both' do
    sign_in blocked
    get feed_path(type: 'posts')
    expect(response.body).to include('BOB-POST')

    bystander = create(:user)
    bystander.follow(blocker)
    bystander.follow(blocked)
    sign_in bystander
    get feed_path(type: 'posts')
    expect(response.body).to include('BEA-POST', 'BOB-POST')
    get spots_path(tab: 'public')
    expect(response.body.downcase).to include('beaspot', 'bobspot')
    get trophies_path
    expect(response.body).to include('Blocker Bea', 'Blocked Bob', 'Beafish', 'Bobfish')
  end

  # Bite reports (S2F-091) are crew news on a spot page only: no listing page
  # shows one, not even to an angler who follows both reporters.
  it 'shows no bite report on any listing page' do
    bystander = create(:user)
    bystander.follow(blocker)
    bystander.follow(blocked)
    sign_in bystander

    pages.each do |path|
      get path

      expect(response).to have_http_status(:ok), "GET #{path} answered #{response.status}"
      markers = ['BEA-BITE', 'BOB-BITE', 'Recent bite reports', 'crew_bite_reports']
      shown = markers.select { |marker| response.body.include?(marker) }
      expect(shown).to be_empty, "GET #{path} shows a bite report: #{shown}"
    end
  end
end
