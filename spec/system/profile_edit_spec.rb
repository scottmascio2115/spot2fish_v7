# frozen_string_literal: true

require 'rails_helper'

# End-to-end coverage of the angler profile editor: the MD3 select, text fields,
# and fishing-style checkbox grid are form-associated custom elements, so this
# drives them in a real browser (the request spec only posts raw params). Runs at
# desktop and mobile so the form is exercised on both surfaces.
RSpec.describe 'Profile editing', :js, type: :system do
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

    it 'lets a user without an avatar pick a preset from the gallery' do
      visit edit_my_profile_path

      # Radio is visually hidden behind its avatar image, so click the label.
      choose 'user_default_avatar_default-03', allow_label_click: true
      click_md_button 'Save profile'

      # Wait for the post-redirect flash, not the display name: 'Reel Deal' is also
      # in the signed-in nav, so it matches before the save lands and the avatar
      # attach (committed before the redirect) hasn't happened yet.
      expect(page).to have_content('Profile updated.')
      expect(me.reload.avatar.filename.to_s).to eq('default-03.png')
    end

    it 'shows photo feedback after choosing an avatar file' do
      visit edit_my_profile_path

      attach_file 'user_avatar', Rails.root.join('spec/fixtures/files/sample.png'), make_visible: true

      expect(page).to have_css('.m3-photo-feedback__thumb', visible: :visible)
      expect(page).to have_content('sample.png')
      expect(page).to have_content('Photo ready — save to upload it')
    end

    it 'hides the preset gallery once the user has an avatar' do
      DefaultAvatars.attach(me, 'default-01')
      me.save!
      visit edit_my_profile_path

      expect(page).to have_no_css('.m3-avatar-picker')
    end

    it 'shows the reminder email switch reflecting the current preference' do
      me.update!(email_enrolled: true)
      visit edit_my_profile_path

      within('fieldset', text: 'Emails') do
        expect(page).to have_content('Reminders about my saved spots and catches')
        expect(page).to have_content('At most one every 90 days')
      end
      expect(page).to have_css('md-checkbox[name="user[email_preferences][winback]"][checked]', visible: :all)

      uncheck_md 'user[email_preferences][winback]', '1'
      click_md_button 'Save profile'

      expect(page).to have_current_path(profile_path(me))
      expect(me.reload.email_opt_outs).to eq(%w[winback])
      expect(me.email_enrolled).to be(true)

      visit edit_my_profile_path
      expect(page).to have_css('md-checkbox[name="user[email_preferences][winback]"]', visible: :all)
      expect(page).to have_no_css('md-checkbox[name="user[email_preferences][winback]"][checked]', visible: :all)
    end

    it 'hides the Emails section when winback_email and trophy_beaten_notice are off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:winback_email, anything).and_return(false)
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, anything).and_return(false)

      visit edit_my_profile_path

      expect(page).to have_content('Preferred fishing styles')
      expect(page).to have_no_css('legend', text: 'Emails')
      expect(page).to have_no_css('md-checkbox[name="user[email_preferences][winback]"]', visible: :all)
    end

    it 'shows the trophy notice switch reflecting the current preference' do
      me.update!(email_enrolled: true, email_opt_outs: %w[winback])
      visit edit_my_profile_path

      within('fieldset', text: 'Emails') do
        expect(page).to have_content('When another angler beats my trophy record')
        expect(page).to have_content('Email and app notification, at most one a day.')
      end
      trophy = 'md-checkbox[name="user[email_preferences][trophy_beaten]"]'
      expect(page).to have_css("#{trophy}[checked]", visible: :all)

      uncheck_md 'user[email_preferences][trophy_beaten]', '1'
      click_md_button 'Save profile'

      expect(page).to have_current_path(profile_path(me))
      expect(me.reload.email_opt_outs).to contain_exactly('winback', 'trophy_beaten')
      expect(me.email_enrolled).to be(true)

      visit edit_my_profile_path
      expect(page).to have_css(trophy, visible: :all)
      expect(page).to have_no_css("#{trophy}[checked]", visible: :all)

      check_md 'user[email_preferences][trophy_beaten]', '1'
      click_md_button 'Save profile'

      expect(page).to have_current_path(profile_path(me))
      expect(me.reload.email_opt_outs).to eq(%w[winback])
    end

    it 'hides the trophy notice switch when trophy_beaten_notice is off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, anything).and_return(false)
      me.update!(email_enrolled: true, email_opt_outs: %w[trophy_beaten])

      visit edit_my_profile_path

      within('fieldset', text: 'Emails') do
        expect(page).to have_content('Reminders about my saved spots and catches')
        expect(page).to have_no_content('When another angler beats my trophy record')
      end
      expect(page).to have_no_css('md-checkbox[name="user[email_preferences][trophy_beaten]"]', visible: :all)

      click_md_button 'Save profile'

      expect(page).to have_current_path(profile_path(me))
      expect(me.reload.email_opt_outs).to eq(%w[trophy_beaten])
    end

    it 'clears every fishing style when all boxes are unchecked' do
      me.update!(fishing_styles: %w[Fly Kayak])
      visit edit_my_profile_path

      uncheck_md 'user[fishing_styles][]', 'Fly'
      uncheck_md 'user[fishing_styles][]', 'Kayak'
      click_md_button 'Save profile'

      # Wait for the redirect to the public profile before reading the record.
      # ('Reel Deal' alone isn't enough: the desktop nav shows it on the edit page
      # too, so that assertion could pass before the update was saved.)
      expect(page).to have_current_path(profile_path(me))
      expect(page).to have_content('Reel Deal')
      expect(me.reload.fishing_styles).to be_empty
    end
  end
end
