# frozen_string_literal: true

# Anglers directory (index) and public angler profiles (show).
class ProfilesController < ApplicationController
  def index
    @users = User.where.not(id: current_user.id)
                 .order(:email)
                 .page(params[:page]).per(30)
  end

  def show
    @user = User.find(params[:id])
    @spots = @user.spots.public_spots.ordered
  end
end
