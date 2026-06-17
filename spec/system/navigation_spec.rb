# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Navigation', type: :system, js: true do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  describe 'the theme toggle' do
    it 'switches to light and remembers the choice across a reload' do
      # Start from a known dark state (the default theme depends on the OS
      # prefers-color-scheme, which varies by CI environment). The pre-paint
      # script in layouts/_theme_script applies the stored choice on load.
      visit feed_path
      page.execute_script("window.localStorage.setItem('theme', 'dark')")
      visit feed_path
      expect(page).to have_css("html[data-theme='dark']")

      # md-icon-button is a custom element with a shadow DOM, so it falls outside
      # Capybara's default visibility filter — match it directly and click.
      find("md-icon-button[data-controller='theme']", visible: :all).click

      # Toggling to light removes the data-theme attribute and stores the choice.
      expect(page).to have_no_css('html[data-theme]')
      expect(page.evaluate_script("window.localStorage.getItem('theme')")).to eq('light')

      visit feed_path
      expect(page).to have_no_css('html[data-theme]')
    end
  end

  describe 'the primary nav' do
    it 'links to every top-level surface from any page' do
      visit feed_path

      within 'header.m3-app-bar nav' do
        expect(page).to have_link(href: feed_path)
        expect(page).to have_link(href: spots_path)
        expect(page).to have_link(href: trips_path)
        expect(page).to have_link(href: discover_path)
        expect(page).to have_link(href: profiles_path)
        expect(page).to have_link(href: ai_fishing_guide_path)
      end
    end
  end
end
