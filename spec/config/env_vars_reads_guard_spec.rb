# frozen_string_literal: true

require 'rails_helper'
require 'ripper'
require 'erb'
require 'yaml'

# Independent check on docs/env_vars.yml (card S2F-123, QA). The inventory spec
# finds reads with regexes; this one lexes the same files with Ripper (ERB is
# compiled to Ruby first), so `ENV` inside strings and comments is ignored and
# every real use of the ENV constant is seen, whatever its spacing or method.
# A use that is not a plain literal read (ENV['X'], ENV.fetch('X' ...),
# ENV.key?('X')) must sit in one of the files whose indirection the inventory
# spec already explains; anything else (ENV.values_at, ENV.select, ENV.fetch 'X'
# without parentheses, a new `env = ENV` injection) would let a variable slip
# past the list, so it fails naming the file and line.
module EnvVarLexGuard
  ROOT = File.expand_path('../..', __dir__)
  LIST_PATH = 'docs/env_vars.yml'
  GLOBS = %w[app/**/*.{rb,erb} config/**/*.{rb,yml,erb} lib/**/*.{rb,rake} Procfile].freeze
  SECRET = lambda { |rel|
    File.basename(rel).start_with?('.env') || rel.start_with?('config/credentials/') || rel.end_with?('.key', '.enc')
  }

  # Files where a non-literal use of ENV is a known, explained indirection.
  INDIRECTION_FILES = %w[
    lib/allowed_hosts.rb lib/redis_config.rb lib/app_revision.rb lib/feature_flag.rb
    lib/azure_healthcheck.rb app/services/photo_moderation_sweep.rb app/jobs/send_push_notification_job.rb
  ].freeze

  STRING = %i[on_tstring_beg on_tstring_content on_tstring_end].freeze
  # Token shapes after ENV that make a literal read: ['X'], .fetch('X', .key?('X'.
  LITERAL_SHAPES = [[:on_lbracket, *STRING], [:on_period, :fetch, :on_lparen, *STRING],
                    [:on_period, :key?, :on_lparen, *STRING]].freeze
  SKIP = %i[on_sp on_ignored_nl].freeze

  module_function

  def files
    paths = GLOBS.flat_map { |glob| Dir.glob(glob, base: ROOT) }
    paths.select { |r| File.file?(File.join(ROOT, r)) }.reject(&SECRET).uniq.sort
  end

  # Ruby source for any scanned file: ERB compiled, YAML comment lines blanked
  # first (the card does not count `# url: <%= ENV[...] %>`), line count kept.
  def ruby_source(rel, text)
    return text if rel.end_with?('.rb', '.rake')

    text = text.gsub(/^\s*#.*$/, '') if rel.end_with?('.yml')
    return text.gsub(/^\s*#.*$/, '') if rel == 'Procfile'

    ERB.new(text, trim_mode: '-').src.sub(/\A#coding:[^\n]*\n/, '') # keep line numbers
  end

  # [[name_or_nil, line, code]] for every ENV constant token in `source`:
  # name is the literal variable name, nil when the use is not a literal read.
  def uses(source)
    tokens = Ripper.lex(source).reject { |t| SKIP.include?(t[1]) }
    tokens.each_index.filter_map do |i|
      next unless env_const?(tokens, i)

      line = tokens[i][0][0]
      [literal_name(tokens, i), line, source.lines[line - 1].to_s.strip]
    end
  end

  # The ENV constant itself (not Foo.ENV, ENV_KEY or MY_ENV).
  def env_const?(tokens, index)
    return false unless tokens[index][1] == :on_const && tokens[index][2] == 'ENV'

    !(index.positive? && tokens[index - 1][1] == :on_period)
  end

  def literal_name(tokens, index)
    after = tokens[(index + 1)..(index + 6)].to_a.map { |t| kind(t) }
    shape = LITERAL_SHAPES.find { |s| after.first(s.size) == s }
    tokens[index + shape.size - 1][2] if shape
  end

  # A method name counts by its text (fetch, key?), anything else by token type.
  def kind(token) = token[1] == :on_ident ? token[2].to_sym : token[1]

  def scan
    files.each_with_object({ names: Hash.new { |h, k| h[k] = [] }, other: [] }) do |rel, acc|
      uses(ruby_source(rel, File.read(File.join(ROOT, rel), encoding: 'UTF-8'))).each do |name, line, code|
        if name then acc[:names][name] |= [rel]
        else acc[:other] << [rel, line, code]
        end
      end
    end
  end

  def unexplained(other)
    other.reject { |rel, _, _| INDIRECTION_FILES.include?(rel) }.map { |rel, line, code| "#{rel}:#{line}: #{code}" }
  end

  def list_entries
    data = YAML.safe_load_file(File.join(ROOT, LIST_PATH))
    Array(data['variables']) + Array(data['patterns'])
  end
end

RSpec.describe 'Environment variable reads, lexed (docs/env_vars.yml guard)' do
  let(:guard) { EnvVarLexGuard }

  describe 'lexer' do
    def uses(src) = guard.uses(src).map { |name, line, _| [name, line] }

    it 'reads the literal forms the inventory recognises, whatever the spacing' do
      src = "ENV['A']\nENV[\"B\"]\nENV.fetch('C')\nENV.fetch( 'D', nil)\nENV.key?('E')\nENV .fetch('F') { 1 }\n"
      expect(uses(src)).to eq([['A', 1], ['B', 2], ['C', 3], ['D', 4], ['E', 5], ['F', 6]])
    end

    it 'reports every other use of ENV as not a literal read' do
      src = <<~RUBY
        ENV.values_at('A')
        ENV.select { |k, _| k.start_with?('QA_') }
        ENV.fetch 'NO_PAREN'
        def x(env = ENV) = env['INJECTED']
        ENV.fetch("X_\#{y}")
        ENV.to_h['B']
      RUBY
      expect(uses(src)).to eq([[nil, 1], [nil, 2], [nil, 3], [nil, 4], [nil, 5], [nil, 6]])
    end

    it 'ignores ENV in comments, strings and other constants' do
      src = "# ENV['A']\nabort('X is not set (ENV or credentials).')\nMY_ENV['B']\nENV_KEY = 'C'\nFoo::ENV_X\n"
      expect(uses(src)).to eq([])
    end

    it 'reads ERB in views and config YAML, skipping ERB and YAML comments' do
      erb = "<%# ENV['GONE'] %>\n<% if ENV['SHOWN'] %>\n<%= ENV.fetch(\"ALSO\") { 1 } %>\n<% end %>\n"
      expect(guard.uses(guard.ruby_source('app/views/a.html.erb', erb)).map(&:first)).to eq(%w[SHOWN ALSO])
      yml = "a:\n#  url: <%= ENV[\"COMMENTED\"] %>\n  url: <%= ENV['REAL'] %>\n"
      expect(guard.uses(guard.ruby_source('config/x.yml', yml)).map { |n, l, _| [n, l] }).to eq([['REAL', 3]])
    end

    it 'allows a non-literal use only in a known indirection file' do
      other = [['lib/redis_config.rb', 15, 'def url(env = ENV)'], ['lib/new_thing.rb', 3, 'def x(env = ENV)']]
      expect(guard.unexplained(other)).to eq(['lib/new_thing.rb:3: def x(env = ENV)'])
    end
  end

  describe 'the real tree' do
    let(:result) { guard.scan }
    let(:entries) { guard.list_entries }

    it 'uses ENV other than as a literal read only in the known indirection files' do
      problems = guard.unexplained(result[:other])
      expect(problems).to be_empty,
                          "ENV used other than ENV['X'] / ENV.fetch('X') / ENV.key?('X'):\n#{problems.join("\n")}"
    end

    it 'has an entry, with that file in read_in, for every literal read the lexer finds' do
      listed = entries.to_h { |e| [e['name'], Array(e['read_in'])] }
      problems = result[:names].flat_map do |name, paths|
        next ["#{name} (read in #{paths.join(', ')}) is missing from #{guard::LIST_PATH}"] unless listed.key?(name)

        (paths - listed[name]).map { |p| "#{name} is read in #{p} but read_in does not list it" }
      end
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'explains every entry the lexer cannot see literally by an indirection file in its read_in' do
      problems = entries.reject { |e| result[:names].key?(e['name']) }.filter_map do |e|
        next if Array(e['read_in']).intersect?(guard::INDIRECTION_FILES)

        "#{e['name']} is listed but no file reads it literally or through a known indirection"
      end
      expect(problems).to be_empty, problems.join("\n")
    end

    it 'marks every name that looks like a credential as secret' do
      credential = Regexp.union(/(?:\A|_)(?:DSN|PASSWORD|SECRET(?:_KEY)?|TOKEN|ACCESS_KEY|API_KEY|P8_KEY)\z/i,
                                /_URL\z/i)
      problems = entries.select { |e| e['name'].match?(credential) && e['secret'] != true }.pluck('name')
      expect(problems).to be_empty, "listed as secret: false but name looks like a credential: #{problems.join(', ')}"
    end
  end
end
