# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # A controller that answers signed-out visitors (and so crawlers) may
      # only reach spots through `Spot.publicly_listed`: public, not under
      # review, not smoke-test-owned, not deleted. Any other entry point on
      # the model can put a private or reported spot on a public page.
      #
      # A controller counts as public when it inherits from
      # `BasePublicController` or skips `authenticate_user!`.
      #
      #   # bad (in a public controller)
      #   Spot.where(state: params[:state])
      #   Spot.public_spots.find_by!(slug: params[:slug])
      #
      #   # good
      #   Spot.publicly_listed.where(state: params[:state])
      class PublicSpotScope < Base
        MSG = 'A signed-out surface reads spots through `Spot.publicly_listed` only, not `Spot.%<method>s`.'

        # @!method spot_entry_point(node)
        def_node_matcher :spot_entry_point, '(send (const {nil? cbase} :Spot) $_ ...)'

        # @!method skips_sign_in?(node)
        def_node_search :skips_sign_in?, '(send nil? :skip_before_action (sym :authenticate_user!) ...)'

        # @!method public_base?(node)
        def_node_search :public_base?, '(class _ (const {nil? cbase} :BasePublicController) ...)'

        def on_send(node)
          method = spot_entry_point(node)
          return if method.nil? || method == :publicly_listed
          return unless public_controller?

          add_offense(node, message: format(MSG, method: method))
        end

        private

        def public_controller?
          return @public_controller if defined?(@public_controller)

          root = processed_source.ast
          @public_controller = !root.nil? && (skips_sign_in?(root) || public_base?(root))
        end
      end
    end
  end
end
