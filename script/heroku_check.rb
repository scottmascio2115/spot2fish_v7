# frozen_string_literal: true

require 'json'
require 'yaml'
require_relative 'agent_loop/release_watch'

# Tests for production's Heroku setup: reads the app through Heroku's API and
# compares it with config/heroku.yml. Only GET requests; config values are never
# printed.
#
#   bin/heroku-check              is production set up the way we said?
#   bin/heroku-check --dynos 2    could it run two web dynos, and if not, what
#                                 has to change first?
#
# Exit: 0 yes, 1 no (each problem on a line), 3 can't tell (no key, or Heroku
# didn't answer), 64 usage. Needs HEROKU_API_KEY [HEROKU_APP].
class HerokuCheck
  class Error < StandardError; end

  API = 'https://api.heroku.com'
  EXPECTED = File.expand_path('../config/heroku.yml', __dir__)

  def self.cli(args, env: ENV, http: AgentLoop::ReleaseWatch::Http.new.method(:call), out: $stdout)
    dynos = args.empty? ? nil : args.join(' ')[/\A--dynos ([1-9]\d?)\z/, 1]&.to_i
    return usage(out) if args.any? && dynos.nil?
    return cannot_tell(out, 'HEROKU_API_KEY is not set') if env['HEROKU_API_KEY'].to_s.strip.empty?

    report(new(env: env, http: http, dynos: dynos).problems, out)
  rescue Error => e
    cannot_tell(out, e.message)
  end

  def self.report(problems, out)
    out.puts(problems.empty? ? 'ok   Heroku matches config/heroku.yml' : problems.map { |problem| "FAIL #{problem}" })
    problems.empty? ? 0 : 1
  end

  def self.cannot_tell(out, why)
    out.puts "can't tell: #{why}"
    3
  end

  def self.usage(out)
    out.puts 'usage: bin/heroku-check [--dynos 1..99]'
    64
  end
  private_class_method :report, :cannot_tell, :usage

  # dynos: ask about this many web dynos instead of the number running.
  def initialize(env:, http:, expected: YAML.safe_load_file(EXPECTED), dynos: nil)
    @env = env
    @http = http
    @expected = expected
    @dynos = dynos
  end

  # One line per thing that is wrong; empty when all is well.
  def problems
    (app_problems + web_problems + config_problems + connection_problems).compact
  end

  private

  def app_problems
    stack = app.dig('build_stack', 'name')
    [("the stack is #{stack}, not #{@expected['stack']}" unless stack == @expected['stack']),
     ('the certificate is not renewed automatically' if @expected['certificate_renews_itself'] && !app['acm']),
     ('maintenance mode is on' if app['maintenance'])]
  end

  def web_problems
    wanted = @expected['web']
    running = web['quantity']
    [("#{running} web dynos are running, expected at least #{wanted['dynos']}" if running < wanted['dynos']),
     ("web runs `#{web['command']}`, not `#{wanted['command']}`" unless web['command'] == wanted['command']),
     size_problem]
  end

  def size_problem
    size = @expected['dyno_sizes'][web['size']]
    return "dyno size #{web['size']} is not in config/heroku.yml" unless size

    most = size['max_dynos']
    "#{web['size']} allows #{count(most, 'dyno')}, not #{dynos}" if dynos > most
  end

  def config_problems
    missing = @expected['config_vars'].select { |name| config[name].to_s.strip.empty? }
    wrong = @expected['config_values'].reject { |name, value| config[name] == value }
    missing.map { |name| "#{name} is not set" } + wrong.map { |name, value| "#{name} is not #{value}" }
  end

  # Every dyno opens its own pool, so the database plan is what runs out first
  # when dynos are added.
  def connection_problems
    plan = plans.find { |name| @expected['connections'].key?(name) }
    return ['there is no database plan listed in config/heroku.yml'] unless plan

    spare = @expected['spare_database_connections']
    needed = (dynos * pool) + spare
    allowed = @expected['connections'][plan]
    return [] if needed <= allowed

    ["#{count(dynos, 'dyno')} x #{pool} connections, plus #{spare} spare, is #{needed}; #{plan} allows #{allowed}"]
  end

  # The same sum as config/database.yml.
  def pool
    (config['DB_POOL'] || ((config['RAILS_MAX_THREADS'] || 3).to_i + (config['JOB_THREADS'] || 3).to_i + 5)).to_i
  end

  def dynos = @dynos || web['quantity']
  def count(number, noun) = "#{number} #{noun}#{'s' unless number == 1}"

  def app = (@app ||= read(''))
  def config = (@config ||= read('/config-vars'))
  def plans = (@plans ||= read('/addons').map { |addon| addon.dig('plan', 'name') })
  def web = (@web ||= read('/formation').find { |process| process['type'] == 'web' } || { 'quantity' => 0 })

  def read(path)
    status, body = @http.call(:get, "#{API}/apps/#{name}#{path}", headers: {
                                'Accept' => 'application/vnd.heroku+json; version=3',
                                # Heroku gzips the longer answers otherwise.
                                'Accept-Encoding' => 'identity',
                                'Authorization' => "Bearer #{@env['HEROKU_API_KEY']}"
                              })
    raise Error, "Heroku answered #{status} for the app#{path}" unless status == 200

    JSON.parse(body)
  end

  def name = @env.fetch('HEROKU_APP', AgentLoop::ReleaseWatch::DEFAULT_APP)
end
