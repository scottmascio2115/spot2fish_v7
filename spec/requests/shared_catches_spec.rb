# frozen_string_literal: true

require 'rails_helper'

# "Your shared catches" (S2F-172): the list the share re-check note opens, its
# "Make private" button, and the note's "Dismiss".
RSpec.describe 'Shared catches', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.utc(2027, 1, 5, 12) }
  let(:angler) { create(:user, created_at: now - 1.year) }
  let(:other) { create(:user, created_at: now - 1.year) }

  around { |example| travel_to(now) { example.run } }

  def log_catch(fish_name, at: now - 30.days, user: angler, **attrs)
    create(:catch, :spotless, :public, user: user, fish: create(:fish, name: fish_name), caught_at: at,
                                       created_at: at, **attrs)
  end

  def rows = response.parsed_body.css('[id^="shared_catch_"]')

  def flag_off
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:share_recheck_note, anything).and_return(false)
  end

  def expect_record_not_found
    expect(response).to redirect_to(spots_path)
    expect(flash[:alert]).to eq('Record not found')
  end

  describe 'GET /shared_catches' do
    it 'lists only my public catches, newest first' do
      older = log_catch('red drum', at: Time.utc(2026, 11, 2, 15), weight: 6.5, length: nil)
      newer = log_catch('snook', at: Time.utc(2026, 12, 30, 15), weight: 4.0, length: 21.25)
      bare = log_catch('tarpon', at: Time.utc(2026, 10, 1, 15), weight: nil, length: nil)
      under_review = log_catch('cobia', at: Time.utc(2026, 9, 1, 15), weight: nil, length: 30)
      create(:report, reportable: under_review, user: other)
      log_catch('secret grouper', public: false)
      log_catch('foreign pike', user: other)
      sign_in angler

      get shared_catches_path

      expect(response).to have_http_status(:ok)
      page = response.parsed_body
      expect(page.at_css('h1').text.squish).to eq('Your shared catches')
      expect(page.text.squish).to include(
        'Other anglers can see these catches. Choose "Make private" for any you want to keep to yourself. ' \
        "A private catch can't hold a Trophy Case record."
      )
      expect(page.css("a[href='#{catches_path}']").map { |link| link.text.squish }).to include('Go to my catches')

      expect(rows.pluck('id')).to eq([newer, older, bare, under_review].map { |record| "shared_catch_#{record.id}" })
      expect(rows.map { |row| row.at_css('.m3-spot-card__meta').text.squish })
        .to eq(['Dec 30, 2026 · 4 lb · 21.25 in', 'Nov 2, 2026 · 6.5 lb', 'Oct 1, 2026', 'Sep 1, 2026 · 30 in'])
      first = rows.first
      expect(first.at_css("a[href='#{catch_path(newer)}']").text.squish).to eq('Snook')
      expect(first.at_css('form')['action']).to eq(shared_catch_path(newer))
      button = first.at_css('button')
      expect(button.text.squish).to eq('Make private')
      expect(button['aria-label']).to eq('Make private: Snook, Dec 30, 2026')
      expect(button['class']).to start_with('m3-btn m3-btn--')
      expect(response.body).not_to include('Secret Grouper', 'Foreign Pike', 'Private now', "You're not sharing")
    end

    it 'names no spot, place or coordinate' do
      spot = create(:spot, users: [angler], name: 'Honey Hole Flats', lat: 27.123456, long: -82.654321,
                           city: 'Crewville')
      log_catch('snook', spot: spot)
      sign_in angler

      get shared_catches_path

      expect(rows.size).to eq(1)
      expect(response.body).not_to include('Honey Hole Flats', 'Crewville', '27.12', '82.65')
    end

    it 'says when nothing is shared' do
      log_catch('snook', public: false)
      sign_in angler

      get shared_catches_path

      expect(response).to have_http_status(:ok)
      expect(rows).to be_empty
      expect(response.parsed_body.text).to include("You're not sharing any catches right now.")
      expect(response.body).not_to include('Other anglers can see these catches')
    end

    it 'does not query per row' do
      sign_in angler
      small, large = expect_flat_query_count(grow: -> { 3.times { |i| log_catch("fish #{Catch.count}-#{i}") } }) do
        get shared_catches_path
      end

      expect(small.scan('id="shared_catch_').size).to eq(3)
      expect(large.scan('id="shared_catch_').size).to eq(6)
    end

    it 'leaves the note alone: opening the list does not dismiss it' do
      log_catch('snook')
      sign_in angler

      get shared_catches_path

      expect(angler.reload.share_recheck_done_at).to be_nil
    end

    it 'hides the list with the flag off' do
      flag_off
      log_catch('snook')
      sign_in angler

      get shared_catches_path

      expect_record_not_found
    end
  end

  describe 'PATCH /shared_catches/:id' do
    it 'makes a catch private' do
      shared = log_catch('snook', at: Time.utc(2026, 12, 30, 15))
      kept = log_catch('red drum')
      sign_in angler

      patch shared_catch_path(shared), as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(shared.reload.public).to be(false)
      expect(kept.reload.public).to be(true)
      stream = Nokogiri::HTML5.fragment(response.body).css('turbo-stream')
      expect(stream.map { |node| [node['action'], node['target']] }).to eq([['replace', "shared_catch_#{shared.id}"]])
      row = Nokogiri::HTML5.fragment(stream.first.inner_html)
      expect(row.css('button, form')).to be_empty
      done = row.at_css('[autofocus]')
      expect(done.text.squish).to eq('Private now')
      expect(done['tabindex']).to eq('-1')
      expect(row.text.squish).to include('Snook', 'Dec 30, 2026')

      # Repeating it is harmless.
      patch shared_catch_path(shared), as: :turbo_stream
      expect(response).to have_http_status(:ok)
      expect(shared.reload.public).to be(false)
    end

    it 'answers plain HTML with the list' do
      shared = log_catch('snook')
      sign_in angler

      patch shared_catch_path(shared)

      expect(response).to redirect_to(shared_catches_path)
      expect(response).to have_http_status(:see_other)
      expect(shared.reload.public).to be(false)
    end

    it 'takes nothing from the request but the id' do
      shared = log_catch('snook', notes: 'mine')
      sign_in angler

      patch shared_catch_path(shared), params: { public: '1', catch: { public: '1', notes: 'changed' } },
                                       as: :turbo_stream

      expect(shared.reload).to have_attributes(public: false, notes: 'mine')
    end

    it 'makes an old catch private even if it no longer passes validation' do
      shared = log_catch('snook')
      shared.update_column(:weight, -1)
      expect(shared.reload).not_to be_valid
      sign_in angler

      patch shared_catch_path(shared), as: :turbo_stream

      expect(response).to have_http_status(:ok)
      expect(shared.reload.public).to be(false)
    end

    it 'hides it from a follower, in the feed and by its address' do
      shared = log_catch('snook')
      other.follow(angler)
      sign_in other
      get feed_path(type: 'catches')
      expect(response.body).to include(catch_path(shared))
      sign_out other

      sign_in angler
      patch shared_catch_path(shared), as: :turbo_stream
      sign_out angler

      sign_in other
      get feed_path(type: 'catches')
      expect(response.body).not_to include(catch_path(shared))
      get catch_path(shared)
      expect_record_not_found
    end

    # The link an angler sent (S2F-160) and its photo (S2F-161): both ask again on
    # every request, so the button is enough to take them back.
    it 'closes the share page and its photo at once' do
      shared = log_catch('snook')
      attach_screened_photo(shared)
      link = catch_share_path(CatchShare.token_for(shared))
      visitor = open_session
      statuses = -> { [link, "#{link}/photo"].map { |path| visitor.get(path) } }
      expect(statuses.call).to eq([200, 200])
      sign_in angler

      patch shared_catch_path(shared), as: :turbo_stream

      expect(statuses.call).to eq([404, 404])
      # The angler, too.
      get link
      expect(response).to have_http_status(:not_found)
    end

    it 'hands on its trophy' do
      fish = create(:fish, name: 'snook')
      best = create(:catch, :spotless, :public, :with_photo, user: angler, fish: fish, weight: 9, length: 30)
      next_best = create(:catch, :spotless, :public, :with_photo, user: other, fish: fish, weight: 5, length: 20)
      expect(Trophy.where(fish: fish).pluck(:catch_id)).to eq([best.id, best.id])
      sign_in angler

      patch shared_catch_path(best), as: :turbo_stream
      expect(Trophy.where(fish: fish).pluck(:catch_id)).to eq([next_best.id, next_best.id])
      sign_out angler

      # Nobody left to hold it: the record is gone.
      sign_in other
      patch shared_catch_path(next_best), as: :turbo_stream
      expect(Trophy.where(fish: fish)).to be_empty
    end

    it "refuses another angler's catch" do
      theirs = log_catch('snook', user: other)
      sign_in angler

      answers = [theirs.id, 0].map do |id|
        patch shared_catch_path(id), as: :turbo_stream
        expect(response).to have_http_status(:not_found)
        body = response.body
        patch shared_catch_path(id)
        expect_record_not_found
        body
      end

      expect(answers.uniq.size).to eq(1)
      expect(theirs.reload.public).to be(true)
    end

    it 'still makes a catch private with the flag off' do
      flag_off
      shared = log_catch('snook')
      sign_in angler

      patch shared_catch_path(shared), as: :turbo_stream

      expect(response.body).to include('Private now')
      expect(shared.reload.public).to be(false)
    end

    it 'goes to the logbook, not the hidden list, with the flag off' do
      flag_off
      shared = log_catch('snook')
      sign_in angler

      patch shared_catch_path(shared)

      expect(response).to redirect_to(catches_path)
      expect(response).to have_http_status(:see_other)
      expect(shared.reload.public).to be(false)
      follow_redirect!
      expect(response).to have_http_status(:ok)
      expect(flash[:alert]).to be_nil
    end
  end

  describe 'DELETE /shared_catches/note' do
    it 'remembers the dismissal on the account' do
      log_catch('snook', at: Time.utc(2026, 12, 1))
      sign_in angler
      get feed_path
      expect(response.body).to include('share-recheck-note')

      delete note_shared_catches_path, as: :turbo_stream

      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
      expect(angler.reload.share_recheck_done_at).to eq(now)
      expect(other.reload.share_recheck_done_at).to be_nil

      # Another device: a new session of the same account.
      reset!
      sign_in angler.reload
      [feed_path, catches_path].each do |path|
        get path
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('share-recheck-note')
      end
    end

    it 'sends a plain HTML dismissal back to the page it came from, or to the feed' do
      sign_in angler

      delete note_shared_catches_path, headers: { 'Referer' => catches_url }
      expect(response).to redirect_to(catches_url)
      expect(response).to have_http_status(:see_other)

      delete note_shared_catches_path
      expect(response).to redirect_to(feed_path)
    end

    it 'still remembers a dismissal with the flag off' do
      flag_off
      sign_in angler

      delete note_shared_catches_path, as: :turbo_stream

      expect(response).to have_http_status(:no_content)
      expect(angler.reload.share_recheck_done_at).to eq(now)
    end
  end

  it 'sends signed-out visitors to sign in' do
    shared = log_catch('snook')

    get shared_catches_path
    expect(response).to redirect_to(new_user_session_path)
    patch shared_catch_path(shared)
    expect(response).to redirect_to(new_user_session_path)
    delete note_shared_catches_path
    expect(response).to redirect_to(new_user_session_path)
    expect(shared.reload.public).to be(true)
  end
end
