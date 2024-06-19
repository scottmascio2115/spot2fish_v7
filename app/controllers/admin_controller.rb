# frozen_string_literal: true

class AdminController < ApplicationController
  before_action :authenticate_user!
  before_action :authorize_admin!
  before_action :top_users_by_spots, only: :top_users

  def index
    # Admin dashboard actions
  end

  def top_users

  end

  def new_users
    @new_users = User.order(created_at: :desc).limit(20)
  end

  private

  def authorize_admin!
    flash.now[:notice] = 'Admin: Access Denied' unless current_user&.admin?
    redirect_to(root_path, alert: 'Admin: Access Denied') unless current_user&.admin?
  end

  def top_users_by_spots
    @top_users = User.joins(:spots)
                     .select('users.*, COUNT(spots.id) AS spots_count')
                     .group('users.id')
                     .order('spots_count DESC')
                     .limit(100)

    # Assign spots_count to each user object
    @top_users.each do |user|
      user.spots_count = user.read_attribute(:spots_count)
    end
  end
end
