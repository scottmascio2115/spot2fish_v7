# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Feed', type: :system, js: true do
  across_viewports do
    let(:me)       { create(:user, email: 'me@example.com') }
    let(:angler)   { create(:user, email: 'mike@example.com') }
    let(:stranger) { create(:user, email: 'stranger@example.com') }

    before { sign_in_as(me) }

    # The composer starts collapsed behind a "New post" trigger; expand it before
    # interacting with the form fields.
    def open_composer
      find('.m3-composer__trigger').click
    end

    describe 'composing a post' do
      it 'shares a post that appears in the feed and on the profile' do
        visit feed_path
        expect(page).to have_content('Your feed is quiet')

        open_composer
        fill_in_md 'post_body', with: 'First cast of the season!'
        click_md_button 'Share'

        expect(page).to have_content('First cast of the season!')
        expect(me.posts.reload.last.body).to eq('First cast of the season!')

        visit profile_path(me)
        expect(page).to have_content('First cast of the season!')
      end

      it 'previews a selected photo in the composer before posting' do
        visit feed_path
        open_composer

        within '#post_composer' do
          expect(page).to have_css('.m3-photo-feedback', visible: :hidden)

          attach_file 'post_photo', Rails.root.join('spec/fixtures/files/sample.png'), make_visible: true

          expect(page).to have_css('.m3-photo-feedback__thumb', visible: :visible)
          expect(page).to have_content('sample.png')
          expect(page).to have_content('Photo ready — save to upload it')
        end
      end

      it 'shares a web link as a loading card that subscribes for the async unfurl' do
        allow(UnfurlLinkJob).to receive(:perform_async)
        visit feed_path

        open_composer
        fill_in_md 'post_link_url', with: 'https://example.com/great-read'
        click_md_button 'Share'

        expect(page).to have_css('.m3-post-card__link-card')
        expect(page).to have_content('Loading preview…')
        expect(page).to have_content('example.com')
        expect(page).to have_css('turbo-cable-stream-source', visible: :all)

        post = me.posts.reload.last
        expect(page).to have_css("#link_post_#{post.id}")
        expect(UnfurlLinkJob).to have_received(:perform_async).with(post.id)
      end

      it 'embeds a YouTube link as a video player instead of a link card' do
        visit feed_path

        open_composer
        fill_in_md 'post_link_url', with: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'
        click_md_button 'Share'

        expect(page).to have_css('.m3-post-card__embed iframe')
        expect(page).to have_no_css('.m3-post-card__link-card')

        post = me.posts.reload.last
        expect(post.link_provider).to eq('youtube')
      end

      it 'shows an inline error and stays on the feed when the post is empty' do
        visit feed_path

        open_composer
        click_md_button 'Share'

        within '#post_composer' do
          expect(page).to have_content('Post must have text, a photo, or a link')
        end
        expect(page).to have_current_path(feed_path)
        expect(me.posts.reload).to be_empty
      end

      it 'clears a half-written post and its photo with the Clear button' do
        visit feed_path
        open_composer

        fill_in_md 'post_body', with: 'Draft I will discard'
        attach_file 'post_photo', Rails.root.join('spec/fixtures/files/sample.png'), make_visible: true
        within('#post_composer') { expect(page).to have_css('.m3-photo-feedback__thumb', visible: :visible) }

        within('#post_composer') { click_button 'Clear' }

        within '#post_composer' do
          expect(page).to have_css('.m3-photo-feedback', visible: :hidden)
        end
        expect(page.evaluate_script("document.getElementById('post_body').value")).to eq('')
      end

      it 'deletes the angler own post from the feed' do
        post = create(:post, user: me, body: 'Oops wrong spot')
        visit feed_path
        expect(page).to have_content('Oops wrong spot')

        within "#post_#{post.id}" do
          accept_confirm { find("button[aria-label='Delete post']").click }
        end

        expect(page).to have_no_content('Oops wrong spot')
        expect(Post.exists?(post.id)).to be(false)
      end
    end

    describe 'what the feed shows' do
      it 'surfaces followed anglers content and hides strangers' do
        me.follow(angler)
        create(:post, user: angler, body: 'Followed angler post')
        create(:spot, :public, users: [angler], name: 'Followed Public Reef')
        shared = create(:spot, :shared, users: [stranger], name: 'Shared With Me Reef')
        create(:spot_share, spot: shared, user: me)

        create(:post, user: stranger, body: 'Stranger post')
        create(:spot, :public, users: [stranger], name: 'Stranger Public Reef')
        create(:spot, users: [angler], name: 'Followed Private Reef')

        visit feed_path

        expect(page).to have_content('Followed angler post')
        expect(page).to have_content('Followed Public Reef')
        expect(page).to have_content('Shared With Me Reef')

        expect(page).to have_no_content('Stranger post')
        expect(page).to have_no_content('Stranger Public Reef')
        expect(page).to have_no_content('Followed Private Reef')
      end
    end

    describe 'filtering the feed by content type' do
      before do
        me.follow(angler)
        create(:post, user: angler, body: 'Crew status update')
        create(:spot, :public, users: [angler], name: 'Crew Honey Hole')
      end

      it 'flips between posts and my spots from the segmented control' do
        create(:spot, users: [me], name: 'My Honey Hole')

        visit feed_path
        expect(page).to have_content('Crew status update')
        expect(page).to have_content('Crew Honey Hole')

        within "[aria-label='Filter feed by type']" do
          click_link 'My Spots'
        end

        expect(page).to have_content('My Honey Hole')
        expect(page).to have_no_content('Crew status update')
        expect(page).to have_no_content('Crew Honey Hole') # crew spots live in the All blend
        within "[aria-label='Filter feed by type']" do
          expect(page).to have_css('.m3-segmented__segment--active', text: 'My Spots')
        end

        within "[aria-label='Filter feed by type']" do
          click_link 'Posts'
        end

        expect(page).to have_content('Crew status update')
        expect(page).to have_no_content('Crew Honey Hole')
      end

      it 'narrows to platform-wide videos from the Videos segment' do
        stranger = create(:user)
        create(:post, user: stranger, body: 'Stranger casting tutorial',
                      link_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ')

        visit feed_path
        # The blend surfaces the stranger's video as an embedded player.
        expect(page).to have_content('Stranger casting tutorial')
        expect(page).to have_css("iframe[src*='youtube-nocookie.com/embed']")

        within "[aria-label='Filter feed by type']" do
          click_link 'Videos'
        end

        expect(page).to have_content('Stranger casting tutorial')
        expect(page).to have_no_content('Crew status update')
        expect(page).to have_no_content('Crew Honey Hole')
        within "[aria-label='Filter feed by type']" do
          expect(page).to have_css('.m3-segmented__segment--active', text: 'Videos')
        end
      end
    end

    describe 'author profile labels on cards' do
      it "shows a followed angler's guide badge, experience, and fishing styles on their post" do
        me.follow(angler)
        angler.update!(official: true, experience_level: 'Advanced',
                       fishing_styles: %w[Fly Spin Saltwater])
        post = create(:post, user: angler, body: 'Dialed in the flats today')

        visit feed_path

        within "#post_#{post.id}" do
          within '.m3-author-labels' do
            expect(page).to have_content('Spot2Fish Guide')
            expect(page).to have_content('Advanced')
            expect(page).to have_content('Fly')
            expect(page).to have_content('Spin')
            expect(page).to have_content('Saltwater')
          end
        end
      end

      it 'renders no labels container for an author with no profile labels' do
        me.follow(angler)
        post = create(:post, user: angler, body: 'Just a plain report')

        visit feed_path

        within("#post_#{post.id}") { expect(page).to have_no_css('.m3-author-labels') }
      end
    end

    describe 'a busy, ranked feed' do
      # The feed is ranked (recency + engagement + a random jitter) rather than
      # strictly chronological, and reshuffles on each fresh load. The key
      # guarantee is that paging through one load never drops or duplicates an
      # item: the pagination links thread the shuffle seed (?seed=), so here we
      # pass a fixed seed to mirror that. Reshuffle-on-refresh is covered in the
      # request spec.
      it 'shows every followed post exactly once across paginated pages' do
        me.follow(angler)
        markers = Array.new(25) { |i| format('CrewPost %02d', i) }
        markers.each { |m| create(:post, user: angler, body: m) }

        # Pin the pool anchor (?at=) alongside the seed, as the pagination
        # links do, so both visits compose from the same frozen pools.
        anchor = Time.current.to_i
        visit feed_path(seed: 7, at: anchor)
        expect(page).to have_css('#feed_items')
        page_one_text = page.text # read once: every `page.text` is a browser round trip
        page_one = markers.select { |m| page_one_text.include?(m) }

        visit feed_path(page: 2, seed: 7, at: anchor)
        expect(page).to have_css('#feed_items')
        page_two_text = page.text
        page_two = markers.select { |m| page_two_text.include?(m) }

        # 20 per page, so the 25 posts split across two pages with no overlap.
        expect(page_one.size).to eq(20)
        expect(page_two.size).to eq(5)
        expect(page_one & page_two).to be_empty
        expect((page_one + page_two).sort).to eq(markers.sort)
      end
    end

    describe 'liking a feed item' do
      it 'toggles a post like on and back off, updating the count' do
        post = create(:post, user: me, body: 'Nice snook today')
        visit feed_path

        within "#like_post_#{post.id}" do
          expect(page).to have_content('0')
          find('button').click
        end
        within("#like_post_#{post.id}") { expect(page).to have_content('1') }
        expect(post.likes.reload.count).to eq(1)

        within("#like_post_#{post.id}") { find('button').click }
        within("#like_post_#{post.id}") { expect(page).to have_content('0') }
        expect(post.likes.reload.count).to eq(0)
      end

      it 'likes a public spot in the feed' do
        me.follow(angler)
        spot = create(:spot, :public, users: [angler], name: 'Open Reef')
        visit feed_path

        within "#like_spot_#{spot.id}" do
          find('button').click
        end

        within("#like_spot_#{spot.id}") { expect(page).to have_content('1') }
        expect(spot.likes.reload.count).to eq(1)
        expect(me.liked?(spot)).to be(true)
      end

      # Native tabs keep long-lived page snapshots, so hearts routinely go
      # stale — these pin that a stale tap recovers in place instead of
      # painting Turbo's "Content missing" into the like frame.
      it 'recovers in place when the like was already removed elsewhere' do
        post = create(:post, user: me, body: 'Dawn patrol redfish')
        create(:like, user: me, likeable: post)
        visit feed_path
        within("#like_post_#{post.id}") { expect(page).to have_content('1') }

        # The heart on the page now references a like that no longer exists.
        Like.destroy_all

        within("#like_post_#{post.id}") { find('button').click }

        within("#like_post_#{post.id}") { expect(page).to have_content('0') }
        expect(page).to have_no_content('Content missing')
        expect(page).to have_current_path(feed_path)
      end

      it 'removes the card and explains when the liked content was deleted' do
        post = create(:post, user: me, body: 'Ghost post')
        visit feed_path
        expect(page).to have_css("#post_#{post.id}")

        post.destroy

        within("#like_post_#{post.id}") { find('button').click }

        # The stream removes the whole card — assert at page level, never
        # re-enter the removed `within` scope.
        expect(page).to have_css('.m3-snackbar', text: 'no longer available')
        expect(page).to have_no_css("#post_#{post.id}")
        expect(page).to have_no_content('Content missing')
        expect(page).to have_current_path(feed_path)
      end
    end

    describe 'catches in the feed' do
      it "shows a followed angler's public catch and lets you like it" do
        me.follow(angler)
        spot = create(:spot, users: [angler], name: 'Tarpon Alley')
        catch = create(:catch, :public, user: angler, spot: spot,
                                        fish: create(:fish, name: 'Trophy Tarpon'))
        visit feed_path

        expect(page).to have_content('Trophy Tarpon')

        within "#like_catch_#{catch.id}" do
          find('button').click
        end

        within("#like_catch_#{catch.id}") { expect(page).to have_content('1') }
        expect(catch.likes.reload.count).to eq(1)
        expect(me.liked?(catch)).to be(true)
      end

      it 'hides a private catch from a followed angler' do
        me.follow(angler)
        create(:catch, user: angler, fish: create(:fish, name: 'Secret Sturgeon'))

        visit feed_path

        expect(page).to have_no_content('Secret Sturgeon')
      end
    end

    describe 'reporting another angler post' do
      it 'removes the reported post from the feed in place, without leaving the page' do
        me.follow(angler)
        post = create(:post, user: angler, body: 'Questionable content')
        visit feed_path

        within "#report_post_#{post.id}" do
          find('summary', text: 'Report').click
          select 'Spam', from: 'reason'
          click_button 'Submit report'
        end

        # The turbo stream removes the whole post card (a reported item is hidden
        # pending review), so assert at the page level — re-entering the now-gone
        # `within` scope would race the removal (same discipline as the like specs).
        expect(page).to have_css('.m3-snackbar', text: 'reported and hidden')
        expect(page).to have_no_css("#post_#{post.id}")
        expect(page).to have_current_path(feed_path)
        expect(Report.last).to have_attributes(reportable: post, reason: 'Spam')
      end
    end

    describe "opening an angler's profile from a feed card" do
      # Feed cards are each wrapped in a turbo frame; the author links must set
      # data-turbo-frame="_top" or the click is swallowed by the frame and never
      # navigates. These exercise the full click-through.
      before { me.follow(angler) }

      it 'navigates from a post card author to their profile' do
        post = create(:post, user: angler, body: 'First cast of season!')
        visit feed_path

        within("#post_#{post.id}") { find('.m3-post-card__name').click }

        expect(page).to have_current_path(profile_path(angler))
      end

      it 'navigates from a spot card author to their profile' do
        spot = create(:spot, :public, users: [angler], name: 'Skyway Pier')
        visit feed_path

        within("#spot_#{spot.id}") { find('.m3-spot-card__author').click }

        expect(page).to have_current_path(profile_path(angler))
      end

      it 'navigates from a catch card author to their profile' do
        spot = create(:spot, users: [angler], name: 'Tarpon Alley')
        catch = create(:catch, :public, user: angler, spot: spot,
                                        fish: create(:fish, name: 'Trophy Tarpon'))
        visit feed_path

        within("#catch_#{catch.id}") { find('.m3-spot-card__author').click }

        expect(page).to have_current_path(profile_path(angler))
      end
    end

    describe 'an empty feed' do
      it 'guides the angler to both Find Anglers and Discover' do
        visit feed_path

        expect(page).to have_content('Your feed is quiet')
        expect(page).to have_link('Find Anglers', href: profiles_path)
        expect(page).to have_link('Explore Discover', href: discover_path)
      end
    end

    describe 'editing your profile' do
      it 'sets a display name and bio shown on the profile and in the nav' do
        visit edit_my_profile_path

        fill_in_md 'user_display_name', with: 'Captain Ahab'
        fill_in_md 'user_bio', with: 'Chasing the big one since 1851.'
        click_md_button 'Save profile'

        expect(page).to have_current_path(profile_path(me))
        expect(page).to have_content('Captain Ahab')
        expect(page).to have_content('Chasing the big one since 1851.')
        # The nav shows the display name on desktop; on mobile it collapses to the
        # avatar-only account link (the label is hidden behind the drawer breakpoint).
        if mobile?
          expect(page).to have_link(href: profile_path(me))
        else
          expect(page).to have_link('Captain Ahab', href: profile_path(me))
        end

        expect(me.reload.display_name).to eq('Captain Ahab')
        expect(me.bio).to eq('Chasing the big one since 1851.')
      end
    end
  end
end
