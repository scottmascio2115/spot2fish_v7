# frozen_string_literal: true

require 'rails_helper'

# Every route that takes a record id must say what a signed-in member who does
# NOT own that record gets. Each `rule_for` below declares it for one action
# and proves it; the last example fails when a routed action with an id in its
# path has no rule, so a new member route cannot ship without one.
#
# `stranger` is an ordinary signed-in member with no relationship to `owner`.
RSpec.describe 'Ownership of routes that take a record id', :route_sweep, type: :request do
  include ActiveSupport::Testing::TimeHelpers

  # 'controller#action' => true, filled in as the rules below are defined.
  rules = {}
  define_singleton_method(:rule_for) do |key, description, &block|
    rules[key] = true
    it("#{key}: #{description}", &block) # rubocop:disable RSpec/Pending -- the body is the block passed in
  end

  let(:owner)    { create(:user, display_name: 'Owner Olive') }
  let(:stranger) { create(:user, display_name: 'Stranger Sam') }

  let(:private_spot) do
    create(:spot, users: [owner], name: 'Secretholeprivate', text: 'OWNER-ONLY-NOTES', lat: 27.123456, long: -82.654321)
  end
  let(:public_spot) { create(:spot, :public, users: [owner], name: 'Openpier', lat: 28.234567, long: -81.765432) }
  let(:private_catch) { create(:catch, :spotless, user: owner, notes: 'PRIVATE-CATCH-NOTES') }
  let(:public_catch)  { create(:catch, :spotless, :public, user: owner, notes: 'PUBLIC-CATCH-NOTES') }
  let(:owner_post)    { create(:post, user: owner, body: 'OWNER-POST-BODY') }
  let(:owner_trip) do
    create(:trip, name: 'Ownerstrip', users: [owner], creator: owner).tap { |trip| trip.spots << private_spot }
  end

  before { sign_in stranger }

  def reached
    RouteCoverage.reached_during_example.to_a
  end

  # What ApplicationController#record_not_found answers: the same response an
  # id that does not exist gets, so a guess learns nothing.
  def expect_record_not_found
    expect(response).to redirect_to(spots_path)
    expect(flash[:alert]).to eq('Record not found')
  end

  describe 'spots' do
    rule_for 'spots#show', "another angler's private spot is not shown" do
      get spot_path(private_spot)

      expect_record_not_found
      expect(reached).not_to include('spots#show')
    end

    rule_for 'spots#edit', "another angler's spot cannot be opened for editing, even a public one" do
      get edit_spot_path(public_spot)

      expect_record_not_found
      expect(reached).not_to include('spots#edit')
      expect(response.body).not_to include('28.234567', '81.765432')
    end

    rule_for 'spots#update', "another angler's spot cannot be changed, even a public one" do
      %i[patch put].each do |verb|
        public_send(verb, spot_path(public_spot),
                    params: { spot: { name: 'Hijacked', lat: 1.0, long: 1.0, visibility: 'private_spot' } })

        expect_record_not_found
      end
      expect(reached).not_to include('spots#update')
      expect(public_spot.reload).to have_attributes(name: 'Openpier', visibility: 'public_spot')
      expect(public_spot.lat.to_f).to eq(28.234567)
    end

    rule_for 'spots#destroy', "another angler's spot cannot be deleted, even a public one" do
      public_spot

      expect { delete spot_path(public_spot) }.not_to change(Spot, :count)
      expect_record_not_found
      expect(reached).not_to include('spots#destroy')
    end
  end

  describe 'bite reports' do
    rule_for 'spot_reports#create', 'nobody can post a bite report on a spot they may not see' do
      expect do
        post spot_bite_reports_path(private_spot), params: { spot_report: { bite: 'slow' } }
      end.not_to change(SpotReport, :count)
      expect_record_not_found
      expect(reached).not_to include('spot_reports#create')
    end

    rule_for 'spot_reports#destroy', "another angler's bite report is not deleted, even on a public spot" do
      theirs = create(:spot_report, user: owner, spot: public_spot)

      # The action runs: the report is looked up among the member's own only.
      expect { delete spot_bite_report_path(public_spot, theirs) }.not_to change(SpotReport, :count)
      expect_record_not_found
    end
  end

  describe 'the season page' do
    rule_for 'season_reviews#show', "the path names only a year: another angler's catches are not counted" do
      travel_to(Time.utc(2026, 11, 15, 12)) do
        spot = create(:spot, users: [owner, stranger], name: 'Sharedcove')
        create_list(:catch, 3, :public, user: owner, spot: spot)
        get season_review_path(2026)

        expect(response.body).to include('No catches logged in 2026.')
        expect(response.body).not_to include('Sharedcove')
      end
    end
  end

  describe 'the baits page' do
    # Not a rule_for: the path takes no id, and the completeness example below
    # allows rules only for routes that do.
    it "my_baits#show: the path names nobody: another angler's catches are not counted" do
      spot = create(:spot, users: [owner, stranger], name: 'Sharedcove')
      create_list(:catch, 3, :public, user: owner, spot: spot, bait_used: 'Ownerjig')
      get my_baits_path

      expect(response.body).to include('No baits in your logbook yet.')
      expect(response.body).not_to match(/ownerjig|Sharedcove/i)
    end
  end

  describe 'catches' do
    rule_for 'catches#show', "another angler's private catch is not shown" do
      get catch_path(private_catch)

      expect_record_not_found
      expect(reached).not_to include('catches#show')
    end

    rule_for 'catches#edit', "another angler's catch cannot be opened for editing, even a public one" do
      get edit_catch_path(public_catch)

      expect_record_not_found
      expect(reached).not_to include('catches#edit')
    end

    rule_for 'catches#update', "another angler's catch cannot be changed, even a public one" do
      %i[patch put].each do |verb|
        public_send(verb, catch_path(public_catch), params: { catch: { notes: 'Hijacked', public: '0' } })

        expect_record_not_found
      end
      expect(reached).not_to include('catches#update')
      expect(public_catch.reload).to have_attributes(notes: 'PUBLIC-CATCH-NOTES', public: true)
    end

    rule_for 'catches#destroy', "another angler's catch cannot be deleted, even a public one" do
      public_catch

      expect { delete catch_path(public_catch) }.not_to change(Catch, :count)
      expect_record_not_found
      expect(reached).not_to include('catches#destroy')
    end
  end

  describe 'trips' do
    rule_for 'trips#show', 'a trip the member is not on answers like a missing record, spots and all' do
      get trip_path(owner_trip)

      expect_record_not_found
      expect(reached).not_to include('trips#show')
    end

    rule_for 'trips#destroy', 'a trip the member is not on cannot be deleted' do
      owner_trip

      expect { delete trip_path(owner_trip) }.not_to change(Trip, :count)
      expect_record_not_found
      expect(reached).not_to include('trips#destroy')
    end

    rule_for 'trips#forecast', 'a trip the member is not on has no forecast: a plain 404, NWS never asked' do
      allow(NwsForecast).to receive(:for)

      get forecast_trip_path(owner_trip)

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('Secretholeprivate')
      expect(reached).not_to include('trips#forecast')
      expect(NwsForecast).not_to have_received(:for)
    end
  end

  describe 'posts' do
    rule_for 'posts#show', 'posts have no per-viewer privacy: any member may open one' do
      get post_path(owner_post)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('OWNER-POST-BODY')
    end

    rule_for 'posts#destroy', "another angler's post is not deleted" do
      owner_post

      expect { delete post_path(owner_post) }.not_to change(Post, :count)
      expect { delete post_path(owner_post), as: :turbo_stream }.not_to change(Post, :count)
    end
  end

  describe 'comments' do
    let(:bystander) { create(:user) }

    rule_for 'comments#index', 'the thread of a spot or trophy the member may not see answers like a missing record' do
      create(:comment, commentable: private_spot, user: owner, body: 'PRIVATE-THREAD-COMMENT')
      hidden_trophy = create(:trophy, catch: create(:catch, :spotless, user: owner))

      [spot_comments_path(private_spot), trophy_comments_path(hidden_trophy)].each do |path|
        get path, as: :turbo_stream

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include('PRIVATE-THREAD-COMMENT')
      end
      expect(reached).not_to include('comments#index')
    end

    rule_for 'comments#create', 'nobody can comment on a spot or trophy they may not see' do
      hidden_trophy = create(:trophy, catch: create(:catch, :spotless, user: owner))

      expect do
        post spot_comments_path(private_spot), params: { comment: { body: 'I found your spot' } }
        post trophy_comments_path(hidden_trophy), params: { comment: { body: 'I found your catch' } }
      end.not_to change(Comment, :count)
      expect_record_not_found
      expect(reached).not_to include('comments#create')
    end

    rule_for 'comments#destroy', 'a comment that is neither yours nor on your content cannot be deleted' do
      on_post   = create(:comment, commentable: owner_post, user: bystander)
      on_spot   = create(:comment, commentable: public_spot, user: bystander)
      on_trophy = create(:comment, commentable: create(:trophy, catch: public_catch), user: bystander)

      expect do
        delete post_comment_path(owner_post, on_post)
        expect(response).to have_http_status(:forbidden)
        delete spot_comment_path(public_spot, on_spot)
        expect(response).to have_http_status(:forbidden)
        delete trophy_comment_path(on_trophy.commentable, on_trophy)
        expect(response).to have_http_status(:forbidden)
      end.not_to change(Comment, :count)
    end

    it "comments#destroy: the id in the path cannot be used to delete a comment through someone else's parent" do
      mine = create(:post, user: stranger)
      theirs = create(:comment, commentable: owner_post, user: bystander)

      # The parent in the URL is the stranger's own post; the comment is not on it.
      expect { delete post_comment_path(mine, theirs) }.not_to change(Comment, :count)
      expect(response).to have_http_status(:forbidden)
    end

    it 'comments#destroy: a trophy holder cannot delete what others wrote under the trophy' do
      trophy = create(:trophy, catch: create(:catch, :spotless, :public, user: stranger))
      theirs = create(:comment, commentable: trophy, user: bystander)

      expect { delete trophy_comment_path(trophy, theirs) }.not_to change(Comment, :count)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'likes, recasts and device tokens' do
    rule_for 'likes#destroy', "another angler's like is left alone" do
      like = create(:like, user: owner, likeable: owner_post)

      expect { delete like_path(like), params: { likeable_type: 'Post', likeable_id: owner_post.id } }
        .not_to change(Like, :count)
    end

    rule_for 'recasts#destroy', "another angler's recast cannot be undone" do
      recast = create(:recast, user: owner, post: create(:post))

      expect { delete recast_path(recast) }.not_to change(Recast, :count)
      expect_record_not_found
    end

    rule_for 'api/v1/device_tokens#destroy', "another angler's push token cannot be unregistered" do
      token = create(:device_token, user: owner)

      expect { delete api_v1_device_token_path(token.token) }.not_to change(DeviceToken, :count)
      expect(token.reload.user).to eq(owner)
    end
  end

  describe 'profiles and the social graph' do
    rule_for 'profiles#show', "any member may open an angler's profile; it never shows private content" do
      private_spot
      private_catch

      get profile_path(owner)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Owner Olive')
      expect(response.body).not_to include('Secretholeprivate', 'OWNER-ONLY-NOTES', 'PRIVATE-CATCH-NOTES',
                                           '27.123456', '82.654321', owner.email)
    end

    rule_for 'profiles#followers', 'any member may list who follows an angler' do
      create(:user, display_name: 'Follower Fran').follow(owner)

      get followers_profile_path(owner)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Follower Fran')
    end

    rule_for 'profiles#following', 'any member may list who an angler follows' do
      owner.follow(create(:user, display_name: 'Followed Finn'))

      get following_profile_path(owner)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Followed Finn')
    end

    rule_for 'follows#create', 'the id is who to follow: only your own follow is created' do
      expect { post follow_profile_path(owner) }.to change(Follow, :count).by(1)

      expect(Follow.last).to have_attributes(follower_id: stranger.id, followed_id: owner.id)
    end

    rule_for 'follows#destroy', "the id is who to unfollow: nobody else's follow is removed" do
      other_follow = create(:follow, follower: create(:user), followed: owner)
      stranger.follow(owner)

      expect { delete unfollow_profile_path(owner) }.to change(Follow, :count).by(-1)
      expect(Follow.exists?(other_follow.id)).to be(true)
    end

    rule_for 'blocks#create', 'the id is who to block: only your own block is created' do
      expect { post block_profile_path(owner) }.to change(Block, :count).by(1)

      expect(Block.last).to have_attributes(blocker_id: stranger.id, blocked_id: owner.id)
    end

    rule_for 'blocks#destroy', "the id is who to unblock: nobody else's block is lifted" do
      their_block = create(:user).tap { |user| user.block(owner) }.active_blocks.first
      stranger.block(owner)

      expect { delete unblock_profile_path(owner) }.to change(Block, :count).by(-1)
      expect(Block.exists?(their_block.id)).to be(true)
    end
  end

  describe 'trophies' do
    rule_for 'trophies#show', 'a trophy still attached to a private catch is shown to nobody but its angler' do
      trophy = create(:trophy, catch: private_catch)

      get trophy_path(trophy)

      expect_record_not_found
    end
  end

  it 'has a rule for every signed-in route that takes a record id' do
    member_routes = RouteAccess.protected_entries.select { |entry| entry.segments.any? }.map(&:key).uniq

    missing = member_routes - rules.keys
    expect(missing).to be_empty, "No ownership rule in #{__FILE__} for: #{missing.join(', ')}"
    expect(rules.keys - member_routes).to be_empty
  end
end
