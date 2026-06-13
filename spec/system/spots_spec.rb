# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Spots', type: :system, js: true do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  describe 'creating a spot' do
    it 'saves a new spot and shows it in the list' do
      visit spots_path
      click_link 'New Spot'

      fill_in_md 'spot_name', with: 'Honey Hole'
      fill_in_md 'spot_text', with: 'Reds stack up on the flat at dawn.'
      select_md 'spot_color', value: 'Blue'
      click_md_button 'Save'

      expect(page).to have_content('Honey Hole')
      expect(user.spots.reload.last.name).to eq('Honey Hole')
    end

    it 'attaches a selected label' do
      label = create(:label, user: user, name: 'Topwater')

      visit spots_path
      click_link 'New Spot'

      fill_in_md 'spot_name', with: 'Mangrove Edge'
      check_md 'spot[labels][]', label.id
      click_md_button 'Save'

      expect(page).to have_content('Mangrove Edge')
      expect(user.spots.reload.last.labels).to include(label)
    end

    it 'updates the color preview when a color is chosen' do
      visit new_spot_path

      select_md 'spot_color', value: 'Blue'

      preview_color = page.evaluate_script(
        "getComputedStyle(document.getElementById('color_preview')).backgroundColor"
      )
      expect(preview_color).to eq('rgb(25, 118, 210)') # Spot::HEX_VALUES[:Blue] => #1976D2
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

  describe 'deleting a spot' do
    it 'removes the spot' do
      spot = create(:spot, users: [user], name: 'Throwaway Spot')

      visit edit_spot_path(spot)
      click_link "Delete #{spot.name.titleize} Fishing Spot"

      expect(page).to have_no_selector("#spot_#{spot.id}")
      expect(Spot.exists?(spot.id)).to be(false)
    end
  end

  describe 'finding bait shops' do
    it 'updates the spot with the AI response' do
      create(:spot, users: [user], name: 'Bait Test Spot', strategy: nil)

      visit spots_path
      click_button 'Find Bait Shops Nearby'

      expect(page).to have_content('Stubbed Skipper answer')
    end
  end
end
