# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Profile timeline', type: :system, js: true do
  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com') }

    before { sign_in_as(me) }

    describe 'filtering the timeline by content type' do
      before do
        create(:post, user: angler, body: 'Angler status update')
        create(:spot, :public, users: [angler], name: 'Public Honey Hole')
        create(:catch, :public, user: angler, fish: create(:fish, name: 'Bronze Snapper'))
      end

      it 'flips between posts, spots, and catches from the segmented control' do
        visit profile_path(angler)
        expect(page).to have_content('Angler status update')
        expect(page).to have_content('Public Honey Hole')
        expect(page).to have_content('Bronze Snapper')

        within "[aria-label='Filter profile by type']" do
          click_link 'Catches'
        end

        expect(page).to have_content('Bronze Snapper')
        expect(page).to have_no_content('Angler status update')
        expect(page).to have_no_content('Public Honey Hole')
        within "[aria-label='Filter profile by type']" do
          expect(page).to have_css('.m3-segmented__segment--active', text: 'Catches')
        end

        within "[aria-label='Filter profile by type']" do
          click_link 'Spots'
        end

        expect(page).to have_content('Public Honey Hole')
        expect(page).to have_no_content('Bronze Snapper')
      end
    end
  end
end
