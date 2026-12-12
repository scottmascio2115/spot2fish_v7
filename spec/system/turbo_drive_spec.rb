# frozen_string_literal: true

require 'rails_helper'

# Behaviour that belongs to the Turbo runtime itself rather than to one feature:
# hover prefetch, a frame answered by a page without that frame, the snapshot
# cache on back/forward, and live Turbo Streams over Action Cable. A Turbo
# upgrade changes all of these under otherwise untouched app code, so they are
# pinned here in a real browser at both viewports. Feature flows (auth, feed,
# likes, comments, spots, trips, Skipper, the tour) keep their own specs.
RSpec.describe 'Turbo Drive', :js, type: :system do
  # Every request the app server handles while the block runs, as
  # [method, path, X-Sec-Purpose header] rows.
  def record_requests
    seen = []
    subscriber = ActiveSupport::Notifications.subscribe('process_action.action_controller') do |*, payload|
      seen << [payload[:method], payload[:path], payload[:headers]['HTTP_X_SEC_PURPOSE']]
    end
    yield seen
    seen
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  # Turbo waits 100ms on a hovered link before prefetching it; rest on each link
  # well past that so a prefetch, if enabled, has reached the server.
  def rest_on(link)
    link.hover
    sleep 0.4 # sleep-ok: proving that nothing is sent needs a wait; Turbo's prefetch delay is 100ms
  end

  def visible_link_to(path)
    find(%(a[href="#{path}"]), visible: :visible, match: :first)
  end

  across_viewports do
    let(:me)     { create(:user, email: 'me@example.com') }
    let(:angler) { create(:user, email: 'mike@example.com', display_name: 'Mike Marlin') }

    before do
      me.follow(angler)
      sign_in_as(me)
    end

    describe 'hover prefetch' do
      before { create(:post, user: angler, body: 'Snook on the outgoing tide') }

      it 'sends nothing to the server for links the angler only hovers' do
        visit feed_path
        expect(page).to have_content('Snook on the outgoing tide')
        expect(page).to have_css('meta[name="turbo-prefetch"][content="false"]', visible: :all)

        seen = record_requests do
          # Skipper (GET creates the chat row), a feed filter (re-runs the feed
          # query), the spots list and an angler profile.
          rest_on(visible_link_to('/ai/fishing_guide'))
          rest_on(visible_link_to('/spots'))
          rest_on(find('a[href*="type=posts"]', visible: :visible, match: :first))
          rest_on(find(%(a[href="#{profile_path(angler)}"]), visible: :visible, match: :first))
        end

        expect(seen).to eq([])
        expect(me.chats.count).to eq(0)
        expect(page).to have_current_path(feed_path)
      end

      # Positive control for the example above: the same hover, with the opt-out
      # removed, does reach the server. Without this, a harness that never
      # triggers Turbo's hover handling would pass the example above vacuously.
      it 'is what would hit the server without the opt-out (control)' do
        visit feed_path
        expect(page).to have_content('Snook on the outgoing tide')
        page.execute_script(%(document.querySelector('meta[name="turbo-prefetch"]').remove()))

        seen = record_requests do |requests|
          visible_link_to('/spots').hover
          # sleep-ok: poll interval of a bounded wait for a condition
          Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 while requests.empty? }
        end

        expect(seen).to include(['GET', '/spots', 'prefetch'])
      end
    end

    describe 'a card frame answered by a full page' do
      let!(:post) { create(:post, user: angler, body: 'Redfish in the grass') }

      # The session ends elsewhere (signed out in another tab, cookie expired)
      # while a feed is still on screen. The like button lives in a turbo-frame;
      # the sign-in page it is redirected to has no such frame.
      it 'lands on sign-in instead of painting "Content missing" into the card' do
        visit feed_path
        expect(page).to have_css("#like_post_#{post.id}")

        page.driver.browser.manage.delete_all_cookies
        Warden.test_reset!
        within("#like_post_#{post.id}") { find('button').click }

        expect(page).to have_current_path(new_user_session_path)
        expect(page).to have_no_content('Content missing')
        expect(page).to have_css('#spinner:not(.show)', visible: :all)
        expect(post.likes.count).to eq(0)
      end
    end

    describe 'back and forward through the snapshot cache' do
      let!(:post) { create(:post, user: angler, body: 'Tarpon rolling at dawn') }

      it 'restores a working feed: frames, forms and Stimulus controllers still respond' do
        visit feed_path
        expect(page).to have_content('Tarpon rolling at dawn')

        within("#post_#{post.id}") { click_link 'Mike Marlin', match: :first }
        expect(page).to have_current_path(profile_path(angler))

        page.go_back
        expect(page).to have_current_path(feed_path)
        expect(page).to have_content('Tarpon rolling at dawn')
        expect(page).to have_css('#spinner:not(.show)', visible: :all)

        # A turbo-frame form on the restored page still round-trips.
        within("#like_post_#{post.id}") { find('button[aria-label^="Like,"]').click }
        within("#like_post_#{post.id}") { expect(page).to have_css('button[aria-label^="Unlike,"]', text: '1') }
        expect(post.likes.count).to eq(1)

        # A Stimulus controller on the restored page still responds.
        find('.m3-composer__trigger').click
        expect(page).to have_css('#post_body', visible: :all)

        page.go_forward
        expect(page).to have_current_path(profile_path(angler))
        expect(page).to have_content('Mike Marlin')
        expect(page).to have_css('link[rel="stylesheet"][href*="application"]', visible: :all)
      end
    end

    describe 'a rejected form inside a frame' do
      # Turbo only renders a form response that is not a redirect when its
      # status is 4xx/5xx; the new_spot frame must then show the errors in place.
      it 'shows the validation errors inside the New Spot frame and stays on the list' do
        visit spots_path
        click_link 'New Spot'
        expect(page).to have_css('turbo-frame#new_spot #spot_name', visible: :all)

        page.execute_script("document.getElementById('spot_name').removeAttribute('required')")
        click_md_button 'Save'

        within('turbo-frame#new_spot') { expect(page).to have_content("can't be blank") }
        expect(page).to have_current_path(spots_path)
        expect(page).to have_no_content('Content missing')
        expect(page).to have_css('#spinner:not(.show)', visible: :all)
        expect(me.spots.count).to eq(0)
      end
    end

    describe 'frame buttons answered by Turbo Streams' do
      let!(:post) { create(:post, user: angler, body: 'Permit on the flats') }

      it 'recasts a post and undoes it, updating the count in place' do
        visit feed_path

        within("#recast_post_#{post.id}") { find('button[aria-label^="Recast,"]').click }
        within("#recast_post_#{post.id}") { expect(page).to have_css('button[aria-label^="Undo recast,"]', text: '1') }
        expect(post.recasts.count).to eq(1)

        within("#recast_post_#{post.id}") { find('button[aria-label^="Undo recast,"]').click }
        within("#recast_post_#{post.id}") { expect(page).to have_css('button[aria-label^="Recast,"]', text: '0') }
        expect(post.recasts.count).to eq(0)
        expect(page).to have_current_path(feed_path)
      end
    end

    describe 'data-turbo-confirm' do
      let!(:post) { create(:post, user: me, body: 'Keep this one') }

      it 'sends nothing when the angler cancels the confirmation' do
        visit feed_path

        seen = record_requests do
          within("#post_#{post.id}") { dismiss_confirm { find("button[aria-label='Delete post']").click } }
          sleep 0.3 # sleep-ok: proving that nothing is sent needs a wait
        end

        expect(seen).to eq([])
        expect(page).to have_css("#post_#{post.id}")
        expect(Post.exists?(post.id)).to be(true)
      end
    end

    describe 'a Turbo Stream broadcast over Action Cable' do
      let!(:post) do
        create(:post, user: angler, body: 'Worth a read', link_url: 'https://example.com/tides', link_provider: 'web')
      end

      # The browser's Action Cable client subscribes, and the link card that the
      # unfurl job broadcasts later is swapped into the open page.
      it 'updates the open page when the unfurl job broadcasts the link card' do
        allow_any_instance_of(UnfurlLinkJob).to receive(:unfurlable?).and_return(true)
        allow_any_instance_of(UnfurlLinkJob).to receive(:fetch_metadata)
          .and_return({ link_title: 'Reading the tides like a guide', link_description: 'Moving water moves fish.' })

        visit feed_path
        expect(page).to have_content('Loading preview…')
        expect(page).to have_css('turbo-cable-stream-source[connected]', visible: :all)

        UnfurlLinkJob.new.perform(post.id)

        within("#link_post_#{post.id}") do
          expect(page).to have_content('Reading the tides like a guide')
          expect(page).to have_no_content('Loading preview…')
        end
        expect(page).to have_current_path(feed_path)
      end
    end
  end
end
