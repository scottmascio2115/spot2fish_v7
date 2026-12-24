# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Catches', :js, type: :system do
  across_viewports do
    let(:user) { create(:user) }
    let!(:spot) { create(:spot, users: [user], name: 'Honey Hole') }
    let!(:fish) { create(:fish, name: 'Largemouth Bass') }

    before { sign_in_as(user) }

    describe 'logging a catch' do
      it 'saves a new catch and shows it in the logbook' do
        visit catches_path
        click_link 'Log a Catch'

        select_md 'catch_spot_id', value: spot.id
        select_combobox 'catch_fish_id', label: 'Largemouth Bass'
        fill_in_md 'catch_caught_at', with: 1.day.ago.strftime('%Y-%m-%dT%H:%M')
        # Size, bait and conditions live in the collapsed "Add details" expander.
        find('summary', text: 'Add details').click
        fill_in_md 'catch_weight', with: '4.5'
        fill_in_md 'catch_length', with: '18'
        fill_in_md 'catch_bait_used', with: 'Spinnerbait'
        check_md 'catch[public]', '1'
        click_md_button 'Save catch'

        # Wait for the save-completed flash before asserting DB state.
        expect(page).to have_content('Catch was successfully logged.')
        expect(page).to have_content('Largemouth Bass')

        catch = user.catches.reload.last
        expect(catch.fish).to eq(fish)
        expect(catch.spot).to eq(spot)
        expect(catch.weight).to eq(4.5)
        expect(catch).to be_public
      end

      it 'saves a catch without selecting a spot' do
        visit catches_path
        click_link 'Log a Catch'

        # Leave the spot select on its blank "No spot" prompt.
        select_combobox 'catch_fish_id', label: 'Largemouth Bass'
        fill_in_md 'catch_caught_at', with: 1.day.ago.strftime('%Y-%m-%dT%H:%M')
        find('summary', text: 'Add details').click
        fill_in_md 'catch_weight', with: '3.0'
        click_md_button 'Save catch'

        expect(page).to have_content('Catch was successfully logged.')

        catch = user.catches.reload.last
        expect(catch.fish).to eq(fish)
        expect(catch.spot).to be_nil
      end
    end

    describe 'the empty logbook' do
      it 'invites the angler to log their first catch' do
        visit catches_path
        expect(page).to have_content('No catches logged yet')
        expect(page).to have_link('Log Your First Catch')
      end
    end

    describe 'editing a catch' do
      it 'updates the notes' do
        catch = create(:catch, user: user, spot: spot, fish: fish, notes: 'old notes')

        visit edit_catch_path(catch)
        fill_in_md 'catch_notes', with: 'they were hammering topwater'
        click_md_button 'Save catch'

        expect(page).to have_content('Catch was successfully updated.')
        expect(catch.reload.notes).to eq('they were hammering topwater')
      end
    end

    describe 'deleting a catch' do
      it 'removes the catch from the logbook' do
        catch = create(:catch, user: user, spot: spot, fish: fish)

        visit edit_catch_path(catch)
        message = accept_confirm { click_link 'Delete catch' }

        expect(message).to eq("Delete this catch? This can't be undone.")
        expect(page).to have_no_css("#catch_#{catch.id}")
        expect(Catch.exists?(catch.id)).to be(false)
      end

      # S2F-210 (delete_confirm): dismissing the confirm deletes nothing.
      it 'keeps the catch when the confirm is dismissed' do
        catch = create(:catch, user: user, spot: spot, fish: fish)

        visit edit_catch_path(catch)
        dismiss_confirm { click_link 'Delete catch' }

        expect(page).to have_link('Delete catch')
        expect(page).to have_current_path(edit_catch_path(catch))
        expect(Catch.exists?(catch.id)).to be(true)
      end
    end

    describe 'viewing a catch' do
      it 'names the species in the breadcrumb and shows its details' do
        catch = create(:catch, user: user, spot: spot, fish: fish,
                               bait_used: 'Topwater frog', notes: 'Blew up on the first cast.')

        visit catch_path(catch)

        within 'nav[aria-label="breadcrumb"]' do
          expect(page).to have_link('Back to Catches', href: catches_path)
          expect(page).to have_content('Largemouth Bass')
        end
        expect(page).to have_content('Topwater frog')
        expect(page).to have_content('Blew up on the first cast.')
      end
    end

    describe 'the photo picker' do
      it 'previews a chosen photo before saving' do
        visit catches_path
        click_link 'Log a Catch'

        attach_file 'catch_photo', Rails.root.join('spec/fixtures/files/sample.png'), make_visible: true

        expect(page).to have_css('.m3-photo-feedback__thumb', visible: :visible)
        expect(page).to have_content('sample.png')
        expect(page).to have_content('Photo ready — save to upload it')
      end
    end

    describe 'when the angler has no spots yet' do
      let!(:spot) { nil }

      it 'still lets them log a catch without a spot' do
        visit new_catch_path

        expect(page).to have_content('No saved spots yet')
        expect(page).to have_link('Create a spot', href: new_spot_path)

        select_combobox 'catch_fish_id', label: 'Largemouth Bass'
        fill_in_md 'catch_caught_at', with: 1.day.ago.strftime('%Y-%m-%dT%H:%M')
        click_md_button 'Save catch'

        expect(page).to have_content('Catch was successfully logged.')
        expect(user.catches.reload.last.spot).to be_nil
      end
    end
  end
end
