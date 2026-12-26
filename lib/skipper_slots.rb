# frozen_string_literal: true

# How many Skipper questions one process may have waiting on Azure at once: one
# fewer than its web threads. A question holds its thread until Azure answers,
# up to AzureService::REQUEST_TIMEOUT seconds, so without a limit three
# questions on a slow day took all three threads and every other page waited
# behind them (script/load_test.rb azure_slow). Past the limit a question is
# refused at once, before anything is sent to Azure.
#
# Per process on purpose: what it protects is this process's threads.
module SkipperSlots
  class Busy < StandardError; end

  # Puma's own default, config/puma.rb.
  DEFAULT_THREADS = 3

  @taken = 0
  @lock = Mutex.new

  module_function

  # Runs the block in a slot, or raises Busy when they are all taken.
  def hold
    SkipperSlots.take || raise(Busy, 'every Skipper slot is taken')
    begin
      yield
    ensure
      SkipperSlots.release
    end
  end

  def limit(threads = ENV.fetch('RAILS_MAX_THREADS', nil))
    [(threads || DEFAULT_THREADS).to_i - 1, 1].max
  end

  def self.take
    @lock.synchronize { @taken < limit && (@taken += 1) }
  end

  def self.release
    @lock.synchronize { @taken -= 1 }
  end
end
