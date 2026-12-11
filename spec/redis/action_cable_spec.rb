# frozen_string_literal: true

require 'rails_helper'
require 'action_cable/subscription_adapter/redis'

# Action Cable's Redis adapter, configured from the production section of
# config/cable.yml, against a real Redis: the path UnfurlLinkJob's
# `broadcast_update_to` takes to reach a browser.
RSpec.describe 'Action Cable Redis adapter against a real Redis', :real_redis do
  let(:cable_config) { production_cable_config(RealRedis::URL) }
  let(:server) { production_cable_server(RealRedis::URL) }
  let(:adapter) { server.pubsub }
  let(:redis) { RealRedis.client }
  let(:received) { Queue.new }
  let(:prefixed) { 'spot2fish_clone_production:smoke_channel' }

  after { adapter.shutdown }

  def subscribe(channel = 'smoke_channel')
    subscribed = Queue.new
    adapter.subscribe(channel, ->(message) { received << message }, -> { subscribed << true })
    expect(subscribed.pop(timeout: 5)).to be(true)
  end

  def subscriber_count
    redis.pubsub('numsub', prefixed).last.to_i
  end

  it 'is the Redis adapter with the production channel prefix' do
    expect(adapter).to be_a(ActionCable::SubscriptionAdapter::Redis)
    expect(cable_config[:channel_prefix]).to eq('spot2fish_clone_production')
  end

  it 'delivers a broadcast to a subscriber' do
    subscribe

    adapter.broadcast('smoke_channel', '{"card":"link preview"}')

    expect(received.pop(timeout: 5)).to eq('{"card":"link preview"}')
  end

  it 'publishes on the prefixed channel, so a second process on the same Redis receives it' do
    subscribe

    expect(redis.publish(prefixed, 'from another dyno')).to eq(1)
    expect(received.pop(timeout: 5)).to eq('from another dyno')
  end

  it 'delivers what Turbo broadcasts for a stream (the server-wide broadcast API)' do
    stream = 'smoke_stream'
    adapter.subscribe(stream, ->(message) { received << message }, -> { received << :subscribed })
    expect(received.pop(timeout: 5)).to eq(:subscribed)

    server.broadcast(stream, { html: '<turbo-stream></turbo-stream>' })

    expect(JSON.parse(received.pop(timeout: 5))).to eq('html' => '<turbo-stream></turbo-stream>')
  end

  it 'stops delivering after unsubscribe' do
    callback = ->(message) { received << message }
    subscribed = Queue.new
    adapter.subscribe('smoke_channel', callback, -> { subscribed << true })
    subscribed.pop(timeout: 5)

    adapter.unsubscribe('smoke_channel', callback)

    expect(RealRedis.wait_until { subscriber_count.zero? }).to be(true)
    adapter.broadcast('smoke_channel', 'nobody home')
    expect(received.pop(timeout: 0.5)).to be_nil
  end

  it 'resubscribes after the server drops the subscription connection' do
    subscribe
    expect(redis.call('CLIENT', 'KILL', 'TYPE', 'pubsub')).to be >= 1

    expect(RealRedis.wait_until(10) { subscriber_count == 1 }).to be(true)
    adapter.broadcast('smoke_channel', 'after reconnect')

    expect(received.pop(timeout: 5)).to eq('after reconnect')
  end

  it 'broadcasts again after the server drops the broadcast connection' do
    subscribe
    adapter.broadcast('smoke_channel', 'first')
    expect(received.pop(timeout: 5)).to eq('first')
    expect(redis.call('CLIENT', 'KILL', 'TYPE', 'normal')).to be >= 1

    adapter.broadcast('smoke_channel', 'second')

    expect(received.pop(timeout: 5)).to eq('second')
  end
end
