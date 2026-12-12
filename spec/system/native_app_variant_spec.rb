# frozen_string_literal: true

require 'rails_helper'

# The iOS shell is a WKWebView that loads these same pages and this same
# JavaScript bundle (Turbo, Stimulus, the bridge controllers) with a
# "Turbo Native" user agent. The Swift unit tests never load a page, so the
# web half of the app is driven here: a real browser sending the shell's user
# agent, which makes Rails serve the :app variant and Turbo run exactly the
# bundle the webview runs.
#
# What a browser cannot stand in for is the native half: the Swift adapter
# that takes over visit proposals, the path-configuration modals and the bridge
# components' native side. Those are covered by spec/javascript/
# turbo_runtime.test.js (adapter surface), the bridge_* Vitest files, the
# request specs in spec/requests/hotwire_native_spec.rb and the XCUITest suite
# (.github/workflows/ios-ui.yml).
RSpec.describe 'iOS app variant in a browser', type: :system, js: true do
  # No bridge components are advertised, so the bridge controllers stay
  # unloaded: there is no native side here to answer them.
  let(:native_user_agent) do
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 ' \
      '(KHTML, like Gecko) Mobile/15E148 Hotwire Native iOS; Turbo Native iOS; bridge-components: []'
  end

  let(:me)     { create(:user, email: 'me@example.com', password: 'password') }
  let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike Marlin') }

  before do
    ViewportSizer.resize(page.driver, :mobile)
    @browser_user_agent = page.driver.browser.execute_script('return navigator.userAgent')
    page.driver.browser.execute_cdp('Network.setUserAgentOverride', userAgent: native_user_agent)
    me.follow(angler)
  end

  after do
    page.driver.browser.execute_cdp('Network.setUserAgentOverride', userAgent: @browser_user_agent)
  end

  # The menu rows reflow when the icon font arrives; a click aimed just before
  # that lands between rows. Wait for the page to settle before clicking a row.
  def wait_for_fonts
    page.evaluate_async_script('document.fonts.ready.then(arguments[0])')
  end

  def expect_app_chrome
    expect(page).to have_css('body.hotwire-native')
    expect(page).to have_no_css('.m3-app-bar')
    expect(page).to have_no_css('.m3-bottom-nav')
    expect(page).to have_css('meta[name="turbo-prefetch"][content="false"]', visible: :all)
  end

  it 'signs in through the native form, keeps the session and signs out from the More menu' do
    visit new_user_session_path
    expect_app_chrome

    fill_in_md 'user_email', with: me.email
    fill_in_md 'user_password', with: 'password'
    click_md_button 'Log in'

    expect(page).to have_current_path(feed_path)
    expect_app_chrome
    expect(page).to have_css('[data-controller="bridge--session"][data-bridge--session-signed-in-value="true"]',
                             visible: :all)
    expect(page).to have_css('[data-controller="bridge--push-token"]', visible: :all)
    # The native form forces remember_me so the session survives a cold start.
    expect(me.reload.remember_created_at).to be_present

    visit menu_path
    wait_for_fonts
    click_button 'Sign Out'

    # Native lands on the sign-in screen (replace_root), not the marketing page.
    expect(page).to have_current_path(new_user_session_path)
    expect_app_chrome
    visit spots_path
    expect(page).to have_current_path(new_user_session_path)
  end

  context 'when signed in' do
    before { sign_in_as(me) }

    it 'moves between screens with Turbo visits and keeps the app layout' do
      visit menu_path
      expect_app_chrome

      # A Turbo Drive visit (no full reload): the marker set on window survives.
      page.execute_script('window.__sameDocument = true')
      wait_for_fonts
      click_link 'Trips'
      expect(page).to have_current_path(trips_path)
      expect_app_chrome
      expect(page.evaluate_script('window.__sameDocument')).to be(true)

      page.go_back
      expect(page).to have_current_path(menu_path)
      wait_for_fonts
      click_link 'Catches'
      expect(page).to have_current_path(catches_path)
      expect_app_chrome
      expect(page).to have_css('#spinner:not(.show)', visible: :all)
    end

    it 'likes and comments inside a feed card through frames and streams' do
      post = create(:post, user: angler, body: 'Pompano in the surf')
      visit feed_path
      expect_app_chrome

      within("#like_post_#{post.id}") { find('button[aria-label^="Like,"]').click }
      within("#like_post_#{post.id}") { expect(page).to have_css('button[aria-label^="Unlike,"]', text: '1') }

      within "#post_#{post.id}" do
        fill_in_md "comment_body_post_#{post.id}", with: 'Sand fleas?'
        click_md_button 'Comment'
        expect(page).to have_content('Sand fleas?')
        expect(page).to have_content('1 comment')
      end

      expect(page).to have_current_path(feed_path)
      expect(page).to have_no_content('Content missing')
      expect(post.likes.count).to eq(1)
      expect(post.comments.pluck(:body)).to eq(['Sand fleas?'])
    end

    # The shell presents /spots/new as a modal. The page must carry no
    # turbo-frame, and a successful save must answer with the
    # refresh_historical_location redirect the shell turns into "dismiss the
    # modal and reload the screen underneath".
    it 'saves the New Spot page form and is redirected to the refresh location' do
      visit spots_path
      expect_app_chrome
      click_link 'New Spot'

      expect(page).to have_current_path(new_spot_path)
      expect(page).to have_no_css('turbo-frame#new_spot')
      expect(page).to have_no_css('#map')
      expect(page).to have_css('[data-controller~="bridge--map-picker"]')
      expect(page).to have_button('Pick location on map')

      fill_in_md 'spot_name', with: 'Native Cove'
      click_md_button 'Save'

      expect(page).to have_current_path('/refresh_historical_location', ignore_query: true)
      expect(me.spots.reload.pluck(:name)).to eq(['Native Cove'])

      visit spots_path
      expect(page).to have_content('Native Cove')
    end

    it 're-renders the form with errors, still frameless, when the save is rejected' do
      visit new_spot_path
      page.execute_script("document.getElementById('spot_name').removeAttribute('required')")
      click_md_button 'Save'

      expect(page).to have_css('.m3-form')
      expect(page).to have_content("can't be blank")
      expect(page).to have_no_content('Content missing')
      expect(page).to have_no_css('turbo-frame#new_spot')
      expect_app_chrome
      expect(me.spots.count).to eq(0)
    end

    it 'asks Skipper a question and streams the answer into the chat' do
      visit ai_fishing_guide_path
      expect_app_chrome

      fill_in_md 'prompt-input', with: 'Best bait for snook?'
      click_md_button 'Ask'

      expect(page).to have_content('Best bait for snook?')
      expect(page).to have_content('Stubbed Skipper answer')
      expect(page).to have_current_path(ai_fishing_guide_path)
      expect(me.chats.last.messages.where(role: 'assistant')).to be_present
    end
  end
end
