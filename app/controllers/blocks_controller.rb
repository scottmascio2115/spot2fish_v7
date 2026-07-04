# frozen_string_literal: true

# Block/unblock another angler from their profile page. Blocking severs
# follows both ways and hides their content from your surfaces (see Block).
class BlocksController < ApplicationController
  before_action :set_target

  def create
    current_user.block(@target)
    redirect_to profile_path(@target),
                notice: "#{@target.name} is blocked. They can no longer follow you or comment on your content."
  end

  def destroy
    current_user.unblock(@target)
    redirect_to profile_path(@target), notice: "#{@target.name} is unblocked."
  end

  private

  def set_target
    @target = User.find(params[:id])
  end
end
