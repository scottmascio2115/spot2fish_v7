# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Fishing Crew', type: :system, js: true do
  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike') }

    before { sign_in_as(me) }

    describe 'following an angler and discovering their spots' do
      it 'follows from the directory and surfaces their public spots in Discover' do
        create(:spot, :public, users: [angler], name: 'Mangrove Flats')

        visit profiles_path
        expect(page).to have_content('Mike')

        click_button 'Follow'
        expect(page).to have_button('Following')
        expect(me.following.reload).to include(angler)

        visit discover_path
        expect(page).to have_content('Mangrove Flats')
      end

      it 'unfollows again, but public spots stay on the public Discover surface' do
        create(:spot, :public, users: [angler], name: 'Mangrove Flats')
        me.follow(angler)

        visit profiles_path
        click_button 'Following'
        expect(page).to have_button('Follow')

        # Discover is a public discovery surface: public spots remain visible to
        # everyone regardless of who you follow.
        visit discover_path
        expect(page).to have_content('Mangrove Flats')
      end
    end

    describe 'sharing a spot with chosen anglers' do
      it 'reveals the share list and saves the grant to a followed angler' do
        me.follow(angler)
        spot = create(:spot, users: [me], name: 'Secret Channel')

        visit edit_spot_path(spot)
        select_md 'spot_visibility', value: 'shared'
        check_md 'spot[shared_user_ids][]', angler.id
        click_md_button 'Save'

        # Wait for the save to actually round-trip before reading the DB. The spot
        # name is already on the edit page, so asserting on it wouldn't wait for
        # the async Turbo update; the success flash only appears once it lands.
        expect(page).to have_content('Spot was successfully updated')
        expect(spot.reload.shared_users).to include(angler)
        expect(spot).to be_shared
      end
    end

    describe 'browsing a crew from the profile counts' do
      it 'navigates from the following and followers counts to the angler lists' do
        fan = create(:user, email: 'fan@example.com')
        fan.follow(angler)
        angler.follow(me)

        visit profile_path(angler)

        click_link '1 following'
        expect(page).to have_content('Following')
        expect(page).to have_link(href: profile_path(me))

        visit profile_path(angler)
        click_link '1 followers'
        expect(page).to have_content('Followers')
        expect(page).to have_link(href: profile_path(fan))
      end

      it 'shows an empty state for an angler with no followers' do
        visit profile_path(angler)
        click_link '0 followers'
        expect(page).to have_content('No followers yet.')
      end
    end

    describe 'following from a profile page' do
      it 'follows an angler and shows their public spots' do
        create(:spot, :public, users: [angler], name: 'Pier Light')

        visit profile_path(angler)
        expect(page).to have_content('Pier Light')

        # The angler's public spot card also carries a compact follow button, so
        # scope to the profile header's button to avoid an ambiguous match.
        within "#follow_button_#{angler.id}" do
          click_button 'Follow'
        end
        expect(page).to have_button('Following')
        expect(me.following.reload).to include(angler)
      end
    end

    describe 'the visibility selector (Stimulus)' do
      it 'reveals the share list for Shared and hides it otherwise' do
        me.follow(angler)
        spot = create(:spot, users: [me], name: 'Toggle Spot')
        visit edit_spot_path(spot)

        share_list = '[data-visibility-target="shareList"]'
        expect(page).to have_css(share_list, visible: :hidden)

        select_md 'spot_visibility', value: 'shared'
        expect(page).to have_css(share_list, visible: :visible)
        expect(page).to have_content('Mike')

        select_md 'spot_visibility', value: 'private_spot'
        expect(page).to have_css(share_list, visible: :hidden)
      end
    end

    describe 'location precision' do
      it 'shows a followed angler public spot at an approximate location' do
        me.follow(angler)
        create(:spot, :public, users: [angler], name: 'Open Reef', lat: 26.712345, long: -82.263210)

        visit discover_path

        expect(page).to have_content('Open Reef')
        expect(page).to have_content('26.71')
        expect(page).to have_no_content('26.712345')
      end

      it 'shows exact coordinates to an angler the spot is shared with' do
        spot = create(:spot, :shared, users: [angler], name: 'Inside Line',
                                      lat: 26.712345, long: -82.263210)
        create(:spot_share, spot: spot, user: me)

        visit spot_path(spot)

        expect(page).to have_content('Inside Line')
        # The card trims display to 5 decimals; the point is the shared-with
        # angler gets the precise pin, not the ~1 km fuzz ("26.71, -82.26").
        expect(page).to have_content('26.71235, -82.26321')
      end
    end

    describe 'discover empty state' do
      it 'prompts to find anglers when nobody is followed' do
        visit discover_path
        expect(page).to have_content('Find Anglers to Follow')
      end
    end

    describe 'official accounts on Discover' do
      it 'surfaces posts from official accounts to a brand-new angler who follows nobody' do
        official = create(:user, :official, email: 'guides@spot2fish.com')
        create(:post, user: official, body: 'Where the bite is on this week')

        visit discover_path

        expect(page).to have_content('Where the bite is on this week')
        expect(page).to have_content('Suggested anglers')
      end
    end

    describe 'finding public spots near me' do
      it 'uses the browser location to switch Discover to nearby public spots' do
        create(:spot, :public, users: [angler], name: 'Nearby Pier', lat: 26.70, long: -82.26)
        create(:spot, :public, users: [angler], name: 'Distant Lake', lat: 47.60, long: -122.33)

        visit discover_path
        # Stub the geolocation API so the test is deterministic and needs no real
        # permission prompt; the Stimulus controller reads navigator.geolocation at click time.
        page.execute_script(<<~JS)
          navigator.geolocation.getCurrentPosition = function (success) {
            success({ coords: { latitude: 26.701, longitude: -82.261 } })
          }
        JS

        click_button 'Find spots near me'

        expect(page).to have_content('Public spots near you')
        expect(page).to have_content('Nearby Pier')
        expect(page).to have_no_content('Distant Lake')
      end
    end

    describe 'spot visibility enforcement' do
      it 'keeps another angler private spot out of reach' do
        private_spot = create(:spot, users: [angler], name: 'Hidden Hole')

        visit spot_path(private_spot)

        expect(page).to have_current_path(spots_path, ignore_query: true)
        expect(page).to have_no_content('Hidden Hole')
      end
    end
  end
end
