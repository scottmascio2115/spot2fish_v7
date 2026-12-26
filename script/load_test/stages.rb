# frozen_string_literal: true

module LoadTest
  # The stages of script/load_test.rb. Each boots its own server.
  class Stages
    NAMES = %w[evening azure_slow azure_throttled capacity].freeze
    GOALS = YAML.safe_load_file(File.join(__dir__, 'goals.yml')).freeze
    FLAGS = YAML.safe_load_file(File.join(RuntimeSmoke::ROOT, 'docs/feature_flags.yml')).fetch('flags').keys.freeze

    def initialize
      @password = SecureRandom.hex(12)
      @misses = []
    end

    # true when every goal was met. A missed goal doesn't stop the other stages.
    def run(names)
      seed
      names.each { |name| RuntimeSmoke.step(name.tr('_', ' ')) { public_send(name) } }
      puts(@misses.empty? ? "\nLoad test passed: #{names.join(', ')}" : "\nFAILED:\n#{@misses.join("\n")}")
      @misses.empty?
    end

    def evening
      goal = GOALS.fetch('evening')
      with_server('evening') do |server, traffic|
        results = traffic.run(rate: goal['pages_per_second'], seconds: goal['seconds'])
        report(results)
        judge('evening', goal, results)
        meet('evening', 'memory', memory_mb(server), goal['memory_mb'], ' MB')
      end
    end

    def capacity
      goal = GOALS.fetch('capacity')
      limit = GOALS.fetch('evening')['p95_ms']
      with_server('capacity') do |_server, traffic|
        kept_up = goal['steps'].take_while do |rate|
          results = traffic.run(rate: rate, seconds: goal['seconds'])
          p95 = Traffic.percentile(results, 95)
          puts "  #{rate} pages a second: p95 #{p95} ms, #{results.count { |r| !r.ok? }} failed"
          p95 <= limit
        end
        puts "  keeps up with #{kept_up.last || 0} pages a second (p95 within #{limit} ms)"
      end
    end

    def azure_slow
      goal = GOALS.fetch('azure_slow')
      with_azure('azure_slow', goal, seconds: goal['answer_seconds'])
    end

    def azure_throttled
      with_azure('azure_throttled', GOALS.fetch('azure_throttled'), status: 429)
    end

    private

    # The evening's pages while `askers` anglers each ask Skipper something.
    def with_azure(name, goal, **azure)
      stand_in = AzureStandIn.new(**azure)
      with_server(name, stand_in.env) do |_server, traffic|
        askers = traffic.anglers.last(goal['askers'])
        askers.each { |angler| traffic.open_skipper(angler) }
        questions = askers.map { |angler| Thread.new { traffic.ask_skipper(angler) } }
        results = traffic.run(rate: goal['pages_per_second'], seconds: goal['seconds'])
        report(results)
        judge(name, goal, results)
        answers = questions.map(&:value)
        puts "  Skipper: #{stand_in.calls} of #{goal['askers']} questions reached Azure"
        meet(name, 'Skipper questions with no friendly answer',
             answers.count { |code, body| code != 200 || !body.include?('Skipper') }, 0, '')
      end
    ensure
      stand_in&.stop
    end

    def with_server(name, env = {})
      # RAILS_MAX_THREADS and WEB_CONCURRENCY unset: production's own defaults.
      server = RuntimeSmoke::Server.new(name: "load-#{name}", env: { 'RAILS_MAX_THREADS' => nil }.merge(flags, env))
      server.start
      traffic = Traffic.new(server, password: @password)
      traffic.run(rate: 4, seconds: 5) # the first requests warm caches; not counted
      yield server, traffic
    ensure
      server&.kill
    end

    # Every feature flag on: the app as it will be, not as it was.
    def flags = FLAGS.to_h { |flag| ["FEATURE_#{flag.upcase}", 'on'] }

    def seed
      RuntimeSmoke.with_env('RAILS_ENV' => 'production', 'LOAD_TEST_PASSWORD' => @password) do
        Dir.chdir(RuntimeSmoke::ROOT) do
          system('bundle', 'exec', 'rails', 'runner', 'script/load_test/seed.rb') || abort('the seed failed')
        end
      end
    end

    def judge(name, goal, results)
      meet(name, '95th percentile', Traffic.percentile(results, 95), goal['p95_ms'], ' ms')
      meet(name, 'failed pages', results.count { |r| !r.ok? }, goal['errors'], '')
    end

    def meet(name, what, value, limit, unit)
      good = value <= limit
      puts "  #{good ? 'ok  ' : 'MISS'} #{what}: #{value}#{unit} (goal: at most #{limit}#{unit})"
      @misses << "  #{name}: #{what} was #{value}#{unit}, goal #{limit}#{unit}" unless good
    end

    def report(results)
      puts "  #{results.size} pages: median #{Traffic.percentile(results, 50)} ms, " \
           "p95 #{Traffic.percentile(results, 95)} ms, slowest #{results.map(&:ms).max} ms"
      results.group_by(&:page).sort_by { |_, r| -Traffic.percentile(r, 95) }.each do |page, r|
        puts format('    %-42<page>s %4<count>d pages  median %5<median>d ms  p95 %5<p95>d ms',
                    page: page, count: r.size, median: Traffic.percentile(r, 50), p95: Traffic.percentile(r, 95))
      end
    end

    def memory_mb(server) = File.read("/proc/#{server.pid}/status")[/^VmRSS:\s+(\d+)/, 1].to_i / 1024
  end
end
