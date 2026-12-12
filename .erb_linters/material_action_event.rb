# frozen_string_literal: true

require 'better_html/tree/tag'

module ERBLint
  module Linters
    # Stimulus only knows the default event of native elements. On an `md-*`
    # web component the shorthand `data-action="menu#open"` binds nothing and
    # fails silently, so every descriptor there names its event:
    # `data-action="click->menu#open"` (frontend skill).
    # See docs/engineering_principles.md.
    class MaterialActionEvent < Linter
      include LinterRegistry

      def run(processed_source)
        processed_source.ast.descendants(:tag).each do |tag_node|
          tag = BetterHtml::Tree::Tag.from_node(tag_node)
          next if tag.closing? || !tag.name.to_s.start_with?('md-')

          action = tag.attributes['data-action']
          bare = bare_descriptor(action)
          next unless bare

          add_offense(action.loc, "`#{bare}` on <#{tag.name}> names no event, so Stimulus binds nothing. " \
                                  "Write `click->#{bare}`.")
        end
      end

      private

      def bare_descriptor(action)
        return unless action

        action.value.to_s.gsub(/<%.*?%>/m, '').split.find { |descriptor| !descriptor.include?('->') }
      end
    end
  end
end
