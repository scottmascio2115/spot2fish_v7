# frozen_string_literal: true

require 'json'

# Route-level safety net, part 1: every routed controller action must be
# exercised by a real spec.
#
# While the suite runs, this records which controller actions were *reached*:
# the request got past every before_action (sign-in, terms, admin gate, record
# lookup) and the action method itself ran. A request that was only refused
# does not count, and neither do the sweeping specs in spec/routing (tagged
# `route_sweep: true`), which touch every route by design and would make this
# check always pass.
#
# After the suite:
#   * when every request + controller spec file ran (the non-system CI leg, or
#     a full local run), any routed action that was not reached and is not in
#     one of the two lists below fails the run;
#   * when every system spec file ran, any SYSTEM_SPEC_ONLY action that the
#     system specs did not reach fails the run, so that list cannot go stale.
#
# A partial run (a few named files) records but never fails.
#
# The lists themselves are checked by spec/routing/route_safety_net_spec.rb:
# every entry must name a real route.
module RouteCoverage
  # Actions exercised by browser-driven system specs only. Prefer adding a
  # request spec (they are fast and are where refusals are asserted); list an
  # action here only when a browser is the only meaningful way to drive it.
  #   'controller#action' => 'spec/system/the_spec_that_reaches_it_spec.rb'
  SYSTEM_SPEC_ONLY = {}.freeze

  # Actions no spec reaches, each with the reason that is acceptable. Keep this
  # short: an entry here is production code that runs with no reviewer at all.
  #   'controller#action' => 'why it is not tested'
  UNTESTED = {}.freeze

  # Routes mounted by Rails and gems rather than by config/routes.rb. Their
  # controllers are tested upstream; what this app must get right about them
  # (who may call them) is covered by spec/routing/route_safety_net_spec.rb.
  FRAMEWORK_CONTROLLER_PREFIXES = %w[
    rails/ active_storage/ action_mailbox/ turbo/native/
  ].freeze

  OUTPUT_PATH = 'coverage/route_hits.json'

  # What fills a dynamic segment whose route constraint refuses '0'.
  SEGMENT_SAMPLES = { year: '2026' }.freeze

  # One route that dispatches to a controller. The sweeping specs in
  # spec/routing build a request from it: #path fills every dynamic segment.
  Entry = Struct.new(:key, :verb, :route) do
    def segments
      route.required_parts
    end

    def path(params = {})
      route.format(segments.index_with { |name| params.fetch(name) { SEGMENT_SAMPLES.fetch(name, '0') } })
    end

    def label
      "#{verb} #{route.path.spec.to_s.delete_suffix('(.:format)')} (#{key})"
    end
  end

  class << self
    # Redirect routes and mounted Rack apps have no controller and are skipped.
    def entries
      Rails.application.routes.routes.filter_map do |route|
        controller = route.defaults[:controller]
        action = route.defaults[:action]
        Entry.new("#{controller}##{action}", route.verb, route) if controller.present? && action.present?
      end.uniq(&:label)
    end

    # Every "controller#action" the router can dispatch to, spelled the way
    # `bin/rails routes` prints it, framework routes included.
    def all_routed_actions
      entries.map(&:key).uniq.sort
    end

    def framework?(key)
      FRAMEWORK_CONTROLLER_PREFIXES.any? { |prefix| key.start_with?(prefix) }
    end

    # The actions this app defines and must test itself.
    def app_routed_actions
      all_routed_actions.reject { |key| framework?(key) }
    end

    def reached_during_example # rubocop:disable Rails/Delegate -- a plain module method
      Recorder.reached_during_example
    end

    # The failure text, or nil when everything required was reached. A partial
    # run (neither flag set) never fails.
    def failure_message(reached_keys:, request_specs_complete:, system_specs_complete:)
      problems = []
      problems.concat(request_spec_problems(reached_keys)) if request_specs_complete
      problems.concat(system_spec_problems(reached_keys)) if system_specs_complete
      problems.join("\n\n").presence
    end

    private

    def request_spec_problems(reached_keys)
      missing = app_routed_actions - reached_keys - SYSTEM_SPEC_ONLY.keys - UNTESTED.keys
      stale = UNTESTED.keys & reached_keys
      [(Messages.missing(missing) if missing.any?), (Messages.stale(stale) if stale.any?)].compact
    end

    def system_spec_problems(reached_keys)
      unproven = SYSTEM_SPEC_ONLY.keys - reached_keys
      unproven.any? ? [Messages.unproven(unproven)] : []
    end
  end

  # What a failing run prints.
  module Messages
    def self.list(keys)
      keys.map { |key| "  #{key}" }.join("\n")
    end

    def self.missing(keys)
      <<~MESSAGE.strip
        Route coverage: no request or controller spec reaches these routed actions
        (a request that a before_action refuses does not count):

        #{list(keys)}

        Add a request spec that gets into the action. Only if that is truly not
        possible, list the action in spec/support/route_coverage.rb with the reason.
      MESSAGE
    end

    def self.stale(keys)
      <<~MESSAGE.strip
        Route coverage: these actions are listed as UNTESTED in
        spec/support/route_coverage.rb but a spec reaches them now. Remove them
        from the list so they stay covered:

        #{list(keys)}
      MESSAGE
    end

    def self.unproven(keys)
      <<~MESSAGE.strip
        Route coverage: these actions are listed as SYSTEM_SPEC_ONLY in
        spec/support/route_coverage.rb but no system spec reached them:

        #{list(keys)}
      MESSAGE
    end
  end

  # What the running suite has reached so far. Written to from the example's
  # own thread (request specs) and from Puma threads (system specs).
  module Recorder
    @reached = Set.new
    @requested = Set.new
    @reached_during_example = Set.new
    @lock = Mutex.new
    @recording = false

    class << self
      # Actions the current example reached, sweeping specs included: lets a
      # spec assert "the action did not run".
      attr_reader :reached_during_example

      def start_example(recording:)
        @lock.synchronize do
          @recording = recording
          @reached_during_example.clear
        end
      end

      def stop_example
        @lock.synchronize { @recording = false }
      end

      # The action method itself is about to run.
      def reached!(key)
        @lock.synchronize do
          @reached << key if @recording
          @reached_during_example << key
        end
      end

      # A request was routed to the action, whether or not a before_action let it in.
      def requested!(key)
        @lock.synchronize { @requested << key if @recording }
      end

      def write_report(path = OUTPUT_PATH)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, JSON.pretty_generate(report))
      end

      def failure_message(files_run)
        RouteCoverage.failure_message(
          reached_keys: @reached.to_a,
          request_specs_complete: all_files_ran?(files_run, %w[spec/requests spec/controllers]),
          system_specs_complete: all_files_ran?(files_run, %w[spec/system])
        )
      end

      private

      def report
        {
          reached: @reached.to_a.sort,
          refused_only: (@requested - @reached).to_a.sort,
          never_requested: RouteCoverage.all_routed_actions - @requested.to_a - @reached.to_a
        }
      end

      def all_files_ran?(files_run, directories)
        expected = directories.flat_map { |dir| Rails.root.glob("#{dir}/**/*_spec.rb").map(&:to_s) }
        expected.any? && (expected - files_run).empty?
      end
    end
  end

  # Runs immediately before the action method itself, after every before_action
  # has let the request through. Prepended to ActionController::Base and
  # ActionController::API (SmokeSignupsController is an API controller), so it
  # sees this app's controllers and the framework's alike.
  module Probe
    private

    def send_action(method_name, *args)
      RouteCoverage::Recorder.reached!("#{controller_path}##{action_name}")
      super
    end
  end
end

# Prepended now, not in an on_load hook: the probe must be on both classes before any request spec.
ActionController::Base.prepend(RouteCoverage::Probe) # rubocop:disable Rails/ActiveSupportOnLoad -- test-only; the environment boot has already loaded Base, so on_load would run at once
ActionController::API.prepend(RouteCoverage::Probe) # rubocop:disable Rails/ActiveSupportOnLoad -- test-only; this reference loads API, which only test runs pay for

# Every request that got as far as a controller, refused or not.
ActiveSupport::Notifications.subscribe('process_action.action_controller') do |*, payload|
  controller = payload[:controller].to_s.delete_suffix('Controller').underscore
  RouteCoverage::Recorder.requested!("#{controller}##{payload[:action]}")
end

RSpec.configure do |config|
  config.around do |example|
    RouteCoverage::Recorder.start_example(recording: !example.metadata[:route_sweep])
    example.run
  ensure
    RouteCoverage::Recorder.stop_example
  end

  config.after(:suite) do
    RouteCoverage::Recorder.write_report
    message = RouteCoverage::Recorder.failure_message(config.files_to_run.map { |file| File.expand_path(file) })
    raise message if message
  end
end
