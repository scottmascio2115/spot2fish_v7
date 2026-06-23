# frozen_string_literal: true

require 'rails_helper'

# End-to-end coverage of the angler profile editor: the MD3 select, text fields,
# and fishing-style checkbox grid are form-associated custom elements, so this
# drives them in a real browser (the request spec only posts raw params). Runs at
# desktop and mobile so the form is exercised on both surfaces.
RSpec.describe 'Profile editing', type: :system, js: true do
  across_viewports do
    let(:me) { create(:user, display_name: 'Reel Deal') }

    before { sign_in_as(me) }

    it 'fills in the angler details and shows them on the profile' do
      visit edit_my_profile_path

      fill_in_md 'user_display_name', with: 'Reel Deal'
      fill_in_md 'user_bio', with: 'Inshore slammer chasing tails.'
      select_md 'user_experience_level', value: 'Advanced'
      fill_in_md 'user_favorite_species', with: 'Largemouth bass'
      fill_in_md 'user_home_water', with: 'Lake Fork'
      check_md 'user[fishing_styles][]', 'Fly'
      check_md 'user[fishing_styles][]', 'Kayak'

      click_md_button 'Save profile'

      # Lands on the public profile; wait for it before asserting persisted state.
      expect(page).to have_content('Inshore slammer chasing tails.')
      expect(page).to have_content('Advanced')
      expect(page).to have_content('Targets Largemouth bass')
      expect(page).to have_content('Home waters: Lake Fork')
      expect(page).to have_content('Fly')
      expect(page).to have_content('Kayak')

      me.reload
      expect(me.experience_level).to eq('Advanced')
      expect(me.favorite_species).to eq('Largemouth bass')
      expect(me.home_water).to eq('Lake Fork')
      expect(me.fishing_styles).to contain_exactly('Fly', 'Kayak')
    end

    it 'clears every fishing style when all boxes are unchecked' do
      me.update!(fishing_styles: %w[Fly Kayak])
      visit edit_my_profile_path

      uncheck_md 'user[fishing_styles][]', 'Fly'
      uncheck_md 'user[fishing_styles][]', 'Kayak'
      click_md_button 'Save profile'

      # The profile renders without the styles chips once it round-trips empty.
      expect(page).to have_content('Reel Deal')
      expect(me.reload.fishing_styles).to be_empty
    end
  end
end
