# frozen_string_literal: true

require 'rails_helper'

# The two Redis checks of GET /up/ready (lib/readiness.rb), against a real
# Redis and against a port nothing listens on. The rest of the readiness
# checks are in spec/lib/readiness_spec.rb; these live here because this
# directory is the one CI runs with a Redis server (runtime-smoke.yml).
RSpec.describe Readiness, :real_redis do
  before { described_class.reset! }
  after { described_class.reset! }

  def with_cable(server)
    allow(ActionCable).to receive(:server).and_return(server)
    yield
  ensure
    server.pubsub.shutdown
  end

  def checks
    described_class.reset!
    described_class.report.checks
  end

  describe 'cache_redis', :real_redis do
    it 'is ok against a Redis that answers' do
      allow(Rails).to receive(:cache).and_return(RealRedis.cache_store)

      expect(checks[:cache_redis]).to eq('ok')
    end

    it 'fails when nothing is listening' do
      allow(CacheErrorReporter).to receive(:call)
      allow(Rails).to receive(:cache).and_return(RealRedis.cache_store(RealRedis.closed_port_url))

      expect(checks[:cache_redis]).to eq('fail')
    end
  end

  describe 'cable_redis', :real_redis do
    it 'is ok against a Redis that answers' do
      with_cable(production_cable_server(RealRedis::URL)) { expect(checks[:cable_redis]).to eq('ok') }
    end

    it 'fails when nothing is listening' do
      config = ActionCable::Server::Configuration.new
      config.cable = production_cable_config(RealRedis.closed_port_url).merge(reconnect_attempts: 0)
                                                                       .with_indifferent_access
      config.logger = Logger.new(nil)

      with_cable(ActionCable::Server::Base.new(config: config)) { expect(checks[:cable_redis]).to eq('fail') }
    end
  end

  it 'answers 503 naming both when Redis is down, through the endpoint', type: :request do
    allow(CacheErrorReporter).to receive(:call)
    allow(Rails).to receive(:cache).and_return(RealRedis.cache_store(RealRedis.closed_port_url))
    config = ActionCable::Server::Configuration.new
    config.cable = production_cable_config(RealRedis.closed_port_url).merge(reconnect_attempts: 0)
                                                                     .with_indifferent_access
    config.logger = Logger.new(nil)

    with_cable(ActionCable::Server::Base.new(config: config)) do
      get '/up/ready'

      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq('status' => 'degraded', 'failing' => %w[cache_redis cable_redis])
    end
  end
end
