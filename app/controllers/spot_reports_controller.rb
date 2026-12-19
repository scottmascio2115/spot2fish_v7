# frozen_string_literal: true

# Bite reports on a spot page (S2F-090, flag spot_bite_reports): post how a
# spot fished, and delete one of your own. There is no GET: the "How was it?"
# card and "Your bite reports here" live on spots/show.
#
# The spot comes from the route and must be one the member can view (the same
# rule as SpotsController#show, blocks both ways included); a report comes only
# from the member's own reports at that spot. Anything else answers like a
# missing record.
class SpotReportsController < ApplicationController
  before_action :require_flag
  before_action :set_viewable_spot
  before_action :block_suspended_poster, only: :create

  def create
    @spot_report = current_user.spot_reports.new(spot: @spot, **spot_report_params)

    if @spot_report.save
      redirect_to spot_path(@spot, anchor: 'bite_reports'), notice: 'Bite report posted.'
    else
      render 'spots/show', status: :unprocessable_content
    end
  end

  def destroy
    current_user.spot_reports.where(spot: @spot).find(params[:id]).destroy
    redirect_to spot_path(@spot, anchor: 'bite_reports'), notice: 'Bite report deleted.'
  end

  private

  def require_flag
    raise ActiveRecord::RecordNotFound unless FeatureFlag.enabled?(:spot_bite_reports, current_user)
  end

  # SpotsController#set_viewable_spot, except that a spot under review is a
  # plain 404 here for anyone but its owners and admins.
  def set_viewable_spot
    @spot = Spot.find(params[:spot_id]) # rubocop:disable Spot2fish/UnscopedParamsFinder -- viewable_by? on the next line refuses it
    raise ActiveRecord::RecordNotFound unless @spot.viewable_by?(current_user)
    return if @spot.owned_by?(current_user)

    hide_from_blocked!(@spot.user_ids)
    raise ActiveRecord::RecordNotFound if @spot.under_review? && !current_user.admin?
  end

  # Never a spot_id or user_id: those come from the route and the session.
  def spot_report_params
    params.require(:spot_report).permit(:bite, :note, :ice_thickness_in).to_h.symbolize_keys
  end
end
