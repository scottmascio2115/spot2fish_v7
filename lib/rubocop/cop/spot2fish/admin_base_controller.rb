# frozen_string_literal: true

module RuboCop
  module Cop
    module Spot2fish
      # Every controller under `Admin::` inherits `Admin::BaseController`,
      # which holds the one admin gate (`authorize_admin!`), the terms check
      # and the admin layout. A controller that inherits anything else has to
      # rebuild that gate by hand, and can forget to.
      #
      #   # bad
      #   module Admin
      #     class ExportsController < ApplicationController
      #
      #   # good
      #   module Admin
      #     class ExportsController < BaseController
      class AdminBaseController < Base
        MSG = 'Admin controllers inherit `Admin::BaseController`, the one place admin access is checked.'

        # @!method admin_base?(node)
        def_node_matcher :admin_base?, <<~PATTERN
          {
            (const {nil? cbase} :BaseController)
            (const (const {nil? cbase} :Admin) :BaseController)
          }
        PATTERN

        def on_class(node)
          return if node.identifier.short_name == :BaseController
          return if node.parent_class && admin_base?(node.parent_class)

          add_offense(node.parent_class || node.identifier)
        end
      end
    end
  end
end
