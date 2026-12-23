# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # A switched-off check must say, on the directive's own line, what makes
      # the code safe (docs/engineering_principles.md, principle 3). Without it
      # nobody can re-check the exemption when the code around it changes, and
      # a reason on the line above drifts away from the directive.
      #
      # The examples leave out the directive's own `#`, so RuboCop does not
      # read this comment as one.
      #
      #   # bad
      #   def build  rubocop:disable Metrics/AbcSize
      #   def build  rubocop:disable Metrics/AbcSize -- fine here
      #
      #   # good
      #   def build  rubocop:disable Metrics/AbcSize -- builds the fixture in one place
      class DisableNeedsReason < Base
        MSG = 'Add `-- <why this is safe>` on the same line (three words or more), ' \
              'so the exemption can be re-checked when the code changes.'

        REASON_SEPARATOR = ' -- '
        MIN_REASON_WORDS = 3

        # RuboCop's own parser decides what a directive is: disable, todo and
        # their -next forms, wherever they sit in the comment.
        def on_new_investigation
          processed_source.comments.each do |comment|
            next unless DirectiveComment.new(comment).disabled?
            next if reasoned?(comment.text)

            add_offense(comment)
          end
        end

        private

        # Only text after the directive counts: a ` -- ` earlier in the comment
        # belongs to whatever came before it.
        def reasoned?(text)
          after_directive = text.match(DirectiveComment::DIRECTIVE_COMMENT_REGEXP).post_match
          _cops, separator, reason = after_directive.partition(REASON_SEPARATOR)
          !separator.empty? && reason.split.size >= MIN_REASON_WORDS
        end
      end
    end
  end
end
