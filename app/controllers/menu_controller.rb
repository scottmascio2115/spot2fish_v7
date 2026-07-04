# frozen_string_literal: true

# Backs the iOS app's "More" tab: the nav destinations that don't get their own
# native tab (plus profile/sign-out). Reachable on web too, but only linked from
# the native shell.
class MenuController < ApplicationController
  def show; end
end
