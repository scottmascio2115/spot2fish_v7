# frozen_string_literal: true

require 'rails_helper'

# "Want to try" (S2F-083): an owner marks a saved spot they haven't fished yet,
# sees a chip on their own card and spot page, and filters My Spots to the
# marked ones. The mark is owner data: nobody else ever sees it.
RSpec.describe 'Want to try spots', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 10, 12, 0, 0) }
  let(:owner) { create(:user) }
  let(:viewer) { create(:user) }
  let(:coords) { { lat: '27.12345', long: '-82.65432' } }

  around { |example| travel_to(now) { example.run } }

  def page = response.parsed_body

  def card_for(spot) = page.at_css("##{ActionView::RecordIdentifier.dom_id(spot)} .m3-spot-card")

  # The chip on a spot card (the filter chips above the list are not cards).
  def chip_on?(spot)
    card = card_for(spot)
    raise "no card for spot #{spot.id}" unless card

    card.css('.m3-chip').any? { |chip| chip.text.squish == 'explore Want to try' }
  end

  def checkbox = page.at_css('md-checkbox[name="spot[want_to_try]"]')

  def listed_names = page.css('.m3-spot-card__title a').map { |link| link.text.squish }

  def flag_off!
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:want_to_try_spots, anything).and_return(false)
  end

  def mark(spot) = spot.tap { |record| record.update_column(:want_to_try, true) }

  # Spots list newest first by id, so creation order is list order.
  def owned(name, **attrs) = create(:spot, users: [owner], name: name, **attrs)

  describe 'the form and saving the mark' do
    before { sign_in owner }

    it 'shows the checkbox after a hidden 0, between the visibility block and the catches' do
      create(:catch, user: owner, spot: nil)

      get new_spot_path

      expect(checkbox).to be_present
      label = checkbox.ancestors('label').first
      expect(label.text.squish).to eq("Haven't fished it yet (want to try)")
      hidden = page.css('input[type="hidden"][name="spot[want_to_try]"]')
      expect(hidden.pluck('value')).to eq(['0'])
      expect(hidden.first['id']).to be_nil
      html = response.body
      expect(html.index('name="spot[visibility]"')).to be < html.index('name="spot[want_to_try]"')
      expect(html.index('name="spot[want_to_try]"')).to be < html.index('Pin catches to this spot')
    end

    it 'create saves want_to_try when ticked' do
      post spots_path, params: { spot: { name: 'Satellite Cove', want_to_try: '1', **coords } }

      spot = owner.spots.find_by!(name: 'Satellite Cove')
      expect(spot.want_to_try).to be(true)
      follow_redirect!
      expect(chip_on?(spot)).to be(true)
      get spot_path(spot)
      expect(chip_on?(spot)).to be(true)
    end

    it 'create without the box saves false' do
      post spots_path, params: { spot: { name: 'Proven Pier', want_to_try: '0', **coords } }
      post spots_path, params: { spot: { name: 'No Key Pier', **coords } }

      expect(owner.spots.pluck(:name, :want_to_try)).to contain_exactly(['Proven Pier', false], ['No Key Pier', false])
      get spots_path
      owner.spots.each { |spot| expect(chip_on?(spot)).to be(false) }
      get spot_path(owner.spots.first)
      expect(chip_on?(owner.spots.first)).to be(false)
    end

    it 'the edit form shows the box ticked for a marked spot' do
      spot = mark(owned('Weed Edge'))

      get edit_spot_path(spot)

      expect(checkbox['checked']).not_to be_nil
    end

    it 'update clears want_to_try when unticked (hidden 0 field)' do
      spot = mark(owned('Weed Edge'))

      patch spot_path(spot), params: { spot: { name: 'Weed Edge', want_to_try: '0' } }

      expect(spot.reload.want_to_try).to be(false)
      get spot_path(spot)
      expect(chip_on?(spot)).to be(false)
    end

    it 'update sets the mark when ticked' do
      spot = owned('Weed Edge')

      patch spot_path(spot), params: { spot: { name: 'Weed Edge', want_to_try: '1' } }

      expect(spot.reload.want_to_try).to be(true)
    end

    it 'the turbo-stream answers to create and update carry the chip on the card' do
      post spots_path, params: { spot: { name: 'Stream Cove', want_to_try: '1', **coords } }, as: :turbo_stream
      spot = owner.spots.find_by!(name: 'Stream Cove')
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('Want to try')

      patch spot_path(spot), params: { spot: { name: 'Stream Cove', want_to_try: '1' } }, as: :turbo_stream
      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(response.body).to include('Want to try')

      patch spot_path(spot), params: { spot: { name: 'Stream Cove', want_to_try: '0' } }, as: :turbo_stream
      expect(response.body).not_to include('Want to try')
    end

    it 'quick rename leaves want_to_try unchanged' do
      spot = mark(owned('Quick Spot Dec 10 12 00 PM'))

      patch spot_path(spot), params: { spot: { name: 'Back Bay' } }

      expect(spot.reload.name).to eq('Back Bay')
      expect(spot.want_to_try).to be(true)
    end

    it 'a one-tap quick mark never sets it' do
      post quick_spots_path, params: { lat: '27.1', long: '-82.6', spot: { want_to_try: '1' } }

      expect(owner.spots.sole.want_to_try).to be(false)
    end
  end

  describe 'the My Spots filter' do
    before { sign_in owner }

    it 'mine filter lists only own marked spots' do
      older = mark(owned('Older Marked'))
      newer = mark(owned('Newer Marked'))
      owned('Proven Pier')
      mark(create(:spot, :public, users: [viewer], name: 'Not Mine'))

      get spots_path(filter: 'want_to_try')

      expect(response).to have_http_status(:ok)
      expect(listed_names).to eq(['Newer Marked', 'Older Marked'])
      expect([newer, older].map { |spot| chip_on?(spot) }).to eq([true, true])
      active = page.at_css('a.m3-chip[aria-current="true"]')
      expect(active.text.squish).to eq('explore Want to try')
      expect(active['class']).to include('m3-chip--primary')
      all = page.css('a.m3-chip').find { |chip| chip.text.squish.end_with?('All') }
      expect(all['href']).to eq(spots_path)
      expect(all['aria-current']).to be_nil
    end

    it 'the unfiltered list marks "All" active and links the filter' do
      mark(owned('Marked'))
      owned('Proven Pier')

      get spots_path

      expect(listed_names).to contain_exactly('Marked', 'Proven Pier')
      active = page.at_css('a.m3-chip[aria-current="true"]')
      expect(active.text.squish).to end_with('All')
      want = page.css('a.m3-chip').find { |chip| chip.text.squish.end_with?('Want to try') }
      expect(want['href']).to eq(spots_path(filter: 'want_to_try'))
      expect(page.at_css('form[action="/spots"] input[name="filter"]')).to be_nil
    end

    it 'mine filter keeps q and sort' do
      mark(owned('Cove North'))
      mark(owned('Cove South'))
      mark(owned('Jetty'))
      owned('Cove Proven')

      get spots_path(filter: 'want_to_try', q: 'cove', sort: 'oldest')

      expect(listed_names).to eq(['Cove North', 'Cove South'])
      expect(page.at_css('form[action="/spots"] input[type="hidden"][name="filter"]')['value']).to eq('want_to_try')
    end

    it 'pagination keeps the filter' do
      101.times { |i| mark(owned("Scout #{i}")) }

      get spots_path(filter: 'want_to_try')

      next_link = page.at_css('nav.pagination a[rel="next"], .pagination a[rel="next"]')
      expect(next_link['href']).to include('filter=want_to_try')
      get next_link['href']
      expect(listed_names).to eq(['Scout 0'])
    end

    it 'mine filter with none marked shows its own empty state' do
      owned('Proven Pier')

      get spots_path(filter: 'want_to_try')

      expect(listed_names).to be_empty
      empty = page.at_css('#want_to_try_empty')
      expect(empty.text.squish)
        .to include("No want-to-try spots yet. Mark a spot you haven't fished from the spot form.")
      link = empty.at_css('a.m3-btn.m3-btn--tonal')
      expect(link['href']).to eq(new_spot_path)
      expect(link.text.squish).to end_with('New Spot')
      expect(response.body).not_to include('Create Your First Spot')
    end

    it 'a search with no match under the filter shows the no-results message, not the empty state' do
      mark(owned('Cove North'))

      get spots_path(filter: 'want_to_try', q: 'zzz')

      expect(page.at_css('#want_to_try_empty')).to be_nil
      expect(response.body).not_to include('Create Your First Spot')
    end

    it 'public tab ignores the filter param' do
      marked = mark(create(:spot, :public, users: [viewer], name: 'Their Marked'))
      create(:spot, :public, users: [viewer], name: 'Their Plain')

      get spots_path(tab: 'public', filter: 'want_to_try')

      expect(listed_names).to contain_exactly('Their Marked', 'Their Plain')
      expect(chip_on?(marked)).to be(false)
      expect(page.css('a.m3-chip').map { |chip| chip.text.squish }).not_to include('explore Want to try')
      expect(page.at_css('form[action="/spots"] input[name="filter"]')).to be_nil
      expect(response.body).not_to match(/want to try/i)
    end

    it 'mine filter with 3 marked spots passes prosopite' do
      3.times { |i| mark(owned("Scout #{i}")) }

      expect { get spots_path(filter: 'want_to_try') }.not_to raise_error

      expect(response).to have_http_status(:ok)
      expect(listed_names.size).to eq(3)
    end
  end

  describe 'never shown to anyone but the owners' do
    it 'a co-owner sees the chip too' do
      spot = mark(owned('Shared Pin'))
      co_owner = create(:user)
      spot.users << co_owner

      sign_in co_owner
      get spot_path(spot)

      expect(chip_on?(spot)).to be(true)
    end

    it 'shared viewer sees no chip on the spot page' do
      spot = mark(owned('Inside Tip', visibility: :shared))
      create(:spot_share, spot: spot, user: viewer)

      sign_in viewer
      get spot_path(spot)

      expect(response).to have_http_status(:ok)
      expect(chip_on?(spot)).to be(false)
      expect(response.body).not_to match(/want.to.try/i)
    end

    it 'public spot shows no chip on the public tab, feed and trip page' do
      spot = mark(owned('Open Water', visibility: :public_spot))
      create(:follow, follower: viewer, followed: owner)
      trip = create(:trip, users: [owner, viewer])
      trip.spots << spot

      sign_in viewer
      paths = [spot_path(spot), spots_path(tab: 'public'), feed_path, feed_path(type: 'public_spots'), trip_path(trip)]
      paths.each do |path|
        get path
        expect(response).to have_http_status(:ok), path
        expect(response.body).to include('Open Water'), path
        expect(response.body).not_to match(/want.to.try/i), path
      end
    end

    it "owner's card in the feed shows no chip" do
      spot = mark(owned('Open Water', visibility: :public_spot))
      trip = create(:trip, users: [owner])
      trip.spots << spot

      sign_in owner
      [feed_path(type: 'spots'), trip_path(trip)].each do |path|
        get path
        expect(response.body).to include('Open Water'), path
        expect(chip_on?(spot)).to be(false)
        expect(response.body).not_to match(/want.to.try/i), path
      end
    end

    it 'public directory and spot page never mention want to try' do
      spot = mark(owned('Open Water', visibility: :public_spot, state: 'Florida', city: 'Tampa'))

      get public_spots_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Open Water')
      expect(response.body).not_to match(/want.to.try/i)

      get public_spot_path(spot.reload.slug)
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to match(/want.to.try/i)
    end
  end

  describe 'with the flag off' do
    before do
      flag_off!
      sign_in owner
    end

    it 'flag off: no checkbox, param ignored on create and update' do
      get new_spot_path
      expect(checkbox).to be_nil
      expect(response.body).not_to include('spot[want_to_try]')

      post spots_path, params: { spot: { name: 'Sneaky', want_to_try: '1', **coords } }
      expect(owner.spots.find_by!(name: 'Sneaky').want_to_try).to be(false)

      marked = mark(owned('Already Marked'))
      patch spot_path(marked), params: { spot: { name: 'Already Marked', want_to_try: '0' } }
      expect(marked.reload.want_to_try).to be(true)

      get edit_spot_path(marked)
      expect(checkbox).to be_nil
    end

    it 'shows no chip on the card or the spot page' do
      spot = mark(owned('Already Marked'))

      get spots_path
      expect(chip_on?(spot)).to be(false)
      get spot_path(spot)
      expect(chip_on?(spot)).to be(false)
      expect(response.body).not_to match(/want.to.try/i)
    end

    it 'flag off: filter param ignored' do
      mark(owned('Marked'))
      owned('Proven Pier')

      get spots_path(filter: 'want_to_try')

      expect(listed_names).to contain_exactly('Marked', 'Proven Pier')
      expect(page.css('a.m3-chip').map { |chip| chip.text.squish }).not_to include('explore Want to try')
      expect(page.at_css('form[action="/spots"] input[name="filter"]')).to be_nil
      expect(response.body).not_to match(/want.to.try/i)
    end
  end

  # QA (S2F-083): paths the developer's examples did not take.
  describe 'QA: writes and views by someone who is not an owner' do
    it "a stranger cannot set or clear the mark on someone else's spot" do
      marked = mark(owned('Their Scout', visibility: :public_spot))
      plain = owned('Their Proven', visibility: :public_spot)

      sign_in viewer
      patch spot_path(marked), params: { spot: { name: 'Their Scout', want_to_try: '0' } }
      expect(response).to redirect_to(spots_path)
      expect(flash[:alert]).to eq('Record not found')
      patch spot_path(plain), params: { spot: { name: 'Their Proven', want_to_try: '1' } }, as: :turbo_stream
      expect(response).to have_http_status(:not_found)

      expect([marked.reload.want_to_try, plain.reload.want_to_try]).to eq([true, false])
    end

    it 'a shared viewer cannot clear the mark either' do
      spot = mark(owned('Inside Tip', visibility: :shared))
      create(:spot_share, spot: spot, user: viewer)

      sign_in viewer
      patch spot_path(spot), params: { spot: { name: 'Inside Tip', want_to_try: '0' } }

      expect(flash[:alert]).to eq('Record not found')
      expect(spot.reload.want_to_try).to be(true)
    end

    it "an admin viewing an angler's marked public spot sees no chip" do
      spot = mark(owned('Open Water', visibility: :public_spot))

      sign_in create(:user, admin: true)
      get spot_path(spot)

      expect(response).to have_http_status(:ok)
      expect(chip_on?(spot)).to be(false)
      expect(response.body).not_to match(/want.to.try/i)
    end

    it "a co-owner's My Spots lists the shared mark under the filter" do
      spot = mark(owned('Shared Pin'))
      co_owner = create(:user)
      spot.users << co_owner
      create(:spot, users: [co_owner], name: 'Co Proven')

      sign_in co_owner
      get spots_path(filter: 'want_to_try')

      expect(listed_names).to eq(['Shared Pin'])
      expect(chip_on?(spot)).to be(true)
    end
  end

  describe 'QA: odd input' do
    before { sign_in owner }

    it 'an unknown filter value gives the plain list with "All" active' do
      mark(owned('Marked'))
      owned('Proven Pier')

      get spots_path(filter: 'nope')

      expect(listed_names).to contain_exactly('Marked', 'Proven Pier')
      expect(page.at_css('a.m3-chip[aria-current="true"]').text.squish).to end_with('All')
      expect(page.at_css('form[action="/spots"] input[name="filter"]')).to be_nil
    end

    it 'a create that fails validation re-renders the form with the box still ticked' do
      post spots_path, params: { spot: { name: '', want_to_try: '1', **coords } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(Spot.count).to eq(0)
      expect(checkbox['checked']).not_to be_nil
    end

    it 'the filtered list has no first-spot empty state when the angler has spots but a search misses' do
      owned('Proven Pier')

      get spots_path(filter: 'want_to_try', q: 'pier')

      expect(listed_names).to be_empty
      expect(page.at_css('#want_to_try_empty')).to be_nil
      expect(response.body).not_to include('Create Your First Spot')
    end
  end

  describe 'guards' do
    it 'filter redirects a guest to sign in' do
      get spots_path(filter: 'want_to_try')

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'filter sends a user without terms to the EULA page' do
      not_agreed = create(:user).tap { |user| user.update_column(:agreed_to_terms, false) }
      sign_in not_agreed

      get spots_path(filter: 'want_to_try')

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('Please agree to terms and conditions.')
    end
  end
end
