# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # An id from the request names a record the caller may not own. Looking it
      # up on the bare model hands back anybody's record; go through the
      # signed-in user's association (or a visibility scope) instead.
      #
      # Which param keys count is the `Keys` setting (default spot_id, user_id).
      # A lookup that is authorized some other way carries an inline
      # `rubocop:disable` naming that check.
      #
      #   # bad
      #   Spot.find(params[:spot_id])
      #   User.find_by(id: params[:user_id])
      #
      #   # good
      #   current_user.spots.find(params[:spot_id])
      #   Spot.publicly_listed.find(params[:spot_id])
      class UnscopedParamsFinder < Base
        MSG = '`%<model>s.%<finder>s` with `params[:%<key>s]` reaches any record. Scope it to the owner ' \
              '(`current_user.…`) or to a visibility scope.'
        RESTRICT_ON_SEND = %i[find find_by find_by! where exists? find_or_initialize_by find_or_create_by].freeze

        # @!method params_key(node)
        def_node_matcher :params_key, <<~PATTERN
          (send (send nil? :params) {:[] :fetch :require} ({sym str} $_) ...)
        PATTERN

        def on_send(node)
          return unless node.receiver&.const_type?

          key = untrusted_key(node)
          return unless key

          add_offense(node, message: format(MSG, model: node.receiver.const_name, finder: node.method_name, key: key))
        end

        private

        def untrusted_key(node)
          node.arguments.each do |argument|
            [argument, *argument.each_descendant(:send)].each do |candidate|
              key = candidate.send_type? && params_key(candidate)
              return key if key && keys.include?(key.to_s)
            end
          end
          nil
        end

        def keys = cop_config.fetch('Keys', %w[spot_id user_id])
      end
    end
  end
end
