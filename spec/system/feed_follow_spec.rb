# frozen_string_literal: true

require 'rails_helper'

# End-to-end coverage for the two feed/discover discovery features: the
# Feed⇆Discover segmented toggle and the per-card Follow button (which lets an
# angler follow a content author without leaving the page). Runs at both desktop
# and mobile viewports via `across_viewports`.
RSpec.describe 'Feed discovery', type: :system, js: true do
  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike') }

    before { sign_in_as(me) }

    describe 'Feed/Discover toggle' do
      it 'flips between the feed and discover surfaces' do
        visit feed_path
        # Scope to the Feed/Discover toggle specifically: the feed page also
        # renders a content-type filter, which is a second .m3-segmented control.
        within "[aria-label='Feed view']" do
          expect(page).to have_css('.m3-segmented__segment--active', text: 'Feed')
          click_link 'Discover'
        end

        expect(page).to have_current_path(discover_path, ignore_query: true)
        within "[aria-label='Feed view']" do
          expect(page).to have_css('.m3-segmented__segment--active', text: 'Discover')
          click_link 'Feed'
        end

        expect(page).to have_current_path(feed_path, ignore_query: true)
      end
    end

    describe 'following an author from a Discover card' do
      it 'follows in place and swaps the button to Following' do
        spot = create(:spot, :public, users: [angler], name: 'Skyway Pier')

        visit discover_path

        within "#spot_#{spot.id}" do
          expect(page).to have_button('Follow')
          click_button 'Follow'
          expect(page).to have_button('Following')
        end

        expect(page).to have_current_path(discover_path, ignore_query: true)
        expect(me.following?(angler)).to be(true)
      end

      it 'shows no follow button on your own card' do
        spot = create(:spot, :public, users: [me], name: 'My Honey Hole')

        visit discover_path

        within "#spot_#{spot.id}" do
          expect(page).to have_no_button('Follow')
        end
      end
    end
  end
end
