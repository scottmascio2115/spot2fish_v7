# frozen_string_literal: true

require 'rails_helper'

# QA's independent checks for bite mode (S2F-039): the cases the developer's
# spec does not pin down, chiefly a spot with two owners, where everything in
# a session must stay per angler.
RSpec.describe 'Bite mode (QA)', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:turbo) { { 'Accept' => 'text/vnd.turbo-stream.html, text/html' } }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
  let(:user) { create(:user) }
  let(:partner) { create(:user) }
  let(:shared) { create(:spot, users: [user, partner], name: 'Shared Slough', lat: 29.987654, long: -81.123456) }
  let(:bass) { Fish.find_or_create_by!(name: 'Largemouth Bass') }
  let(:gill) { Fish.find_or_create_by!(name: 'Bluegill') }
  let(:start) { Time.zone.local(2026, 6, 1, 6, 0, 0) }

  around { |example| travel_to(start) { example.run } }

  def bite_params(fish, spot: shared, since: start.to_i)
    { spot_id: spot.id, since: since, fish_id: fish.id }
  end

  context 'with a spot that has two owners' do
    it 'shows the Bite mode button to a co-owner and opens the page for them' do
      sign_in partner

      get spot_path(shared)
      expect(response.body).to include(bite_catches_path(spot_id: shared.id))

      get bite_catches_path(spot_id: shared.id)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.at_css('h1').text).to include('Shared Slough')
    end

    it 'keeps the tally to the signed-in angler' do
      create(:catch, user: partner, spot: shared, fish: gill, created_at: start + 1.second)
      sign_in user
      travel 5.seconds

      post bite_catches_path, params: bite_params(bass), headers: turbo

      expect(response.body).to include('1 Largemouth Bass this session')
      expect(response.body).not_to include('Bluegill')
    end

    it "takes the bait from the angler's own catches, not the co-owner's" do
      create(:catch, user: user, spot: shared, fish: gill, caught_at: 2.days.ago, bait_used: 'My jig')
      create(:catch, user: partner, spot: shared, fish: gill, caught_at: 1.hour.ago, bait_used: 'Their spoon')
      sign_in user

      post bite_catches_path, params: bite_params(bass), headers: turbo

      expect(user.catches.order(:id).last.bait_used).to eq('My jig')
    end

    it "never lets Undo delete the co-owner's newer catch" do
      mine = create(:catch, user: user, spot: shared, fish: bass, created_at: start + 1.second)
      theirs = create(:catch, user: partner, spot: shared, fish: gill, created_at: start + 2.seconds)
      sign_in user
      travel 5.seconds

      delete bite_last_catches_path, params: { spot_id: shared.id, since: start.to_i }, headers: turbo

      expect(Catch.exists?(theirs.id)).to be(true)
      expect(Catch.exists?(mine.id)).to be(false)
    end

    it "does not treat the co-owner's fish a second ago as the angler's double tap" do
      create(:catch, user: partner, spot: shared, fish: bass, created_at: 1.second.ago)
      sign_in user

      expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)
    end
  end

  it 'Undo leaves a newer catch at another of my spots alone' do
    sign_in user
    other = create(:spot, users: [user])
    here = create(:catch, user: user, spot: shared, fish: bass, created_at: start + 1.second)
    elsewhere = create(:catch, user: user, spot: other, fish: gill, created_at: start + 2.seconds)
    travel 5.seconds

    delete bite_last_catches_path, params: { spot_id: shared.id, since: start.to_i }, headers: turbo

    expect(Catch.exists?(elsewhere.id)).to be(true)
    expect(Catch.exists?(here.id)).to be(false)
  end

  it 'logs a second fish of the same species once 3 seconds have passed exactly' do
    sign_in user
    post bite_catches_path, params: bite_params(bass), headers: turbo
    travel 3.seconds

    expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.to change(Catch, :count).by(1)
    expect(response.body).to include('2 Largemouth Bass this session')
  end

  it 'answers 404, not an error, when no species is sent' do
    sign_in user

    expect do
      post bite_catches_path, params: { spot_id: shared.id, since: start.to_i }, headers: turbo
    end.not_to change(Catch, :count)
    expect(response).to have_http_status(:not_found)
  end

  it 'escapes a species name in the buttons and the tally' do
    sign_in user
    odd = create(:fish, name: '<img src=x onerror=alert(1)> Gar')
    create(:catch, user: user, spot: shared, fish: odd, created_at: 1.day.ago)

    get bite_catches_path(spot_id: shared.id)
    expect(response.body).not_to include('<img src=x')

    post bite_catches_path, params: bite_params(odd), headers: turbo
    expect(response.body).to include('1 &lt;img src=x onerror=alert(1)&gt; Gar this session')
    expect(response.body).not_to include('<img src=x')
  end

  it 'renders in the iOS app without the spot coordinates' do
    sign_in user

    get bite_catches_path(spot_id: shared.id), headers: { 'User-Agent' => native_ua }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Shared Slough')
    expect(response.body).not_to include('29.98')
    expect(response.body).not_to include('-81.12')
  end

  it 'breaks a tie at the spot by the count anywhere before the name' do
    sign_in user
    other = create(:spot, users: [user])
    alpha = create(:fish, name: 'Alpha Tie')
    zulu = create(:fish, name: 'Zulu Tie')
    create(:catch, user: user, spot: shared, fish: alpha)
    create(:catch, user: user, spot: shared, fish: zulu)
    create_list(:catch, 3, user: user, spot: other, fish: zulu)

    expect(BiteModeSpecies.for(user, shared).map(&:name).first(2)).to eq(['Zulu Tie', 'Alpha Tie'])
  end

  it 'ranks by the count at the spot before the count anywhere' do
    sign_in user
    other = create(:spot, users: [user])
    alpha = create(:fish, name: 'Alpha Rank')
    zulu = create(:fish, name: 'Zulu Rank')
    create_list(:catch, 2, user: user, spot: shared, fish: alpha)
    create(:catch, user: user, spot: shared, fish: zulu)
    create_list(:catch, 5, user: user, spot: other, fish: zulu)

    get bite_catches_path(spot_id: shared.id)

    names = response.parsed_body.css('form button').map { |b| b.text.strip }
    expect(names.index('Alpha Rank')).to be < names.index('Zulu Rank')
  end

  # S2F-041 (QA): the bait the bite page shows and saves, checked from the
  # angles the developer's spec does not take.
  describe 'the session bait (S2F-041)' do
    let(:mine) { create(:spot, users: [user], name: 'Solo Pond', lat: 30.111111, long: -83.222222) }

    def bait_line
      response.parsed_body.at_css('#bite_bait').text.strip
    end

    before { sign_in user }

    it "never offers a co-owner's recent bait as mine" do
      create(:catch, user: partner, spot: shared, fish: gill, caught_at: 10.minutes.ago, bait_used: 'Partner jig')

      get bite_catches_path(spot_id: shared.id)
      expect(bait_line).to eq('Bait: none')
      expect(response.body).not_to include('Partner jig')

      post bite_catches_path, params: bite_params(bass), headers: turbo
      expect(user.catches.order(:id).last.bait_used).to be_nil
    end

    it 'defaults to a bait just inside 12 hours and drops it one second past' do
      create(:catch, user: user, spot: mine, fish: gill, caught_at: 12.hours.ago + 1.second,
                     created_at: 12.hours.ago + 1.second, bait_used: 'Inside spoon')

      get bite_catches_path(spot_id: mine.id)
      expect(bait_line).to eq('Bait: Inside spoon')

      travel 2.seconds
      get bite_catches_path(spot_id: mine.id)
      expect(bait_line).to eq('Bait: none')
    end

    it 'offers a bait back-logged during this session even with an old caught_at' do
      since = start - 30.minutes
      create(:catch, user: user, spot: mine, fish: gill, caught_at: 20.hours.ago, created_at: start - 10.minutes,
                     bait_used: 'Back-logged frog')

      get bite_catches_path(spot_id: mine.id, since: since.to_i)
      expect(bait_line).to eq('Bait: Back-logged frog')

      get bite_catches_path(spot_id: mine.id, since: start.to_i)
      expect(bait_line).to eq('Bait: none')
    end

    it 'saves the chosen bait over a client-sent bait_used, and ignores bait_used alone' do
      create(:catch, user: user, spot: mine, fish: gill, caught_at: 1.hour.ago, created_at: 1.hour.ago,
                     bait_used: 'Recent worm')

      post bite_catches_path, params: bite_params(gill, spot: mine).merge(bait_used: 'Forged'), headers: turbo
      expect(user.catches.order(:id).last.bait_used).to eq('Recent worm')

      travel 5.seconds
      post bite_catches_path, params: bite_params(bass, spot: mine).merge(bait: 'Spinnerbait', bait_used: 'Forged'),
                              headers: turbo
      expect(user.catches.order(:id).last.bait_used).to eq('Spinnerbait')
    end

    it 'keeps a chosen "none" through the plain-HTML reload even with a recent bait at the spot' do
      create(:catch, user: user, spot: mine, fish: gill, caught_at: 1.hour.ago, created_at: 1.hour.ago,
                     bait_used: 'Recent worm')

      post bite_catches_path, params: bite_params(bass, spot: mine).merge(bait: '')
      expect(user.catches.order(:id).last.bait_used).to be_nil
      follow_redirect!

      expect(bait_line).to eq('Bait: none')
      forms = response.parsed_body.css('.m3-bite-mode__species form, form.m3-bite-mode__other-form, #bite_tally form')
      expect(forms.size).to be >= 3
      forms.each { |form| expect(form.at_css('input[type=hidden][name=bait]')['value'].to_s).to eq('') }

      travel 5.seconds
      post bite_catches_path, params: bite_params(gill, spot: mine).merge(bait: '')
      expect(user.catches.order(:id).last.bait_used).to be_nil
    end

    it 'redirects with the default bait when the request named none, and leaves bait out when there is none' do
      post bite_catches_path, params: bite_params(bass, spot: mine)
      expect(response).to redirect_to(bite_catches_path(spot_id: mine.id, since: start.to_i))
      expect(URI(response.location).query).not_to include('bait')

      create(:catch, user: user, spot: mine, fish: gill, caught_at: 1.hour.ago, created_at: 1.hour.ago,
                     bait_used: 'Recent worm')
      travel 5.seconds
      post bite_catches_path, params: bite_params(gill, spot: mine)
      expect(response).to redirect_to(bite_catches_path(spot_id: mine.id, since: start.to_i, bait: 'Recent worm'))
    end

    it "keeps the bait on the turbo-stream Undo's replaced tally" do
      create(:catch, user: user, spot: mine, fish: bass, created_at: start)

      delete bite_last_catches_path, params: { spot_id: mine.id, since: (start - 1.minute).to_i, bait: 'Spinnerbait' },
                                     headers: turbo

      expect(response.media_type).to eq('text/vnd.turbo-stream.html')
      expect(user.catches.where(spot: mine)).to be_empty
      create(:catch, user: user, spot: mine, fish: bass, created_at: start)
      create(:catch, user: user, spot: mine, fish: gill, created_at: start)
      delete bite_last_catches_path, params: { spot_id: mine.id, since: (start - 1.minute).to_i, bait: 'Spinnerbait' },
                                     headers: turbo
      expect(response.body.scan(/<input[^>]*name="bait"[^>]*>/).join).to include('value="Spinnerbait"')
    end

    it 'cuts a multi-byte bait at 100 characters and keeps exactly 100' do
      post bite_catches_path, params: bite_params(bass, spot: mine).merge(bait: "\u{1F41F}" * 101), headers: turbo
      expect(user.catches.order(:id).last.bait_used).to eq("\u{1F41F}" * 100)

      travel 5.seconds
      post bite_catches_path, params: bite_params(gill, spot: mine).merge(bait: 'y' * 100), headers: turbo
      expect(user.catches.order(:id).last.bait_used).to eq('y' * 100)
    end

    it "answers 404 with a bait on someone else's spot and logs nothing" do
      theirs = create(:spot, users: [create(:user)], name: 'Their Hole')

      get bite_catches_path(spot_id: theirs.id, bait: 'Probe bait')
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('Probe bait')

      expect do
        post bite_catches_path, params: bite_params(bass, spot: theirs).merge(bait: 'Probe bait'), headers: turbo
      end.not_to change(Catch, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'refuses a bait when bite_mode is off or the angler is signed out' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:bite_mode, anything).and_return(false)

      get bite_catches_path(spot_id: mine.id, bait: 'Spinnerbait')
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('Spinnerbait')

      sign_out user
      expect do
        post bite_catches_path, params: bite_params(bass, spot: mine).merge(bait: 'Spinnerbait')
      end.not_to change(Catch, :count)
      expect(response).to redirect_to(new_user_session_path)
    end

    it 'shows the bait and change form in the iOS app without the spot coordinates' do
      get bite_catches_path(spot_id: mine.id, bait: 'Spinnerbait'), headers: { 'User-Agent' => native_ua }

      expect(bait_line).to eq('Bait: Spinnerbait')
      expect(response.parsed_body.at_css('.m3-bite-mode__bait-change input[name=bait]')['value']).to eq('Spinnerbait')
      expect(response.body).not_to include('30.111111', '-83.222222', '30.11', '-83.22')
    end
  end

  # S2F-042: each tap is confirmed by one line inside the tally card, never a
  # snackbar in #flash; refusals still interrupt through #flash.
  describe 'the in-tally confirmation (S2F-042)' do
    def stream_pairs
      Nokogiri::HTML5.fragment(response.body).css('turbo-stream').map { |stream| [stream['action'], stream['target']] }
    end

    def tally_node
      Nokogiri::HTML5.fragment(response.body).at_css('turbo-stream[target=bite_tally] template #bite_tally')
    end

    before { sign_in user }

    it 'puts the line after the summary with no live region of its own, and no coordinates' do
      post bite_catches_path, params: bite_params(gill), headers: turbo

      lines = tally_node.css('.m3-bite-mode__last-action')
      expect(lines.map { |line| line.text.strip }).to eq(['Logged Bluegill.'])
      expect(lines.first.name).to eq('p')
      expect(lines.first.attributes.keys).to contain_exactly('class')
      expect(tally_node.css('[role], [aria-live]').pluck('role')).to eq(['status'])
      expect(tally_node.css('p').pluck('class').last).to include('m3-bite-mode__last-action')
      expect(response.body).not_to include('29.98', '-81.12')
    end

    it 'answers a double tap with the tally only: no line and no snackbar' do
      post bite_catches_path, params: bite_params(bass), headers: turbo
      travel 1.second

      expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.not_to change(Catch, :count)
      expect(stream_pairs).to eq([%w[replace bite_tally]])
      expect(tally_node.css('.m3-bite-mode__last-action')).to be_empty
    end

    it 'shows the iOS app the undone tally on the reloaded page with no line and no snackbar' do
      create(:catch, user: user, spot: shared, fish: bass, created_at: start + 1.second)
      create(:catch, user: user, spot: shared, fish: gill, created_at: start + 2.seconds)
      native = { 'User-Agent' => native_ua }
      travel 5.seconds

      delete bite_last_catches_path, params: { spot_id: shared.id, since: start.to_i }, headers: native
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to be_nil
      follow_redirect!(headers: native)

      summary = response.parsed_body.at_css('#bite_tally .m3-bite-mode__summary')
      expect(summary.text).to include('1 Largemouth Bass this session')
      expect(response.parsed_body.css('.m3-bite-mode__last-action, .m3-snackbar')).to be_empty
    end

    it 'still refuses a suspended poster through the #flash alert, with no line and no catch' do
      allow_any_instance_of(User).to receive(:posting_suspended?).and_return(true)

      expect { post bite_catches_path, params: bite_params(bass), headers: turbo }.not_to change(Catch, :count)
      expect(stream_pairs).to eq([%w[prepend flash]])
      expect(response.body).to include('under review', 'role="alert"')
      expect(response.body).not_to include('m3-bite-mode__last-action', 'Logged')
    end
  end
end
