# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Feed', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user)     { create(:user) }
  let(:followed) { create(:user) }
  let(:stranger) { create(:user) }

  describe 'authentication guard' do
    it 'redirects a guest to sign in' do
      get feed_path
      expect(response).to redirect_to(new_user_session_path)
    end
  end

  context 'when signed in' do
    before { sign_in user }

    it 'renders the Feed/Discover toggle with Feed active' do
      get feed_path

      expect(response.body).to include('m3-segmented')
      active_link = response.body[/<a[^>]*m3-segmented__segment--active[^>]*>/]
      expect(active_link).to include(%(href="#{feed_path}"))
      expect(response.body).to include(%(href="#{discover_path}"))
    end

    it 'shows no per-card follow button on the feed (you already follow the authors)' do
      user.follow(followed)
      create(:post, user: user, body: 'My own update')
      create(:post, user: followed, body: 'Followed angler post')

      get feed_path

      expect(response.body).not_to include('m3-card-follow')
    end

    it 'shows posts from the user and the anglers they follow' do
      user.follow(followed)
      create(:post, user: user, body: 'My own update')
      create(:post, user: followed, body: 'Followed angler post')
      create(:post, user: stranger, body: 'Stranger post')

      get feed_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('My own update')
      expect(response.body).to include('Followed angler post')
      expect(response.body).not_to include('Stranger post')
    end

    # S2F-162: the button is the logbook's; the shared card adds none elsewhere.
    it 'own catches in the feed have no Share' do
      own = create(:catch, :public, user: user, fish: create(:fish, name: 'Walleye'))

      [feed_path, feed_path(type: 'catches'), profile_path(user, type: 'catches')].each do |path|
        get path
        expect(response.body).to include("edit_catch_#{own.id}"), path
        expect(response.body).not_to include('data-controller="share"'), path
        expect(response.body).not_to include('/c/'), path
      end
      get catches_path
      expect(response.body).to include('data-controller="share"')
    end

    it 'shows public spots from followed anglers and spots shared with the user' do
      user.follow(followed)
      create(:spot, :public, users: [followed], name: 'Followed Public Reef')
      shared = create(:spot, :shared, users: [stranger], name: 'Shared With Me Reef')
      create(:spot_share, spot: shared, user: user)
      create(:spot, users: [followed], name: 'Followed Private Reef')

      get feed_path

      expect(response.body).to include('Followed Public Reef')
      expect(response.body).to include('Shared With Me Reef')
      expect(response.body).not_to include('Followed Private Reef')
    end

    it 'shows public catches from the user and followed anglers, not private ones or strangers' do
      user.follow(followed)
      create(:catch, :public, user: user, fish: create(:fish, name: 'My Walleye'))
      create(:catch, :public, user: followed, fish: create(:fish, name: 'Crew Pike'))
      create(:catch, user: followed, fish: create(:fish, name: 'Crew Private Bass'))
      create(:catch, :public, user: stranger, fish: create(:fish, name: 'Stranger Trout'))

      get feed_path

      expect(response.body).to include('My Walleye')
      expect(response.body).to include('Crew Pike')
      expect(response.body).not_to include('Crew Private Bass')
      expect(response.body).not_to include('Stranger Trout')
    end

    # S2F-152 (personal_bests): the PB chip on public catches in the feed,
    # for the crew as well as the owner. Edited in place from S2F-150's guard
    # "a public personal best shows no PB chip in the feed yet".
    describe 'personal bests' do
      include ActiveSupport::Testing::TimeHelpers

      let(:pike) { create(:fish, name: 'Crew Pike') }
      let(:walleye) { create(:fish, name: 'My Walleye') }

      around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

      before { user.follow(followed) }

      def land(angler, fish, length, public: true, **attrs)
        create(:catch, user: angler, fish: fish, length: length, public: public, caught_at: 1.day.ago, **attrs)
      end

      def page = response.parsed_body

      def chip_frame_ids
        page.css('[aria-label^="Personal best"]').map { |chip| chip.ancestors('turbo-frame').first['id'] }
      end

      def flag_off!
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:personal_bests, anything).and_return(false)
      end

      it "shows the PB chip on a crew member's public personal best" do
        land(followed, pike, 10)
        crew_pb = land(followed, pike, 20)
        land(user, walleye, 10)
        my_pb = land(user, walleye, 20)

        get feed_path

        expect(response.body).to include('Crew Pike', 'My Walleye')
        expect(chip_frame_ids).to contain_exactly("catch_#{crew_pb.id}", "catch_#{my_pb.id}")
        expect(page.at_css("[aria-label='Personal best Crew Pike']").text).to include('PB')
      end

      it 'Catches view shows the PB chip' do
        land(followed, pike, 10)
        crew_pb = land(followed, pike, 20)
        lone = land(followed, walleye, 30)

        get feed_path(type: 'catches')

        expect(response.body).to include("catch_#{lone.id}")
        expect(chip_frame_ids).to eq(["catch_#{crew_pb.id}"])
      end

      it 'the PB chip shows nothing about the beaten catch' do
        land(followed, pike, 10, public: false, notes: 'Hidden lunker notes', weight: 7.25)
        land(followed, pike, 31, public: false, notes: 'Private giant notes', weight: 9.75)
        land(followed, pike, 12)
        crew_pb = land(followed, pike, 20)

        get feed_path(type: 'catches')

        expect(chip_frame_ids).to eq(["catch_#{crew_pb.id}"])
        expect(response.body)
          .not_to include('Hidden lunker notes', 'Private giant notes', '7.25', '9.75', '31.0 in', '(was')
        chip = page.at_css('[aria-label^="Personal best"]')
        expect(chip.text.squish).to eq('emoji_events PB')
        expect(chip.css('a')).to be_empty
      end

      it "feed with several anglers' public catches raises no N+1" do
        crew = create_list(:user, 2).each { |angler| user.follow(angler) }
        species = [pike, walleye, create(:fish)]
        ([followed] + crew).product(species).each do |angler, fish|
          land(angler, fish, 10)
          land(angler, fish, 14)
        end

        queries = sql_queries { get feed_path(type: 'catches') }

        expect(response).to have_http_status(:ok)
        expect(chip_frame_ids.size).to eq(9)
        expect(queries.grep(/ROW_NUMBER/).size).to eq(1)
      end

      # S2F-154: the ranking measure is decided from what the crew can see.
      it "the crew PB chip follows the public catches' ranking measure" do
        longest = land(followed, pike, 25)
        weighed = land(followed, pike, 20, weight: 4)
        secret = land(followed, pike, nil, public: false, weight: 2)

        get feed_path(type: 'catches')
        expect(chip_frame_ids).to eq(["catch_#{longest.id}"])

        secret.update!(public: true)
        report = create(:report, reportable: secret)
        get feed_path(type: 'catches')
        expect(chip_frame_ids).to eq(["catch_#{longest.id}"])

        report.update!(status: :dismissed)
        get feed_path(type: 'catches')
        expect(chip_frame_ids).to eq(["catch_#{weighed.id}"])
      end

      it 'with personal_bests off: no PB chip in the feed' do
        flag_off!
        land(followed, pike, 10)
        land(followed, pike, 20)

        queries = sql_queries { get feed_path(type: 'catches') }

        expect(response.body).to include('Crew Pike')
        expect(chip_frame_ids).to be_empty
        expect(queries.grep(/ROW_NUMBER|NULLS LAST/)).to be_empty
      end

      it 'personal_bests does not change the composed page for a seed and anchor' do
        [10, 20].each { |length| land(followed, pike, length) }
        5.times { |i| create(:post, user: followed, body: "PBMIX-POST-#{i}") }
        3.times { |i| create(:spot, :public, users: [followed], name: "PBMIX Reef #{i}") }
        anchor = Time.current.to_i
        item_ids = lambda do
          get feed_path, params: { seed: 4242, at: anchor }
          page.css('turbo-frame[id], [id^="post_"], [id^="spot_"]').pluck('id').uniq
        end

        with_flag = item_ids.call
        expect(chip_frame_ids).to be_present
        flag_off!
        without_flag = item_ids.call

        expect(chip_frame_ids).to be_empty
        expect(without_flag).to eq(with_flag)
        expect(with_flag).to include(*Catch.where(fish: pike).map { |record| "catch_#{record.id}" },
                                     a_string_matching(/\Apost_\d+\z/), a_string_matching(/\Aspot_\d+\z/))
      end
    end

    it 'hides a reported public catch until it is reviewed' do
      user.follow(followed)
      reported = create(:catch, :public, user: followed, fish: create(:fish, name: 'Reported Marlin'))
      create(:catch, :public, user: followed, fish: create(:fish, name: 'Clean Snapper'))
      create(:report, reportable: reported, user: user)

      get feed_path

      expect(response.body).to include('Clean Snapper')
      expect(response.body).not_to include('Reported Marlin')
    end

    describe 'awarded trophies in the feed (item 7)' do
      # weight: nil keeps it to a single (length) trophy so assertions are clean.
      # Public by default: only a public catch is trophy-eligible.
      def award_for(angler, fish_name:, spot:, length: 30.0, public: true)
        fish = create(:fish, name: fish_name)
        create(:catch, :with_photo, user: angler, fish: fish, spot: spot, length: length, weight: nil,
                                    public: public)
      end

      it "never surfaces a followed angler's private catch as a trophy" do
        user.follow(followed)
        spot = create(:spot, visibility: :public_spot, users: [followed])
        award_for(followed, fish_name: 'Private Record Gar', spot: spot, public: false)

        get feed_path

        expect(response.body).not_to include('Private Record Gar')
        expect(response.body).not_to include('earned a trophy')
      end

      it 'drops the trophy card once the angler makes the catch private' do
        user.follow(followed)
        spot = create(:spot, visibility: :public_spot, users: [followed])
        catch = award_for(followed, fish_name: 'Withdrawn Gar', spot: spot)

        catch.update!(public: false)
        get feed_path

        expect(response.body).not_to include('Withdrawn Gar')
        expect(response.body).not_to include('earned a trophy')
      end

      it 'hides a leftover trophy still attached to a private catch' do
        user.follow(followed)
        spot = create(:spot, visibility: :public_spot, users: [followed])
        catch = award_for(followed, fish_name: 'Leftover Gar', spot: spot)
        catch.update_column(:public, false)

        get feed_path
        expect(response.body).not_to include('Leftover Gar')

        get feed_path(type: 'catches')
        expect(response.body).not_to include('Leftover Gar')
      end

      it 'surfaces a trophy won by a followed angler' do
        user.follow(followed)
        spot = create(:spot, name: 'Public Lake', visibility: :public_spot, users: [followed])
        award_for(followed, fish_name: 'Trophy Muskie', spot: spot, length: 44)

        get feed_path

        expect(response.body).to include('Trophy Muskie')
        expect(response.body).to include('earned a trophy')
      end

      it 'redacts a private spot on a trophy in the feed (DESIGN DECISION 3)' do
        user.follow(followed)
        spot = create(:spot, name: 'Hidden Cove', visibility: :private_spot, users: [followed])
        award_for(followed, fish_name: 'Private Pike', spot: spot)

        get feed_path

        expect(response.body).to include('Private Pike')
        expect(response.body).to include('Private spot')
        expect(response.body).not_to include('Hidden Cove')
      end

      it "does not surface a stranger's trophy" do
        spot = create(:spot, visibility: :public_spot, users: [stranger])
        award_for(stranger, fish_name: 'Stranger Bass Trophy', spot: spot)

        get feed_path

        expect(response.body).not_to include('Stranger Bass Trophy')
      end
    end

    describe 'recasts in the feed' do
      it "surfaces a stranger's post recast by a followed angler, with the recast lead-in" do
        user.follow(followed)
        original = create(:post, user: stranger, body: 'STRANGER-ORIGINAL-POST')
        create(:recast, user: followed, post: original)

        get feed_path

        expect(response.body).to include('STRANGER-ORIGINAL-POST')
        expect(response.body).to include('recast this')
      end

      it 'hides a recast whose underlying post has been reported' do
        user.follow(followed)
        reported = create(:post, user: stranger, body: 'RECAST-REPORTED-POST')
        create(:recast, user: followed, post: reported)
        create(:report, reportable: reported, user: user)

        get feed_path

        expect(response.body).not_to include('RECAST-REPORTED-POST')
      end

      it 'does not surface a recast made by someone you do not follow' do
        original = create(:post, user: create(:user), body: 'UNFOLLOWED-RECAST-POST')
        create(:recast, user: stranger, post: original)

        get feed_path

        expect(response.body).not_to include('UNFOLLOWED-RECAST-POST')
      end

      it "includes a followed angler's recast in the Posts filter tab" do
        user.follow(followed)
        original = create(:post, user: stranger, body: 'POSTS-TAB-RECAST')
        create(:recast, user: followed, post: original)

        get feed_path(type: 'posts')

        expect(response.body).to include('POSTS-TAB-RECAST')
        expect(response.body).to include('recast this')
      end
    end

    # S2F-137: a block hides the pair's content from each other, whichever
    # side blocked, even where a follow or share row outlives the block.
    describe 'anglers behind a block' do
      let(:blocker) { create(:user) }

      it 'does not show a crew recast of a post by an angler who blocked the viewer, ' \
         'on the Posts tab or the All feed' do
        user.follow(followed)
        create(:recast, user: followed, post: create(:post, user: blocker, body: 'BLOCKER-RECAST-BODY'))
        create(:recast, user: followed, post: create(:post, user: stranger, body: 'CONTROL-RECAST-BODY'))
        Block.create!(blocker: blocker, blocked: user)

        [feed_path(type: 'posts'), feed_path].each do |path|
          get path

          expect(response).to have_http_status(:ok)
          expect(response.body).to include('CONTROL-RECAST-BODY')
          expect(response.body).not_to include('BLOCKER-RECAST-BODY')
        end
      end

      it 'does not show posts of an angler behind a block even if a follow row survives the block' do
        user.follow(followed)
        create(:post, user: followed, body: 'CREW-CONTROL-POST')
        create(:post, user: stranger, body: 'BLOCKED-BY-VIEWER-POST')
        create(:post, user: blocker, body: 'BLOCKED-THE-VIEWER-POST')
        Block.create!(blocker: user, blocked: stranger)
        Block.create!(blocker: blocker, blocked: user)
        Follow.new(follower: user, followed: stranger).save!(validate: false)
        Follow.new(follower: user, followed: blocker).save!(validate: false)

        get feed_path(type: 'posts')

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('CREW-CONTROL-POST')
        expect(response.body).not_to include('BLOCKED-BY-VIEWER-POST')
        expect(response.body).not_to include('BLOCKED-THE-VIEWER-POST')
      end

      it 'does not show a video by an angler who blocked the viewer on the Videos tab' do
        create(:post, user: blocker, body: 'BLOCKER-VIDEO', link_url: 'https://youtu.be/blockervid')
        create(:post, user: stranger, body: 'STRANGER-VIDEO', link_url: 'https://youtu.be/strangervid')
        Block.create!(blocker: blocker, blocked: user)

        get feed_path(type: 'videos')

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('STRANGER-VIDEO')
        expect(response.body).not_to include('BLOCKER-VIDEO')
      end

      it 'My Spots tab does not list a spot shared by an angler behind a block' do
        create(:spot, users: [user], name: 'Ownspot Control Reef')
        Block.create!(blocker: blocker, blocked: user)
        Block.create!(blocker: user, blocked: stranger)
        # Shares written after the blocks, so Block#sever_spot_shares never saw them.
        SpotShare.create!(user: user, spot: create(:spot, :shared, users: [blocker], name: 'Blockercove Ledge'))
        SpotShare.create!(user: user, spot: create(:spot, :shared, users: [stranger], name: 'Blockedcove Ledge'))

        get feed_path(type: 'my_spots')

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Ownspot Control Reef')
        expect(response.body).not_to include('Blockercove Ledge')
        expect(response.body).not_to include('Blockedcove Ledge')
      end

      # QA (S2F-137): the rendered tabs the unit examples cover but the request
      # examples above do not.
      describe 'QA: every rendered surface' do
        def photo_catch(angler, fish_name)
          create(:catch, :with_photo, user: angler, fish: create(:fish, name: fish_name), length: 40, weight: nil,
                                      public: true, spot: create(:spot, :public, users: [angler]))
        end

        it 'keeps the catch and trophy of an angler behind a surviving follow off the Catches tab and the All feed' do
          user.follow(followed)
          photo_catch(followed, 'Crewcontrol Snapper')
          photo_catch(blocker, 'Blockerfish Pike')
          photo_catch(stranger, 'Blockedfish Gar')
          Block.create!(blocker: blocker, blocked: user)
          Block.create!(blocker: user, blocked: stranger)
          Follow.new(follower: user, followed: blocker).save!(validate: false)
          Follow.new(follower: user, followed: stranger).save!(validate: false)
          expect(Trophy.joins(:catch).where(catches: { user_id: [blocker.id, stranger.id] })).to exist

          [feed_path(type: 'catches'), feed_path].each do |path|
            get path

            expect(response).to have_http_status(:ok)
            expect(response.body).to include('Crewcontrol Snapper')
            expect(response.body).not_to include('Blockerfish Pike')
            expect(response.body).not_to include('Blockedfish Gar')
          end
        end

        it 'keeps a recast of a post by an angler the viewer blocked, or by a smoke account, off both surfaces' do
          smoke = create(:user, :smoke_test)
          user.follow(followed)
          create(:recast, user: followed, post: create(:post, user: stranger, body: 'BLOCKED-ORIGINAL-BODY'))
          create(:recast, user: followed, post: create(:post, user: smoke, body: 'SMOKE-ORIGINAL-BODY'))
          create(:recast, user: followed, post: create(:post, user: blocker, body: 'CONTROL-ORIGINAL-BODY'))
          Block.create!(blocker: user, blocked: stranger)

          [feed_path(type: 'posts'), feed_path].each do |path|
            get path

            expect(response.body).to include('CONTROL-ORIGINAL-BODY')
            expect(response.body).not_to include('BLOCKED-ORIGINAL-BODY')
            expect(response.body).not_to include('SMOKE-ORIGINAL-BODY')
          end
        end

        it "keeps a followed smoke account's post and public spot off the Posts tab and the All feed" do
          smoke = create(:user, :smoke_test)
          user.follow(followed)
          user.follow(smoke)
          create(:post, user: followed, body: 'CREW-CONTROL-POST')
          create(:post, user: smoke, body: 'SMOKE-CREW-POST')
          create(:spot, :public, users: [followed], name: 'Crewcontrol Flats')
          create(:spot, :public, users: [smoke], name: 'Smokeowned Flats')

          get feed_path(type: 'posts')
          expect(response.body).to include('CREW-CONTROL-POST')
          expect(response.body).not_to include('SMOKE-CREW-POST')

          get feed_path
          expect(response.body).to include('CREW-CONTROL-POST', 'Crewcontrol Flats')
          expect(response.body).not_to include('SMOKE-CREW-POST')
          expect(response.body).not_to include('Smokeowned Flats')
        end

        it "lets a smoke-test viewer read their own post and spot (the post-deploy smoke run's own feed)" do
          smoke_viewer = create(:user, :smoke_test)
          create(:post, user: smoke_viewer, body: 'SMOKE-OWN-POST')
          create(:spot, users: [smoke_viewer], name: 'Smokeown Private Cove')
          sign_in smoke_viewer

          get feed_path(type: 'posts')
          expect(response.body).to include('SMOKE-OWN-POST')

          get feed_path(type: 'my_spots')
          expect(response.body).to include('Smokeown Private Cove')
        end

        it "keeps a blocker's video, shared spot and still-followed public spot off the All feed" do
          create(:post, user: blocker, body: 'BLOCKER-ALL-VIDEO', link_url: 'https://youtu.be/blockerall')
          create(:post, user: stranger, body: 'STRANGER-ALL-VIDEO', link_url: 'https://youtu.be/strangerall')
          create(:spot, :public, users: [blocker], name: 'Blockerpublic Point')
          Block.create!(blocker: blocker, blocked: user)
          SpotShare.create!(user: user, spot: create(:spot, :shared, users: [blocker], name: 'Blockershared Point'))
          Follow.new(follower: user, followed: blocker).save!(validate: false)

          get feed_path

          expect(response.body).to include('STRANGER-ALL-VIDEO')
          expect(response.body).not_to include('BLOCKER-ALL-VIDEO')
          expect(response.body).not_to include('Blockerpublic Point')
          expect(response.body).not_to include('Blockershared Point')
        end

        it 'keeps a spot the viewer co-owns with an angler they blocked on the My Spots tab' do
          create(:spot, users: [user, stranger], name: 'Coowned Private Reef')
          Block.create!(blocker: user, blocked: stranger)

          get feed_path(type: 'my_spots')

          expect(response.body).to include('Coowned Private Reef')
        end
      end
    end

    it 'hides reported posts and spots until they are reviewed' do
      user.follow(followed)
      reported_post = create(:post, user: followed, body: 'Reported angler post')
      create(:post, user: followed, body: 'Clean angler post')
      reported_spot = create(:spot, :public, users: [followed], name: 'Reported Reef')
      create(:spot, :public, users: [followed], name: 'Clean Reef')
      create(:report, reportable: reported_post, user: user)
      create(:report, reportable: reported_spot, user: user)

      get feed_path

      expect(response.body).to include('Clean angler post')
      expect(response.body).to include('Clean Reef')
      expect(response.body).not_to include('Reported angler post')
      expect(response.body).not_to include('Reported Reef')
    end

    it 'renders an empty state that points to both composing and following' do
      get feed_path
      expect(response.body).to include('Your feed is quiet')
      expect(response.body).to include('Share your first post')
      expect(response.body).to include('Find Anglers')
    end

    it 'keeps a stable order for a given seed (pagination safety) but reshuffles for a new one' do
      user.follow(followed)
      markers = Array.new(18) { |i| format('CREWPOST-%02d', i) }
      markers.each { |m| create(:post, user: followed, body: m) }

      # The same seed + anchor -> identical ordering, so paging through one load
      # (which carries ?seed= and ?anchor=) never duplicates or drops items.
      anchor = Time.current.to_i
      get feed_path, params: { seed: 12_345, at: anchor }
      first_order = feed_order(response.body, markers)

      get feed_path, params: { seed: 12_345, at: anchor }
      expect(feed_order(response.body, markers)).to eq(first_order)

      # A different seed reshuffles the blended order.
      get feed_path, params: { seed: 99_999, at: anchor }
      expect(feed_order(response.body, markers)).not_to eq(first_order)
    end

    it 'reshuffles on a fresh load and carries the seed forward in pagination links' do
      user.follow(followed)
      # More than one page of items so pagination links render.
      Array.new(25) { |i| create(:post, user: followed, body: format('PAGEPOST-%02d', i)) }

      get feed_path
      first_seed = response.body[/seed=(\d+)/, 1]
      expect(first_seed).to be_present # generated and threaded into the page links

      # A second fresh load (no seed param) gets its own seed -> a new mix.
      get feed_path
      second_seed = response.body[/seed=(\d+)/, 1]
      expect(second_seed).to be_present
      expect(second_seed).not_to eq(first_seed)
    end

    it 'serves the next infinite-scroll page as a turbo stream (append + next sentinel)' do
      user.follow(followed)
      Array.new(25) { |i| create(:post, user: followed, body: format('TSPOST-%02d', i)) }

      get feed_path(page: 1, seed: 7), as: :turbo_stream

      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('action="append" target="feed_items"')
      expect(response.body).to include('action="replace" target="feed_pagination"')
      # The replaced sentinel points at the next page and keeps the same seed.
      expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*page=2[^"]*seed=7/)
    end

    it 'omits the sentinel target on the last page' do
      user.follow(followed)
      create(:post, user: followed, body: 'ONLY-POST')

      get feed_path(page: 1, seed: 7), as: :turbo_stream

      # Sentinel is replaced with an empty container (no auto-loader/url-value).
      expect(response.body).to include('action="replace" target="feed_pagination"')
      expect(response.body).not_to include('data-infinite-scroll-url-value')
    end

    describe 'composed blend (10 videos / 5 authored / 5 spots per page)' do
      def create_video(author, marker, idx)
        create(:post, user: author, body: marker, link_url: "https://youtu.be/vid#{idx}")
      end

      it 'composes a page as 10 videos, 5 authored items and 5 spots when pools are ample' do
        user.follow(followed)
        15.times { |i| create_video(stranger, "VIDMIX-#{i}x", i) }
        15.times { |i| create(:post, user: followed, body: "AUTHMIX-#{i}x") }
        15.times { |i| create(:spot, :public, users: [followed], name: "Spotmix Reef #{i}") }

        get feed_path

        expect(response.body.scan(/VIDMIX-\d+x/).uniq.size).to eq(10)
        expect(response.body.scan(/AUTHMIX-\d+x/).uniq.size).to eq(5)
        expect(response.body.scan(/Spotmix Reef \d+/).uniq.size).to eq(5)
      end

      it 'includes video posts from anglers you do not follow, but not their other content' do
        create_video(stranger, 'STRANGER-VIDEO', 1)
        create(:post, user: stranger, body: 'STRANGER-TEXT-POST')

        get feed_path

        expect(response.body).to include('STRANGER-VIDEO')
        expect(response.body).not_to include('STRANGER-TEXT-POST')
      end

      it "fills a brand-new angler's All feed with platform videos before they follow anyone" do
        create_video(stranger, 'NEWBIE-VIDEO-A', 1)
        create_video(stranger, 'NEWBIE-VIDEO-B', 2)

        get feed_path

        expect(user.following).to be_empty
        expect(response.body).to include('NEWBIE-VIDEO-A', 'NEWBIE-VIDEO-B')
        expect(response.body).not_to include('Your feed is quiet')
      end

      it 'backfills a short video pool from authored items and spots' do
        user.follow(followed)
        create_video(stranger, 'VIDMIX-ONLY', 1)
        12.times { |i| create(:post, user: followed, body: "AUTHMIX-#{i}x") }
        12.times { |i| create(:spot, :public, users: [followed], name: "Spotmix Reef #{i}") }

        get feed_path

        expect(response.body).to include('VIDMIX-ONLY')
        expect(response.body.scan(/AUTHMIX-\d+x/).uniq.size +
               response.body.scan(/Spotmix Reef \d+/).uniq.size).to eq(19)
      end

      it 'never duplicates or drops an item across the pages of one load' do
        user.follow(followed)
        markers = []
        20.times { |i| create_video(stranger, markers.push("VIDMIX-#{i}x").last, i) }
        10.times { |i| create(:post, user: followed, body: markers.push("AUTHMIX-#{i}x").last) }
        10.times { |i| create(:spot, :public, users: [followed], name: markers.push("Spotmix Reef #{i}").last) }

        anchor = Time.current.to_i
        get feed_path, params: { seed: 7, at: anchor }
        page1 = markers.select { |m| response.body.include?(m) }

        get feed_path, params: { seed: 7, at: anchor, page: 2 }
        page2 = markers.select { |m| response.body.include?(m) }

        expect(page1.size).to eq(20)
        expect(page1 & page2).to be_empty
        expect((page1 + page2).sort).to eq(markers.sort)
      end

      it 'carries the pool anchor forward in pagination links' do
        user.follow(followed)
        25.times { |i| create(:post, user: followed, body: "ANCHORPOST-#{i}x") }

        get feed_path(page: 1, seed: 7), as: :turbo_stream

        expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*at=\d+/)
      end
    end

    describe 'content-type filter' do
      let(:spot_name) { 'Filter Reef' }

      before do
        user.follow(followed)
        create(:post, user: followed, body: 'FILTER-POST')
        create(:spot, :public, users: [followed], name: spot_name)
        create(:catch, :public, user: followed, fish: create(:fish, name: 'Crew Snapper'))
        # A trophy-worthy catch on a private spot surfaces a trophy card (grouped
        # with catches) without leaking the spot name or adding a spot card.
        create(:catch, :public, :with_photo, user: followed, fish: create(:fish, name: 'Filter Marlin'),
                                             spot: create(:spot, users: [followed], name: 'Hidden Trophy Cove'),
                                             length: 44, weight: nil)
      end

      it 'shows every content type by default' do
        get feed_path

        expect(response.body).to include('FILTER-POST')
        expect(response.body).to include(spot_name)
        expect(response.body).to include('Crew Snapper')
        expect(response.body).to include('earned a trophy')
      end

      it 'narrows to posts only' do
        get feed_path(type: 'posts')

        expect(response.body).to include('FILTER-POST')
        expect(response.body).not_to include(spot_name)
        expect(response.body).not_to include('Crew Snapper')
        expect(response.body).not_to include('earned a trophy')
      end

      it 'narrows My Spots to own and shared-with-me spots only' do
        create(:spot, users: [user], name: 'Ownspot Reef')
        create(:spot_share, user: user, spot: create(:spot, users: [stranger], name: 'Sharedcove Ledge'))

        get feed_path(type: 'my_spots')

        expect(response.body).to include('Ownspot Reef')
        expect(response.body).to include('Sharedcove Ledge')
        expect(response.body).not_to include(spot_name) # followed's public spot: All blend only
        expect(response.body).not_to include('FILTER-POST')
        expect(response.body).not_to include('Crew Snapper')
        expect(response.body).not_to include('earned a trophy')
      end

      it 'maps the legacy spots type to My Spots' do
        create(:spot, users: [user], name: 'Ownspot Reef')

        get feed_path(type: 'spots')

        expect(response.body).to include('Ownspot Reef')
        expect(response.body).not_to include(spot_name)
        expect(response.body).not_to include('FILTER-POST')
      end

      it 'narrows to catches, including trophies' do
        get feed_path(type: 'catches')

        expect(response.body).to include('Crew Snapper')
        expect(response.body).to include('earned a trophy')
        expect(response.body).not_to include('FILTER-POST')
        expect(response.body).not_to include(spot_name)
      end

      it 'narrows to videos, platform-wide' do
        create(:post, user: stranger, body: 'STRANGER-VIDEO', link_url: 'https://youtu.be/filtervid')

        get feed_path(type: 'videos')

        expect(response.body).to include('STRANGER-VIDEO')
        expect(response.body).not_to include('FILTER-POST')
        expect(response.body).not_to include(spot_name)
        expect(response.body).not_to include('Crew Snapper')
      end

      it 'keeps the posts filter follow-scoped (no stranger videos)' do
        create(:post, user: stranger, body: 'STRANGER-VIDEO', link_url: 'https://youtu.be/filtervid')

        get feed_path(type: 'posts')

        expect(response.body).to include('FILTER-POST')
        expect(response.body).not_to include('STRANGER-VIDEO')
      end

      it 'falls back to the full blend for an unknown type' do
        get feed_path(type: 'bogus')

        expect(response.body).to include('FILTER-POST')
        expect(response.body).to include(spot_name)
        expect(response.body).to include('Crew Snapper')
      end

      it 'shows the post composer only where posts live (All and Posts)' do
        # The onboarding tour config always mentions #post_composer in the page
        # script, so assert on the element itself.
        get feed_path
        expect(response.body).to include('id="post_composer"')

        get feed_path(type: 'posts')
        expect(response.body).to include('id="post_composer"')

        %w[my_spots public_spots catches videos].each do |type|
          get feed_path(type: type)
          expect(response.body).not_to include('id="post_composer"')
        end
      end

      it 'renders the six filter segments and marks the active one' do
        get feed_path(type: 'my_spots')

        ['All', 'Posts', 'My Spots', 'Public Spots', 'Catches', 'Videos'].each do |label|
          expect(response.body).to include(label)
        end
        active = response.body.scan(%r{<a[^>]*m3-segmented__segment--active[^>]*>.*?</a>}m).join
        expect(active).to include('My Spots')
        expect(active).not_to include('Catches')
      end

      it 'threads the active type through infinite-scroll pagination links' do
        Array.new(25) { |i| create(:post, user: followed, body: format('TYPEPOST-%02d', i)) }

        get feed_path(page: 1, seed: 7, type: 'posts'), as: :turbo_stream

        expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*type=posts/)
      end
    end

    describe 'public spots search (type=public_spots)' do
      let!(:tampa_spot) do
        create(:spot, :public, users: [stranger], name: 'Tampareef Flats', lat: 27.96, long: -82.45)
      end
      let!(:orlando_spot) do
        create(:spot, :public, users: [stranger], name: 'Orlandolake Point', lat: 28.54, long: -81.38)
      end

      it 'browses all public spots newest-first when no location is given' do
        create(:spot, :public, users: [user], name: 'Ownpublic Shoal')
        create(:spot, users: [stranger], name: 'Strangerhole Creek')

        get feed_path(type: 'public_spots')

        expect(response.body).to include('Orlandolake Point')
        expect(response.body).to include('Tampareef Flats')
        expect(response.body).to include('Browsing the newest public spots')
        expect(response.body).not_to include('Ownpublic Shoal') # own spots live in My Spots
        expect(response.body).not_to include('Strangerhole Creek') # public only
        expect(feed_order(response.body, ['Orlandolake Point', 'Tampareef Flats']))
          .to eq(['Orlandolake Point', 'Tampareef Flats']) # newest first
      end

      it 'shows spots within ~50 miles of explicit coordinates, with distance labels' do
        get feed_path(type: 'public_spots', lat: 27.95, lng: -82.46)

        expect(response.body).to include('Tampareef Flats')
        expect(response.body).to include('mi away')
        expect(response.body).not_to include('Orlandolake Point') # ~77 mi, out of radius
      end

      it 'falls back to browsing on malformed coordinates' do
        get feed_path(type: 'public_spots', lat: 'junk', lng: 'junk')

        expect(response.body).to include('Tampareef Flats')
        expect(response.body).to include('Orlandolake Point')
        expect(response.body).to include('Browsing the newest public spots')
      end

      it 'geocodes a typed location and shows nearby spots' do
        Geocoder::Lookup::Test.add_stub('tampa', [{ 'coordinates' => [27.95, -82.46] }])

        get feed_path(type: 'public_spots', q: 'tampa')

        expect(response.body).to include('Tampareef Flats')
        expect(response.body).to include('mi away')
        expect(response.body).not_to include('Orlandolake Point')
      end

      it 'falls back to browsing with a notice when the location is not found' do
        Geocoder::Lookup::Test.add_stub('nowhereville', [])

        get feed_path(type: 'public_spots', q: 'nowhereville')

        expect(response.body).to include("couldn't find that location")
        expect(response.body).to include('Tampareef Flats')
        expect(response.body).to include('Orlandolake Point')
      end

      it 'loads the Google Maps script for Places Autocomplete on this tab only' do
        get feed_path(type: 'public_spots')
        expect(response.body).to include('maps.googleapis.com')

        get feed_path
        expect(response.body).not_to include('maps.googleapis.com')
      end

      it 'threads the search context through infinite-scroll pagination links' do
        Array.new(25) do |i|
          create(:spot, :public, users: [stranger], name: format('Nearspot %02d', i),
                                 lat: 27.90 + (i * 0.001), long: -82.46)
        end

        get feed_path(type: 'public_spots', lat: 27.95, lng: -82.46, page: 1), as: :turbo_stream

        expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*type=public_spots/)
        expect(response.body).to match(/data-infinite-scroll-url-value="[^"]*lat=27.95/)
      end
    end
  end

  # Order of known markers by their first appearance in the rendered HTML.
  def feed_order(body, markers)
    markers.sort_by { |m| body.index(m) || Float::INFINITY }
  end
end
