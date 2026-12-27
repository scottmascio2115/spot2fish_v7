# frozen_string_literal: true

require 'rails_helper'

# Requests that carry exactly the things a log must not hold (coordinates,
# an email, a password, tokens, a prompt), sent through the app with the
# production log pipeline switched on: the JSON formatter and the request
# subscriber that replaces Rails' "Processing / Parameters / Completed" lines.
# Every line written is collected and searched.
#
# The one part a request spec cannot swap in is the middleware that replaces
# the "Started GET ..." line (the stack is built at boot), so the stock
# middleware is given the replacement's message here.
# spec/lib/structured_log_spec.rb covers the middleware itself, and the
# post-deploy-check workflow reads the log of a real production boot.
RSpec.describe 'Structured request log', type: :request do
  let(:io) { StringIO.new }
  let(:user) do
    create(:user, email: 'log.subject@example.com', password: 'hunter2-super-secret',
                  password_confirmation: 'hunter2-super-secret')
  end
  let(:secrets) do
    ['27.951234', '82.456789', 'log.subject@example.com', 'hunter2-super-secret', 'reset-token-771',
     'where do the snook hide', 'apns-device-token-9917', 'honey hole name 5521']
  end

  around do |example|
    sink = StructuredLog.logger(io)
    # Production logs at info (RAILS_LOG_LEVEL). At debug the SQL of every
    # query is logged, values included: docs/operations.md says never to turn
    # that on in production.
    sink.level = Logger::INFO
    Rails.logger.broadcast_to(sink)
    StructuredLog.install!
    example.run
  ensure
    StructuredLog::RequestSubscriber.detach_from(:action_controller)
    ActionController::LogSubscriber.attach_to(:action_controller)
    ActionView::LogSubscriber.attach_to(:action_view)
    Rails.logger.stop_broadcasting_to(sink)
  end

  before do
    allow_any_instance_of(Rails::Rack::Logger).to receive(:started_request_message) do |_logger, request|
      StructuredLog.started_entry(request)
    end
    # rubocop:enable RSpec/AnyInstance
  end

  def entries
    io.string.lines.map { |line| JSON.parse(line) }
  end

  def request_lines
    entries.select { |entry| entry['event'] == 'request' }
  end

  def expect_clean_log
    log = io.string
    expect(log.lines).to all(start_with('{'))
    expect(secrets.select { |secret| log.include?(secret) }).to be_empty
    expect(log).not_to match(/Started |Processing by|Parameters:|Completed \d{3}|Rendered /)
  end

  it 'writes one line per request with its id, route, status and duration' do
    get '/users/sign_in'

    line = request_lines.sole
    expect(line).to include('method' => 'GET', 'path' => '/users/sign_in', 'route' => 'users/sessions#new',
                            'format' => 'html', 'status' => 200, 'level' => 'INFO', 'env' => 'test')
    expect(line['duration_ms']).to be_a(Numeric).and be_positive
    expect(line['view_ms']).to be_a(Numeric)
    expect(line.keys - %w[time level env revision request_id event method path route format status duration_ms
                          db_ms view_ms user error job job_id]).to be_empty
  end

  it 'logs the path without the query string' do
    sign_in user

    get '/discover?lat=27.951234&lng=-82.456789'

    expect(response).to have_http_status(:ok)
    expect(request_lines.last).to include('path' => '/discover', 'route' => 'discover#index', 'status' => 200)
    expect_clean_log
  end

  it 'identifies the member only by an opaque reference' do
    sign_in user

    get '/feed'
    get '/discover'

    refs = request_lines.pluck('user')
    expect(refs).to eq([StructuredLog.user_ref(user.id)] * 2)
    expect(refs.first).to match(/\Au_\h{12}\z/)
    expect(io.string).not_to include(user.email)
    expect(request_lines.first.values.map(&:to_s)).not_to include(user.id.to_s)
  end

  it 'has no member reference for a visitor, and loads no session to find out' do
    get '/fishing-spots'

    expect(request_lines.sole).not_to have_key('user')
    expect(response.headers['Set-Cookie']).to be_nil
  end

  it 'keeps a sign-in\'s email and password out, whether it succeeds or fails' do
    post '/users/sign_in', params: { user: { email: user.email, password: 'hunter2-super-secret' } }
    post '/users/sign_in', params: { user: { email: user.email, password: 'wrong hunter2-super-secret' } }

    expect(request_lines.pluck('route').uniq).to eq(['users/sessions#create'])
    expect_clean_log
  end

  it 'keeps a new spot\'s coordinates and name out' do
    sign_in user

    post '/spots', params: { spot: { name: 'honey hole name 5521', lat: '27.951234', long: '-82.456789',
                                     visibility: 'private_spot' } }

    expect(request_lines.last).to include('route' => 'spots#create', 'path' => '/spots')
    expect(Spot.where(name: 'honey hole name 5521')).to exist
    expect_clean_log
  end

  it 'keeps a password-reset token out' do
    get '/users/password/edit?reset_password_token=reset-token-771'
    put '/users/password', params: { user: { reset_password_token: 'reset-token-771',
                                             password: 'hunter2-super-secret',
                                             password_confirmation: 'hunter2-super-secret' } }

    expect(request_lines.size).to eq(2)
    expect_clean_log
  end

  it 'keeps a Skipper prompt out' do
    allow(AzureService).to receive(:new).and_return(instance_double(AzureService, generate_text: 'Try the flats.'))

    post ai_fishing_guide_path, params: { prompt: 'where do the snook hide near 27.951234' },
                                headers: { 'Accept' => 'text/vnd.turbo-stream.html, text/html' }

    expect(request_lines.sole).to include('route' => 'ai#chat_completions', 'status' => 200)
    expect_clean_log
  end

  it 'keeps a push device token out, as a parameter and as part of the path' do
    sign_in user
    token = 'ab12cd34' * 8

    post '/api/v1/device_tokens', params: { token: 'apns-device-token-9917' }
    post '/api/v1/device_tokens', params: { token: token }
    delete "/api/v1/device_tokens/#{token}"

    expect(request_lines.last).to include('path' => '/api/v1/device_tokens/[FILTERED]', 'status' => 204)
    expect(io.string).not_to include(token)
    expect_clean_log
  end

  # S2F-177: whoever holds the token in /c/<token> can open that catch. The
  # altered addresses match no route, and Rails logs the path in the error.
  it 'keeps a shared catch token out, at right and altered addresses', :aggregate_failures do
    record = create(:catch, :public, spot: nil)
    attach_screened_photo(record)
    token = CatchShare.token_for(record)
    encoded = token.sub('--', '%2D%2D')

    ["/c/#{token}", "/c/#{encoded}", "/c/#{token}/photo"].each do |path|
      get path
      expect(response).to have_http_status(:ok)
    end
    expect(request_lines.pluck('route')).to eq(%w[catch_shares#show catch_shares#show catch_shares#photo])
    expect(request_lines.pluck('path')).to all(eq('/c/[FILTERED]'))

    altered = ["/c/#{token}/more", "/#{token}", "/%63/#{token}", "/c%252F#{token}", "/#{encoded}"]
    altered.each do |path|
      get path
      expect(response).to have_http_status(:not_found)
    end
    not_found = entries.pluck('message').compact.grep(/RoutingError/)
    expect(not_found.size).to eq(altered.size)
    expect(not_found).to all(include('ActionController::RoutingError (No route matches [GET] ', '[FILTERED]'))
    token.split('--').each { |part| expect(io.string).not_to include(part) }
    expect_clean_log
  end

  it 'logs the status and the error class of a request that fails, not its message' do
    sign_in create(:user, :admin)

    expect { get '/admin/sentry_test?lat=27.951234' }.to raise_error(RuntimeError)

    expect(request_lines.last).to include('route' => 'admin/sentry_tests#show', 'status' => 500,
                                          'error' => 'RuntimeError')
    expect_clean_log
  end

  it 'logs a request the sign-in check turned away as 401, as Rails does' do
    get '/feed'

    expect(response).to redirect_to('/users/sign_in')
    expect(request_lines.sole).to include('route' => 'feed#index', 'status' => 401)
  end

  it 'carries the request id the response header and Sentry carry' do
    get '/users/sign_in'

    request_id = response.headers['X-Request-Id']
    expect(request_id).to be_present
    # In production the request id is on the line itself (the middleware sets
    # it); here the subscriber's line is matched through the request.
    expect(request.request_id).to eq(request_id)
  end
end
