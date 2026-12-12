# frozen_string_literal: true

require 'yaml'

module Ci
  # The workflow files under .github/workflows, read the way GitHub reads them:
  # which events start each one, and which changed files or branches its
  # filters let through. The CI gate (gate.rb) uses this to know which
  # workflows MUST have run for a commit; the policy check (workflow_policy.rb)
  # uses it to walk every job.
  #
  # Plain Ruby, standard library only: the gate runs it with the runner's own
  # Ruby, before (and without) a bundle install.
  class Workflow
    DIR = '.github/workflows'
    DEFAULT_PULL_REQUEST_TYPES = %w[opened synchronize reopened].freeze

    attr_reader :path, :source, :data

    def self.all(root = Dir.pwd)
      Dir.glob(File.join(root, DIR, '*.{yml,yaml}')).map do |file|
        new(path: file.delete_prefix("#{root}/"), source: File.read(file))
      end
    end

    def initialize(path:, source:)
      @path = path
      @source = source
      @data = YAML.safe_load(source, aliases: true) || {}
    end

    def name = data['name'] || path
    def jobs = data['jobs'] || {}

    # YAML 1.1 reads a bare `on` key as the boolean true.
    def triggers
      @triggers ||= case (raw = data.key?('on') ? data['on'] : data[true])
                    when String then { raw => {} }
                    when Array then raw.to_h { |event| [event, {}] }
                    when Hash then raw.transform_values { |config| config || {} }
                    else {}
                    end
    end

    def trigger?(event) = triggers.key?(event)

    def pull_request_types
      return [] unless trigger?('pull_request')

      triggers['pull_request'].fetch('types', DEFAULT_PULL_REQUEST_TYPES)
    end

    # Would GitHub start this workflow for `event` on `branch` (the base branch
    # of a pull request, the pushed branch of a push) given `changed_files`?
    # A nil file list means "unknown", and counts as a match: the gate must
    # expect a workflow it cannot rule out.
    def applies?(event:, branch:, changed_files:)
      return false unless trigger?(event)

      config = triggers[event]
      return false unless config.is_a?(Hash)

      branch_matches?(config, branch) && paths_match?(config, changed_files)
    end

    private

    def branch_matches?(config, branch)
      if config['branches']
        Glob.selected?(config['branches'], branch)
      elsif config['branches-ignore']
        !Glob.selected?(config['branches-ignore'], branch)
      else
        true
      end
    end

    def paths_match?(config, files)
      return true if files.nil?

      if config['paths']
        files.any? { |file| Glob.selected?(config['paths'], file) }
      elsif config['paths-ignore']
        files.any? { |file| !Glob.selected?(config['paths-ignore'], file) }
      else
        true
      end
    end
  end

  # GitHub's filter patterns for `paths` and `branches`
  # (docs: "Workflow syntax", filter pattern cheat sheet):
  #   *      any characters except /
  #   **     any characters including /  (so `**/x` also matches a top-level x)
  #   ?  +   zero or one / one or more of the preceding character
  #   [...]  a character class
  #   !      at the start: a later pattern that excludes what an earlier one took
  module Glob
    QUANTIFIERS = ['?', '+'].freeze

    module_function

    # The last pattern in the list that matches decides, as on GitHub.
    def selected?(patterns, value)
      Array(patterns).reduce(false) do |selected, pattern|
        negated = pattern.start_with?('!')
        if match?(negated ? pattern[1..] : pattern, value)
          !negated
        else
          selected
        end
      end
    end

    def match?(pattern, value) = regexp(pattern).match?(value)

    def regexp(pattern)
      out = +''
      chars = pattern.chars
      index = 0
      while index < chars.size
        char = chars[index]
        if char == '*' && chars[index + 1] == '*'
          index += 1
          if chars[index + 1] == '/'
            index += 1
            out << '(?:.*/)?'
          else
            out << '.*'
          end
        elsif char == '*' then out << '[^/]*'
        elsif QUANTIFIERS.include?(char) then out << char
        elsif char == '['
          close = chars[index..].index(']')
          if close
            out << chars[index, close + 1].join
            index += close
          else
            out << '\['
          end
        else
          out << Regexp.escape(char)
        end
        index += 1
      end
      Regexp.new("\\A#{out}\\z")
    end
  end
end
