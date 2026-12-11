# frozen_string_literal: true

# The Trophy Case: the record-holding catches per species, two trophies each
# (longest + heaviest). Read-only — trophies are awarded automatically by
# TrophyAwarder when catches change, never minted by hand here.
#
# Every query eager-loads species, the winning catch + its photo, the angler and
# the comment thread to keep the case and its cards N+1-free. Reported trophies
# are hidden via `not_under_review`, mirroring the rest of the feed.
class TrophiesController < ApplicationController
  def index
    @trophies_by_species = Trophy.not_under_review
                                 .includes(eager_loads)
                                 .ordered
                                 .group_by(&:fish)
  end

  def show
    @trophy = Trophy.includes(eager_loads).find(params[:id])
    return if !@trophy.under_review? || @trophy.user == current_user || current_user.admin?

    # Same rule as posts, spots and catches: a reported item is hidden from
    # everyone but its author and admins until it has been reviewed.
    redirect_to trophies_path, alert: 'That trophy is under review.'
  end

  private

  def eager_loads
    [:fish, :likes, { comments: :user,
                      catch: [:spot, { photo_attachment: :blob, user: { avatar_attachment: :blob } }] }]
  end
end
