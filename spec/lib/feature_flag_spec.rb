# frozen_string_literal: true

require 'spec_helper'
require_relative '../../lib/feature_flag'

RSpec.describe FeatureFlag do
  let(:admin) { Struct.new(:admin?).new(true) }
  let(:angler) { Struct.new(:admin?).new(false) }

  it 'builds the env key from the flag name' do
    expect(described_class.key('tide times')).to eq('FEATURE_TIDE_TIMES')
    expect(described_class.key(:tide_times)).to eq('FEATURE_TIDE_TIMES')
  end

  it 'is on for everyone when set to on' do
    env = { 'FEATURE_TIDE_TIMES' => 'on' }
    expect(described_class.enabled?(:tide_times, angler, env: env)).to be(true)
    expect(described_class.enabled?(:tide_times, nil, env: env)).to be(true)
  end

  it 'is on only for admins when set to admins' do
    env = { 'FEATURE_TIDE_TIMES' => 'admins' }
    expect(described_class.enabled?(:tide_times, admin, env: env)).to be(true)
    expect(described_class.enabled?(:tide_times, angler, env: env)).to be(false)
    expect(described_class.enabled?(:tide_times, nil, env: env)).to be(false)
  end

  it 'is off when set to off or anything unknown' do
    expect(described_class.enabled?(:tide_times, admin, env: { 'FEATURE_TIDE_TIMES' => 'off' })).to be(false)
    expect(described_class.enabled?(:tide_times, admin, env: { 'FEATURE_TIDE_TIMES' => 'maybe' })).to be(false)
  end

  it 'falls back to the environment default when unset' do
    allow(described_class).to receive(:default_value).and_return('')
    expect(described_class.enabled?(:tide_times, admin, env: {})).to be(false)
  end
end
