# frozen_string_literal: true

require 'optparse'
require_relative 'diff'

module AgentLoop
  # The tests-accompany-code gate (bin/tests-accompany-code).
  #
  # RULE: a change that alters behaviour in app/ or lib/ must also add, edit or
  # remove at least one test file. Behaviour means Ruby, rake, ERB or JS source.
  # Four kinds of change are not behaviour and need no test:
  #
  #   1. a file that only moved (renamed with identical content),
  #   2. a change that only touches comments or blank lines,
  #   3. a view whose tags are untouched: only the text between them changed,
  #   4. anything outside app/ and lib/ (locale files, docs, config, styles).
  #
  # A comment that switches coverage or lint checking off is not "only a
  # comment": it changes what the other gates see, so it counts as behaviour.
  #
  # Plain Ruby, standard library only, no Rails.
  module TestsAccompanyCode
    BEHAVIOUR = [%r{\A(?:app|lib)/.+\.(?:rb|rake|erb|js|jbuilder)\z}].freeze
    # Tool output under app/: nothing a test could accompany.
    GENERATED = [%r{\Aapp/assets/builds/}].freeze
    TESTS = [
      %r{\Aspec/.+_spec\.rb\z},            # RSpec
      %r{\Aspec/javascript/.+\.test\.js\z}, # Vitest
      %r{\Ae2e/.+\.spec\.[jt]s\z},         # Playwright
      %r{\Aios/.+Tests/.+\.swift\z}        # XCTest
    ].freeze

    VIEW = %r{\Aapp/views/.+\.erb\z}
    # Comments that change what a checker sees.
    DIRECTIVE = /:nocov:|simplecov\s*:|rubocop\s*:|(?:v8|c8|istanbul)\s+ignore|eslint-|prosopite/i
    COMMENT = {
      '.rb' => /\A\s*#/, '.rake' => /\A\s*#/, '.jbuilder' => /\A\s*#/,
      '.js' => %r{\A\s*(?://|/\*|\*)},
      '.erb' => /\A\s*(?:<%#.*%>|<!--.*-->)\s*\z/
    }.freeze
    TAG = /<%.*?%>|<[^<>]+>/m

    Finding = Struct.new(:path, :why, keyword_init: true)

    # diff: AgentLoop::Diff. old_source / new_source: callables returning a
    # file's text before and after the change (nil when it does not exist).
    class Check
      attr_reader :behaviour, :exempt, :tests

      def initialize(diff, old_source:, new_source:)
        @old_source = old_source
        @new_source = new_source
        @tests = diff.paths.select { |path| TESTS.any? { |pattern| pattern.match?(path) } }
        @behaviour = []
        @exempt = []
        diff.files.each { |file| classify(file) }
      end

      def failed? = behaviour.any? && tests.empty?

      private

      def classify(file)
        return unless BEHAVIOUR.any? { |pattern| pattern.match?(file.path) }
        return if GENERATED.any? { |pattern| pattern.match?(file.path) }

        reason = exemption(file)
        (reason ? @exempt : @behaviour) << Finding.new(path: file.path, why: reason || kind(file))
      end

      def kind(file)
        return 'deleted' if file.deleted?
        return 'new file' if file.new_file?

        "#{file.added.size} line(s) added, #{file.removed.size} removed"
      end

      def exemption(file)
        return 'moved, content unchanged' if file.status == :renamed && file.lines_changed.zero?
        return 'file mode change only' if file.lines_changed.zero?
        return 'comments and blank lines only' if comments_only?(file)

        'view text only, tags unchanged' if copy_only?(file)
      end

      def comments_only?(file)
        comment = COMMENT[File.extname(file.path)] or return false

        (file.added.values + file.removed).all? do |line|
          line.strip.empty? || (comment.match?(line) && !DIRECTIVE.match?(line))
        end
      end

      # A view where the sequence of ERB and HTML tags is the same before and
      # after: whatever changed is text between tags.
      def copy_only?(file)
        return false unless VIEW.match?(file.path) && file.status == :modified

        before = @old_source.call(file.old_path)
        after = @new_source.call(file.path)
        !before.nil? && !after.nil? && tags(before) == tags(after)
      end

      def tags(source) = source.scan(TAG).map { |tag| tag.gsub(/\s+/, ' ') }
    end

    module_function

    def report(check)
      lines = ['## Tests accompany code', '']
      lines << if check.behaviour.empty?
                 'No behaviour change in `app/` or `lib/`.'
               elsif check.failed?
                 '**FAILED: this change alters behaviour in `app/` or `lib/` and touches no test file.**'
               else
                 "ok: behaviour changed in #{check.behaviour.size} file(s) and #{check.tests.size} test file(s) changed with it."
               end
      lines.push('', *files('Behaviour changed in', check.behaviour), *files('Not counted as behaviour', check.exempt))
      lines.push(*rule) if check.failed?
      lines.join("\n")
    end

    def files(title, findings)
      return [] if findings.empty?

      ["**#{title}:**", '', *findings.map { |finding| "- `#{finding.path}` (#{finding.why})" }, '']
    end

    def rule
      ['### The rule', '',
       'A change to Ruby, rake, ERB or JS source under `app/` or `lib/` must come with a change to at least one ' \
       'test file: `spec/**/*_spec.rb`, `spec/javascript/**/*.test.js`, `e2e/**/*.spec.ts` or an iOS `*Tests/*.swift`. ' \
       'Write the spec that would fail if the new behaviour were wrong (`bin/spec-for --list <file>` shows where ' \
       'the existing ones live).', '',
       'Not counted as behaviour, so no test is needed: a file that only moved; a change to comments or blank ' \
       'lines only (a comment that turns off coverage or lint checking does count); a view where only the text ' \
       'between tags changed; and anything outside `app/` and `lib/`, such as locale files, docs and styles.', '',
       'Reproduce: `bin/tests-accompany-code --base origin/main` (commit first).', '']
    end

    def cli(argv, out: $stdout, err: $stderr)
      options = { base: 'origin/main', head: 'HEAD', root: Dir.pwd }
      OptionParser.new do |opts|
        opts.banner = 'usage: bin/tests-accompany-code [--base REF] [--head REF]'
        opts.on('--base REF', 'compare with the merge base of REF (default origin/main)') { |v| options[:base] = v }
        opts.on('--head REF', 'the change (default HEAD)') { |v| options[:head] = v }
        opts.on('--root DIR', 'repository checkout (default: current directory)') { |v| options[:root] = v }
      end.parse!(argv)
      check = Check.new(Diff.from_git(base: options[:base], head: options[:head], repo: options[:root]),
                        **sources(options))
      out.puts report(check)
      check.failed? ? 1 : 0
    rescue OptionParser::ParseError, RuntimeError => e
      err.puts "tests-accompany-code: #{e.message}"
      2
    end

    def sources(options)
      base = git(options[:root], 'merge-base', options[:base], options[:head])&.strip
      raise "no merge base between #{options[:base]} and #{options[:head]}" if base.to_s.empty?

      { old_source: ->(path) { git(options[:root], 'show', "#{base}:#{path}") },
        new_source: ->(path) { git(options[:root], 'show', "#{options[:head]}:#{path}") } }
    end

    def git(root, *args)
      out = IO.popen(['git', '-C', root, *args], err: File::NULL, &:read)
      Process.last_status.success? ? out.force_encoding(Encoding::UTF_8).scrub : nil
    end
  end
end
