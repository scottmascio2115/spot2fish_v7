# frozen_string_literal: true

# An angler's catch log: record what you landed at one of your spots. Catches
# are private by default; marking one public surfaces it in the feed (where it
# can be liked and flagged like posts and spots).
class CatchesController < ApplicationController
  before_action :set_catch, only: %i[edit update destroy]
  before_action :set_viewable_catch, only: %i[show]
  before_action :load_form_collections, only: %i[new create edit update]
  before_action :block_suspended_poster, only: %i[create]

  def index
    @catches = current_user.catches
                           .includes(:fish, :spot, :likes).with_attached_photo
                           .ordered
                           .page(params[:page]).per(20)
  end

  def show; end

  def new
    @catch = current_user.catches.build(caught_at: Time.current)
  end

  def edit; end

  def create
    @catch = current_user.catches.build(catch_params)

    if @catch.save
      flag_first_create(:catch) if current_user.catches.count == 1
      refresh_or_respond_with_success catches_path, 'Catch was successfully logged.'
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @catch.update(catch_params)
      refresh_or_respond_with_success catches_path, 'Catch was successfully updated.'
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @catch.destroy
    refresh_or_respond_with_success catches_path, 'Catch was successfully deleted.'
  end

  private

  # Editing/deleting a catch is always scoped to the current user.
  def set_catch
    @catch = current_user.catches.find(params[:id])
  end

  # Viewing: the owner, or anyone if the catch is public. A reported catch is
  # hidden from everyone but its owner and admins until reviewed. A public
  # catch answers like a missing record to either side of a block with its
  # angler.
  def set_viewable_catch
    @catch = Catch.find(params[:id])
    # Someone else's private catch answers exactly like an id that does not exist.
    raise ActiveRecord::RecordNotFound unless @catch.viewable_by?(current_user)

    hide_from_blocked!(@catch.user_id)
    redirect_to catches_path, alert: 'That catch is under review.' if hidden_for_review?(@catch)
  end

  def hidden_for_review?(catch_record)
    catch_record.under_review? && catch_record.user_id != current_user.id && !current_user.admin?
  end

  def load_form_collections
    @spots  = current_user.spots.ordered
    @fishes = Fish.ordered
  end

  def catch_params
    permitted = params.require(:catch).permit(:fish_id, :spot_id, :weight, :length,
                                              :bait_used, :caught_at, :weather_conditions,
                                              :notes, :public, :photo)
    # Never trust the spot id from the form: you can only log a catch at one of
    # your own spots. Only touch it when the form actually sent one (so partial
    # updates keep the existing spot); blanking an unowned id fails validation.
    permitted[:spot_id] = nil if permitted.key?(:spot_id) && !current_user.spots.exists?(id: permitted[:spot_id])
    permitted
  end
end
