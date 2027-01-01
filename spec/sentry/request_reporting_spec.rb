# frozen_string_literal: true

require 'rails_helper'

# What Sentry receives when a request fails, and what it must never receive.
# The SDK runs for real here (see spec/support/sentry_capture.rb); only the
# network transport is replaced.
RSpec.describe 'Sentry reporting for requests', :sentry_capture, type: :request do
  let(:admin) { create(:user, :admin, email: 'angler.admin@example.com') }
  let(:client_ip) { '203.0.113.77' }
  let(:forwarded_ip) { '198.51.100.23' }
  let(:headers) do
    {
      'HTTP_REFERER' => 'https://other.example/the-page-before?lat=27.951234&lng=-82.456789',
      'REMOTE_ADDR' => client_ip,
      'HTTP_X_FORWARDED_FOR' => forwarded_ip,
      'HTTP_AUTHORIZATION' => 'Bearer do-not-send-this-token',
      'HTTP_USER_AGENT' => 'SpecBrowser/1.0'
    }
  end
  let(:secrets) do
    ['27.951234', '-82.456789', admin.email, client_ip, forwarded_ip, 'do-not-send-this-token', session_cookie]
  end

  def session_cookie
    cookies.to_hash.values.max_by(&:length)
  end

  def fail_request
    sign_in admin
    get '/', headers: headers # establishes the session cookie the failing request then carries
    expect { get '/admin/sentry_test?lat=27.951234&lng=-82.456789', headers: headers }
      .to raise_error(RuntimeError, 'This is a test error for Sentry.')
  end

  describe 'an exception raised in a controller' do
    before { fail_request }

    let(:event) { sent(sentry_error_events.sole) }

    it 'is captured exactly once' do
      expect(sentry_error_events.size).to eq(1)
    end

    it 'carries the exception, the controller action and the unhandled mechanism' do
      exception = event['exception']['values'].last

      expect(exception).to include('type' => 'RuntimeError',
                                   'value' => a_string_including('This is a test error for Sentry.'))
      expect(exception['mechanism']).to include('handled' => false)
      expect(exception['stacktrace']['frames']).not_to be_empty
      expect(event['transaction']).to eq('Admin::SentryTestsController#show')
      expect(event['level']).to eq('error')
    end

    it 'is tagged with the request id and nothing else' do
      expect(event['tags'].keys).to eq(['request_id'])
      expect(event['tags']['request_id']).to eq(response.headers['X-Request-Id']).or be_present
    end

    it 'reports the environment, the SDK and the release fields' do
      expect(event['environment']).to eq('test')
      expect(event['sdk']).to eq('name' => 'sentry.ruby.rails', 'version' => Sentry::VERSION)
      expect(event['platform']).to eq('ruby')
    end

    it 'attaches no user, even though one is signed in' do
      expect(event['user']).to eq({})
    end

    it 'sends the request URL without its query string and no body, query or cookies' do
      request = event['request']

      expect(request['url']).to eq('http://www.example.com/admin/sentry_test')
      expect(request.keys).to match_array(%w[method url cookies headers env])
      expect(request['cookies']).to eq({})
    end

    it 'masks the Cookie, Authorization and forwarding headers and the remote address' do
      request = event['request']

      expect(request['headers'].slice('Cookie', 'Authorization', 'X-Forwarded-For').values).to all(eq('[Filtered]'))
      expect(request['env']['REMOTE_ADDR']).to eq('[Filtered]')
      expect(request['env'].keys).to match_array(%w[SERVER_NAME SERVER_PORT REMOTE_ADDR])
    end

    it 'sends only this fixed set of request headers' do
      expect(event['request']['headers'].keys).to match_array(
        %w[Host Accept User-Agent X-Forwarded-For Authorization Cookie X-Request-Id]
      )
    end

    it 'sends no Referer' do
      expect(event['request']['headers']).not_to have_key('Referer')
      expect(event['request']['headers']).to include('User-Agent' => 'SpecBrowser/1.0')
      ['the-page-before', 'other.example'].each { |part| expect(everything_sent).not_to include(part) }
    end

    it 'contains none of the coordinates, the email, the IPs, the token or the session cookie anywhere' do
      expect(session_cookie.to_s.length).to be > 20
      secrets.each { |secret| expect(everything_sent).not_to include(secret) }
    end

    it 'adds no extra data and no local variables' do
      expect(event['extra']).to eq({})
      expect(event['exception']['values'].flat_map { |v| v['stacktrace']['frames'] }).to all(satisfy { |f|
        !f.key?('vars')
      })
    end
  end

  describe 'breadcrumbs' do
    before { fail_request }

    let(:crumbs) { sent(sentry_error_events.sole)['breadcrumbs']['values'] }

    it 'records the controller action without its path or parameters' do
      controller_crumbs = crumbs.select { |c| c['category'].end_with?('.action_controller') }

      expect(controller_crumbs).not_to be_empty
      controller_crumbs.each do |crumb|
        expect(crumb['data'].keys - %w[controller action format method status view_runtime db_runtime filter])
          .to be_empty
      end
    end

    it 'records cache activity without the cache key' do
      Rails.cache.fetch("geocode:#{admin.email}") { 1 }
      Sentry.capture_message('after a cache read')
      cache_crumbs = sent(sentry_error_events.last)['breadcrumbs']['values'].select do |c|
        c['category'].start_with?('cache_')
      end

      expect(cache_crumbs).not_to be_empty
      expect(cache_crumbs).to all(satisfy { |c| !c['data'].key?('key') })
    end
  end

  describe 'a failing form post' do
    it 'sends neither the posted password nor the posted email' do
      allow_any_instance_of(Users::SessionsController).to receive(:create).and_raise(ArgumentError, 'boom in create')

      expect do
        post '/users/sign_in?near_lat=27.951234',
             params: { user: { email: admin.email, password: 'hunter2-super-secret' } }, headers: headers
      end.to raise_error(ArgumentError)

      expect(sentry_error_events.size).to eq(1)
      expect(sent(sentry_error_events.sole)['request']).not_to have_key('data')
      [admin.email, 'hunter2-super-secret', '27.951234', client_ip].each do |secret|
        expect(everything_sent).not_to include(secret)
      end
    end
  end

  # S2F-205: the UUID a phone gives a catch. With tracing on, so the SQL spans
  # of the lock, both checks, the save and the record are searched too.
  describe 'a failing save or undo of a catch the phone named', sentry_traces: 1.0 do
    let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }
    let(:json) { headers.merge('Accept' => 'application/json') }
    let(:named) do
      { client_uuid: uuid, angler_id: admin.id, spot_id: create(:spot, users: [admin]).id, fish_id: create(:fish).id }
    end

    it 'an error while saving or undoing a named catch carries no client_uuid', :aggregate_failures do
      sign_in admin
      get '/', headers: headers # the session cookie the failing requests then carry
      allow(WantToTry).to receive(:clear_for_catch!).and_raise(ArgumentError, 'boom after the save')
      expect { post bite_catches_path, params: named, headers: json }.to raise_error(ArgumentError)

      allow_any_instance_of(BiteModeController).to receive(:answer_with_tally).and_raise(ArgumentError, 'boom')
      # The undo that deletes the catch, then the one that finds nothing.
      2.times do
        expect { delete bite_last_catches_path, params: named, headers: json }.to raise_error(ArgumentError)
      end
      # The resend of a deleted catch.
      expect { post bite_catches_path, params: named, headers: json }.to raise_error(ArgumentError)

      expect(DeletedCatchUuid.sole.client_uuid).to eq(uuid)
      expect([sentry_error_events.size, sentry_transactions.size]).to eq([4, 5])
      expect(everything_sent).to include('BiteModeController', 'pg_advisory_xact_lock', 'INTO \\"deleted_catch_uuids')
      [uuid, uuid.delete('-')].each { |spelling| expect(everything_sent.downcase).not_to include(spelling) }
    end
  end

  # S2F-230: the zone hints at where an angler is. With tracing on, so the SQL
  # spans of the save are searched too.
  describe 'a failing save of a catch with a time zone', sentry_traces: 1.0 do
    it 'the zone never reaches Sentry', :aggregate_failures do
      sign_in admin
      get '/', headers: headers # the session cookie the failing request then carries
      allow(WantToTry).to receive(:clear_for_catch!).and_raise(ArgumentError, 'boom after the save')
      fields = { fish_id: create(:fish).id, caught_at: 1.day.ago.strftime('%Y-%m-%dT%H:%M'),
                 caught_at_zone: 'America/Los_Angeles' }

      expect { post '/catches', params: { catch: fields }, headers: headers }.to raise_error(ArgumentError)

      expect(sentry_error_events.size).to eq(1)
      expect(everything_sent).to include('CatchesController', 'INTO \\"catches\\"')
      expect(everything_sent).not_to match(/Los_Angeles/i)
    end
  end

  describe 'with tracing on', sentry_traces: 1.0 do
    it 'sends one transaction per request, named after the controller action' do
      get '/users/sign_in', headers: headers

      transaction = sent(sentry_transactions.sole)
      expect(transaction['transaction']).to eq('Users::SessionsController#new')
      expect(transaction['spans'].pluck('op')).to include(
        'view.process_action.action_controller', 'template.render_template.action_view'
      )
      expect(sentry_error_events).to be_empty
    end

    it 'keeps query strings, coordinates, IPs and parameters out of transactions' do
      fail_request
      get '/users/sign_in?lat=27.951234&lng=-82.456789', headers: headers

      expect(sentry_transactions.size).to be >= 3
      secrets.each { |secret| expect(everything_sent).not_to include(secret) }
      controller_spans = sentry_transactions.flat_map { |t| sent(t)['spans'] }
                                            .select { |s| s['op'] == 'view.process_action.action_controller' }
      expect(controller_spans).not_to be_empty
      expect(controller_spans.map { |s| s['data']['params'] }).to all(eq({}))
      expect(controller_spans.map { |s| s['data']['path'] }).to all(satisfy { |path| path.exclude?('?') })
    end

    # config/initializers/sentry.rb strips query strings from span[:data][:path].
    it 'gives the before_send_transaction hook spans shaped the way it reads them' do
      get '/users/sign_in', headers: headers

      span = sentry_transactions.sole.spans.find { |s| s[:op] == 'view.process_action.action_controller' }
      expect(span).to be_a(Hash)
      expect(span[:data]).to include(path: '/users/sign_in')
    end

    # In production the throttle counters are cache writes on every sign-in
    # attempt, keyed by client IP and by the email that was tried.
    it 'records the throttle counters as cache spans without their keys' do
      original = Rack::Attack.cache.store
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
      post '/users/sign_in', params: { user: { email: admin.email, password: 'wrong-password' } }, headers: headers

      spans = sentry_transactions.flat_map { |t| sent(t)['spans'] }.select { |s| s['op'].start_with?('cache.') }
      expect(spans.size).to be >= 2
      expect(spans.map { |s| s['data'].keys }).to all(eq(['cache.hit']))
      [admin.email, client_ip, forwarded_ip].each { |secret| expect(everything_sent).not_to include(secret) }
    ensure
      Rack::Attack.cache.store = original
    end

    it 'keeps a failed sign-in (email, password, query string) out of the transaction' do
      post '/users/sign_in?near_lat=27.951234&near_lng=-82.456789',
           params: { user: { email: admin.email, password: 'wrong-password' } }, headers: headers

      expect(flash[:alert]).to include('Invalid')
      expect(sentry_transactions.size).to eq(1)
      ['27.951234', '-82.456789', admin.email, 'wrong-password', client_ip].each do |secret|
        expect(everything_sent).not_to include(secret)
      end
    end

    it 'still traces 404 and redirect responses (trace_ignore_status_codes is empty)' do
      get '/no-such-page', headers: headers
      get '/admin/sentry_test' # signed out: redirected to sign in

      expect(response).to have_http_status(:found)
      statuses = sentry_transactions.map { |t| sent(t).dig('contexts', 'trace', 'data', 'http.response.status_code') }
      expect(statuses).to eq([404, 302])
      expect(sentry_error_events).to be_empty
    end

    it 'sends no error event when a signed-in non-admin tries the Sentry test endpoint, old or new address' do
      sign_in create(:user)

      expect { get '/sentry_test?lat=27.951234', headers: headers }.not_to raise_error
      expect(response).to have_http_status(:moved_permanently)
      expect { follow_redirect!(headers: headers) }.not_to raise_error
      expect(response).to redirect_to(root_path)

      transactions = sentry_transactions.map { |t| sent(t)['transaction'] }
      expect(transactions).to include('Admin::SentryTestsController#show')
      expect(sentry_error_events).to be_empty
    end

    # redirect_back_or_to answers with the previous page's address. Only a page
    # of our own host is used; any other falls back to the default page.
    it "keeps the previous page's address out of a transaction that redirects back", :aggregate_failures do
      target = create(:user)
      sign_in admin
      previous_page = 'http://www.example.com/the-page-before?lat=27.951234&lng=-82.456789'
      post follow_profile_path(target), headers: headers.merge('HTTP_REFERER' => previous_page)

      expect(response).to redirect_to(previous_page)
      transaction = sent(sentry_transactions.sole)
      expect(transaction['transaction']).to eq('FollowsController#create')
      expect(transaction['request']['headers']).not_to have_key('Referer')
      redirects = transaction['breadcrumbs']['values'].select { |c| c['category'] == 'redirect_to.action_controller' }
      expect(redirects.pluck('data')).to eq([{ 'status' => 302 }])
      ['the-page-before', '27.951234', '-82.456789'].each { |part| expect(everything_sent).not_to include(part) }
    end

    it 'sends events and transactions only: no logs, metrics or sessions' do
      fail_request
      Sentry.get_current_client.flush

      types = sentry_envelopes.flat_map { |envelope| envelope.items.map { |item| item.headers[:type] } }
      expect(types.uniq - %w[event transaction client_report]).to be_empty
      expect(sentry_logs).to be_empty
      expect(sentry_metrics).to be_empty
    end
  end

  describe 'with tracing off', sentry_traces: 0.0 do
    it 'sends no transaction, and still sends the error' do
      fail_request

      expect(sentry_transactions).to be_empty
      expect(sentry_error_events.size).to eq(1)
    end
  end

  # Code that rescues an error and hands it to Rails.error mid-request. Rails
  # adds the controller it is running to the report's context.
  describe 'an error handled inside a request and reported through Rails.error' do
    before do
      sign_in admin
      get '/', headers: headers
      report = lambda do |*|
        Rails.error.report(KeyError.new('handled mid-request'), handled: true,
                                                                context: { email: admin.email, lat: 27.951234 })
      end
      ActiveSupport::Notifications.subscribed(report, 'start_processing.action_controller') do
        get '/feed?lat=27.951234&lng=-82.456789', headers: headers
      end
    end

    let(:event) { sent(sentry_error_events.sole) }

    it 'does not fail the request and is sent once, as handled' do
      expect(response).to have_http_status(:ok)
      expect(event['exception']['values'].last).to include('type' => 'KeyError')
      expect(event['exception']['values'].last['mechanism']).to include('handled' => true)
    end

    it 'names the controller and filters what the caller put in the context' do
      expect(event['contexts']['rails.error'])
        .to eq('controller' => 'FeedController', 'email' => '[Filtered]', 'lat' => '[Filtered]')
    end

    it 'contains none of the coordinates, the email, the IPs, the token or the session cookie anywhere' do
      expect(session_cookie.to_s.length).to be > 20
      secrets.each { |secret| expect(everything_sent).not_to include(secret) }
      expect(event['request']['url']).to eq('http://www.example.com/feed')
      expect(event['user']).to eq({})
    end
  end

  # S2F-175: the token in /c/<token> opens the catch for whoever holds it.
  describe 'a shared catch link', sentry_traces: 1.0 do
    include_context 'at the start of a throttle window'

    let(:token) do
      record = create(:catch, :public, spot: nil)
      attach_screened_photo(record)
      CatchShare.token_for(record)
    end
    let(:transactions) { sentry_transactions.map { |transaction| sent(transaction)['transaction'] } }

    # Each half of the token by itself, in the events and in the envelopes that
    # carry them (their headers name the transaction too).
    def expect_no_token
      headers = JSON.generate(sentry_envelopes.map(&:headers))
      token.split('--').each do |part|
        expect(everything_sent).not_to include(part)
        expect(headers).not_to include(part)
      end
    end

    it 'sends no shared catch token in a trace, page or photo, at any spelling', :aggregate_failures do
      pages = ["/c/#{token}", "/c/#{token}/", "/c/#{token}.html", "/c/#{token.sub('--', '%2D%2D')}",
               "http://www.example.com//c//#{token}"]
      photos = ["/c/#{token}/photo", "/c/#{token}/photo.jpg", "/c/#{token}/photo/", "/c/#{token}//photo"]
      (pages + photos).each do |path|
        expect(CatchShare.link?(path)).to be(true), path
        get path, headers: headers
        expect(response).to have_http_status(:ok), path
      end

      expect(transactions).to eq((['CatchSharesController#show'] * pages.size) +
                                 (['CatchSharesController#photo'] * photos.size))
      expect_no_token
    end

    it 'sends no shared catch token with an error, page or photo', :aggregate_failures do
      token
      allow(CatchShare).to receive(:find!) do |given, **|
        raise ArgumentError, "cannot open http://www.example.com/c/#{given}/photo, nor /s/#{given}"
      end
      ["/c/#{token}", "/c/#{token}/photo"].each do |path|
        expect { get path, headers: headers }.to raise_error(ArgumentError)
      end

      actions = %w[CatchSharesController#show CatchSharesController#photo]
      expect(sentry_error_events.map { |event| sent(event)['transaction'] }).to eq(actions)
      expect(sentry_error_events.map { |event| sent(event)['exception']['values'].last['value'] })
        .to all(start_with('cannot open http://www.example.com/c/[Filtered] nor /s/[Filtered]'))
      expect(transactions).to eq(actions)
      expect_no_token
    end

    # Sentry names a request by its raw path until a controller runs.
    it 'sends no shared catch token when the request is throttled or matches no route', :aggregate_failures do
      original = Rack::Attack.cache.store
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
      ["/c/#{token}/more", "/%63/#{token}", "/c%252F#{token}", "/#{token}"].each do |path|
        get path, headers: headers
        expect(response).to have_http_status(:not_found), path
      end
      119.times { get '/c/guess', headers: headers }
      ["/c/#{token}", "/c/#{token}/photo"].each do |path|
        get path, headers: headers
        expect(response).to have_http_status(:too_many_requests)
      end

      expect(transactions.first(4)).to eq(%w[/c/[Filtered] /%63/[Filtered] /[Filtered] /[Filtered]])
      expect(transactions.last(2)).to all(eq('/c/[Filtered]'))
      expect_no_token
    ensure
      Rack::Attack.cache.store = original
    end

    # S2F-177: text the app sends itself, not only what a request carries.
    it 'sends no shared catch token in a message, tag or extra', :aggregate_failures do
      address = "http://www.example.com/c/#{token}/photo"
      Sentry.capture_message("cannot open #{address} nor /s/#{token}",
                             tags: { page: address, queue: 'default' },
                             extra: { count: 3, to: { 'urls' => [address, "/#{token.sub('--', '%2D%2D')}"] } })
      Sentry.capture_message('3 photos wait', tags: { queue: 'default' }, extra: { count: 3, ids: [1, 2] })

      with_token, without = sentry_error_events.map { |event| sent(event) }
      expect(with_token).to include(
        'message' => 'cannot open http://www.example.com/c/[Filtered] nor /s/[Filtered]',
        'tags' => { 'page' => 'http://www.example.com/c/[Filtered]', 'queue' => 'default' },
        'extra' => { 'count' => 3, 'to' => { 'urls' => %w[http://www.example.com/c/[Filtered] /[Filtered]] } }
      )
      expect(without).to include('message' => '3 photos wait', 'tags' => { 'queue' => 'default' },
                                 'extra' => { 'count' => 3, 'ids' => [1, 2] })
      expect_no_token
    end

    # A client chooses its request id, so it can send a token as one.
    it 'sends no shared catch token in a request header', :aggregate_failures do
      token
      allow(CatchShare).to receive(:find!).and_raise(ArgumentError, 'boom')
      sent_headers = headers.merge('HTTP_X_REQUEST_ID' => token, 'HTTP_X_PAGE' => "/c/#{token}/photo")
      expect { get '/c/guess', headers: sent_headers }.to raise_error(ArgumentError)

      [sentry_error_events.sole, sentry_transactions.sole].each do |event|
        expect(sent(event)['request']['headers'])
          .to include('X-Request-Id' => '[Filtered]', 'X-Page' => '/c/[Filtered]', 'User-Agent' => 'SpecBrowser/1.0')
      end
      expect_no_token
    end

    it 'still sends an event whose request has no headers' do
      event = Sentry::ErrorEvent.new(configuration: Sentry.configuration)
      event.rack_env = Rack::MockRequest.env_for('/spots')
      event.request.headers = nil

      expect(Sentry.configuration.before_send.call(event, {})).to be(event)
      expect(event.request.headers).to be_nil
    end
  end

  describe 'errors Rails turns into a response' do
    it 'does not report a missing page or a missing record' do
      get '/no-such-page'
      sign_in admin
      get '/spots/999999999'

      expect(sentry_error_events).to be_empty
    end
  end
end
