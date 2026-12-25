# frozen_string_literal: true

require 'rails_helper'

# The page behind a shared catch link (S2F-160): open to anyone, so everything
# it shows, and every reason it must stop working, is pinned here.
RSpec.describe 'Shared catch page', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| freeze_time { example.run } }

  # Ids far above anything a page prints by chance.
  let(:angler) { create(:user, id: 910_000_001, display_name: 'Dan', email: 'danforth.hidden@example.com') }
  let(:walleye) { create(:fish, name: 'Walleye') }
  let(:spot) do
    create(:spot, :public, id: 920_000_001, users: [angler], name: 'Honeyhole', text: 'SPOT-NOTES',
                           city: 'Duluth', state: 'Minnesota', address: '12 Secret Lane',
                           location: 'FREE-TEXT-LOCATION', lat: 46.781234, long: -92.106789)
  end
  let(:shared_catch) do
    create(:catch, :public, id: 930_000_001, user: angler, fish: walleye, spot: spot, length: 24.0, weight: 5.5,
                            caught_at: Time.zone.local(2026, 6, 3, 5, 47), notes: 'CATCH-NOTES',
                            bait_used: 'SECRET-BAIT', weather_conditions: 'FOGGY-DAWN')
  end
  let(:link) { catch_share_path(shared_catch.signed_id(purpose: :catch_share)) }
  let(:page_text) { response.parsed_body.at_css('main').text.squish }

  def meta(name)
    response.parsed_body.at_css("meta[property='#{name}'], meta[name='#{name}']")['content']
  end

  # The page for `path`, with the address it was asked for taken out.
  def anonymous_body(path)
    get path
    response.body.gsub(path, '/c/TOKEN')
  end

  # The same page, byte for byte, as a token nobody ever made: nothing says
  # which rule closed the link, or that there was a catch.
  def expect_dead_link(path = link)
    never_a_link = anonymous_body('/c/never-a-link')
    expect(response.parsed_body.at_css('h1').text).to eq('We couldn’t find that page')

    expect(anonymous_body(path)).to eq(never_a_link)
    expect(response).to have_http_status(:not_found)
  end

  def expect_open_link
    get link

    expect(response).to have_http_status(:ok)
    expect(page_text).to include('Walleye')
  end

  # CatchShare.link? must not miss an address that opens this page (S2F-167).
  it 'opens at every spelling of the address that CatchShare.link? knows' do
    attach_screened_photo(shared_catch)
    token = CatchShare.token_for(shared_catch)
    encoded = token.each_byte.map { |byte| format('%%%02X', byte) }.join
    ["/c/#{token}", "/c/#{token}/", "/c/#{token}.html", "//c/#{token}", "/c//#{token}", "/c/#{encoded}",
     "/c/#{token}/photo", "/c/#{token}/photo/", "/c/#{token}/photo.jpg", "//c//#{token}//photo",
     "/c/#{encoded}/photo"].each do |path|
      get "http://www.example.com#{path}"
      expect(response).to have_http_status(:ok), path
      expect(CatchShare.link?("http://www.example.com#{path}")).to be(true), path
    end
  end

  describe 'what it shows' do
    it 'links its own stylesheet, on the web and in the app, and its 404 does not' do
      [{}, { 'User-Agent' => 'Turbo Native iOS' }].each do |headers|
        get link, headers: headers
        sheets = response.parsed_body.css('head link[rel=stylesheet]')
        expect(sheets.pluck('href')).to match([%r{/application-}, %r{/catch_share-}])
        expect(sheets.pluck('data-turbo-track')).to eq(%w[reload dynamic])
      end

      get '/c/never-a-link'
      expect(response.parsed_body.css('link[rel=stylesheet]').pluck('href')).to match([%r{/application-}])
      expect(Rails.application.assets['application.css'].to_s).not_to include('.m3-catch-share')
    end

    it 'shows a public catch to a signed-out visitor' do
      get link

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/html')
      expect(response.parsed_body.css('h1').map { |h| h.text.strip }).to eq(['Walleye'])
      expect(page_text).to include('24 in', '5.5 lb', 'Jun 3, 2026', 'Dan', 'Duluth, Minnesota')
      buttons = response.parsed_body.css('main a')
      expect(buttons.map { |a| [a.text.strip, a['href']] })
        .to eq([['Log your own catches on Spot2fish', '/?ref=catch_share']])
    end

    it 'leaves out a length and weight that were not logged' do
      shared_catch.update!(length: nil, weight: nil)

      get link

      expect(page_text).to include('Walleye', 'Jun 3, 2026')
      expect(page_text).not_to match(/Length|Weight|\d (in|lb)\b/)
    end

    it 'never prints the email-derived name' do
      angler.update_columns(display_name: nil)

      get link

      expect(page_text).to include('A Spot2fish angler')
      expect(meta('og:title')).to eq('24 in walleye, caught by a Spot2fish angler')
      expect(response.body).not_to match(/danforth/i)
    end

    it 'prints no notes, bait, weather or ids' do
      get link

      expect(response.body).not_to include('CATCH-NOTES', 'SECRET-BAIT', 'FOGGY-DAWN', '05:47', '5:47',
                                           '910000001', '920000001', '930000001')
    end

    it 'shows no photo and no avatar' do
      shared_catch.photo.attach(io: StringIO.new('img'), filename: 'catch.png', content_type: 'image/png')

      get link

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('active_storage')
      expect(response.parsed_body.css('main img')).to be_empty
    end

    it "previews with the catch's own title and description" do
      get link

      expect([meta('og:title'), meta('twitter:title')]).to all(eq('24 in walleye, caught by Dan'))
      expect([meta('og:description'), meta('twitter:description'), meta('description')])
        .to all(eq('Caught in Duluth, Minnesota on Jun 3, 2026.'))
      expect([meta('og:image'), meta('twitter:image')]).to all(include('logo_black'))
    end

    it 'escapes a display name once, in the page and in the preview' do
      angler.update!(display_name: %q(Dan's "<b>Boat</b>"))

      get link

      expect(page_text).to include(%q(Dan's "<b>Boat</b>"))
      expect(meta('og:title')).to eq(%q(24 in walleye, caught by Dan's "<b>Boat</b>"))
      expect(response.parsed_body.at_css('title').text).not_to include('&')
    end

    it 'the preview never names a private spot' do
      spot.update!(visibility: :private_spot)

      get link

      expect(meta('og:description')).to eq('Caught at a secret spot on Jun 3, 2026.')
      expect(response.body).not_to include('Honeyhole', 'Duluth', 'Minnesota')
    end

    it 'answers with the page whatever format is asked for' do
      get "#{link}.json"
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/html')

      get "#{link}x.json"
      expect(response).to have_http_status(:not_found)
      expect(response.media_type).to eq('text/html')

      get link, as: :turbo_stream
      expect(response.media_type).to eq('text/html')
    end
  end

  describe 'the place' do
    def expect_no_spot_details
      expect(response.body).not_to include('Honeyhole', 'SPOT-NOTES', '12 Secret Lane', 'FREE-TEXT-LOCATION')
      expect(response.body).not_to match(/46\.78|92\.1|honeyhole|data-map|leaflet/)
    end

    it 'names the city and state of a listed spot' do
      get link

      expect(page_text).to include('Duluth, Minnesota')
      expect_no_spot_details
    end

    it 'says a secret spot for a private, shared, reported, deleted or missing spot' do
      hide = {
        private: -> { spot.update!(visibility: :private_spot) },
        shared: -> { spot.update!(visibility: :shared) },
        reported: -> { create(:report, reportable: spot) },
        deleted: -> { spot.update_columns(deleted_at: Time.current) },
        'owned by a smoke account': -> { spot.users << create(:user, :smoke_test) },
        'without a city and state': -> { spot.update_columns(city: nil, state: nil) },
        missing: -> { shared_catch.update!(spot: nil) }
      }
      link # made here: a record made inside the loop would be rolled back with it
      hide.each do |kind, step|
        ActiveRecord::Base.transaction(requires_new: true) do
          step.call
          get link

          expect(response).to have_http_status(:ok), kind.to_s
          expect(page_text).to include('a secret spot'), kind.to_s
          expect(response.body).not_to include('Duluth', 'Minnesota')
          expect_no_spot_details
          raise ActiveRecord::Rollback
        end
      end
    end

    it 'says the same to the owner of the private spot' do
      spot.update!(visibility: :private_spot)
      sign_in angler

      get link

      expect(page_text).to include('a secret spot')
      expect(response.body).not_to include('Duluth')
      expect_no_spot_details
    end
  end

  describe 'when the link does not work' do
    it 'answers 404 when the catch is private from the start' do
      shared_catch.update_columns(public: false)
      expect_dead_link
    end

    it 'answers 404 when the catch was turned private after sharing, for its own angler too' do
      expect_open_link
      shared_catch.update!(public: false)
      expect_dead_link

      sign_in angler
      get link
      expect(response).to have_http_status(:not_found)
    end

    it 'answers 404 when the catch has a pending report' do
      expect_open_link
      create(:report, reportable: shared_catch)
      expect_dead_link
    end

    it 'answers 404 when the catch was deleted' do
      expect_open_link
      shared_catch.destroy!
      expect_dead_link
    end

    it 'answers 404 when the angler deleted their account' do
      expect_open_link
      angler.destroy!
      expect_dead_link
    end

    it 'answers 404 when the angler is suspended from posting' do
      create_list(:post, 3, user: angler).each { |post| create(:report, reportable: post) }
      expect(angler).to be_posting_suspended
      expect_dead_link
    end

    it 'answers 404 when the angler is a smoke-test account' do
      angler.update_columns(smoke_test: true)
      expect_dead_link
    end

    it 'answers 404 when the angler is under 18' do
      angler.update!(birthdate: 18.years.ago.to_date + 1)
      expect_dead_link
    end

    it 'answers 404 when the flag is off for the angler' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:catch_share_link, angler).and_return(false)
      expect_dead_link
    end

    it 'answers 404 when the token is malformed, altered or signed for another purpose' do
      token = shared_catch.signed_id(purpose: :catch_share)
      ['nope', shared_catch.id.to_s, "#{token}x", token.swapcase, shared_catch.signed_id,
       shared_catch.signed_id(purpose: :other), '%00', '%FF', '%3Cscript%3E'].each do |bad|
        expect_dead_link("/c/#{bad}")
      end
    end
  end

  it 'opens for an angler with no birthdate' do
    angler.update_columns(birthdate: nil)
    expect_open_link
  end

  it 'opens for any other signed-in member' do
    sign_in create(:user)
    expect_open_link
  end

  it 'opens for a signed-out visitor while the flag is on for the angler only' do
    allow(FeatureFlag).to receive(:enabled?) { |name, user| name == :catch_share_link && user == angler }
    expect_open_link
  end

  it 'works again once public or allowed' do
    shared_catch.update!(public: false)
    expect_dead_link
    shared_catch.update!(public: true)
    expect_open_link

    create(:report, reportable: shared_catch)
    expect_dead_link
    sign_in create(:user, :admin)
    post allow_admin_reports_path, params: { reportable_type: 'Catch', reportable_id: shared_catch.id }
    reset!
    expect_open_link
  end

  # QA, S2F-160: the flag's real values, not a stub of FeatureFlag, because the
  # flag reads "on" in test when unset and "off" everywhere else.
  it "follows the flag's stage by the angler's own account, for a signed-out visitor" do
    stage = ''
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('FEATURE_CATCH_SHARE_LINK', anything) { stage }
    expect_dead_link

    stage = 'admins'
    expect_dead_link
    angler.update_columns(admin: true)
    expect_open_link

    stage = 'off'
    expect_dead_link
    angler.update_columns(admin: false)
    stage = 'on'
    expect_open_link
  end

  it 'never answers "not modified" for a page seen before the catch was turned private' do
    get link
    seen = { 'If-None-Match' => response.headers['ETag'], 'If-Modified-Since' => 1.day.from_now.httpdate }.compact
    shared_catch.update!(public: false)

    get link, headers: seen
    expect(response).to have_http_status(:not_found)
    expect(response.body).not_to include('Dan', 'Duluth')
  end

  it 'shows the same facts, and no more, in the iOS app layout' do
    angler.update_columns(display_name: nil)
    spot.update!(visibility: :private_spot)
    get link, headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

    expect(response).to have_http_status(:ok)
    expect(page_text).to include('Walleye', '24 in', 'A Spot2fish angler', 'a secret spot')
    expect(response.body).not_to match(/danforth|Honeyhole|SPOT-NOTES|Secret Lane|FREE-TEXT|Duluth|46\.78|92\.1/i)
    expect(response.body).not_to include('CATCH-NOTES', 'SECRET-BAIT', 'FOGGY-DAWN')
  end

  describe 'crawlers, caches, referrers and analytics' do
    it 'sends noindex, no-store and strict-origin on 200 and 404' do
      { link => 200, '/c/nope' => 404 }.each do |path, status|
        get path

        expect(response.status).to eq(status)
        expect(response.headers['X-Robots-Tag']).to eq('noindex, noarchive')
        expect(response.headers['Cache-Control'].split(', ')).to include('no-store')
        expect(response.headers['Cache-Control']).not_to include('public')
        expect(response.headers['Referrer-Policy']).to eq('strict-origin')
      end
    end

    describe 'in production with analytics configured' do
      before do
        allow(Rails.env).to receive(:production?).and_return(true)
        allow_any_instance_of(SeoHelper).to receive_messages(ga_measurement_id: ga_id, plausible_domain: 'example.test')
      end

      { 'Google Analytics' => 'G-TEST', 'Plausible' => nil }.each do |name, id|
        describe name do
          let(:ga_id) { id }
          let(:analytics) { /googletagmanager|gtag|plausible/ }

          it 'loads no analytics on the page' do
            get faq_path
            expect(response.body).to match(analytics)

            get link
            expect(response).to have_http_status(:ok)
            expect(response.body).not_to match(analytics)
          end

          it 'loads no analytics on the 404' do
            get '/c/nope'
            expect(response).to have_http_status(:not_found)
            expect(response.body).not_to match(analytics)
          end
        end
      end
    end

    # The landing page does load analytics, which report every later Back or
    # Forward in the same document. turbo-root makes each link from here a full
    # page load, so there is no such document (spec/javascript/turbo_runtime.test.js).
    it 'makes every link from the page and its 404 a full page load' do
      native = { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
      [link, '/c/nope'].product([{}, native]).each do |path, headers|
        get path, headers: headers
        expect(response.parsed_body.at_css('head meta[name="turbo-root"]')['content']).to eq('/c')
      end

      get faq_path
      expect(response.body).not_to include('turbo-root')
    end

    # turbo-root covers the way out; this covers the way in (S2F-167). Turbo
    # sees the tag before it changes the address, so the app page's analytics
    # are gone by the time the link's address appears.
    it 'asks Turbo for a full page load on 200 and 404' do
      native = { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }
      { link => :ok, '/c/nope' => :not_found }.to_a.product([{}, native]).each do |(path, status), headers|
        get path, headers: headers
        expect(response).to have_http_status(status)
        expect(response.parsed_body.css('head meta[name="turbo-visit-control"]').pluck('content')).to eq(['reload'])
      end

      get faq_path
      expect(response.body).not_to include('turbo-visit-control')
    end

    it 'is linked from no public page and not disallowed in robots.txt' do
      link
      [root_path, public_spots_path, public_spot_path(spot.slug), fish_page_path(walleye.slug)].each do |path|
        get path
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('"/c/', "#{root_url}c/")
      end

      rules = Rails.public_path.join('robots.txt').read.scan(/^Disallow:\s*(\S+)/).flatten
      expect(rules).not_to be_empty
      expect(rules.select { |rule| '/c/token'.start_with?(rule) }).to be_empty
    end
  end

  describe 'where a new angler came from' do
    def sign_up
      post user_registration_path, params: {
        user: { email: 'friend@example.com', password: 'password', password_confirmation: 'password',
                agreed_to_terms: '1', birthdate: '1990-01-15' }
      }
      User.find_by!(email: 'friend@example.com').signup_source
    end

    it 'a sign-up after opening the page is recorded as catch_share' do
      get link
      get root_path # the header's "Get started", with no ref

      expect(sign_up).to eq('catch_share')
    end

    it 'a dead link records nothing' do
      shared_catch.update!(public: false)
      get link

      expect(session[:signup_ref]).to be_nil
      expect(sign_up).to be_nil
    end

    it 'records nothing for a browser that asks not to be tracked' do
      get link, headers: { 'DNT' => '1' }

      expect(response).to have_http_status(:ok)
      expect(sign_up).to be_nil
    end

    it 'records nothing under Global Privacy Control' do
      get link, headers: { 'Sec-GPC' => '1' }

      expect(response).to have_http_status(:ok)
      expect(sign_up).to be_nil
    end

    it 'records nothing for a signed-in member' do
      sign_in create(:user)
      get link

      expect(response).to have_http_status(:ok)
      expect(session[:signup_ref]).to be_nil
    end
  end

  it 'keeps the token out of the logged path' do
    get link
    logged = StructuredLog.scrub_path(request.path, request.path_parameters)

    expect(logged).to eq('/c/[FILTERED]')
  end
end
