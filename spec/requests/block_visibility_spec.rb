# frozen_string_literal: true

require 'rails_helper'

# A block hides the blocker from the blocked angler: the blocker's profile
# (and its followers/following lists) and the pair's post/catch/spot permalinks
# answer exactly like a record that does not exist. Admins keep full access,
# and signed-out/public surfaces are deliberately untouched.
RSpec.describe 'Block visibility', type: :request do
  let(:blocker)   { create(:user, display_name: 'Blocker Bea') }
  let(:blocked)   { create(:user, display_name: 'Blocked Bo') }
  let(:bystander) { create(:user) }
  let(:admin)     { create(:user, admin: true) }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

  let!(:their_post)  { create(:post, user: blocker, body: 'BLOCKER-POST-BODY') }
  let!(:their_spot)  { create(:spot, :public, users: [blocker], name: 'Blockercove') }
  let!(:their_catch) { create(:catch, :public, user: blocker, notes: 'BLOCKER-CATCH-NOTES') }

  before { blocker.block(blocked) }

  # What the app does for a record that is not there (ApplicationController#
  # record_not_found). A block has to be indistinguishable from it.
  def expect_missing_record_response
    expect(response).to redirect_to(spots_path)
    expect(flash[:alert]).to eq('Record not found')
  end

  shared_examples 'a page hidden like a missing record' do
    it 'answers like a missing record' do
      get path

      expect_missing_record_response
    end

    it 'answers exactly as a missing id does' do
      get missing_path
      missing = [response.status, response.location, flash[:alert]]

      get path

      expect([response.status, response.location, flash[:alert]]).to eq(missing)
    end

    it 'answers like a missing record in the iOS app variant' do
      get path, headers: { 'User-Agent' => native_ua }

      expect_missing_record_response
    end
  end

  shared_examples 'a page everyone else still sees' do
    it 'is unaffected for an unrelated angler' do
      sign_in bystander

      get path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(marker)
    end

    it 'is unaffected for an admin, even one the owner has blocked' do
      blocker.block(admin)
      sign_in admin

      get path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(marker)
    end

    it 'is unaffected for the owner' do
      sign_in blocker

      get path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(marker)
    end
  end

  context 'when the blocked angler is signed in' do
    before { sign_in blocked }

    describe 'GET /profiles/:id (the blocker)' do
      let(:path)         { profile_path(blocker) }
      let(:missing_path) { profile_path(0) }

      it_behaves_like 'a page hidden like a missing record'

      it 'is visible again once the block is lifted' do
        blocker.unblock(blocked)

        get path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('BLOCKER-POST-BODY')
      end
    end

    describe 'GET /profiles/:id/followers (the blocker)' do
      let(:path)         { followers_profile_path(blocker) }
      let(:missing_path) { followers_profile_path(0) }

      it_behaves_like 'a page hidden like a missing record'
    end

    describe 'GET /profiles/:id/following (the blocker)' do
      let(:path)         { following_profile_path(blocker) }
      let(:missing_path) { following_profile_path(0) }

      it_behaves_like 'a page hidden like a missing record'
    end

    describe 'GET /posts/:id (the blocker post)' do
      let(:path)         { post_path(their_post) }
      let(:missing_path) { post_path(0) }

      it_behaves_like 'a page hidden like a missing record'
    end

    describe 'GET /catches/:id (the blocker public catch)' do
      let(:path)         { catch_path(their_catch) }
      let(:missing_path) { catch_path(0) }

      it_behaves_like 'a page hidden like a missing record'
    end

    describe 'GET /spots/:id (the blocker public spot)' do
      let(:path)         { spot_path(their_spot) }
      let(:missing_path) { spot_path(0) }

      it_behaves_like 'a page hidden like a missing record'

      it 'still shows a spot the blocked angler co-owns' do
        their_spot.users << blocked

        get path

        expect(response).to have_http_status(:ok)
      end
    end

    it 'still reaches unrelated anglers and their content' do
      other_post = create(:post, user: bystander, body: 'BYSTANDER-POST')

      get profile_path(bystander)
      expect(response).to have_http_status(:ok)

      get post_path(other_post)
      expect(response).to have_http_status(:ok)
    end
  end

  # Symmetry is already the house rule for content (likes, recasts and
  # comments use Block.between?): the blocker cannot open the blocked angler's
  # permalinks either. The blocker's view of the blocked PROFILE is unchanged —
  # header only, with the Unblock control, which lives nowhere else.
  context 'when the blocker is signed in' do
    before { sign_in blocker }

    it 'keeps the header-only profile with the Unblock control' do
      create(:post, user: blocked, body: 'BLOCKED-SIDE-POST')

      get profile_path(blocked)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Unblock')
      expect(response.body).not_to include('BLOCKED-SIDE-POST')
    end

    it "hides the blocked angler's post, public catch and public spot permalinks" do
      paths = [post_path(create(:post, user: blocked)),
               catch_path(create(:catch, :public, user: blocked)),
               spot_path(create(:spot, :public, users: [blocked]))]

      paths.each do |path|
        get path

        expect_missing_record_response
      end
    end
  end

  describe 'GET /profiles/:id' do
    let(:path)   { profile_path(blocker) }
    let(:marker) { 'BLOCKER-POST-BODY' }

    it_behaves_like 'a page everyone else still sees'
  end

  describe 'GET /profiles/:id/followers' do
    let(:path)   { followers_profile_path(blocker) }
    let(:marker) { 'Followers' }

    it_behaves_like 'a page everyone else still sees'
  end

  describe 'GET /profiles/:id/following' do
    let(:path)   { following_profile_path(blocker) }
    let(:marker) { 'Following' }

    it_behaves_like 'a page everyone else still sees'
  end

  describe 'GET /posts/:id' do
    let(:path)   { post_path(their_post) }
    let(:marker) { 'BLOCKER-POST-BODY' }

    it_behaves_like 'a page everyone else still sees'
  end

  describe 'GET /catches/:id' do
    let(:path)   { catch_path(their_catch) }
    let(:marker) { 'BLOCKER-CATCH-NOTES' }

    it_behaves_like 'a page everyone else still sees'
  end

  describe 'GET /spots/:id' do
    let(:path)   { spot_path(their_spot) }
    let(:marker) { 'Blockercove' }

    it_behaves_like 'a page everyone else still sees'
  end

  # Signed-out surfaces cannot be block-filtered and are public by design.
  describe 'signed-out visitors' do
    it "still see the blocker's public spot on /fishing-spots" do
      get public_spots_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Blockercove')

      get public_spot_path(their_spot.slug)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Blockercove')
    end

    it 'are still sent to sign in for the members-only pages' do
      [profile_path(blocker), post_path(their_post), catch_path(their_catch), spot_path(their_spot)].each do |path|
        get path

        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  # The public SEO pages stay public for a signed-in blocked angler too: the
  # same page is one sign-out away, so filtering it would hide nothing.
  it 'leaves /fishing-spots unfiltered for the signed-in blocked angler' do
    sign_in blocked

    get public_spot_path(their_spot.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Blockercove')
  end

  it 'the Public Spots tab lists no spot of the other angler, on either side of a block' do
    create(:spot, :public, users: [blocked], name: 'Blockedcove')
    create(:spot, :public, users: [bystander], name: 'Bystandercove')

    { blocked => 'Blockercove', blocker => 'Blockedcove' }.each do |viewer, hidden_spot|
      sign_in viewer
      get spots_path(tab: 'public')

      expect(response.body).to include('Bystandercove')
      expect(response.body).not_to include(hidden_spot)
    end
  end

  # The one signed-out page that knows who is looking (S2F-160): a member on
  # either side of a block gets the page's own 404, the same one a bad link gets.
  it 'a shared catch link is a 404 on either side of a block' do
    theirs = create(:catch, :public, user: blocked)
    { blocked => their_catch, blocker => theirs }.each do |viewer, record|
      sign_in viewer
      get catch_share_path(CatchShare.token_for(record))
      expect(response).to have_http_status(:not_found)
      hidden = response.parsed_body.at_css('main').text

      get '/c/not-a-link'
      expect(response.parsed_body.at_css('main').text).to eq(hidden)
    end

    sign_in bystander
    get catch_share_path(CatchShare.token_for(their_catch))
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Blocker Bea')
  end

  # Bite reports (S2F-091): a spot owner sees every crew report on their spot,
  # except one from across a block, in either direction.
  describe 'bite reports on a spot page' do
    let(:blocked_spot) { create(:spot, :public, users: [blocked], name: 'Blockedbay') }

    # Posted before the block (a report needs a spot its author can see).
    before do
      blocker.unblock(blocked)
      create(:spot_report, user: blocked, spot: their_spot, note: 'BLOCKED-BITE-NOTE')
      create(:spot_report, user: blocker, spot: blocked_spot, note: 'BLOCKER-BITE-NOTE')
      create(:spot_report, user: bystander, spot: their_spot, note: 'BYSTANDER-ON-BLOCKER-SPOT')
      create(:spot_report, user: bystander, spot: blocked_spot, note: 'BYSTANDER-ON-BLOCKED-SPOT')
      blocker.block(blocked)
    end

    it "a blocked or blocking angler's bite report never shows on a spot page" do
      sign_in blocker
      get spot_path(their_spot)
      expect(response.parsed_body.at_css('#crew_bite_reports').text).to include('BYSTANDER-ON-BLOCKER-SPOT')
      expect(response.body).not_to include('BLOCKED-BITE-NOTE', 'Blocked Bo')

      sign_in blocked
      get spot_path(blocked_spot)
      expect(response.parsed_body.at_css('#crew_bite_reports').text).to include('BYSTANDER-ON-BLOCKED-SPOT')
      expect(response.body).not_to include('BLOCKER-BITE-NOTE', 'Blocker Bea')
    end
  end
end
