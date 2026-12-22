# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # A switched-off check must say, on the directive's own line, what makes
      # the code safe (docs/engineering_principles.md, principle 3). Without it
      # nobody can re-check the exemption when the code around it changes, and
      # a reason on the line above drifts away from the directive.
      #
      #   # bad
      #   Spot.find(params[:spot_id]) # rubocop:disable Spot2fish/UnscopedParamsFinder
      #   def build # rubocop:disable Metrics/AbcSize -- fine here
      #
      #   # good
      #   Spot.find(params[:spot_id]) # rubocop:disable Spot2fish/UnscopedParamsFinder -- viewable_by? below refuses it
      class DisableNeedsReason < Base
        MSG = 'Add `-- <why this is safe>` on the same line (three words or more), ' \
              'so the exemption can be re-checked when the code changes.'

        DIRECTIVE = /\A#\s*rubocop\s*:\s*(disable|todo)\b/
        REASON_SEPARATOR = ' -- '
        MIN_REASON_WORDS = 3

        def on_new_investigation
          processed_source.comments.each do |comment|
            next unless comment.text.match?(DIRECTIVE)
            next if reasoned?(comment.text)

            add_offense(comment)
          end
        end

        private

        def reasoned?(text)
          _directive, separator, reason = text.partition(REASON_SEPARATOR)
          !separator.empty? && reason.split.size >= MIN_REASON_WORDS
        end
      end
    end
  end
end
