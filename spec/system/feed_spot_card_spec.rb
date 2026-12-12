# frozen_string_literal: true

require 'rails_helper'

# End-to-end coverage for the engagement features on a spot card in the feed:
# a human-readable location, an embedded Leaflet mini-map, and comments. Runs at
# both desktop and mobile viewports via `across_viewports`.
RSpec.describe 'Feed spot card', :js, type: :system do
  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike') }

    # A public spot owned by someone `me` follows, so it surfaces in the feed.
    let(:spot) do
      create(:spot, :public, users: [angler],
                             name: 'Skyway Pier',
                             city: 'St. Petersburg', state: 'FL',
                             lat: 27.6206, long: -82.6557,
                             strategy: 'Live shrimp on a knocker rig at the turn of the tide.',
                             text: 'Snook and redfish stack up here on the outgoing.')
    end

    before do
      me.follow(angler)
      sign_in_as(me)
    end

    def comment_field
      "comment_body_spot_#{spot.id}"
    end

    it 'shows the human-readable location and an initialized map' do
      spot
      visit feed_path

      within "#spot_#{spot.id}" do
        expect(page).to have_content('Skyway Pier')
        expect(page).to have_content('St. Petersburg, Florida')
        # Leaflet stamps `leaflet-container` on the map div once the controller
        # initializes it, so this asserts the map actually mounted. A card's map
        # is drawn when it nears the viewport, so bring it there first.
        scroll_to find('.m3-spot-map')
        expect(page).to have_css('.m3-spot-map.leaflet-container')
      end
    end

    it 'shows rounded coordinates to a non-owner (honey-hole privacy)' do
      spot
      visit feed_path

      within "#spot_#{spot.id}" do
        expect(page).to have_content('27.62, -82.66') # rounded for non-owner
        expect(page).to have_no_content('27.6206, -82.6557') # never the exact coords
      end
    end

    it 'posts a comment on the spot that persists on reload' do
      spot
      visit feed_path

      within "#spot_#{spot.id}" do
        expect(page).to have_content('0 comments')
        fill_in_md comment_field, with: 'What leader size are you running?'
        click_md_button 'Comment'

        expect(page).to have_content('What leader size are you running?')
        expect(page).to have_content('1 comment')
        expect(page).to have_no_content('0 comments')
      end
      expect(spot.comments.reload.last.body).to eq('What leader size are you running?')

      visit feed_path
      expect(page).to have_content('What leader size are you running?')
    end

    it 'lets an angler like a comment on the spot' do
      comment = create(:comment, commentable: spot, user: angler, body: 'Tight lines!')
      visit feed_path

      within "#like_comment_#{comment.id}" do
        expect(page).to have_content('0')
        find('button').click
      end
      within("#like_comment_#{comment.id}") { expect(page).to have_content('1') }
      expect(comment.likes.reload.count).to eq(1)
    end

    it "shows the owner's silhouette avatar when they have no photo" do
      spot
      visit feed_path

      within "#spot_#{spot.id} .m3-spot-card__author" do
        expect(page).to have_css('.m3-avatar--placeholder')
        expect(page).to have_content('Mike')
      end
    end

    it "shows the owner's profile labels (experience and fishing styles) on the spot card" do
      angler.update!(experience_level: 'Pro / Guide', fishing_styles: %w[Saltwater Surf])
      spot
      visit feed_path

      within "#spot_#{spot.id} .m3-author-labels" do
        expect(page).to have_content('Pro / Guide')
        expect(page).to have_content('Saltwater')
        expect(page).to have_content('Surf')
      end
    end

    it 'lets the comment author delete their own comment on the spot' do
      comment = create(:comment, commentable: spot, user: me, body: 'Adding this to my list.')
      visit feed_path

      expect(page).to have_content('Adding this to my list.')
      within "##{ActionView::RecordIdentifier.dom_id(comment)}" do
        accept_confirm { find("button[aria-label='Delete comment']").click }
      end
      expect(page).to have_no_content('Adding this to my list.')
      expect(Comment.exists?(comment.id)).to be(false)
    end
  end
end
