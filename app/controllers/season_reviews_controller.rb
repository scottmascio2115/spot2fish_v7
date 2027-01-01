# frozen_string_literal: true

# "Your 2026 on the water" (S2F-240, flag season_review): the signed-in
# angler's own year. The path names a year and nobody, so there is no one
# else's page to ask for.
class SeasonReviewsController < ApplicationController
  # Every refusal is a plain 404 (the app-wide record_not_found would redirect).
  def show
    year = params[:year].to_i
    unless FeatureFlag.enabled?(:season_review, current_user) && SeasonReview.open_year?(year)
      return render 'errors/not_found', status: :not_found, formats: :html
    end

    SeasonReview.mark_shown!(current_user)
    @review = SeasonReview.new(current_user, year)
  end
end
