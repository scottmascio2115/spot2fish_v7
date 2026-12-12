# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # Strong parameters only say which keys may be assigned, not whose records
      # they point at.
      #
      # * `:user_id` is never taken from the request: ownership comes from
      #   `current_user`.
      # * `:spot_id` may be permitted only by a method that also checks it
      #   against `current_user.spots` (see CatchesController#catch_params),
      #   so a catch cannot be attached to somebody else's spot.
      #
      #   # bad
      #   params.require(:catch).permit(:spot_id, :weight)
      #   params.require(:post).permit(:body, :user_id)
      #
      #   # good
      #   permitted = params.require(:catch).permit(:spot_id, :weight)
      #   permitted[:spot_id] = nil unless current_user.spots.exists?(id: permitted[:spot_id])
      class UnverifiedOwnerParam < Base
        USER_MSG = 'Do not permit `:user_id` from the request. Set the owner from `current_user`.'
        SPOT_MSG = 'Permitting `:spot_id` trusts a spot the user may not own. Check it against ' \
                   '`current_user.spots` in this method.'
        RESTRICT_ON_SEND = %i[permit expect].freeze

        # @!method current_user_spots?(node)
        def_node_matcher :current_user_spots?, '(send (send nil? :current_user) :spots)'

        def on_send(node)
          return unless node.receiver

          permitted_keys(node).each do |sym|
            case sym.value
            when :user_id then add_offense(sym, message: USER_MSG)
            when :spot_id then add_offense(sym, message: SPOT_MSG) unless ownership_checked?(node)
            end
          end
        end

        private

        def permitted_keys(node)
          node.arguments.flat_map { |arg| arg.sym_type? ? [arg] : arg.each_descendant(:sym).to_a }
        end

        def ownership_checked?(node)
          method = node.each_ancestor(:def).first
          return false unless method

          method.each_descendant(:send).any? { |send| current_user_spots?(send) }
        end
      end
    end
  end
end
