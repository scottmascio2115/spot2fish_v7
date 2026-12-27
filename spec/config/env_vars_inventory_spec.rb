# frozen_string_literal: true

require 'rails_helper'
require 'yaml'
require 'tmpdir'
require 'fileutils'

# docs/env_vars.yml is the one list of the environment variables the app reads.
# This spec keeps it honest: it scans app/, config/, lib/ and the Procfile with
# File.read (no boot, no eval) and fails, naming the variable and the file, when
# the code and the list disagree in either direction. Card S2F-123.
module EnvVarInventory
  ROOT = File.expand_path('../..', __dir__)

  GLOBS = %w[
    app/**/*.rb app/**/*.erb
    config/**/*.rb config/**/*.yml config/**/*.erb
    lib/**/*.rb lib/**/*.rake
    Procfile
  ].freeze

  # A literal read: ENV['X'], ENV["X"], ENV.fetch('X'...), ENV.key?('X').
  READ_PREFIX = /\bENV(?:\[|\.(?:fetch|key\?)\()/
  # Any read through ENV or an injected `env` hash, literal or not.
  ANY_READ_PREFIX = /\b(?:ENV|env)(?:\[|\.(?:fetch|key\?)\()/
  LITERAL_NAME = /\A\s*(['"])([A-Za-z_][A-Za-z0-9_]*)\1/
  # Any plain string literal (no interpolation): not a dynamic read.
  STRING_LITERAL = /\A\s*(?:'[^']*'|"[^"#]*")/

  # Reads whose name is not a literal at the call site, each with the place its
  # names come from. `present` must still match the file (renamed => failure),
  # `dynamic` is the one non-literal read it explains, `names` pulls the names.
  INDIRECTIONS = [
    { label: 'AllowedHosts::ENV_KEY', path: 'lib/allowed_hosts.rb',
      present: /^\s*ENV_KEY = '[A-Z0-9_]+'/, dynamic: /\benv\[ENV_KEY\]/,
      names: ->(src) { src.scan(/^\s*ENV_KEY = '([A-Z0-9_]+)'/).flatten } },
    { label: 'RedisConfig::ENV_KEY', path: 'lib/redis_config.rb',
      present: /^\s*ENV_KEY = '[A-Z0-9_]+'/, dynamic: /\benv\.fetch\(ENV_KEY\b/,
      names: ->(src) { src.scan(/^\s*ENV_KEY = '([A-Z0-9_]+)'/).flatten } },
    { label: 'AppRevision::ENV_KEYS', path: 'lib/app_revision.rb',
      present: /^\s*ENV_KEYS = %w\[[A-Z0-9_ ]+\]/, dynamic: /\benv\[key\]/,
      names: ->(src) { src[/^\s*ENV_KEYS = %w\[([A-Z0-9_ ]+)\]/, 1].to_s.split } },
    { label: 'PhotoModerationSweep::DAILY_LIMIT_ENV', path: 'app/services/photo_moderation_sweep.rb',
      present: /^\s*DAILY_LIMIT_ENV = '[A-Z0-9_]+'/, dynamic: /\bENV\.fetch\(DAILY_LIMIT_ENV\b/,
      names: ->(src) { src.scan(/^\s*DAILY_LIMIT_ENV = '([A-Z0-9_]+)'/).flatten } },
    { label: "SendPushNotificationJob.credential('APNS_...')", path: 'app/jobs/send_push_notification_job.rb',
      present: /^\s*def self\.credential\(env_key, /, dynamic: /\bENV\[env_key\]/,
      names: ->(src) { src.scan(/\bcredential\('([A-Z0-9_]+)'/).flatten } },
    { label: 'AzureHealthcheck#cred(:...)', path: 'lib/azure_healthcheck.rb',
      present: /^\s*def cred\(key\)/, dynamic: /\bENV\.fetch\(key\.to_s\b/,
      names: ->(src) { src.scan(/\bcred\(:([a-z0-9_]+)\)/).flatten } },
    { label: 'FeatureFlag FEATURE_ prefix', path: 'lib/feature_flag.rb',
      present: /"FEATURE_#\{/, dynamic: /\benv\.fetch\(key\(name\)/,
      names: ->(_src) { [] }, pattern: 'FEATURE_*' }
  ].freeze

  module_function

  def excluded?(rel)
    base = File.basename(rel)
    base.start_with?('.env') ||
      rel.start_with?('config/credentials/') ||
      rel == 'config/master.key' ||
      base.end_with?('.key', '.enc')
  end

  # Repo-relative paths the scanner may open, secret-bearing files never.
  def files(root)
    GLOBS.flat_map { |glob| Dir.glob(glob, File::FNM_DOTMATCH, base: root) }
         .select { |rel| File.file?(File.join(root, rel)) }
         .reject { |rel| excluded?(rel) }
         .uniq.sort
  end

  def comment_only?(path, line)
    stripped = line.lstrip
    return stripped.start_with?('<%#') if path.end_with?('.erb')
    return stripped.start_with?('#', '<%#') if path.end_with?('.yml')

    stripped.start_with?('#')
  end

  def code_lines(path, source)
    source.each_line.with_index(1).reject { |line, _| comment_only?(path, line) }
  end

  # Names read by `source` (the file at `path`), including through indirections.
  def reads(path, source)
    names = code_lines(path, source).flat_map do |line, _|
      line.to_enum(:scan, READ_PREFIX).filter_map do
        Regexp.last_match.post_match[LITERAL_NAME, 2]
      end
    end
    INDIRECTIONS.each { |ind| names.concat(ind[:names].call(source)) if ind[:path] == path }
    names.uniq.sort
  end

  # Patterns (e.g. FEATURE_*) the file at `path` reads by prefix.
  def patterns(path)
    INDIRECTIONS.filter_map { |ind| ind[:pattern] if ind[:path] == path }
  end

  # Non-literal reads not explained by a known indirection: "path:line: code".
  def dynamic_reads(path, source)
    allowed = INDIRECTIONS.select { |ind| ind[:path] == path }.pluck(:dynamic)
    code_lines(path, source).filter_map do |line, number|
      next if allowed.any? { |re| line.match?(re) }

      "#{path}:#{number}: #{line.strip}" if non_literal_read?(line)
    end
  end

  def non_literal_read?(line)
    line.to_enum(:scan, ANY_READ_PREFIX).any? { !Regexp.last_match.post_match.match?(STRING_LITERAL) }
  end

  # Sources are UTF-8 whatever the process locale is.
  def read_source(root, rel)
    File.read(File.join(root, rel), encoding: 'UTF-8')
  end

  # { 'NAME' => ['path', ...] } for every file under root.
  def scan(root)
    files(root).each_with_object(Hash.new { |h, k| h[k] = [] }) do |rel, found|
      source = read_source(root, rel)
      (reads(rel, source) + patterns(rel)).each { |name| found[name] << rel }
    end
  end
end

# The values the code pairs with a name (defaults, trigger values), which
# docs/env_vars.yml must never repeat.
module EnvVarValues
  QUOTED = /'([^'\\]*)'|"([^"\\#]*)"/

  module_function

  # String literals on the code lines that read `name`: its default and the
  # values compared with it. The list must not repeat any of them.
  def values_near(path, source, name)
    EnvVarInventory.code_lines(path, source).flat_map do |line, _|
      on_line = EnvVarInventory.reads(path, line)
      next [] unless on_line.include?(name)

      line.scan(QUOTED).map { |single, double| single || double }.reject { |v| v.strip.empty? || on_line.include?(v) }
    end.uniq
  end

  # A pattern (FEATURE_*) has no name on its read line: its trigger values are
  # the word lists, the literals compared with `==` and the regex prefixes in
  # the file that reads it (lib/feature_flag.rb: on, admins, pct, ...).
  def pattern_values(path, source)
    code = EnvVarInventory.code_lines(path, source).map(&:first).join
    (code.scan(/%w\[([^\]]*)\]/).flatten.flat_map(&:split) +
      code.scan(/==\s*'([^']+)'/).flatten + code.scan(%r{/\\A([a-z]+):}).flatten).uniq
  end
end

# docs/env_vars.yml: loading, entry shape, and the two-way comparison.
module EnvVarList
  ROOT = EnvVarInventory::ROOT
  LIST_PATH = 'docs/env_vars.yml'
  KINDS = %w[runtime boot platform test_only dev_only task_argument].freeze
  KEYS = %w[name read_in kind required_in_production secret purpose when_unset].freeze
  BOOLEANS = [true, false].freeze
  FORBIDDEN_KEYS = %w[default value example].freeze
  FORBIDDEN_TEXT = %r{://|@|\.(com|net|app|io|invalid)\b|herokuapp|windows\.net}
  TEXT_KEYS = %w[purpose when_unset].freeze
  # Literals on a read line that are not a value of the variable itself:
  # config/puma.rb compares the Rails environment name, not SOLID_QUEUE_IN_PUMA.
  MEANING_WORDS = { 'SOLID_QUEUE_IN_PUMA' => %w[production] }.freeze
  # A number on its own ("3", "0.25"); names such as APNS_P8_KEY or e2e are fine.
  BARE_NUMBER = /(?<![\w.])\d+(?:\.\d+)?(?![\w.])/
  NUMBER_WORDS = %w[zero one two three four five six seven eight nine ten].freeze

  module_function

  # Each rule: the problem it reports, and the check an entry must pass.
  ENTRY_RULES = {
    'has keys other than the allowed set' => ->(e) { e.keys.sort == KEYS.sort },
    'has an unknown kind' => ->(e) { KINDS.include?(e['kind']) },
    'required_in_production is not a boolean' => ->(e) { BOOLEANS.include?(e['required_in_production']) },
    'secret is not a boolean' => ->(e) { BOOLEANS.include?(e['secret']) },
    'read_in is not a non-empty list' => ->(e) { e['read_in'].is_a?(Array) && e['read_in'].any? },
    'purpose is blank' => ->(e) { !e['purpose'].to_s.strip.empty? },
    'when_unset is blank' => ->(e) { !e['when_unset'].to_s.strip.empty? }
  }.freeze

  def entry_problems(entry)
    ENTRY_RULES.reject { |_, ok| ok.call(entry) }.map { |problem, _| "#{entry['name'].inspect} #{problem}" }
  end

  def value_problems(entry)
    errs = (entry.keys & FORBIDDEN_KEYS).map { |key| "#{entry['name']} has a #{key} key" }
    entry.each do |key, value|
      Array(value).grep(FORBIDDEN_TEXT).each do |text|
        errs << "#{entry['name']} #{key} looks like a URL, email or host: #{text}"
      end
    end
    errs
  end

  # `values` are the literals the code pairs with the entry's name (defaults,
  # trigger values); none may appear in its text, nor may a bare number.
  def default_problems(entry, values)
    TEXT_KEYS.flat_map do |key|
      text = entry[key].to_s
      hits = values.flat_map { |v| spellings(v) }.select { |v| text.match?(/(?<!\w)#{Regexp.escape(v)}(?!\w)/i) }
      hits << text[BARE_NUMBER] if text.match?(BARE_NUMBER)
      hits.uniq.map { |hit| "#{entry['name']} #{key} gives a value from the code (#{hit.inspect}): #{text}" }
    end
  end

  def spellings(value)
    word = NUMBER_WORDS[Integer(value, exception: false) || -1] if value.match?(/\A\d+\z/)
    [value, word].compact
  end

  # Both directions of the comparison, as messages.
  def missing_from_list(found, listed)
    found.reject { |name, _| listed.key?(name) }.sort.map do |name, paths|
      "#{name} is read in #{paths.sort.join(', ')} but missing from #{LIST_PATH}"
    end
  end

  def unread_entries(found, listed)
    (listed.keys - found.keys).sort.map { |name| "#{name} is in #{LIST_PATH} but nothing reads it" }
  end

  def read_in_mismatches(found, listed)
    (listed.keys & found.keys).sort.filter_map do |name|
      want = found[name].sort
      have = Array(listed[name]).sort
      next if want == have

      "#{name}: read_in lists #{have.inspect} but the code reads it in #{want.inspect} " \
        "(missing #{(want - have).inspect}, extra #{(have - want).inspect})"
    end
  end

  def list
    YAML.safe_load_file(File.join(ROOT, LIST_PATH))
  end

  def entries
    data = list
    Array(data['variables']) + Array(data['patterns'])
  end

  def listed
    entries.to_h { |entry| [entry['name'], entry['read_in']] }
  end
end

RSpec.describe 'Environment variable inventory (docs/env_vars.yml)' do
  let(:inv) { EnvVarInventory }
  let(:list) { EnvVarList }

  describe 'the list' do
    it 'every entry has exactly the allowed keys, a known kind and boolean required/secret flags' do
      data = list.list
      expect(data.keys).to contain_exactly('variables', 'patterns')
      expect(data['patterns'].pluck('name')).to eq(['FEATURE_*'])

      problems = list.entries.flat_map { |entry| list.entry_problems(entry) }
      expect(problems).to be_empty, problems.join("\n")

      names = list.entries.pluck('name')
      expect(names.tally.select { |_, n| n > 1 }.keys).to be_empty
      task_args = list.entries.select { |e| e['kind'] == 'task_argument' }
      expect(task_args.pluck('required_in_production').uniq).to eq([false])
    end

    it 'holds names and meanings only: no value, default, example, URL or hostname' do
      raw = File.read(File.join(list::ROOT, list::LIST_PATH))
      expect(raw.lines.first).to start_with('# Names and meanings only.')

      problems = list.entries.flat_map { |entry| list.value_problems(entry) }
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'repeats no default or trigger value the code pairs with a name, and no bare number' do
      problems = list.entries.flat_map do |entry|
        values = Array(entry['read_in']).flat_map do |rel|
          source = inv.read_source(inv::ROOT, rel)
          if entry['name'].end_with?('*')
            EnvVarValues.pattern_values(rel,
                                        source)
          else
            EnvVarValues.values_near(rel, source,
                                     entry['name'])
          end
        end
        list.default_problems(entry, values.uniq - list::MEANING_WORDS.fetch(entry['name'], []))
      end
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'finds the default and the compared values on the lines that read a name' do
      source = "level = ENV.fetch('LVL', 'info')\nplain = ENV['FMT'] == 'plain'\n" \
               "x = ENV['A_ONE'] || ENV['B_TWO'] || 'fallback'\n# ENV['LVL'] == 'commented'\n" \
               "ENV['EMPTY'] = ''\nworkers 0 if ENV['WEB'].to_s.strip == '1'\n"
      expect(EnvVarValues.values_near('config/x.rb', source, 'LVL')).to eq(['info'])
      expect(EnvVarValues.values_near('config/x.rb', source, 'FMT')).to eq(['plain'])
      expect(EnvVarValues.values_near('config/x.rb', source, 'B_TWO')).to eq(['fallback'])
      expect(EnvVarValues.values_near('config/x.rb', source, 'EMPTY')).to eq([])
      expect(EnvVarValues.values_near('config/x.rb', source, 'WEB')).to eq(['1'])
      flag = "ON = %w[on yes].freeze\nPERCENT = /\\Apct:(\\d+)\\z/\nreturn x if value == 'admins'\n# value == 'gone'\n"
      expect(EnvVarValues.pattern_values('lib/feature_flag.rb', flag)).to contain_exactly('on', 'yes', 'admins', 'pct')
    end

    it 'reports a default, a trigger value or a bare number in the text' do
      entry = { 'name' => 'LVL', 'purpose' => 'Set to plain for text lines.',
                'when_unset' => 'Logs at the info level.' }
      expect(list.default_problems(entry, %w[info plain])).to contain_exactly(
        'LVL purpose gives a value from the code ("plain"): Set to plain for text lines.',
        'LVL when_unset gives a value from the code ("info"): Logs at the info level.'
      )
      expect(list.default_problems({ 'name' => 'W', 'purpose' => 'A value of one means single mode.' }, ['1']))
        .to eq(['W purpose gives a value from the code ("one"): A value of one means single mode.'])
      expect(list.default_problems({ 'name' => 'N', 'when_unset' => 'Waits 30 seconds.' }, [])).not_to be_empty
      words = { 'name' => 'OK', 'purpose' => 'APNS_P8_KEY for the e2e harness; logs informally.',
                'when_unset' => 'Logs at the built-in level.' }
      expect(list.default_problems(words, %w[info plain 1])).to be_empty
    end

    it 'reports an entry with a missing key, an unknown kind, a non-boolean flag or a blank text' do
      good = { 'name' => 'GOOD', 'read_in' => ['app/x.rb'], 'kind' => 'runtime', 'required_in_production' => false,
               'secret' => true, 'purpose' => 'Says what it is for.', 'when_unset' => 'Nothing happens.' }
      expect(list.entry_problems(good)).to be_empty
      bad = good.merge('name' => 'BAD', 'kind' => 'magic', 'secret' => 'yes', 'read_in' => [], 'purpose' => ' ')
                .except('when_unset')
      expect(list.entry_problems(bad)).to contain_exactly(
        '"BAD" has keys other than the allowed set', '"BAD" has an unknown kind', '"BAD" secret is not a boolean',
        '"BAD" read_in is not a non-empty list', '"BAD" purpose is blank', '"BAD" when_unset is blank'
      )
    end

    it 'reports a value, default or example key and any URL, email or hostname in the text' do
      entry = { 'name' => 'LEAKY', 'default' => '3', 'example' => 'x',
                'purpose' => 'Points at the blob host on windows.net.', 'when_unset' => 'Mails ops@example.org.' }
      problems = list.value_problems(entry)
      expect(problems).to include('LEAKY has a default key', 'LEAKY has a example key')
      expect(problems.grep(/looks like a URL/).size).to eq(2)
      %w[https://x x.herokuapp.y host.com host.invalid a.io b.net c.app].each do |text|
        expect(list.value_problems('name' => 'N', 'purpose' => text)).not_to be_empty, text
      end
      expect(list.value_problems('name' => 'N', 'purpose' => 'Falls back to a hard-coded host.')).to be_empty
    end
  end

  describe 'the list and the code agree' do
    let(:found) { inv.scan(inv::ROOT) }

    it 'lists every variable the code reads' do
      problems = list.missing_from_list(found, list.listed)
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'has no entry for a variable nothing reads' do
      problems = list.unread_entries(found, list.listed)
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'names exactly the files that read each variable' do
      problems = list.read_in_mismatches(found, list.listed)
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'reports a variable read in code but missing from the list' do
      found = { 'FOO_BAR' => ['app/x.rb'], 'KNOWN' => ['lib/y.rb'] }
      expect(list.missing_from_list(found, { 'KNOWN' => ['lib/y.rb'] }))
        .to eq(['FOO_BAR is read in app/x.rb but missing from docs/env_vars.yml'])
    end

    it 'reports a listed variable nothing reads' do
      expect(list.unread_entries({ 'KNOWN' => ['lib/y.rb'] }, { 'KNOWN' => ['lib/y.rb'], 'STALE' => ['app/z.rb'] }))
        .to eq(['STALE is in docs/env_vars.yml but nothing reads it'])
    end

    it 'reports a read_in that misses or adds a path, naming the variable and the paths' do
      found = { 'FOO' => %w[app/a.rb lib/b.rb] }
      problems = list.read_in_mismatches(found, { 'FOO' => %w[app/a.rb config/c.rb] })
      expect(problems.size).to eq(1)
      expect(problems.first).to include('FOO', 'missing ["lib/b.rb"]', 'extra ["config/c.rb"]')
      expect(list.read_in_mismatches(found, { 'FOO' => %w[lib/b.rb app/a.rb] })).to be_empty
    end
  end

  describe 'scanner' do
    def reads(source, path = 'app/x.rb') = inv.reads(path, source)

    it "finds ENV['X']" do
      expect(reads("a = ENV['SINGLE_Q']\n")).to eq(['SINGLE_Q'])
    end

    it 'finds ENV["X"]' do
      expect(reads(%(a = ENV["DOUBLE_Q"].presence\n))).to eq(['DOUBLE_Q'])
    end

    it "finds ENV.fetch('X')" do
      expect(reads("ENV.fetch('FETCH_ONLY')\n")).to eq(['FETCH_ONLY'])
    end

    it "finds ENV.fetch('X', d)" do
      expect(reads("ENV.fetch('FETCH_DEFAULT', 3).to_i\n")).to eq(['FETCH_DEFAULT'])
    end

    it "finds ENV.fetch('X') { }" do
      expect(reads(%(ENV.fetch("FETCH_BLOCK") { ENV.fetch("INNER", 3) }\n))).to eq(%w[FETCH_BLOCK INNER])
    end

    it "finds ENV.key?('X')" do
      expect(reads("return unless ENV.key?('KEY_Q')\n")).to eq(['KEY_Q'])
    end

    it "counts ENV['X'] = assignments and ||= as reads" do
      expect(reads("ENV['ASSIGNED'] = ''\nENV['OR_ASSIGNED'] ||= 'x'\n")).to eq(%w[ASSIGNED OR_ASSIGNED])
    end

    it 'finds every read on one line' do
      expect(reads("x = ENV['A_ONE'] || ENV.fetch('B_TWO', nil)\n")).to eq(%w[A_ONE B_TWO])
    end

    it 'finds reads inside ERB in views' do
      erb = %(<% if ENV['VIEW_FLAG'].present? %>\n  <meta content="<%= ENV["VIEW_VALUE"] %>">\n<% end %>\n)
      expect(reads(erb, 'app/views/layouts/_x.html.erb')).to eq(%w[VIEW_FLAG VIEW_VALUE])
    end

    it 'finds reads inside ERB in config/*.yml' do
      yml = %(production:\n  pool: <%= ENV.fetch("YML_POOL") { 5 } %>\n  url: <%= ENV['YML_URL'] %>\n)
      expect(reads(yml, 'config/database.yml')).to eq(%w[YML_POOL YML_URL])
    end

    it 'finds names of any case and length' do
      expect(reads("ENV['CI']\nENV.fetch('password', nil)\nENV['X']\n")).to eq(%w[CI X password])
    end

    it 'does not take a constant ending in ENV, or a lowercase env hash, as a read' do
      expect(reads("Integer(MY_ENV['NOPE'])\nrequest.env['rack.input']\nENV_KEY = 'ALSO_NOPE'\n")).to eq([])
    end

    it 'ignores comment-only lines' do
      ruby = "# ENV['RB_COMMENT']\n  # ENV.fetch('INDENTED_COMMENT')\nENV['REAL'] # ENV['TRAILING']\n"
      expect(reads(ruby)).to eq(%w[REAL TRAILING])
      yml = %(#  url: <%= ENV["MY_APP_DATABASE_URL"] %>\n  # password: <%= ENV["SECRET_PW"] %>\n) +
            %(url: <%= ENV['DATABASE_URL'] %>\n)
      expect(reads(yml, 'config/database.yml')).to eq(['DATABASE_URL'])
      erb = %(<%# ENV['ERB_COMMENT'] %>\n<%= ENV['ERB_REAL'] %>\n)
      expect(reads(erb, 'app/views/x.html.erb')).to eq(['ERB_REAL'])
      expect(reads("# web: ENV['PROC_COMMENT']\nweb: bundle exec puma\n", 'Procfile')).to eq([])
    end

    it 'finds the names behind each known indirection' do
      expect(reads("  ENV_KEY = 'HOSTS_VAR'\n  def from_env(env = ENV) = parse(env[ENV_KEY])\n",
                   'lib/allowed_hosts.rb')).to eq(['HOSTS_VAR'])
      expect(reads("  ENV_KEY = 'REDIS_VAR'\n  env.fetch(ENV_KEY, DEFAULT_URL)\n", 'lib/redis_config.rb'))
        .to eq(['REDIS_VAR'])
      expect(reads("  ENV_KEYS = %w[REV_ONE REV_TWO].freeze\n", 'lib/app_revision.rb')).to eq(%w[REV_ONE REV_TWO])
      expect(reads("  DAILY_LIMIT_ENV = 'SWEEP_VAR'\n", 'app/services/photo_moderation_sweep.rb')).to eq(['SWEEP_VAR'])
      push = "p8_key: credential('APNS_P8_ONE', :p8_key),\nkey_id: credential('APNS_TWO', :key_id)\n"
      expect(reads(push, 'app/jobs/send_push_notification_job.rb')).to eq(%w[APNS_P8_ONE APNS_TWO])
      expect(reads("cred(:azure_one).present? && cred(:azure_two).present?\n", 'lib/azure_healthcheck.rb'))
        .to eq(%w[azure_one azure_two])
      expect(inv.patterns('lib/feature_flag.rb')).to eq(['FEATURE_*'])
    end

    it 'applies an indirection only in its own file' do
      expect(reads("  ENV_KEY = 'ELSEWHERE'\ncredential('APNS_ELSEWHERE', :x)\n", 'lib/other.rb')).to eq([])
      expect(inv.patterns('lib/other.rb')).to eq([])
    end

    it 'reports a dynamic read with its file and line' do
      source = "a = 1\nENV[some_var]\nENV.fetch(key.to_s, nil)\nenv[name]\nENV.key?(k)\nENV.fetch(\"X_\#{suffix}\")\n"
      expect(inv.dynamic_reads('app/x.rb', source)).to eq([
                                                            'app/x.rb:2: ENV[some_var]',
                                                            'app/x.rb:3: ENV.fetch(key.to_s, nil)',
                                                            'app/x.rb:4: env[name]',
                                                            'app/x.rb:5: ENV.key?(k)',
                                                            "app/x.rb:6: ENV.fetch(\"X_\#{suffix}\")"
                                                          ])
    end

    it 'allows a dynamic read only where its indirection lives' do
      expect(inv.dynamic_reads('lib/azure_healthcheck.rb', "ENV.fetch(key.to_s, nil)\n")).to eq([])
      expect(inv.dynamic_reads('lib/feature_flag.rb', "env.fetch(key(name), default_value)\n")).to eq([])
      expect(inv.dynamic_reads('lib/feature_flag.rb', "ENV[other]\n")).to eq(['lib/feature_flag.rb:1: ENV[other]'])
      expect(inv.dynamic_reads('app/x.rb', "env.fetch(key(name), d)\n")).to eq(['app/x.rb:1: env.fetch(key(name), d)'])
    end

    it 'does not report literal reads or comment-only lines as dynamic' do
      source = "ENV['A']\nenv['action_dispatch.request_id']\n# ENV[whatever]\n"
      expect(inv.dynamic_reads('app/x.rb', source)).to eq([])
    end
  end

  describe 'the real tree' do
    it 'every known indirection is still present in its file' do
      problems = inv::INDIRECTIONS.filter_map do |ind|
        path = File.join(inv::ROOT, ind[:path])
        source = File.exist?(path) ? inv.read_source(inv::ROOT, ind[:path]) : ''
        next if source.match?(ind[:present]) && source.match?(ind[:dynamic]) &&
                (ind[:pattern] || ind[:names].call(source).any?)

        "#{ind[:label]} is no longer where the scanner expects it in #{ind[:path]}: update EnvVarInventory"
      end
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'has no dynamic ENV read outside the known indirections' do
      problems = inv.files(inv::ROOT).flat_map do |rel|
        inv.dynamic_reads(rel, inv.read_source(inv::ROOT, rel))
      end
      expect(problems).to be_empty, "ENV read with a non-literal name:\n#{problems.join("\n")}"
    end

    it 'scans app, config, lib and the Procfile only' do
      files = inv.files(inv::ROOT)
      expect(files).to include('Procfile', 'config/database.yml', 'app/views/layouts/_meta.html.erb',
                               'lib/tasks/trophies.rake', 'config/environments/test.rb')
      expect(files.map { |f| f.split('/').first }.uniq.sort).to eq(%w[Procfile app config lib])
    end
  end

  describe 'secret-bearing files' do
    it 'never scans .env files, credentials or keys' do
      Dir.mktmpdir do |root|
        secret = %w[
          .env .env.production app/.env.rb config/.env.yml
          config/credentials/production.yml config/credentials/production.key
          config/credentials.yml.enc config/master.key config/production.key lib/tasks/thing.rb.enc
        ]
        kept = %w[Procfile app/models/a.rb config/app.yml config/x.yml.erb lib/tasks/t.rake]
        (secret + kept).each do |rel|
          FileUtils.mkdir_p(File.dirname(File.join(root, rel)))
          File.write(File.join(root, rel), "ENV['FROM_#{rel.gsub(/\W/, '_').upcase}']\n")
        end

        expect(inv.files(root)).to eq(kept.sort)
        secret.each { |rel| expect(inv.excluded?(rel)).to be(true), rel }

        opened = []
        allow(File).to receive(:read).and_wrap_original do |original, path, *rest, **opts|
          opened << path.to_s
          original.call(path, *rest, **opts)
        end
        inv.scan(root)
        expect(opened.map { |p| p.delete_prefix("#{root}/") }).to match_array(kept)
      end
    end
  end
end
