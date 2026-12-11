# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Trophies', type: :system, js: true do
  across_viewports do
    let(:user) { create(:user) }

    before { sign_in_as(user) }

    # A trophy is born from an eligible catch (photo + measurement); awarding runs
    # via Catch's after_save hook.
    def award_trophy(length: 27.5)
      fish = create(:fish, name: 'Tarpon')
      spot = create(:spot, name: 'North Pier', visibility: :public_spot)
      create(:catch, :public, :with_photo, fish: fish, spot: spot, length: length, weight: nil)
      Trophy.find_by!(fish: fish, category: :length)
    end

    it 'navigates to the trophy page instead of expanding comments in place' do
      trophy = award_trophy
      create(:comment, commentable: trophy, body: 'Absolute unit of a fish!')

      visit trophies_path
      click_link 'View trophy'

      # A real full-page navigation happened (the bug left the URL on /trophies and
      # swapped the card's frame in place, scrolling to the comments).
      expect(page).to have_current_path(trophy_path(trophy))
      expect(page).to have_css('.breadcrumb') # show-page chrome, absent from the index
      expect(page).to have_content('Tarpon')
    end

    it 'likes a trophy from the trophy case' do
      trophy = award_trophy

      visit trophies_path
      # Only one trophy (and one like button) is on the page.
      expect(page).to have_css('.m3-like-btn__count', text: '0')
      find('.m3-like-btn').click
      expect(page).to have_css('.m3-like-btn--active')
      expect(page).to have_css('.m3-like-btn__count', text: '1')

      expect(trophy.likes.count).to eq(1)
    end
  end
end
