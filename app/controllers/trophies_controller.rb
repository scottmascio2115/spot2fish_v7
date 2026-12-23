# frozen_string_literal: true

# The Trophy Case: the record-holding catches per species, two trophies each
# (longest + heaviest). Read-only — trophies are awarded automatically by
# TrophyAwarder when catches change, never minted by hand here.
#
# Every query eager-loads species, the winning catch + its photo, the angler and
# the comment thread to keep the case and its cards N+1-free. Reported trophies
# are hidden via `Trophy.visible`, mirroring the rest of the feed; so is any
# trophy still attached to a private catch (only public catches are eligible).
class TrophiesController < ApplicationController
  def index
    @trophies_by_species = Trophy.visible
                                 .where.not(catch_id: blocked_catches)
                                 .includes(eager_loads)
                                 .ordered
                                 .group_by(&:fish)
  end

  def show
    @trophy = Trophy.includes(eager_loads).find(params[:id])
    # A private catch is not trophy-eligible; a leftover row for one is shown
    # to nobody but the catch's owner, and answers like an id that does not
    # exist for everyone else.
    raise ActiveRecord::RecordNotFound unless viewable?

    # A block, either way, hides the trophy exactly as it hides the catch.
    hide_from_blocked!(@trophy.user.id)
    return unless hidden_for_review?

    # Same rule as posts, spots and catches: a reported item is hidden from
    # everyone but its author and admins until it has been reviewed.
    redirect_to trophies_path, alert: 'That trophy is under review.'
  end

  private

  # The trophy case is platform-wide, so the catches of anglers the viewer has
  # a block with (either way) are left out, as they are everywhere else.
  def blocked_catches
    Catch.where(user_id: current_user.blocked_either_way_ids).select(:id)
  end

  def viewable?
    @trophy.viewable_by?(current_user)
  end

  def hidden_for_review?
    @trophy.under_review? && @trophy.user != current_user && !current_user.admin?
  end

  def eager_loads
    [:fish, :likes, { comments: :user,
                      catch: [{ spot: :reports }, { photo_attachment: :blob, user: { avatar_attachment: :blob } }] }]
  end
end
