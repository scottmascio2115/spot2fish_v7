# frozen_string_literal: true

require 'rails_helper'

# Pins the privacy filters FeedSources applies to every candidate pool of the
# home feed and to the filtered `?type=` scopes: pending reports, private
# catches, trophies on private catches, the viewer's blocks, smoke-test
# accounts, spot visibility, plus the anchor/window bounds that keep one feed
# load deterministic.
#
# The world: the viewer follows angler A and has blocked angler B (the block
# severed the follow and B's spot share), C is a stranger nobody follows and S
# is a smoke-test account. Every row is dated relative to a fixed anchor_time
# in the past, so rows the test database was seeded with (dated when it was
# prepared) sit after the anchor and stay out of every pool.
RSpec.describe FeedSources, type: :service do
  include ActiveSupport::Testing::TimeHelpers

  let(:anchor_time) { Time.zone.parse('2025-03-10 12:00:00') }
  let(:video_provider) { Post::VIDEO_PROVIDERS.first }

  let(:viewer) { create(:user) }
  let(:angler_a) { create(:user) }
  let(:angler_b) { create(:user) }
  let(:stranger) { create(:user) }
  let(:smoke) { create(:user, :smoke_test) }
  let(:reporter) { create(:user) }

  around { |example| travel_to(anchor_time) { example.run } }

  def sources(window: FeedSources::WINDOW)
    described_class.new(viewer.reload, anchor_time: anchor_time, window: window)
  end

  def refs(pool)
    pool.map { |type, id, _| [type, id] }
  end

  def ref(record)
    [record.class.name, record.id]
  end

  def at(seconds_before_anchor)
    anchor_time - seconds_before_anchor
  end

  def report!(record, status: :pending)
    create(:report, user: reporter, reportable: record, status: status)
  end

  def video_post(user, created_at: at(3600))
    create(:post, user: user, link_provider: video_provider, created_at: created_at)
  end

  def text_post(user, created_at: at(3600))
    create(:post, user: user, created_at: created_at)
  end

  def public_catch(user, created_at: at(3600))
    create(:catch, :public, user: user, created_at: created_at)
  end

  # A trophy stood up explicitly on the given catch. The catch is created
  # first and has no photo, so TrophyAwarder (which runs on every catch save)
  # neither pre-creates a competing row nor removes this one afterwards.
  def trophy_on(catch, created_at: at(3600))
    create(:trophy, fish: catch.fish, catch: catch, created_at: created_at)
  end

  def spot_of(user, *traits, created_at: at(3600))
    create(:spot, *traits, users: [user], created_at: created_at)
  end

  def share!(spot, with:)
    SpotShare.create!(spot: spot, user: with)
  end

  def follow!(follower, followed)
    create(:follow, follower: follower, followed: followed)
  end

  def block!(blocker, blocked)
    Block.create!(blocker: blocker, blocked: blocked)
  end

  context 'with the shared world (A followed, B blocked, C stranger, S smoke)' do
    # B's content exists before the block, while the viewer still followed B,
    # so every exclusion below is the block's doing.
    let!(:b_text_post) { text_post(angler_b) }
    let!(:b_video) { video_post(angler_b) }
    let!(:b_catch) { public_catch(angler_b) }
    let!(:b_trophy) { trophy_on(public_catch(angler_b)) }
    let!(:b_recast) { create(:recast, user: angler_b, post: text_post(stranger), created_at: at(1800)) }
    let!(:b_public_spot) { spot_of(angler_b, :public) }
    let!(:b_spot_shared_before_block) { spot_of(angler_b, :shared).tap { |spot| share!(spot, with: viewer) } }

    let!(:world) do
      follow!(viewer, angler_a)
      follow!(viewer, angler_b)
      block!(viewer, angler_b)
    end

    describe 'video pool' do
      let!(:stranger_video) { video_post(stranger) }
      let!(:crew_video) { video_post(angler_a) }
      let!(:reported_video) { video_post(stranger).tap { |post| report!(post) } }
      let!(:smoke_video) { video_post(smoke) }
      let!(:stranger_text_post) { text_post(stranger) }

      it "videos pool includes a stranger's video and excludes reported, blocked-author and smoke-account videos" do
        pool = refs(sources.candidate_pools[:videos])
        scope = sources.videos.map { |post| ref(post) }

        [pool, scope].each do |videos|
          expect(videos).to include(ref(stranger_video), ref(crew_video))
          expect(videos).not_to include(ref(reported_video), ref(b_video), ref(smoke_video))
          expect(videos).not_to include(ref(stranger_text_post), ref(b_text_post))
        end
      end
    end

    describe 'authored pool' do
      let!(:own_post) { text_post(viewer) }
      let!(:a_post) { text_post(angler_a) }
      let!(:a_link_post) do
        create(:post, user: angler_a, link_url: 'https://example.com/fishing-report', created_at: at(3600))
      end
      let!(:a_catch) { public_catch(angler_a) }
      let!(:a_trophy) { trophy_on(public_catch(angler_a)) }
      let!(:a_recast) { create(:recast, user: angler_a, post: text_post(stranger), created_at: at(1800)) }

      let!(:a_private_catch) { create(:catch, user: angler_a, created_at: at(3600)) }
      let!(:a_reported_post) { text_post(angler_a).tap { |post| report!(post) } }
      let!(:a_reported_catch) { public_catch(angler_a).tap { |c| report!(c) } }
      let!(:a_trophy_on_private_catch) { trophy_on(create(:catch, user: angler_a, created_at: at(3600))) }
      let!(:a_reported_trophy) { trophy_on(public_catch(angler_a)).tap { |trophy| report!(trophy) } }
      let!(:a_recast_of_reported_post) do
        create(:recast, user: angler_a, post: text_post(stranger).tap { |post| report!(post) }, created_at: at(1800))
      end
      let!(:a_video) { video_post(angler_a) }

      let!(:c_post) { text_post(stranger) }
      let!(:c_catch) { public_catch(stranger) }
      let!(:c_trophy) { trophy_on(public_catch(stranger)) }
      let!(:c_recast) { create(:recast, user: stranger, post: text_post(angler_a), created_at: at(1800)) }

      it 'authored pool keeps crew posts, public catches, visible trophies and recasts and excludes private, ' \
         'reported, video, stranger and blocked items' do
        pool = refs(sources.candidate_pools[:authored])

        expect(pool).to include(ref(own_post), ref(a_post), ref(a_link_post), ref(a_catch),
                                ref(a_trophy), ref(a_recast))
        expect(pool).not_to include(ref(a_private_catch), ref(a_reported_post), ref(a_reported_catch),
                                    ref(a_trophy_on_private_catch), ref(a_reported_trophy),
                                    ref(a_recast_of_reported_post), ref(a_video))
        expect(pool).not_to include(ref(c_post), ref(c_catch), ref(c_trophy), ref(c_recast))
        expect(pool).not_to include(ref(b_text_post), ref(b_video), ref(b_catch), ref(b_trophy), ref(b_recast))
        expect(pool.map(&:first).uniq).to all(be_in(%w[Post Catch Trophy Recast]))
      end

      it 'a dismissed report no longer hides the item (not_under_review only looks at pending reports)' do
        dismissed = text_post(angler_a).tap { |post| report!(post, status: :dismissed) }
        reviewed = text_post(angler_a).tap { |post| report!(post, status: :reviewed) }

        expect(refs(sources.candidate_pools[:authored])).to include(ref(dismissed), ref(reviewed))
        expect(sources.posts).to include(dismissed, reviewed)
      end
    end

    describe 'spot pool' do
      let!(:a_public_spot) { spot_of(angler_a, :public) }
      let!(:a_spot_shared_with_viewer) { spot_of(angler_a, :shared).tap { |spot| share!(spot, with: viewer) } }
      let!(:c_spot_shared_with_viewer) { spot_of(stranger, :shared).tap { |spot| share!(spot, with: viewer) } }
      let!(:a_private_spot) { spot_of(angler_a) }
      let!(:a_shared_spot_not_with_viewer) { spot_of(angler_a, :shared).tap { |spot| share!(spot, with: stranger) } }
      let!(:c_public_spot) { spot_of(stranger, :public) }
      let!(:a_reported_spot) { spot_of(angler_a, :public).tap { |spot| report!(spot) } }
      let!(:own_private_spot) { spot_of(viewer) }

      it 'spot pool keeps followed public and shared-with-me spots and excludes private, stranger, reported ' \
         'and blocked-sharer spots' do
        pool = refs(sources.candidate_pools[:spots])

        expect(pool).to include(ref(a_public_spot), ref(a_spot_shared_with_viewer), ref(c_spot_shared_with_viewer))
        expect(pool).not_to include(ref(a_private_spot), ref(a_shared_spot_not_with_viewer), ref(c_public_spot),
                                    ref(a_reported_spot), ref(b_public_spot), ref(b_spot_shared_before_block))
        expect(pool.map(&:first).uniq).to eq(['Spot'])
        expect(pool.uniq).to eq(pool)
      end

      it 'leaves out a spot the blocked angler shares with the viewer even when the share row outlives the block' do
        # Block#sever_spot_shares removes the share at block time; this share
        # row is one left behind by any other write, so the pool's own
        # blocked-owner subtraction is what keeps it out.
        lingering = spot_of(angler_b, :shared).tap { |spot| share!(spot, with: viewer) }

        expect(viewer.shared_spots).to include(lingering)
        expect(refs(sources.candidate_pools[:spots])).not_to include(ref(lingering))
      end

      it 'lists a spot both shared with the viewer and public once' do
        both = spot_of(angler_a, :public).tap { |spot| share!(spot, with: viewer) }

        expect(refs(sources.candidate_pools[:spots]).count(ref(both))).to eq(1)
      end
    end

    describe 'filtered and personal scopes' do
      let!(:own_post) { text_post(viewer) }
      let!(:own_catch) { public_catch(viewer) }
      let!(:own_private_catch) { create(:catch, user: viewer, created_at: at(3600)) }
      let!(:own_trophy) { trophy_on(public_catch(viewer)) }
      let!(:own_recast) { create(:recast, user: viewer, post: text_post(stranger), created_at: at(1800)) }

      let!(:a_post) { text_post(angler_a) }
      let!(:a_catch) { public_catch(angler_a) }
      let!(:a_trophy) { trophy_on(public_catch(angler_a)) }
      let!(:a_recast) { create(:recast, user: angler_a, post: text_post(stranger), created_at: at(1800)) }

      let!(:a_reported_post) { text_post(angler_a).tap { |post| report!(post) } }
      let!(:a_private_catch) { create(:catch, user: angler_a, created_at: at(3600)) }
      let!(:a_reported_catch) { public_catch(angler_a).tap { |c| report!(c) } }
      let!(:a_trophy_on_private_catch) { trophy_on(create(:catch, user: angler_a, created_at: at(3600))) }
      let!(:a_reported_trophy) { trophy_on(public_catch(angler_a)).tap { |trophy| report!(trophy) } }
      let!(:a_recast_of_reported_post) do
        create(:recast, user: angler_a, post: text_post(stranger).tap { |post| report!(post) }, created_at: at(1800))
      end

      let!(:c_post) { text_post(stranger) }
      let!(:c_catch) { public_catch(stranger) }
      let!(:c_trophy) { trophy_on(public_catch(stranger)) }
      let!(:c_recast) { create(:recast, user: stranger, post: text_post(angler_a), created_at: at(1800)) }

      it 'filtered scopes (posts, catches, trophies, recasts) exclude private and reported items and include ' \
         "the viewer's own" do
        feed = sources

        expect(feed.posts).to include(own_post, a_post)
        expect(feed.posts).not_to include(a_reported_post, c_post, b_text_post)

        expect(feed.catches).to include(own_catch, a_catch)
        expect(feed.catches).not_to include(own_private_catch, a_private_catch, a_reported_catch, c_catch, b_catch)

        expect(feed.trophies).to include(own_trophy, a_trophy)
        expect(feed.trophies).not_to include(a_trophy_on_private_catch, a_reported_trophy, c_trophy, b_trophy)

        expect(feed.recasts).to include(own_recast, a_recast)
        expect(feed.recasts).not_to include(a_recast_of_reported_post, c_recast, b_recast)
      end

      it 'my_spots holds own and shared-with-me spots only, minus reported ones' do
        own_private = spot_of(viewer)
        own_public = spot_of(viewer, :public)
        shared_with_me = spot_of(angler_a, :shared).tap { |spot| share!(spot, with: viewer) }
        a_public = spot_of(angler_a, :public)
        own_reported = spot_of(viewer, :public).tap { |spot| report!(spot) }
        shared_reported = spot_of(angler_a, :shared).tap do |spot|
          share!(spot, with: viewer)
          report!(spot)
        end
        c_public = spot_of(stranger, :public)

        my_spots = sources.my_spots

        expect(my_spots).to include(own_private, own_public, shared_with_me)
        expect(my_spots).not_to include(a_public, own_reported, shared_reported, c_public,
                                        b_public_spot, b_spot_shared_before_block)
      end
    end
  end

  describe 'anchor' do
    before { follow!(viewer, angler_a) }

    # One row of every pooled type at exactly the anchor and one a second
    # before it.
    def seed_pair(offset)
      created_at = at(offset)
      { video: video_post(stranger, created_at: created_at),
        post: text_post(angler_a, created_at: created_at),
        catch: public_catch(angler_a, created_at: created_at),
        trophy: trophy_on(public_catch(angler_a), created_at: created_at),
        recast: create(:recast, user: angler_a, post: text_post(stranger), created_at: created_at),
        spot: spot_of(angler_a, :public, created_at: created_at) }
    end

    it 'pools exclude items created at or after the anchor' do
      before_anchor = seed_pair(1)
      at_anchor = seed_pair(0)
      after_anchor = seed_pair(-1)

      pools = sources.candidate_pools
      all_refs = pools.values.flat_map { |pool| refs(pool) }

      expect(refs(pools[:videos])).to include(ref(before_anchor[:video]))
      authored = before_anchor.values_at(:post, :catch, :trophy, :recast).map { |record| ref(record) }
      expect(refs(pools[:authored])).to include(*authored)
      expect(refs(pools[:spots])).to include(ref(before_anchor[:spot]))

      (at_anchor.values + after_anchor.values).each do |record|
        expect(all_refs).not_to include(ref(record))
      end
      expect(pools.values.flatten(1).map(&:last)).to all(be < anchor_time)
    end
  end

  describe 'window' do
    before { follow!(viewer, angler_a) }

    it 'pools keep only the newest window, id breaks ties, authored is capped across types' do
      old_video = video_post(stranger, created_at: at(300))
      tied_video_low = video_post(stranger, created_at: at(200))
      tied_video_high = video_post(stranger, created_at: at(200))
      new_video = video_post(stranger, created_at: at(100))

      old_spot = spot_of(angler_a, :public, created_at: at(300))
      tied_spot_low = spot_of(angler_a, :public, created_at: at(200))
      tied_spot_high = spot_of(angler_a, :public, created_at: at(200))

      older_post = text_post(angler_a, created_at: at(90))
      tied_post_low = text_post(angler_a, created_at: at(70))
      tied_post_high = text_post(angler_a, created_at: at(70))
      newest_catch = public_catch(angler_a, created_at: at(60))
      older_catch = public_catch(angler_a, created_at: at(80))
      trophy = trophy_on(public_catch(angler_a), created_at: at(50))
      recast = create(:recast, user: angler_a, post: text_post(stranger), created_at: at(40))

      pools = sources(window: 2).candidate_pools

      expect(refs(pools[:videos])).to eq([ref(new_video), ref(tied_video_high)])
      expect(refs(pools[:spots])).to eq([ref(tied_spot_high), ref(tied_spot_low)])
      expect(refs(pools[:authored])).to eq([ref(recast), ref(trophy)])

      # Within one type the id tiebreak decides who makes the window; across
      # types the cap is two in total, not two per type.
      authored3 = refs(sources(window: 3).candidate_pools[:authored])
      expect(authored3).to eq([ref(recast), ref(trophy), ref(newest_catch)])
      authored5 = refs(sources(window: 5).candidate_pools[:authored])
      expect(authored5.first(3)).to eq([ref(recast), ref(trophy), ref(newest_catch)])
      expect(authored5.last(2)).to contain_exactly(ref(tied_post_high), ref(tied_post_low))
      expect(authored5).not_to include(ref(older_catch), ref(older_post))
      expect(refs(pools[:videos])).not_to include(ref(old_video), ref(tied_video_low))
      expect(refs(pools[:spots])).not_to include(ref(old_spot))
    end
  end

  describe 'tuple shape' do
    before { follow!(viewer, angler_a) }

    it "pool tuples carry type, id and the row's own created_at (a recast uses its own time)" do
      video = video_post(stranger, created_at: at(500))
      post = text_post(angler_a, created_at: at(400))
      catch = public_catch(angler_a, created_at: at(300))
      trophy = trophy_on(public_catch(angler_a, created_at: at(900)), created_at: at(200))
      recast_of = text_post(stranger, created_at: at(10_000))
      recast = create(:recast, user: angler_a, post: recast_of, created_at: at(100))
      spot = spot_of(angler_a, :public, created_at: at(600))

      pools = sources.candidate_pools

      expect(pools[:videos]).to eq([['Post', video.id, at(500)]])
      expect(pools[:spots]).to eq([['Spot', spot.id, at(600)]])
      expect(pools[:authored]).to contain_exactly(['Post', post.id, at(400)], ['Catch', catch.id, at(300)],
                                                  ['Trophy', trophy.id, at(200)], ['Recast', recast.id, at(100)],
                                                  ['Catch', trophy.catch_id, at(900)])
      expect(pools.values.flatten(1)).to all(match([be_in(%w[Post Catch Trophy Recast Spot]), Integer,
                                                    be_a(ActiveSupport::TimeWithZone)]))
    end
  end

  describe '#hydrate' do
    before { follow!(viewer, angler_a) }

    it 'hydrate keeps ref order and drops items reported or made private mid-scroll' do
      video = video_post(stranger)
      post = text_post(angler_a)
      catch = public_catch(angler_a)
      trophy = trophy_on(public_catch(angler_a))
      private_later = trophy_on(public_catch(angler_a))
      recast = create(:recast, user: angler_a, post: text_post(stranger), created_at: at(1800))
      spot = spot_of(angler_a, :public)
      reported_later = text_post(angler_a)
      reported_spot_later = spot_of(angler_a, :public)

      page = [ref(spot), ref(reported_later), ref(trophy), ref(video), ref(private_later), ref(recast),
              ref(catch), ref(reported_spot_later), ref(post)]

      # The page was composed; then, mid-scroll, a post and a spot are
      # reported and a trophy's catch goes private. update_column skips
      # Catch's save callbacks (which would re-award and delete this photo-less
      # trophy), leaving the row a callback-skipping write leaves behind, so
      # the read-side `visible` filter is what drops it.
      report!(reported_later)
      report!(reported_spot_later)
      private_later.catch.update_column(:public, false)

      hydrated = sources.hydrate(page)

      expect(hydrated).to eq([spot, trophy, video, recast, catch, post])
      expect(hydrated.map { ref(it) }.uniq.size).to eq(hydrated.size)
    end

    it 'hydrate drops a catch, a trophy and a recast (via its post) reported mid-scroll' do
      kept = text_post(angler_a)
      catch = public_catch(angler_a)
      trophy = trophy_on(public_catch(angler_a))
      recast = create(:recast, user: angler_a, post: text_post(stranger), created_at: at(1800))
      page = [ref(catch), ref(kept), ref(trophy), ref(recast)]

      report!(catch)
      report!(trophy)
      report!(recast.post)

      expect(sources.hydrate(page)).to eq([kept])
    end

    it 'hydrate keys records by type and id, so a post and a catch sharing an id both come back in ref order' do
      shared_id = 900_001
      post = create(:post, id: shared_id, user: angler_a, created_at: at(3600))
      catch = create(:catch, :public, id: shared_id, user: angler_a, created_at: at(3600))

      expect(sources.hydrate([ref(catch), ref(post)])).to eq([catch, post])
      expect(sources.hydrate([ref(post), ref(catch)])).to eq([post, catch])
    end

    it 'returns nothing for an empty page' do
      expect(sources.hydrate([])).to eq([])
    end
  end
end
