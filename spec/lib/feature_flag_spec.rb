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

  describe 'percentage stage' do
    let(:member) { Struct.new(:id, :admin?) }

    it 'turns on for the members whose bucket is under the percentage' do
      env = { 'FEATURE_TIDE_TIMES' => 'pct:25' }
      members = (1..400).map { |id| member.new(id, false) }
      on = members.select { |m| described_class.enabled?(:tide_times, m, env: env) }
      expect(on).to eq(members.select { |m| described_class.bucket(:tide_times, m.id) < 25 })
      expect(on.size).to be_between(60, 140)
    end

    it 'keeps a member in as the percentage grows' do
      members = (1..200).map { |id| member.new(id, false) }
      at25 = members.select { |m| described_class.enabled?(:tide_times, m, env: { 'FEATURE_TIDE_TIMES' => 'pct:25' }) }
      at50 = members.select { |m| described_class.enabled?(:tide_times, m, env: { 'FEATURE_TIDE_TIMES' => 'pct:50' }) }
      expect(at50).to include(*at25)
    end

    it 'gives the same member a different bucket for a different flag' do
      buckets = (1..50).map { |id| [described_class.bucket(:tide_times, id), described_class.bucket(:moon_phase, id)] }
      expect(buckets.count { |a, b| a != b }).to be > 40
    end

    it 'always includes admins and never a user without an id' do
      env = { 'FEATURE_TIDE_TIMES' => 'pct:0' }
      expect(described_class.enabled?(:tide_times, member.new(7, true), env: env)).to be(true)
      expect(described_class.enabled?(:tide_times, member.new(7, false), env: env)).to be(false)
      expect(described_class.enabled?(:tide_times, nil, env: { 'FEATURE_TIDE_TIMES' => 'pct:100' })).to be(false)
      expect(described_class.enabled?(:tide_times, Struct.new(:admin?).new(true), env: env)).to be(true)
    end

    it 'is on for everyone at pct:100 and off for a malformed percentage' do
      expect(described_class.enabled?(:tide_times, member.new(9, false),
                                      env: { 'FEATURE_TIDE_TIMES' => 'pct:100' })).to be(true)
      expect(described_class.enabled?(:tide_times, member.new(9, false),
                                      env: { 'FEATURE_TIDE_TIMES' => 'pct:x' })).to be(false)
      expect(described_class.enabled?(:tide_times, member.new(9, false),
                                      env: { 'FEATURE_TIDE_TIMES' => 'pct:1000' })).to be(false)
    end
  end
end
