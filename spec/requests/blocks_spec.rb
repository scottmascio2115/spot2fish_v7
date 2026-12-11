# frozen_string_literal: true

require 'rails_helper'

# Blocking (App Store UGC requirement): block/unblock endpoints, and the
# block's effects across the app — severed follows, hidden content on the
# blocker's surfaces, and barred interaction for the blocked side.
RSpec.describe 'Blocks', type: :request do
  let(:user)  { create(:user) }
  let(:other) { create(:user) }

  before { sign_in user }

  describe 'POST /profiles/:id/block' do
    it 'blocks the angler, severs follows both ways, and redirects to their profile' do
      user.follow(other)
      other.follow(user)

      post block_profile_path(other)

      expect(response).to redirect_to(profile_path(other))
      expect(user.blocked?(other)).to be(true)
      expect(user.following?(other)).to be(false)
      expect(other.following?(user)).to be(false)
    end
  end

  describe 'DELETE /profiles/:id/block' do
    it 'unblocks the angler' do
      user.block(other)

      delete unblock_profile_path(other)

      expect(response).to redirect_to(profile_path(other))
      expect(user.reload.blocked?(other)).to be(false)
    end
  end

  describe 'blocked profile page' do
    before { user.block(other) }

    it 'shows an Unblock control and hides the activity timeline' do
      create(:post, user: other, body: 'BLOCKED-AUTHOR-POST')

      get profile_path(other)

      expect(response.body).to include('Unblock')
      expect(response.body).to include("You've blocked this angler")
      expect(response.body).not_to include('BLOCKED-AUTHOR-POST')
      # No follow toggle on a blocked profile (its turbo frame never renders).
      expect(response.body).not_to include('follow_button_')
    end
  end

  describe 'profile block control' do
    it 'offers Block on other anglers but not on your own profile' do
      get profile_path(other)
      expect(response.body).to include(block_profile_path(other))

      get profile_path(user)
      expect(response.body).not_to include(block_profile_path(user))
    end
  end

  describe 'anglers directory' do
    let(:user)  { create(:user, display_name: 'Blocker Mcgee') }
    let(:other) { create(:user, display_name: 'Blocked Magoo') }

    it 'hides the pair from each other' do
      user.block(other)

      get profiles_path
      expect(response.body).not_to include('Blocked Magoo')

      sign_in other
      get profiles_path
      expect(response.body).not_to include('Blocker Mcgee')
    end
  end

  describe 'feed video pool' do
    it 'excludes videos by blocked authors' do
      create(:post, user: other, body: 'BLOCKED-VIDEO', link_url: 'https://youtu.be/blockedvid')
      user.block(other)

      get feed_path(type: 'videos')

      expect(response.body).not_to include('BLOCKED-VIDEO')
    end
  end

  describe 'discover' do
    it "excludes blocked anglers' public spots" do
      spot = create(:spot, :public, name: 'blockedcove')
      other.spots << spot
      user.block(other)

      get discover_path

      expect(response.body.downcase).not_to include('blockedcove')
    end
  end

  # A shared spot gives its recipient the exact coordinates, so a block has to
  # end the share — otherwise the blocked angler keeps the blocker's honey hole.
  describe 'spots shared between the pair' do
    let(:my_spot) do
      create(:spot, users: [user], visibility: :shared, name: 'blockerhole', lat: 27.123456, long: -82.654321)
    end

    before { create(:spot_share, spot: my_spot, user: other) }

    it 'takes the shared spot away from the blocked angler' do
      post block_profile_path(other)
      sign_in other

      get spot_path(my_spot)

      expect(response).to redirect_to(spots_path)
      expect(flash[:alert]).to eq('That spot is private.')
    end

    it "drops it from the blocked angler's My Spots feed tab" do
      post block_profile_path(other)
      sign_in other

      get feed_path(type: 'my_spots')

      expect(response.body.downcase).not_to include('blockerhole')
      expect(response.body).not_to include('27.123456')
    end

    it 'also ends shares the blocked angler had granted the blocker' do
      theirs = create(:spot, users: [other], visibility: :shared)
      create(:spot_share, spot: theirs, user: user)

      expect { post block_profile_path(other) }.to change(SpotShare, :count).by(-2)
    end

    it 'leaves shares with other anglers alone' do
      friend = create(:user)
      create(:spot_share, spot: my_spot, user: friend)

      post block_profile_path(other)

      expect(my_spot.reload.shared_users).to contain_exactly(friend)
    end
  end

  describe 'commenting' do
    let(:my_post)    { create(:post, user: user) }
    let(:their_post) { create(:post, user: other) }

    before { user.block(other) }

    it 'bars the blocked angler from commenting on the blocker content' do
      sign_in other

      post post_comments_path(my_post), params: { comment: { body: 'let me in' } }

      expect(response).to have_http_status(:forbidden)
      expect(my_post.comments).to be_empty
    end

    it 'bars the blocker from commenting on the blocked angler content' do
      post post_comments_path(their_post), params: { comment: { body: 'still here' } }

      expect(response).to have_http_status(:forbidden)
    end

    it "hides the blocked angler's existing comments from the blocker" do
      third_party = create(:post, user: create(:user))
      create(:comment, user: other, commentable: third_party, body: 'HIDDEN-BLOCKED-COMMENT')

      get post_path(third_party)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('HIDDEN-BLOCKED-COMMENT')
    end
  end

  # Likes and recasts push-notify the author ("X liked your post"), so a block
  # has to bar them too or the blocked side can keep pinging the blocker.
  describe 'liking and recasting' do
    let(:turbo)      { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
    let(:my_post)    { create(:post, user: user) }
    let(:their_post) { create(:post, user: other) }

    before do
      allow(PushNotifier).to receive(:notify)
      user.block(other)
    end

    it 'bars the blocked angler from liking the blocker content' do
      sign_in other

      expect do
        post likes_path, params: { likeable_type: 'Post', likeable_id: my_post.id }, headers: turbo
      end.not_to change(Like, :count)
      expect(response).to have_http_status(:not_found)
      expect(PushNotifier).not_to have_received(:notify)
    end

    it "bars the blocked angler from liking the blocker's public spot and comments" do
      spot = create(:spot, :public, users: [user])
      comment = create(:comment, user: user, commentable: create(:post))
      sign_in other

      expect do
        post likes_path, params: { likeable_type: 'Spot', likeable_id: spot.id }, headers: turbo
        post likes_path, params: { likeable_type: 'Comment', likeable_id: comment.id }, headers: turbo
      end.not_to change(Like, :count)
    end

    it 'bars the blocker from liking the blocked angler content' do
      expect do
        post likes_path, params: { likeable_type: 'Post', likeable_id: their_post.id }, headers: turbo
      end.not_to change(Like, :count)
    end

    it 'still lets either side retract a like made before the block' do
      like = create(:like, user: other, likeable: my_post)
      sign_in other

      expect { delete like_path(like), headers: turbo }.to change(Like, :count).by(-1)
    end

    it 'bars the blocked angler from recasting the blocker post' do
      sign_in other

      expect do
        post recasts_path, params: { post_id: my_post.id }, headers: turbo
      end.not_to change(Recast, :count)
      expect(response).to have_http_status(:not_found)
      expect(PushNotifier).not_to have_received(:notify)
    end

    it 'bars the blocker from recasting the blocked angler post' do
      expect do
        post recasts_path, params: { post_id: their_post.id }, headers: turbo
      end.not_to change(Recast, :count)
    end

    it 'allows both again once the block is lifted' do
      user.unblock(other)
      sign_in other

      expect do
        post likes_path, params: { likeable_type: 'Post', likeable_id: my_post.id }, headers: turbo
        post recasts_path, params: { post_id: my_post.id }, headers: turbo
      end.to change(Like, :count).by(1).and change(Recast, :count).by(1)
    end
  end
end
