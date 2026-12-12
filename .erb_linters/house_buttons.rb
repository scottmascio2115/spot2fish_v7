# frozen_string_literal: true

module ERBLint
  module Linters
    # Buttons use the Material 3 classes the stylesheet defines:
    # `m3-btn m3-btn--{filled,outlined,tonal,text}` (frontend skill). This fails
    # a view that reaches for a Bootstrap button class, names an `m3-btn--`
    # modifier the stylesheet does not define (a typo renders an unstyled
    # button), or emits a button with no class at all.
    # See docs/engineering_principles.md.
    class HouseButtons < Linter
      include LinterRegistry

      STYLESHEETS = 'app/assets/stylesheets/**/*.scss'
      CLASS_VALUE = /\bclass(?:=|:\s*)(["'])(.*?)\1/m
      BUTTON_HELPER = /\b(?:submit_tag|button_tag|button_to)\b|\.(?:submit|button)\b/
      BUTTON_TAG = /<button\b[^>]*>/m

      def run(processed_source)
        source = processed_source.file_content
        check_classes(processed_source, source)
        check_bare_tags(processed_source, source)
        check_bare_helpers(processed_source)
      end

      private

      def check_classes(processed_source, source)
        source.scan(CLASS_VALUE) do
          match = Regexp.last_match
          match[2].scan(/[\w-]+/) do |token|
            message = class_problem(token)
            next unless message

            start = match.begin(2) + Regexp.last_match.begin(0)
            add_offense(processed_source.to_source_range(start...(start + token.size)), message)
          end
        end
      end

      def class_problem(token)
        if token == 'btn' || token.start_with?('btn-')
          "`#{token}` is a Bootstrap button class. Use `m3-btn m3-btn--{filled,outlined,tonal,text}`."
        elsif token.start_with?('m3-btn--') && modifiers.none?(token)
          "`#{token}` is not defined in the stylesheets (known: #{modifiers.sort.join(', ')})."
        end
      end

      def check_bare_tags(processed_source, source)
        source.scan(BUTTON_TAG) do
          match = Regexp.last_match
          next if match[0].match?(/\bclass=/)

          add_offense(processed_source.to_source_range(match.begin(0)...match.end(0)),
                      'This button has no class. Give it `m3-btn m3-btn--…` or another `m3-` component class.')
        end
      end

      def check_bare_helpers(processed_source)
        processed_source.ast.descendants(:erb).each do |erb_node|
          indicator, _, code_node, = *erb_node
          next unless indicator&.loc&.source == '='

          code = code_node.loc.source
          next unless code.match?(BUTTON_HELPER) && !code.match?(/\bclass:/)

          add_offense(code_node.loc,
                      'This button helper passes no `class:`. Give it `m3-btn m3-btn--…` or another `m3-` class.')
        end
      end

      def modifiers
        @modifiers ||= Dir.glob(STYLESHEETS).flat_map { |path| File.read(path).scan(/m3-btn--[a-z-]+/) }.uniq
      end
    end
  end
end
