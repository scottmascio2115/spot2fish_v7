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
                           .includes(:fish, :spot, :likes)
                           .ordered
                           .page(params[:page]).per(20)
  end

  def show; end

  def new
    @catch = current_user.catches.build(caught_at: Time.current)
  end

  def create
    @catch = current_user.catches.build(catch_params)

    if @catch.save
      respond_to do |format|
        format.html { redirect_to catches_path, notice: 'Catch was successfully logged.' }
        format.turbo_stream { flash.now[:notice] = 'Catch was successfully logged.' }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @catch.update(catch_params)
      respond_to do |format|
        format.html { redirect_to catches_path, notice: 'Catch was successfully updated.' }
        format.turbo_stream { flash.now[:notice] = 'Catch was successfully updated.' }
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @catch.destroy
    respond_to do |format|
      format.html { redirect_to catches_path, notice: 'Catch was successfully deleted.' }
      format.turbo_stream { flash.now[:notice] = 'Catch was successfully deleted.' }
    end
  end

  private

  # Editing/deleting a catch is always scoped to the current user.
  def set_catch
    @catch = current_user.catches.find(params[:id])
  end

  # Viewing: the owner, or anyone if the catch is public. A reported catch is
  # hidden from everyone but its owner and admins until reviewed.
  def set_viewable_catch
    @catch = Catch.find(params[:id])
    return redirect_to catches_path, alert: 'That catch is private.' unless @catch.viewable_by?(current_user)
    return if !@catch.under_review? || @catch.user_id == current_user.id || current_user.admin?

    redirect_to catches_path, alert: 'That catch is under review.'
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
