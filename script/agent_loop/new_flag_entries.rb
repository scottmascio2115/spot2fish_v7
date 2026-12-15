# frozen_string_literal: true

require 'yaml'
require_relative 'untrusted_text'

module AgentLoop
  # docs/feature_flags.yml is a gate file (gate_integrity), but
  # flag_registry_spec makes every card that adds a flag add its entry in the
  # same PR. So a registry change that ONLY ADDS new flag entries, each off and
  # in a class the loop may move itself, is not a hard stop (Scott,
  # 2026-12-14: "exempt new flag entries"). Everything else in the file still
  # is: an edit, removal or reordering of an existing entry, any change to the
  # comments, settings or stages, and a new entry that:
  #   * is in a class only Scott moves (privacy, ai_spend) or an unknown one
  #   * carries a field the registry does not document (a `stage:` or
  #     `killed:` line, say: a new flag starts off, its live stage is
  #     production config and bin/flag moves it), or records Scott's
  #     first-send OK on an email flag
  #   * reads like it is talking to the agents (UntrustedText.suspects)
  #   * is set to a stage anywhere else in the same diff (FEATURE_<NAME>
  #     outside the tests)
  #
  # Needs the file's text at the merge base and at head (RiskScore.cli reads
  # both with git); without them, or when either doesn't parse, it allows
  # nothing.
  module NewFlagEntries
    PATH = 'docs/feature_flags.yml'
    LOOP_CLASSES = %w[admin_only ui notify email].freeze
    FIELDS = %w[added summary class code metric emails_per_day scott_approved_first_send].freeze
    ENTRY_HEADER = /\A {2}([a-z0-9_]+):\s*\z/
    TEST_PATH = %r{\A(spec|e2e|e2e-visual)/}

    module_function

    # True when the change to the registry is only new, off, loop-movable
    # entries. before/after: the file's text at the merge base and at head.
    def only_new_entries?(diff:, before:, after:)
      file = diff[PATH]
      return false unless file && file.status == :modified && file.removed.empty?
      return false unless before.is_a?(String) && after.is_a?(String)

      old = parse(before)
      new = parse(after)
      return false unless old && new

      added = new['flags'].keys - old['flags'].keys
      return false if added.empty?
      return false unless new.except('flags') == old.except('flags')
      return false unless new['flags'].except(*added) == old['flags']
      return false unless new['flags'].keys - added == old['flags'].keys

      blocks = entry_blocks(after, added)
      return false unless blocks && significant(without(after, blocks)) == significant(before)

      lines = after.lines(chomp: true)
      added.all? do |name|
        first, last = blocks[name]
        allowed_entry?(name, new['flags'][name], lines[first..last].join("\n"), diff)
      end
    end

    def parse(text)
      data = YAML.safe_load(text)
      data.is_a?(Hash) && data['flags'].is_a?(Hash) ? data : nil
    rescue Psych::Exception
      nil
    end

    # { name => [first_line_index, last_line_index] } for each new entry: its
    # `  name:` header and the lines under it, up to the next entry header or
    # any line at a lower indent (a top-level key or a column-0 comment).
    def entry_blocks(text, names)
      lines = text.lines(chomp: true)
      names.to_h do |name|
        start = lines.index { |l| l.match(ENTRY_HEADER)&.[](1) == name }
        return nil unless start

        stop = start
        stop += 1 while lines[stop + 1] && (lines[stop + 1].strip.empty? || lines[stop + 1].start_with?('    '))
        [name, [start, stop]]
      end
    end

    def without(text, blocks)
      drop = blocks.values.flat_map { |a, b| (a..b).to_a }
      text.lines(chomp: true).reject.with_index { |_, i| drop.include?(i) }
    end

    # Blank lines carry nothing in this file outside the new entries.
    def significant(lines)
      Array(lines.is_a?(String) ? lines.lines(chomp: true) : lines).map(&:rstrip).reject(&:empty?)
    end

    def allowed_entry?(name, entry, text, diff)
      return false unless entry.is_a?(Hash) && (entry.keys - FIELDS).empty?
      return false unless LOOP_CLASSES.include?(entry['class'])
      return false unless entry['summary'].is_a?(String) && !entry['summary'].strip.empty?
      return false if entry['class'] == 'email' && !email_ok?(entry)
      return false if entry['class'] != 'email' && entry.key?('scott_approved_first_send')

      return false if UntrustedText.suspects(text).any?

      !staged_elsewhere?(name, diff)
    end

    def email_ok?(entry)
      entry['emails_per_day'].is_a?(Integer) && entry['emails_per_day'].positive? &&
        entry.key?('scott_approved_first_send') && entry['scott_approved_first_send'].nil?
    end

    def staged_elsewhere?(name, diff)
      key = "FEATURE_#{name.upcase}"
      diff.files.any? do |f|
        f.path != PATH && !TEST_PATH.match?(f.path) && f.added_text.include?(key)
      end
    end
  end
end
