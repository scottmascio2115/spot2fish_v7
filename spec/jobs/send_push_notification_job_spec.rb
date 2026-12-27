# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SendPushNotificationJob do
  let(:user) { create(:user) }
  let(:credentials) do
    { p8_key: 'p8', key_id: 'key', team_id: 'team', bundle_id: 'Spot2fish.Spot2fish' }
  end

  def stub_connection
    connection = instance_double(Apnotic::Connection, close: nil)
    allow(Apnotic::Connection).to receive(:new).and_return(connection)
    connection
  end

  before do
    allow(described_class).to receive(:credentials).and_return(credentials)
  end

  it 'no-ops when APNs credentials are missing' do
    allow(described_class).to receive(:credentials).and_return(credentials.merge(p8_key: nil))
    create(:device_token, user: user)

    expect(Apnotic::Connection).not_to receive(:new)

    described_class.new.perform(user.id, 'Title', 'Body')
  end

  it 'pushes to each of the user\'s devices with the deep-link payload' do
    tokens = create_list(:device_token, 2, user: user)
    connection = stub_connection
    sent = []
    allow(connection).to receive(:push) do |notification|
      sent << notification
      instance_double(Apnotic::Response, ok?: true)
    end

    described_class.new.perform(user.id, 'New like', 'Someone liked your catch', '/catches/1')

    expect(sent.map(&:token)).to match_array(tokens.map(&:token))
    expect(sent.first.alert).to eq(title: 'New like', body: 'Someone liked your catch')
    expect(sent.first.custom_payload).to eq(url: '/catches/1')
    expect(sent.first.topic).to eq('Spot2fish.Spot2fish')
    expect(connection).to have_received(:close)
  end

  it 'prunes tokens APNs reports as dead' do
    dead = create(:device_token, user: user)
    connection = stub_connection
    allow(connection).to receive(:push).and_return(
      instance_double(Apnotic::Response, ok?: false, body: { 'reason' => 'Unregistered' })
    )

    described_class.new.perform(user.id, 'Title', 'Body')

    expect(DeviceToken.exists?(dead.id)).to be(false)
  end

  it 'keeps tokens on transient failures' do
    token = create(:device_token, user: user)
    connection = stub_connection
    allow(connection).to receive(:push).and_return(
      instance_double(Apnotic::Response, ok?: false, body: { 'reason' => 'TooManyRequests' })
    )

    described_class.new.perform(user.id, 'Title', 'Body')

    expect(DeviceToken.exists?(token.id)).to be(true)
  end
end

# Runtime env (S2F-125): the real lookup, with no stub of `.credentials`.
# `ENV[...].presence` means a blank variable falls back to the credential.
RSpec.describe SendPushNotificationJob, '.credential' do
  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(Rails.application.credentials).to receive(:dig).and_call_original
  end

  def stub_env(name, value)
    allow(ENV).to receive(:[]).with(name).and_return(value)
  end

  def stub_credential(name, value)
    allow(Rails.application.credentials).to receive(:dig).with(:apns, name).and_return(value)
  end

  it 'APNS_P8_KEY wins over credentials, blank falls back, both missing sends nothing' do
    stub_credential(:p8_key, 'test-credential-p8-key')

    stub_env('APNS_P8_KEY', 'test-p8-key')
    expect(described_class.credential('APNS_P8_KEY', :p8_key)).to eq('test-p8-key')

    stub_env('APNS_P8_KEY', nil)
    expect(described_class.credential('APNS_P8_KEY', :p8_key)).to eq('test-credential-p8-key')

    stub_env('APNS_P8_KEY', '')
    expect(described_class.credential('APNS_P8_KEY', :p8_key)).to eq('test-credential-p8-key')

    stub_credential(:p8_key, nil)
    expect(described_class.credential('APNS_P8_KEY', :p8_key)).to be_nil

    # Every other APNs value is present, so the missing p8 key alone stops the send.
    stub_env('APNS_KEY_ID', 'test-key-id')
    stub_env('APNS_TEAM_ID', 'test-team-id')
    stub_env('APNS_BUNDLE_ID', 'test.bundle.id')
    stub_env('APNS_P8_KEY', 'test-p8-key')
    expect(described_class.configured?).to be(true)
    stub_env('APNS_P8_KEY', nil)
    create(:device_token, user: create(:user))
    allow(Apnotic::Connection).to receive(:new)

    expect(described_class.configured?).to be(false)
    described_class.new.perform(DeviceToken.last.user_id, 'Title', 'Body')

    expect(Apnotic::Connection).not_to have_received(:new)
  end
end
