# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require_relative '../../script/runtime_smoke/sentry_stage'

# The envelope checks at the end of the runtime smoke's Sentry stage
# (script/runtime_smoke/sentry_stage.rb, SentryStage.inspect_event), driven with
# a fake listener so they run without Puma or a DSN.
RSpec.describe RuntimeSmoke::SentryStage do
  let(:secrets) { ['smoke-admin@example.test', 'hunter2-secret', RuntimeSmoke::SentryStage::LATITUDE] }
  let(:listener) { Struct.new(:items).new(items) }
  let(:transaction) { { type: 'transaction', payload: { 'transaction' => 'Admin::SentryTestsController#show' } } }
  let(:event) do
    {
      'environment' => 'production', 'transaction' => 'Admin::SentryTestsController#show',
      'tags' => { 'request_id' => 'abc' }, 'user' => {},
      'sdk' => { 'version' => RuntimeSmoke.locked_version('sentry-ruby') },
      'request' => { 'url' => 'http://127.0.0.1/admin/sentry_test', 'headers' => { 'Cookie' => '[Filtered]' } },
      'exception' => { 'values' => [{
        'type' => 'RuntimeError', 'value' => 'This is a test error for Sentry.',
        'mechanism' => { 'handled' => false }, 'stacktrace' => { 'frames' => [{ 'function' => 'show' }] }
      }] }
    }
  end
  # What the OperationsCheck recurring task's cron monitor sends every 10 minutes.
  let(:check_in) do
    { type: 'check_in', payload: { 'check_in_id' => 'f00d', 'monitor_slug' => 'operations-check',
                                   'status' => 'ok', 'environment' => 'production' } }
  end
  let(:base_items) do
    [{ type: 'event', payload: event }, transaction, { type: 'sessions', payload: {} },
     { type: 'client_report', payload: {} }]
  end

  let!(:log_dir) { Dir.mktmpdir }
  let(:inspection) { -> { described_class.inspect_event(event, listener, secrets) } }

  before { stub_const('RuntimeSmoke::LOG_DIR', log_dir) }
  after { FileUtils.remove_entry(log_dir) }

  # Each check prints an "ok" line as it passes; the failing examples hide them.
  def silence_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original
  end

  context 'with only events, transactions, sessions and client reports' do
    let(:items) { base_items }

    it 'passes' do
      expect(&inspection).to output(/ok   only events/).to_stdout
    end
  end

  context 'with a cron check_in item from the OperationsCheck monitor' do
    let(:items) { base_items + [check_in] }

    it 'passes, and the check label lists check_in among the allowed types' do
      expect(&inspection).to output(/ok   only events, transactions, sessions, client reports and cron check-ins/)
        .to_stdout
    end
  end

  context 'with an item type nobody allowed' do
    let(:items) { base_items + [check_in, { type: 'profile', payload: {} }] }

    it 'fails the item-type check, naming the type' do
      expect { silence_stdout(&inspection) }.to raise_error(RuntimeSmoke::Failure, /only events, .*\(.*profile.*\)/)
    end
  end

  context 'with a secret inside a check_in payload' do
    let(:items) do
      base_items + [{ type: 'check_in', payload: check_in[:payload].merge('contexts' => { 'note' => secrets.first }) }]
    end

    it 'fails the secret-leak check' do
      expect { silence_stdout(&inspection) }.to raise_error(RuntimeSmoke::Failure, /no envelope contains the email/)
    end
  end

  context 'with coordinates inside a check_in payload' do
    let(:items) do
      base_items + [{ type: 'check_in', payload: check_in[:payload].merge('lat' => secrets.last) }]
    end

    it 'fails the secret-leak check' do
      expect { silence_stdout(&inspection) }.to raise_error(RuntimeSmoke::Failure, /no envelope contains/)
    end
  end
end
