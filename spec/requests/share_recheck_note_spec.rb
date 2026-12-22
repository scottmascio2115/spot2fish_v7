# frozen_string_literal: true

require 'rails_helper'

# The note asking anglers to check which catches they share (S2F-172), above
# the "All" feed and the first page of the logbook. Who is due: ShareRecheck.
RSpec.describe 'Share re-check note', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:fixed_at) { Time.utc(2026, 12, 22, 11, 0) }
  let(:now) { Time.utc(2027, 1, 5, 12) }
  let(:angler) { create(:user, created_at: fixed_at - 90.days) }
  let(:native_ua) { 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

  around { |example| travel_to(now) { example.run } }

  def share_catch(user = angler, at: fixed_at - 10.days, **attrs)
    create(:catch, :spotless, :public, user: user, created_at: at, caught_at: at, **attrs)
  end

  def note = response.parsed_body.at_css('#share-recheck-note')

  def flag(on:)
    allow(FeatureFlag).to receive(:enabled?).and_call_original
    allow(FeatureFlag).to receive(:enabled?).with(:share_recheck_note, anything).and_return(on)
  end

  # The statements only the note can send: its lookup and its write.
  def recheck_sql(path)
    sql_queries(cached: true) { get path }.grep(
      /UPDATE "users" SET "share_recheck_done_at"|SELECT 1 AS one FROM "catches".*"catches"\."created_at" </
    )
  end

  it 'shows the note with its exact text' do
    share_catch
    sign_in angler

    get feed_path

    expect(response).to have_http_status(:ok)
    expect(note.name).to eq('section')
    expect(note['class']).to eq('m3-next-step')
    title = note.at_css("##{note['aria-labelledby']}")
    expect(title.text).to eq('Please check which catches you share')
    expect(note.at_css('.m3-next-step__icon').text).to eq('info')
    expect(note.at_css('.m3-next-step__text').text).to eq(
      'Until December 22, 2026, unticking "Share this catch with your crew" on a catch you had shared didn\'t work. ' \
      'We said the catch was updated, but other anglers could still see it. That was our bug. ' \
      'It\'s fixed, but we can\'t tell which catches it affected, so please check yours. We\'re sorry.'
    )

    check = note.css('a')
    expect(check.map { |link| [link.text.squish, link['href'], link['class']] })
      .to eq([['Check my shared catches', shared_catches_path, 'm3-btn m3-btn--filled']])
    dismiss = note.css('button')
    expect(dismiss.map { |button| [button.text.squish, button['class']] }).to eq([['Dismiss', 'm3-btn m3-btn--tonal']])
    form = note.at_css('form')
    expect(form['action']).to eq(note_shared_catches_path)
    expect(form.at_css('input[name="_method"]')['value']).to eq('delete')
    expect(form['data-action']).to eq('turbo:submit-end->dismissible#close')
    expect(note['data-controller']).to eq('dismissible')
    expect(note['data-dismissible-focus-target-value']).to eq('#feed_items')
    expect(response.parsed_body.css('#feed_items').size).to eq(1)
  end

  it 'shows it in the logbook, above the list' do
    share_catch
    sign_in angler

    get catches_path

    expect(note.at_css('.m3-next-step__title').text).to eq('Please check which catches you share')
    expect(note['data-dismissible-focus-target-value']).to eq('#catches')
    expect(response.parsed_body.css('#catches').size).to eq(1)
    expect(response.body.index('id="share-recheck-note"')).to be < response.body.index('id="catches"')
  end

  it 'shows it to the iOS app' do
    share_catch
    sign_in angler

    [feed_path, catches_path].each do |path|
      get path, headers: { 'User-Agent' => native_ua }

      expect(response.body).to include('hotwire-native')
      expect(note).to be_present
    end
  end

  it 'sits above the welcome-back card, which it leaves unchanged' do
    share_catch(at: now - 60.days)
    sign_in angler

    get feed_path

    expect(note).to be_present
    expect(response.body.index('id="share-recheck-note"')).to be < response.body.index('id="welcome-back-card"')
    expect(angler.reload.welcome_back_seen_at).to eq(now)
  end

  it 'keeps it on the next load, until no old catch is shared' do
    old = share_catch
    share_catch(at: fixed_at + 1.day)
    sign_in angler

    [feed_path, feed_path, catches_path, catches_path, root_path].each do |path|
      get path
      expect(note).to be_present, "no note on #{path}"
    end
    expect(angler.reload.share_recheck_done_at).to be_nil

    old.update!(public: false)
    [feed_path, catches_path].each do |path|
      get path
      expect(note).to be_nil
    end
  end

  it 'leaves it out of filtered and paged requests' do
    share_catch
    create_list(:catch, 20, :spotless, user: angler)
    sign_in angler

    paths = (FeedController::FEED_TYPES - ['all']).map { |type| feed_path(type: type) }
    paths += [feed_path(page: 2, seed: 7), catches_path(page: 2)]
    paths.each do |path|
      expect(recheck_sql(path)).to be_empty
      expect(response).to have_http_status(:ok)
      expect(note).to be_nil, "note on #{path}"
    end

    get feed_path(page: 1, seed: 7), as: :turbo_stream
    expect(response.media_type).to eq('text/vnd.turbo-stream.html')
    expect(response.body).not_to include('share-recheck-note')

    get catches_path, headers: { 'Turbo-Frame' => 'catches' }
    expect(response).to have_http_status(:ok)
    expect(note).to be_nil

    get feed_path
    expect(note).to be_present
  end

  it 'leaves the composed feed and its pagination untouched' do
    share_catch
    create_list(:post, 25, user: angler)
    sign_in angler

    feed = lambda do
      get feed_path(seed: 4242, at: now.to_i)
      [response.parsed_body.css('#feed_items [id]').pluck('id'),
       response.body[/data-infinite-scroll-url-value="([^"]*)"/, 1]]
    end
    with_note = feed.call
    expect(note).to be_present
    flag(on: false)

    expect(feed.call).to eq(with_note)
    expect(note).to be_nil
    expect(with_note.first).not_to be_empty
    expect(CGI.unescapeHTML(with_note.last)).to include('page=2', 'seed=4242', "at=#{now.to_i}")
  end

  it 'names no spot, place or coordinate' do
    spot = create(:spot, users: [angler], name: 'Honey Hole Flats', lat: 27.123456, long: -82.654321, city: 'Crewville')
    create(:catch, :public, user: angler, spot: spot, created_at: fixed_at - 10.days)
    sign_in angler

    get catches_path

    expect(note).to be_present
    ['Honey Hole Flats', 'Crewville', '27.12', '82.65'].each { |leak| expect(note.to_html).not_to include(leak) }
  end

  it 'adds no query for an account created after the fix' do
    newcomer = create(:user, created_at: fixed_at + 1.day)
    share_catch(newcomer, at: fixed_at + 2.days)
    sign_in newcomer

    [feed_path(seed: 9, at: now.to_i), catches_path].each do |path|
      get path # warm-up
      flag(on: false)
      without = count_queries(cached: true) { get path }
      flag(on: true)

      expect(count_queries(cached: true) { get path }).to eq(without)
      expect(note).to be_nil
    end
    expect(newcomer.reload.share_recheck_done_at).to be_nil
  end

  it 'looks once for an older account with nothing shared, then never again' do
    [feed_path, catches_path].each do |first|
      older = create(:user, created_at: fixed_at - 90.days)
      create(:catch, :spotless, user: older, created_at: fixed_at - 10.days)
      sign_in older

      expect(recheck_sql(first)).to contain_exactly(/\ASELECT 1 AS one/, /\AUPDATE "users"/)
      expect(note).to be_nil
      expect(older.reload.share_recheck_done_at).to eq(now)

      [feed_path, catches_path].each { |path| expect(recheck_sql(path)).to be_empty }
      sign_out older
    end
  end

  it 'adds no query after a dismissal' do
    share_catch
    angler.update_column(:share_recheck_done_at, now - 1.day)
    sign_in angler

    [feed_path, catches_path].each do |path|
      expect(recheck_sql(path)).to be_empty
      expect(note).to be_nil
    end
  end

  it 'does nothing with the flag off' do
    flag(on: false)
    allow(ShareRecheck).to receive(:new).and_call_original
    share_catch
    sign_in angler

    [feed_path, catches_path].each do |path|
      get path
      expect(response).to have_http_status(:ok)
      expect(note).to be_nil
    end
    expect(ShareRecheck).not_to have_received(:new)
    expect(FeatureFlag).to have_received(:enabled?).with(:share_recheck_note, angler).twice
    expect(angler.reload.share_recheck_done_at).to be_nil

    # The same angler with the flag on: shown (the cases above were not ineligible).
    flag(on: true)
    get feed_path
    expect(note).to be_present
  end
end
