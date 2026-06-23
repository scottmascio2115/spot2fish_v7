# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Skipper AI chat', type: :system, js: true do
  across_viewports do
    describe 'as a guest' do
      it 'answers a typed question' do
        visit ai_fishing_guide_path

        fill_in_md 'prompt-input', with: 'Where do the reds bite?'
        click_md_button 'Ask'

        expect(page).to have_content('Where do the reds bite?')
        expect(page).to have_content('Stubbed Skipper answer')
      end

      it 'answers when a suggestion chip is clicked' do
        visit ai_fishing_guide_path

        click_button 'Best lure for murky water?'

        expect(page).to have_content('Stubbed Skipper answer')
      end
    end

    describe 'as a signed-in user' do
      let(:user) { create(:user) }

      it 'persists the conversation' do
        sign_in_as(user)
        visit ai_fishing_guide_path

        fill_in_md 'prompt-input', with: 'Any tips for a beginner?'
        click_md_button 'Ask'

        expect(page).to have_content('Stubbed Skipper answer')
        expect(user.chats.last.messages.where(role: 'assistant')).to be_present
      end
    end
  end
end
