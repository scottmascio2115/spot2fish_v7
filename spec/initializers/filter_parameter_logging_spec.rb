# frozen_string_literal: true

require 'rails_helper'

# What reaches the production log (and Sentry's controller spans and
# breadcrumbs, which reuse Rails' filtered params).
RSpec.describe 'Parameter filtering' do
  subject(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

  def filtered(params)
    filter.filter(params)
  end

  it 'hides coordinates at the top level' do
    result = filtered('lat' => '27.9506', 'long' => '-82.4572', 'lng' => '-82.4572',
                      'latitude' => '27.9506', 'longitude' => '-82.4572')

    expect(result.values).to all(eq('[FILTERED]'))
  end

  it 'hides coordinates nested under a resource, leaving the rest readable' do
    result = filtered('spot' => { 'name' => 'Pier', 'lat' => '27.9506', 'long' => '-82.4572',
                                  'visibility' => 'private' })

    expect(result['spot']).to eq('name' => 'Pier', 'lat' => '[FILTERED]', 'long' => '[FILTERED]',
                                 'visibility' => 'private')
  end

  it 'hides the Skipper prompt' do
    expect(filtered('prompt' => 'where are the redfish biting?', 'chat_id' => '7'))
      .to eq('prompt' => '[FILTERED]', 'chat_id' => '7')
  end

  # S2F-205: every resend and undo from a phone carries it.
  it "hides a catch's client_uuid" do
    expect(filtered('client_uuid' => '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11', 'client_uuids' => '2', 'uuid' => 'x'))
      .to eq('client_uuid' => '[FILTERED]', 'client_uuids' => '2', 'uuid' => 'x')
  end

  # S2F-230: it hints at where an angler is.
  it 'filters caught_at_zone' do
    expect(filtered('catch' => { 'caught_at_zone' => 'America/New_York', 'caught_at' => '2026-06-01T06:00' }))
      .to eq('catch' => { 'caught_at_zone' => '[FILTERED]', 'caught_at' => '2026-06-01T06:00' })
  end

  it 'still hides the credentials it always did' do
    result = filtered('user' => { 'email' => 'a@example.com', 'password' => 'hunter2' }, 'token' => 'abc')

    expect(result).to eq('user' => { 'email' => '[FILTERED]', 'password' => '[FILTERED]' }, 'token' => '[FILTERED]')
  end

  it 'does not hide parameters that merely contain a coordinate name' do
    params = {
      'length' => '24', 'language' => 'en', 'platform' => 'ios', 'flat' => '1', 'slug' => 'long-pier',
      'long_description' => 'text', 'lat_lng_source' => 'gps', 'prompts_left' => '2',
      'catch' => { 'length' => '24', 'weight' => '5' }
    }

    expect(filtered(params)).to eq(params)
  end

  it 'leaves the shared search parameter readable' do
    expect(filtered('q' => 'Tampa', 'type' => 'public_spots')).to eq('q' => 'Tampa', 'type' => 'public_spots')
  end

  it 'filters the query string Rails logs for a request' do
    env = Rack::MockRequest.env_for('/discover?lat=27.9506&lng=-82.4572&page=2')
    request = ActionDispatch::Request.new(Rails.application.env_config.merge(env))

    expect(request.filtered_path).to eq('/discover?lat=[FILTERED]&lng=[FILTERED]&page=2')
  end
end
