# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Navigation', :js, type: :system do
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

      within 'header.m3-app-bar nav.m3-app-bar__nav' do
        expect(page).to have_link(href: feed_path)
        expect(page).to have_link(href: spots_path)
        expect(page).to have_link(href: trips_path)
        expect(page).to have_link(href: discover_path)
        expect(page).to have_link(href: profiles_path)
        expect(page).to have_link(href: ai_fishing_guide_path)
        expect(page).to have_link('Engineering Blog', href: blog_path)
      end
    end
  end

  describe 'the mobile bottom nav' do
    it 'is hidden on desktop (the app bar handles primary nav)' do
      visit feed_path
      expect(page).to have_no_css('.m3-bottom-nav', visible: :visible)
    end

    context 'on a phone-width viewport' do
      before { page.driver.browser.manage.window.resize_to(390, 800) }
      after  { page.driver.browser.manage.window.resize_to(1400, 1400) }

      it 'shows the primary tabs and routes More to the menu page' do
        visit feed_path

        within '.m3-bottom-nav' do
          expect(page).to have_link(href: feed_path)
          expect(page).to have_link(href: discover_path)
          expect(page).to have_link(href: spots_path)
          expect(page).to have_link(href: ai_fishing_guide_path)
          click_link(href: menu_path)
        end

        expect(page).to have_current_path(menu_path)
      end
    end
  end

  describe 'the mobile nav drawer' do
    # Resize after the js driver is active (the global before hook switches the
    # driver to Selenium). Restore afterwards so later specs see a desktop window.
    before { page.driver.browser.manage.window.resize_to(390, 800) }
    after  { page.driver.browser.manage.window.resize_to(1400, 1400) }

    it 'opens from the hamburger and closes after navigating' do
      visit feed_path

      # Inline desktop nav is hidden at this width; the drawer starts closed.
      expect(page).to have_no_css('.m3-nav-drawer.is-open')

      find('md-icon-button.m3-app-bar__menu').click
      expect(page).to have_css('.m3-nav-drawer.is-open')

      within '.m3-nav-drawer' do
        click_link(href: spots_path)
      end

      expect(page).to have_current_path(spots_path)
      expect(page).to have_no_css('.m3-nav-drawer.is-open')
    end
  end
end
