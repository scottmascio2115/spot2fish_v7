# frozen_string_literal: true

# The one-time welcome-back card (S2F-021) on the home feed, for an angler back
# after 30+ quiet days (WelcomeBack). Only on a fresh HTML load of the "All"
# blend: never a filtered view (?type=) or an infinite-scroll page (:page).
# Rendering it is the "seen" (once per return), so the welcome is recorded in
# the same request; there is no route and no client request.
#
# Reads only the viewer and WelcomeBack: never the feed's seed, anchor, sources
# or items, so the composed feed is the same with or without the card.
module WelcomeBackCard
  extend ActiveSupport::Concern

  private

  # The WelcomeBack to render as the card, or nil. Behind the welcome_back flag:
  # while it is off for the viewer, WelcomeBack is never built or queried.
  def welcome_back_card
    return unless request.format.html? && params[:page].blank? && feed_type == 'all'
    return unless FeatureFlag.enabled?(:welcome_back, current_user)

    welcome_back = WelcomeBack.new(current_user)
    return unless welcome_back.eligible?

    welcome_back.mark_seen!
    welcome_back
  end
end
