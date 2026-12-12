# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # App code that asks "am I under test?" runs a path in the suite that
      # production never runs, so a green suite proves less. Put the switch in
      # configuration (`config.x.…` in config/environments/test.rb) and have the
      # app read the setting.
      #
      #   # bad
      #   return if Rails.env.test?
      #
      #   # good
      #   return unless Rails.configuration.x.engagement_mail
      class RailsEnvTest < Base
        MSG = 'No test-only branches in app code. Read a `config.x` setting that ' \
              'config/environments/test.rb sets.'

        # @!method rails_env_test?(node)
        def_node_matcher :rails_env_test?, <<~PATTERN
          {
            (send (send (const {nil? cbase} :Rails) :env) :test?)
            (send (send (const {nil? cbase} :Rails) :env) {:== :!=} (str "test"))
            (send (str "test") {:== :!=} (send (const {nil? cbase} :Rails) :env))
          }
        PATTERN

        def on_send(node)
          add_offense(node) if rails_env_test?(node)
        end
      end
    end
  end
end
