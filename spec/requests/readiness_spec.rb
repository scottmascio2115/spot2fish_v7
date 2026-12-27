# frozen_string_literal: true

require 'rails_helper'

# GET /up/ready is public and read by machines: the post-deploy gate and the
# production monitor. It has to say what is broken without saying anything
# else, and it must not become a way to load the database.
RSpec.describe 'Readiness endpoint', type: :request do
  include QueueState
  include ActiveSupport::Testing::TimeHelpers

  before { Readiness.reset! }
  after { Readiness.reset! }

  describe 'GET /up/ready when everything works' do
    before { get '/up/ready' }

    it 'answers an anonymous caller with 200 and one status word per dependency' do
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/json')
      expect(response.parsed_body['status']).to eq('ok')
      expect(response.parsed_body['checks'].keys)
        .to eq(%w[database cache_redis cable_redis migrations queue_supervisor queue_backlog failed_jobs
                  recurring_tasks storage])
      expect(response.parsed_body['checks'].values).to all(be_in(%w[ok skipped]))
    end

    it 'is never cached downstream, sets no cookie and is kept out of search indexes' do
      expect(response.headers['Cache-Control']).to eq('no-store')
      expect(response.headers['X-Robots-Tag']).to eq('noindex')
      expect(response.headers['Set-Cookie']).to be_nil
      expect(Rails.public_path.join('robots.txt').read).to match(%r{^Disallow: /up$})
    end

    it 'is not behind sign-in or the terms gate' do
      expect(response).not_to be_redirect
    end
  end

  describe 'GET /up/ready when a dependency is broken' do
    before { solid_queue_active }

    it 'answers 503 with the failing names and nothing else' do
      get '/up/ready'

      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq('status' => 'degraded', 'failing' => %w[queue_supervisor])
    end

    it 'goes back to 200 once the dependency works again' do
      get '/up/ready'
      expect(response).to have_http_status(:service_unavailable)

      register_queue_processes
      Readiness.reset!
      get '/up/ready'

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['checks']).to include('queue_supervisor' => 'ok')
    end

    it 'names every failing dependency' do
      register_queue_processes(heartbeat: 1.hour.ago)
      queue_job(:ready, at: 1.hour.ago)
      (QueueHealth::FAILED_MAX + 1).times { queue_job(:failed) }

      get '/up/ready'

      expect(response.parsed_body['failing']).to eq(%w[queue_supervisor queue_backlog failed_jobs])
    end
  end

  describe 'what it gives away' do
    it 'carries no counts, ages, error text, hostnames or job names, healthy or not' do
      solid_queue_active
      register_queue_processes(heartbeat: 1.hour.ago)
      queue_job(:failed, job_class: 'UserWelcomeJob')
      allow(ActiveRecord::Base.connection_pool).to receive(:migration_context)
        .and_raise(ActiveRecord::ConnectionNotEstablished, 'could not connect to db.internal.example as app_user')

      get '/up/ready'
      degraded = response.body
      solid_queue_active(active: false)
      allow(ActiveRecord::Base.connection_pool).to receive(:migration_context).and_call_original
      Readiness.reset!
      get '/up/ready'

      [degraded, response.body].each do |body|
        expect(body).to match(/\A[a-z_":,{}\[\]]+\z/)
        expect(body).not_to match(/\d|example|UserWelcomeJob|app_user/)
      end
    end

    it 'ignores parameters and request bodies' do
      get '/up/ready', params: { check: 'storage', lat: '27.95', verbose: '1' }

      expect(response.parsed_body.keys).to eq(%w[status checks])
    end
  end

  describe 'load' do
    it 'answers repeated calls from the in-process cache without touching the database' do
      get '/up/ready'
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') { |*, payload| queries << payload[:sql] }

      10.times { get '/up/ready' }

      expect(response).to have_http_status(:ok)
      expect(queries).to be_empty
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    context 'with Rack::Attack counting' do
      around do |example|
        original = Rack::Attack.cache.store
        Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
        example.run
        Rack::Attack.cache.store = original
      end

      before { travel_to Time.zone.at((Time.current.to_i / 60) * 60) }

      it 'lets one address ask 30 times a minute, then answers 429' do
        30.times do
          get '/up/ready'
          expect(response).to have_http_status(:ok)
        end

        get '/up/ready'
        expect(response).to have_http_status(:too_many_requests)
        expect(request.env['rack.attack.matched']).to eq('readiness/ip')
      end

      it 'counts /up/ready.json and a trailing slash against the same limit' do
        30.times { get '/up/ready' }

        get '/up/ready.json'
        expect(response).to have_http_status(:too_many_requests)
        expect(request.env['rack.attack.matched']).to eq('readiness/ip')
      end

      it 'does not throttle the liveness probe or the revision endpoint' do
        31.times { get '/up/ready' }

        get '/up'
        expect(response).to have_http_status(:ok)
        get '/up/revision'
        expect(response).to have_http_status(:ok)
      end
    end
  end
end
