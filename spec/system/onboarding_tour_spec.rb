# frozen_string_literal: true

require 'rails_helper'

# The `:onboarding` tag flips the master switch back on for these examples; it's
# off for every other system spec (spec/support/onboarding_tour.rb).
RSpec.describe 'Onboarding tour', :js, :onboarding, type: :system do
  let(:me) { create(:user, email: 'newangler@example.com') }
  let(:guide) { create(:user, email: 'guide@example.com') }

  before do
    # Give the feed a card so the "Your feed" step has something to anchor to
    # (real new users auto-follow the official accounts, which seed starter posts).
    me.follow(guide)
    create(:post, user: guide, body: 'Chartreuse jig at first light.')
    sign_in_as(me)
  end

  # Titles of each step the angler actually sees, advancing via the primary
  # (rightmost) button until it reads "Done". Steps whose target is hidden at the
  # current viewport (the app-bar nav on mobile) are skipped by Shepherd and never
  # appear here.
  def walk_tour
    titles = []
    20.times do
      # The step now showing is the one whose title has not been walked yet:
      # wait for that, so a step that is still on its way out is never read
      # (or clicked) a second time.
      title = find('.shepherd-element .shepherd-title', wait: 5) { |heading| titles.exclude?(heading.text) }
      titles << title.text
      break if advance(title.ancestor('.shepherd-element')) == 'Done'
    end
    titles
  end

  # Presses the step's primary (rightmost) button and returns its label. The
  # button is pressed from the keyboard: a step is shown first and positioned
  # after (it can still flip to the other side of its target), and a pointer
  # click aimed at where the button was lands on the overlay and does nothing.
  def advance(element)
    button = element.all('.shepherd-footer .shepherd-button').last
    label = button.text
    button.send_keys(:enter)
    label
  end

  def wait_until(timeout: 5)
    deadline = Time.current + timeout
    until yield
      raise 'Condition not met in time' if Time.current > deadline

      sleep 0.1 # sleep-ok: poll interval of a bounded wait for a condition
    end
  end

  def completed_intro?
    AbrahamHistory.exists?(creator_id: me.id, controller_name: 'feed',
                           action_name: 'index', tour_name: 'skipper_intro')
  end

  across_viewports do
    it 'walks the angler through the right steps for the viewport and records completion' do
      visit feed_path
      expect(page).to have_css('.shepherd-element.s2f-tour', text: 'Welcome aboard!')

      titles = walk_tour

      expected =
        if mobile?
          # Skipper / Spots / Discover / Trips live behind the drawer on phones
          # and are skipped; the Mark Spot FAB is fixed bottom-left, so its
          # step shows at every viewport.
          ['Welcome aboard!', 'Share with your crew', 'Your feed',
           'Mark a spot in one tap', 'Your profile']
        else
          ['Welcome aboard!', 'Share with your crew', 'Your feed',
           'Ask Skipper', 'Save your spots', 'Mark a spot in one tap',
           'Find public spots', 'Log your catch', 'Plan trips', 'Your profile']
        end
      expect(titles).to eq(expected)

      expect(page).to have_no_css('.shepherd-element')
      wait_until { completed_intro? }

      # Completion is read back on the next visit, so the tour does not reappear.
      visit feed_path
      expect(page).to have_css('#feed_items')
      expect(page).to have_no_css('.shepherd-element')
    end

    it 'closes without recording completion when the angler picks "Later"' do
      visit feed_path
      expect(page).to have_css('.shepherd-element', text: 'Welcome aboard!')

      click_button 'Later'

      expect(page).to have_no_css('.shepherd-element')
      expect(completed_intro?).to be(false)
    end

    it 'exits mid-tour without recording completion' do
      visit feed_path
      expect(page).to have_css('.shepherd-element', text: 'Welcome aboard!')
      click_button 'Continue'
      expect(page).to have_css('.shepherd-element', text: 'Share with your crew')

      click_button 'Exit'

      expect(page).to have_no_css('.shepherd-element')
      expect(completed_intro?).to be(false)
    end

    # Turbo snapshots the page as the angler leaves it. The runtime tears the
    # open tour down on turbo:before-cache, so the snapshot that Back restores
    # carries no dead step and no overlay swallowing clicks; the tour, never
    # dismissed, starts over once and still works.
    it 'comes back as one working tour, not a click-blocking overlay, after navigating away and back' do
      visit feed_path
      expect(page).to have_css('.shepherd-element', text: 'Welcome aboard!')

      page.execute_script("Turbo.visit('/spots')")
      expect(page).to have_current_path(spots_path)
      expect(page).to have_no_css('.shepherd-element')
      expect(page).to have_no_css('.shepherd-modal-overlay-container', visible: :all)
      click_link 'New Spot'
      expect(page).to have_css('#spot_name', visible: :all)

      page.go_back
      expect(page).to have_current_path(feed_path)
      expect(page).to have_css('.shepherd-element', text: 'Welcome aboard!', count: 1)
      expect(page).to have_css('.shepherd-modal-overlay-container', count: 1, visible: :all)

      click_button 'Later'
      expect(page).to have_no_css('.shepherd-element')
      find('.m3-composer__trigger').click
      expect(page).to have_css('#post_body', visible: :all)
      expect(completed_intro?).to be(false)
    end

    it 'never shows the tour to an angler who has already completed it' do
      AbrahamHistory.create!(creator_id: me.id, controller_name: 'feed',
                             action_name: 'index', tour_name: 'skipper_intro')

      visit feed_path

      expect(page).to have_css('#feed_items')
      expect(page).to have_no_css('.shepherd-element')
    end
  end

  # The tour runtime (abraham.js) is not turbo-tracked, so moving from a layout
  # that never loads it (admin) to the feed is a Turbo visit. Turbo appends the
  # runtime to the head, where it loads after the body's inline tour script has
  # run: the script must skip the tour instead of throwing, and the tour opens
  # on the next full load of the feed.
  it 'arriving at the feed by a Turbo visit from a page without the tour runtime raises no script error ' \
     'and the tour opens on the next full load' do
    admin = create(:user, admin: true, email: 'skipper-admin@example.com')
    admin.follow(guide)
    sign_in_as(admin)

    visit admin_root_path
    expect(page).to have_css('.admin__main')
    page.execute_script(<<~JS)
      window.__errors = [];
      window.addEventListener('error', function (event) { window.__errors.push(String(event.message)); });
    JS

    find('.m3-app-bar__nav a[href="/feed"]').click

    expect(page).to have_current_path(feed_path)
    expect(page).to have_css('.m3-app-bar__nav a.active[href="/feed"]', text: 'Feed')
    expect(page).to have_css('#feed_items', text: 'Chartreuse jig at first light.')
    # Still the admin page's document (a Turbo visit, not a reload), and no error.
    expect(page.evaluate_script('window.__errors')).to eq([])
    expect(page).to have_no_css('.shepherd-element')

    visit feed_path
    expect(page).to have_css('.shepherd-element.s2f-tour', text: 'Welcome aboard!')
  end
end
