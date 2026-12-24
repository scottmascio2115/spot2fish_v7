# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Spots', :js, type: :system do
  across_viewports do
    let(:user) { create(:user) }

    before { sign_in_as(user) }

    describe 'creating a spot' do
      it 'saves a new spot and shows it in the list' do
        visit spots_path
        click_link 'New Spot'

        fill_in_md 'spot_name', with: 'Honey Hole'
        fill_in_md 'spot_text', with: 'Reds stack up on the flat at dawn.'
        click_md_button 'Save'

        expect(page).to have_content('Honey Hole')
        expect(user.spots.reload.last.name).to eq('Honey Hole')
      end

      it 'pins an existing spot-less catch to the new spot' do
        fish = create(:fish, name: 'Largemouth Bass')
        angler_catch = create(:catch, :spotless, user: user, fish: fish)

        visit spots_path
        click_link 'New Spot'

        fill_in_md 'spot_name', with: 'Catch Cove'
        check_md 'spot[catch_ids][]', angler_catch.id
        click_md_button 'Save'

        expect(page).to have_content('Catch Cove')
        expect(angler_catch.reload.spot).to eq(user.spots.reload.last)
      end
    end

    describe 'searching and sorting spots' do
      before do
        create(:spot, users: [user], name: 'Bass Cove')
        create(:spot, users: [user], name: 'Trout Run')
      end

      it 'filters the list by name as you type' do
        visit spots_path

        fill_in 'q', with: 'Bass'

        expect(page).to have_content('Bass Cove')
        expect(page).to have_no_content('Trout Run')
      end

      it 'reorders the list when sort is changed' do
        visit spots_path

        # Newest first by default: Trout Run (created last) precedes Bass Cove.
        expect(page).to have_text(/Trout Run[\s\S]*Bass Cove/)

        select 'Oldest first', from: 'sort'

        # Regex match on the page text retries until the turbo-frame re-renders in
        # the new order — have_content('Bass Cove') would pass instantly (it was
        # already present) and race the reorder.
        expect(page).to have_text(/Bass Cove[\s\S]*Trout Run/)
      end
    end

    describe 'editing a spot' do
      it 'updates the description' do
        spot = create(:spot, users: [user], name: 'North Point', text: 'old notes')

        visit edit_spot_path(spot)
        fill_in_md 'spot_text', with: 'fresh notes for the day'
        click_md_button 'Save'

        expect(page).to have_content('fresh notes for the day')
        expect(spot.reload.text).to eq('fresh notes for the day')
      end
    end

    describe 'viewing a spot' do
      it 'shows the spot as a Material card with its details and owner actions' do
        spot = create(:spot, users: [user], name: 'Sunset Point', text: 'Reds on the falling tide.')

        visit spot_path(spot)

        expect(page).to have_link('Back to Spots', href: spots_path)
        within '.m3-spot-card' do
          expect(page).to have_content('Sunset Point')
          expect(page).to have_content('Reds on the falling tide.')
          expect(page).to have_link('View on Map')
        end
        expect(page).to have_link('Edit', href: edit_spot_path(spot))
      end
    end

    describe 'finding public spots' do
      it 'flips between My Spots and Public Spots from the tabs' do
        create(:spot, users: [user], name: 'My Secret Hole')
        other = create(:user)
        create(:spot, :public, users: [other], name: 'Open Water Reef')

        visit spots_path

        expect(page).to have_content('My Secret Hole')
        expect(page).to have_no_content('Open Water Reef')
        expect(page).to have_link('New Spot')

        within "[aria-label='Spot list']" do
          click_link 'Public Spots'
        end

        expect(page).to have_content('Open Water Reef')
        expect(page).to have_no_content('My Secret Hole')
        expect(page).to have_link('New Spot')
        within "[aria-label='Spot list']" do
          expect(page).to have_css('.m3-segmented__segment--active', text: 'Public Spots')
        end
      end
    end

    describe 'deleting a spot' do
      it 'removes the spot' do
        spot = create(:spot, users: [user], name: 'Throwaway Spot')

        visit edit_spot_path(spot)
        message = accept_confirm { click_link "Delete #{spot.name.titleize} Fishing Spot" }

        expect(message).to eq("Delete this spot? This can't be undone.")
        expect(page).to have_no_css("#spot_#{spot.id}")
        expect(Spot.exists?(spot.id)).to be(false)
      end

      # S2F-210 (delete_confirm): dismissing the confirm deletes nothing.
      it 'keeps the spot when the confirm is dismissed' do
        spot = create(:spot, users: [user], name: 'Throwaway Spot')

        visit edit_spot_path(spot)
        dismiss_confirm { click_link "Delete #{spot.name.titleize} Fishing Spot" }

        expect(page).to have_link("Delete #{spot.name.titleize} Fishing Spot")
        expect(page).to have_current_path(edit_spot_path(spot))
        expect(Spot.exists?(spot.id)).to be(true)
      end
    end
  end
end
