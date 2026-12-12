# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # A spot's exact coordinates are its owner's secret. Anything that leaves
      # the server (views, helpers, controllers, mailers) reads them through
      # `Spot#display_lat(viewer)` / `display_long(viewer)`, which round them
      # for everyone but the owner and the people it was shared with.
      #
      #   # bad
      #   spot.lat
      #   @spot&.long
      #
      #   # good
      #   spot.display_lat(current_user)
      #   spot.display_long(current_user)
      class RawSpotCoordinates < Base
        MSG = '`%<method>s` is the exact location. Use `display_lat(viewer)` / `display_long(viewer)`, ' \
              'which round it for non-owners.'
        RESTRICT_ON_SEND = %i[lat long latitude longitude].freeze

        def on_send(node)
          return unless node.receiver && !node.arguments?

          add_offense(node.loc.selector, message: format(MSG, method: node.method_name))
        end
        alias on_csend on_send
      end
    end
  end
end
