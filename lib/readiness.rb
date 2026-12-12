# frozen_string_literal: true

require 'timeout'

# What GET /up/ready answers: is everything this release depends on working?
# `/up` only says the process booted. This asks each dependency in turn and
# reduces the answer to one word per name, so the endpoint can be public:
#
#   ok       working
#   fail     not working (the reason is logged here, never sent to the caller)
#   skipped  not used in this environment, or not checked because the database
#            (which the check needs) is down
#
# Checks:
#   database         the primary database answers a query
#   migrations       no migration in db/migrate is waiting to run
#   cache_redis      the Redis behind Rails.cache (and Rack::Attack) answers
#   cable_redis      the Redis behind Action Cable broadcasts answers
#   queue_supervisor Solid Queue's supervisor, worker, dispatcher and scheduler
#                    are registered and their heartbeats are fresh
#   queue_backlog    no job has waited or run for too long
#   failed_jobs      the failed-job table is under its threshold
#   recurring_tasks  every recurring task ran when it was last due
#   storage          the Active Storage service can see a stored file
# The queue thresholds live in QueueHealth.
#
# The whole answer is kept for CACHE_FOR seconds in this process, so however
# often the endpoint is called it runs its queries at most once in that time.
# The cache is deliberately not Rails.cache: that is Redis, one of the things
# being checked, and it fails open. The storage check makes a network call, so
# it is kept longer (STORAGE_CACHE_FOR); it only looks, it never writes.
module Readiness # rubocop:disable Metrics/ModuleLength -- one short method per dependency
  CACHE_FOR = 10
  STORAGE_CACHE_FOR = 60
  CHECK_TIMEOUT = 3
  OK = 'ok'
  FAIL = 'fail'
  SKIPPED = 'skipped'
  NEEDS_DATABASE = %i[migrations queue_supervisor queue_backlog failed_jobs recurring_tasks storage].freeze
  CHECKS = (%i[database cache_redis cable_redis] + NEEDS_DATABASE).freeze
  # How many of the newest settled files to look for before calling storage
  # unreachable; a file uploaded moments ago may not be there yet.
  STORAGE_SAMPLE = 3
  STORAGE_SETTLE_TIME = 1.hour

  Report = Struct.new(:checks) do
    def failing
      checks.select { |_name, status| status == FAIL }.keys.map(&:to_s)
    end

    def ready?
      failing.empty?
    end
  end

  @mutex = Mutex.new
  @cached = nil
  @storage = nil

  class << self
    def report
      @mutex.synchronize do
        now = monotonic
        @cached = [now, build] if @cached.nil? || now - @cached.first >= CACHE_FOR
        @cached.last
      end
    end

    # Forget the cached answers (specs).
    def reset!
      @mutex.synchronize { @cached = @storage = nil }
    end

    private

    def build
      statuses = { database: run(:database) }
      queue = queue_snapshot if statuses[:database] == OK
      CHECKS.drop(1).each do |name|
        statuses[name] = if NEEDS_DATABASE.include?(name) && statuses[:database] != OK
                           SKIPPED
                         else
                           run(name, queue)
                         end
      end
      Report.new(statuses.slice(*CHECKS))
    end

    # One check, reduced to a word. Whatever goes wrong inside it is a `fail`.
    def run(name, queue = nil)
      result = Timeout.timeout(CHECK_TIMEOUT) { queue_check?(name) ? queue_status(name, queue) : send(name) }
      return result if result == SKIPPED

      result ? OK : FAIL
    rescue StandardError => e
      Rails.logger.warn("[readiness] #{name} failed: #{e.class}")
      FAIL
    end

    def queue_check?(name)
      %i[queue_supervisor queue_backlog failed_jobs recurring_tasks].include?(name)
    end

    def queue_snapshot
      Timeout.timeout(CHECK_TIMEOUT) { QueueHealth.snapshot } if QueueHealth.active?
    rescue StandardError => e
      Rails.logger.warn("[readiness] queue snapshot failed: #{e.class}")
      :unreadable
    end

    def queue_status(name, queue)
      return SKIPPED if queue.nil?
      return false if queue == :unreadable

      { queue_supervisor: queue.supervisor_ok?, queue_backlog: queue.backlog_ok?,
        failed_jobs: queue.failed_ok?, recurring_tasks: queue.recurring_ok? }.fetch(name)
    end

    def database
      ActiveRecord::Base.connection_pool.with_connection { |connection| connection.select_value('SELECT 1') == 1 }
    end

    def migrations # rubocop:disable Naming/PredicateMethod -- named after the dependency, like every check here
      !ActiveRecord::Base.connection_pool.migration_context.needs_migration?
    end

    def cache_redis
      store = Rails.cache
      return SKIPPED unless store.respond_to?(:redis)

      store.redis.then { |redis| redis.with { |connection| connection.ping == 'PONG' } }
    end

    def cable_redis
      pubsub = ActionCable.server.pubsub
      return SKIPPED unless pubsub.respond_to?(:redis_connection_for_broadcasts, true)

      # The connection broadcasts are published on (private in the adapter; it
      # has no public health check).
      pubsub.send(:redis_connection_for_broadcasts).ping == 'PONG'
    end

    # Looks for one of the newest stored files; never writes. With no stored
    # file yet there is nothing that could be unreachable.
    def storage
      now = monotonic
      return @storage.last if @storage && now - @storage.first < STORAGE_CACHE_FOR

      @storage = [now, storage_reachable?]
      @storage.last
    end

    def storage_reachable?
      service = ActiveStorage::Blob.service
      keys = ActiveStorage::Blob.where(service_name: service.name.to_s)
                                .where(created_at: ..STORAGE_SETTLE_TIME.ago)
                                .order(id: :desc).limit(STORAGE_SAMPLE).pluck(:key)
      return SKIPPED if keys.empty?

      keys.any? { |key| service.exist?(key) }
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
