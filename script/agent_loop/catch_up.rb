# frozen_string_literal: true

require 'json'
require 'open3'

module AgentLoop
  # Decides whether a card branch's catch-up merge with main is "clean"
  # (docs/agent_workflow.md, step 7), so the orchestrator re-runs only what a
  # clean catch-up needs instead of review, QA and every check again.
  #
  #   bin/catch-up-check --old-base A --old-head B --new-main C --new-head D [--json]
  #
  # Clean means all of these hold:
  #   1. merging old head with new main by hand gives exactly the new head's
  #      tree (`git merge-tree`): no conflicts, and nothing was edited in the
  #      merge;
  #   2. no file main changed since the old base is in the card's diff, except
  #      the shared registries in REGISTRIES, which nearly every card and
  #      release edits in different places;
  #   3. the card's diff is the same before and after: `git diff A B` equals
  #      `git diff C D` apart from `index` lines, and for a registry file that
  #      both sides changed, the card's own added and removed lines are the
  #      same, in order (line numbers and context move when main edits the
  #      same file).
  # The registries stay checked as a whole by CI (`bin/app-map --check`).
  class CatchUp
    REGISTRIES = %w[docs/app_map.yml].freeze
    EXIT = { clean: 0, not_clean: 1, error: 2 }.freeze

    class Error < StandardError; end

    def initialize(old_base:, old_head:, new_main:, new_head:, repo: Dir.pwd)
      @old_base = old_base
      @old_head = old_head
      @new_main = new_main
      @new_head = new_head
      @repo = repo
    end

    def call
      reasons = []
      reasons.concat(merge_reasons)
      reasons.concat(overlap_reasons)
      reasons.concat(identity_reasons)
      { 'verdict' => reasons.empty? ? 'clean' : 'not_clean', 'reasons' => reasons,
        'registries_on_both_sides' => shared & REGISTRIES,
        'shas' => { 'old_base' => @old_base, 'old_head' => @old_head, 'new_main' => @new_main,
                    'new_head' => @new_head } }
    end

    def self.cli(argv, out: $stdout)
      opts = parse(argv)
      json = opts.delete(:json)
      result = new(**opts).call
      if json
        out.puts JSON.pretty_generate(result)
      else
        out.puts "Catch-up: #{result['verdict'] == 'clean' ? 'clean' : 'not clean'}"
        result['reasons'].each { |r| out.puts "  - #{r}" }
        result['registries_on_both_sides'].each { |f| out.puts "  (registry #{f} changed on both sides: allowed)" }
      end
      result['verdict'] == 'clean' ? EXIT[:clean] : EXIT[:not_clean]
    rescue Error, ArgumentError, KeyError => e
      warn "bin/catch-up-check: #{e.message}"
      warn 'usage: bin/catch-up-check --old-base A --old-head B --new-main C --new-head D [--json]'
      EXIT[:error]
    end

    def self.parse(argv)
      argv = argv.dup
      opts = {}
      keys = { '--old-base' => :old_base, '--old-head' => :old_head, '--new-main' => :new_main,
               '--new-head' => :new_head, '--repo' => :repo }
      until argv.empty?
        arg = argv.shift
        if arg == '--json' then opts[:json] = true
        elsif keys.key?(arg) then opts[keys[arg]] = argv.shift.to_s
        else raise ArgumentError, "unknown argument #{arg}"
        end
      end
      missing = %i[old_base old_head new_main new_head] - opts.keys
      raise ArgumentError, "missing #{missing.map { |k| "--#{k.to_s.tr('_', '-')}" }.join(', ')}" if missing.any?

      opts
    end

    private

    def merge_reasons
      out, status = git_status('merge-tree', '--write-tree', '--no-messages', @old_head, @new_main)
      return ['merging the old head with the new main conflicts'] unless status.success?

      merged = out.lines.first.to_s.strip
      new_tree = git('rev-parse', "#{@new_head}^{tree}").strip
      return [] if merged == new_tree

      changed = git('diff', '--name-only', merged, new_tree).split("\n")
      ["the new head differs from a plain merge of the old head and main in: #{changed.join(', ')}"]
    end

    def overlap_reasons
      (shared - REGISTRIES).map { |f| "main changed #{f}, which the card's diff touches" }
    end

    def identity_reasons
      old_files = names(@old_base, @old_head)
      new_files = names(@new_main, @new_head)
      reasons = []
      (old_files | new_files).sort.each do |file|
        before = file_diff(@old_base, @old_head, file)
        after = file_diff(@new_main, @new_head, file)
        same = if shared.include?(file) && REGISTRIES.include?(file)
                 changed_lines(before) == changed_lines(after)
               else
                 strip_index(before) == strip_index(after)
               end
        reasons << "the card's diff of #{file} differs after the catch-up" unless same
      end
      reasons
    end

    def shared
      @shared ||= names(@old_base, @new_main) & names(@old_base, @old_head)
    end

    def names(from, to) = git('diff', '--name-only', from, to).split("\n")

    def file_diff(from, to, file) = git('diff', '--no-color', '--no-ext-diff', from, to, '--', file)

    def strip_index(diff) = diff.lines.grep_v(/\Aindex /).join

    def changed_lines(diff)
      diff.lines.select { |l| l.start_with?('+', '-') && !l.start_with?('+++', '---') }
    end

    def git(*args)
      out, status = git_status(*args)
      raise Error, "git #{args.join(' ')} failed" unless status.success?

      out
    end

    def git_status(*)
      out, _err, status = Open3.capture3('git', '-C', @repo, *)
      [out.force_encoding(Encoding::UTF_8).scrub, status]
    end
  end
end
