# frozen_string_literal: true

require 'ripper'

module ERBLint
  module Linters
    # The Rubocop linter only sees ERB tags that are whole Ruby statements. A
    # tag that opens a block (`<% if spot.lat %>`, `<% foo.each do |x| %>`) is
    # not valid Ruby on its own, so RuboCop skips it. This linter covers those
    # tags for the two house cops that matter in templates:
    # Spot2fish/RawSpotCoordinates and Spot2fish/RailsEnvTest.
    # See docs/engineering_principles.md.
    class BlockTagCode < Linter
      include LinterRegistry

      RULES = {
        /(?<=[\w\])])&?\.(?:lat|long|latitude|longitude)\b(?![\w(?!=])/ =>
          'This reads the exact location. Use `display_lat(viewer)` / `display_long(viewer)`, ' \
          'which round it for non-owners.',
        /\bRails\.env\.test\?|\bRails\.env\s*[!=]=\s*["']test["']/ =>
          'No test-only branches in templates. Read a `config.x` setting that config/environments/test.rb sets.'
      }.freeze

      def run(processed_source)
        processed_source.ast.descendants(:erb).each do |erb_node|
          indicator, _, code_node, = *erb_node
          next if indicator&.loc&.source == '#'
          next if Ripper.sexp(code_node.loc.source) # whole statements are RuboCop's job

          RULES.each { |pattern, message| check(processed_source, code_node, pattern, message) }
        end
      end

      private

      def check(processed_source, code_node, pattern, message)
        code_node.loc.source.scan(pattern) do
          match = Regexp.last_match
          start = code_node.loc.begin_pos + match.begin(0)
          add_offense(processed_source.to_source_range(start...(start + match[0].size)), message)
        end
      end
    end
  end
end
