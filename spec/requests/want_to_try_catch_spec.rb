# frozen_string_literal: true

require 'rails_helper'

# "Want to try" (S2F-084): the first catch an angler logs at one of their own
# spots marked "Want to try" takes the spot off the list and says so. Editing
# a catch onto the spot, or pinning catches to it from the spot form, never
# does.
RSpec.describe 'Want to try: the first catch at a listed spot', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 10, 12, 0, 0) }
  let(:owner) { create(:user) }
  let(:fish) { Fish.find_or_create_by!(name: 'Largemouth Bass') }
  let(:spot) { create(:spot, users: [owner], name: 'Satellite Cove', want_to_try: true) }
  let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:native) { { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' } }
  let(:usual) { 'Catch was successfully logged.' }
  let(:first) { 'Catch was successfully logged. First catch at a spot from your list!' }

  around { |example| travel_to(now) { example.run } }

  before { sign_in owner }

  def catch_params(**attrs)
    { fish_id: fish.id, caught_at: now.strftime('%Y-%m-%dT%H:%M') }.merge(attrs)
  end

  def log_catch(headers: turbo, **attrs)
    post catches_path, params: { catch: catch_params(**attrs) }, headers: headers
  end

  # The notice snackbar of a turbo stream create (the flash prepend).
  def flash_text
    streams = Nokogiri::HTML5.fragment(response.body).css('turbo-stream[target="flash"]')
    streams.flat_map { |stream| stream.css('.m3-snackbar').map { |bar| bar.text.squish } }
           .find { |text| text.start_with?('Catch was') }.to_s
  end

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:want_to_try_spots, anything).and_return(false)
  end

  def listed_on_filter?(target)
    get spots_path(filter: 'want_to_try')
    response.parsed_body.css('.m3-spot-card__title a').any? { |link| link.text.squish == target.name }
  end

  it 'catch at a marked own spot clears it and says so (turbo stream)' do
    expect(listed_on_filter?(spot)).to be(true)
    stamped = spot.reload.updated_at

    travel 1.minute
    expect { log_catch(spot_id: spot.id) }.to change(Catch, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(flash_text).to include(first)
    expect(owner.catches.sole.spot).to eq(spot)
    expect(spot.reload).to have_attributes(want_to_try: false, updated_at: stamped)
    expect(listed_on_filter?(spot)).to be(false)
    get spot_path(spot)
    expect(response.body).not_to include('Want to try')
  end

  it 'same over html and the app variant' do
    other = create(:spot, users: [owner], want_to_try: true)

    log_catch(headers: {}, spot_id: spot.id)
    expect(response).to redirect_to(catches_path)
    expect(flash[:notice]).to eq(first)
    expect(spot.reload.want_to_try).to be(false)

    log_catch(headers: native, spot_id: other.id)
    expect(response).to have_http_status(:redirect)
    expect(flash[:notice]).to eq(first)
    expect(other.reload.want_to_try).to be(false)
  end

  it 'catch at an unmarked spot says nothing extra' do
    plain = create(:spot, users: [owner], want_to_try: false)

    log_catch(spot_id: plain.id)

    expect(flash_text).to include(usual)
    expect(flash_text).not_to include('First catch')
    expect(plain.reload.want_to_try).to be(false)
    expect(spot.reload.want_to_try).to be(true)
  end

  it 'spot-less catch changes no spot' do
    spot

    log_catch(headers: {}, spot_id: '')

    expect(owner.catches.sole.spot).to be_nil
    expect(flash[:notice]).to eq(usual)
    expect(spot.reload.want_to_try).to be(true)
  end

  it 'failed save leaves the mark' do
    expect { log_catch(spot_id: spot.id, caught_at: '') }.not_to change(Catch, :count)

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).not_to include('First catch')
    expect(spot.reload.want_to_try).to be(true)
  end

  it 'second catch says nothing extra' do
    log_catch(spot_id: spot.id)
    expect(flash_text).to include(first)

    log_catch(spot_id: spot.id)

    expect(flash_text).to include(usual)
    expect(flash_text).not_to include('First catch')
    expect(owner.catches.count).to eq(2)
  end

  it "another angler's marked spot is never cleared" do
    theirs = create(:spot, :public, users: [create(:user)], want_to_try: true)

    log_catch(headers: {}, spot_id: theirs.id)

    expect(owner.catches.sole.spot).to be_nil
    expect(flash[:notice]).to eq(usual)
    expect(theirs.reload.want_to_try).to be(true)
  end

  it "a co-owner's catch clears the mark" do
    co_owner = create(:user)
    spot.users << co_owner
    sign_in co_owner

    log_catch(headers: {}, spot_id: spot.id)

    expect(flash[:notice]).to eq(first)
    expect(spot.reload.want_to_try).to be(false)
  end

  it 'flag off: the mark stays and no extra message' do
    flag_off!

    log_catch(spot_id: spot.id)
    expect(flash_text).to include(usual)
    expect(flash_text).not_to include('First catch')

    log_catch(headers: {}, spot_id: spot.id)
    expect(flash[:notice]).to eq(usual)
    expect(spot.reload.want_to_try).to be(true)
  end

  it 'catch update onto a marked spot leaves it' do
    logged = create(:catch, user: owner, spot: nil, fish: fish)

    patch catch_path(logged), params: { catch: { spot_id: spot.id } }

    expect(response).to redirect_to(catches_path)
    expect(flash[:notice]).to eq('Catch was successfully updated.')
    expect(logged.reload.spot).to eq(spot)
    expect(spot.reload.want_to_try).to be(true)
  end

  it 'pinning catches from the spot form leaves it' do
    logged = create(:catch, user: owner, spot: nil, fish: fish)

    patch spot_path(spot), params: { spot: { name: spot.name, catch_ids: [logged.id] } }

    expect(response).to have_http_status(:redirect)
    expect(logged.reload.spot).to eq(spot)
    expect(spot.reload.want_to_try).to be(true)
  end

  # QA (S2F-084): the unhappy paths around the rule, checked independently.
  describe 'QA: who never clears a mark' do
    def flag_admins_only!
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('FEATURE_WANT_TO_TRY_SPOTS', anything).and_return('admins')
    end

    it 'a catch clears only the spot it names, never the angler\'s other marked spots' do
      other = create(:spot, users: [owner], want_to_try: true)

      log_catch(headers: {}, spot_id: spot.id)

      expect(flash[:notice]).to eq(first)
      expect(spot.reload.want_to_try).to be(false)
      expect(other.reload.want_to_try).to be(true)
    end

    it 'a spot_id that does not exist is saved spot-less and touches no mark' do
      spot

      log_catch(headers: {}, spot_id: Spot.maximum(:id).to_i + 1000)

      expect(owner.catches.sole.spot).to be_nil
      expect(flash[:notice]).to eq(usual)
      expect(spot.reload.want_to_try).to be(true)
    end

    it 'a friend the spot is shared with (not an owner) never clears it, on the form or in bite mode' do
      friend = create(:user)
      shared = create(:spot, :shared, users: [owner], want_to_try: true)
      create(:spot_share, spot: shared, user: friend)
      sign_in friend

      log_catch(headers: {}, spot_id: shared.id)
      expect(friend.catches.sole.spot).to be_nil
      expect(flash[:notice]).to eq(usual)

      post bite_catches_path, params: { spot_id: shared.id, since: now.to_i, fish_id: fish.id }, headers: turbo
      expect(response).to have_http_status(:not_found)
      expect(shared.reload.want_to_try).to be(true)
    end

    it 'flag at admins: a member keeps the mark, an admin owner clears it (the flag is read per angler)' do
      flag_admins_only!

      log_catch(headers: {}, spot_id: spot.id)
      expect(flash[:notice]).to eq(usual)
      expect(spot.reload.want_to_try).to be(true)

      admin = create(:user, :admin)
      theirs = create(:spot, users: [admin], want_to_try: true)
      sign_in admin
      log_catch(headers: {}, spot_id: theirs.id)
      expect(flash[:notice]).to eq(first)
      expect(theirs.reload.want_to_try).to be(false)
    end

    it 'a suspended poster is refused and the mark stays' do
      allow_any_instance_of(User).to receive(:posting_suspended?).and_return(true)

      expect { log_catch(spot_id: spot.id) }.not_to change(Catch, :count)
      expect(response.body).not_to include('First catch')
      expect(spot.reload.want_to_try).to be(true)
    end

    it 'signed out, or without the terms agreed, the mark stays' do
      spot
      sign_out owner
      log_catch(headers: {}, spot_id: spot.id)
      expect(response).to redirect_to(new_user_session_path)

      # Acceptance is validated on create, so withdraw it afterwards (as application_guards_spec does).
      late = create(:user).tap { |user| user.update_column(:agreed_to_terms, false) }
      spot.users << late
      sign_in late
      expect { log_catch(headers: {}, spot_id: spot.id) }.not_to change(Catch, :count)
      expect(spot.reload.want_to_try).to be(true)
    end

    it 'deleting the clearing catch does not re-mark the spot' do
      log_catch(headers: {}, spot_id: spot.id)
      expect(spot.reload.want_to_try).to be(false)

      delete catch_path(owner.catches.sole)

      expect(owner.catches.count).to eq(0)
      expect(spot.reload.want_to_try).to be(false)
    end

    it 'bite mode over plain html and the app variant also clears the mark' do
      other = create(:spot, users: [owner], want_to_try: true)

      post bite_catches_path, params: { spot_id: spot.id, since: now.to_i, fish_id: fish.id }
      expect(response).to have_http_status(:see_other)
      expect(spot.reload.want_to_try).to be(false)

      post bite_catches_path, params: { spot_id: other.id, since: now.to_i, fish_id: fish.id }, headers: native
      expect(response).to have_http_status(:see_other)
      expect(other.reload.want_to_try).to be(false)
      expect(owner.catches.count).to eq(2)
    end
  end
end
