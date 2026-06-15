# frozen_string_literal: true

class FollowsController < ApplicationController
  before_action :set_target

  def create
    current_user.follow(@target)
    respond
  end

  def destroy
    current_user.unfollow(@target)
    respond
  end

  private

  def set_target
    @target = User.find(params[:id])
  end

  def respond
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: profile_path(@target) }
    end
  end
end
