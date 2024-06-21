# frozen_string_literal: true

class AdminController < ApplicationController
  before_action :authenticate_user!
  before_action :authorize_admin!
  before_action :top_users_by_spots, only: :top_users
  before_action :set_counts, only: :index
  before_action :users_last_logged_in, only: :last_logged_in

  def index; end

  def top_users; end

  def new_users
    @new_users = User.order(created_at: :desc).limit(20)
  end

  def last_logged_in; end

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

  def set_counts
    spot_count_day
    spot_count_week
    user_count_day
    user_count_week
  end

  def spot_count_day
    @spots_count_day = Spot.where(created_at: Time.zone.now.beginning_of_day..Time.zone.now.end_of_day).count
  end

  def spot_count_week
    @spots_count_week = Spot.where(created_at: Time.zone.now.beginning_of_week..Time.zone.now.end_of_week).count
  end

  def user_count_day
    @users_count_day = User.where(created_at: Time.zone.now.beginning_of_day..Time.zone.now.end_of_day).count
  end

  def user_count_week
    @users_count_week = User.where(created_at: Time.zone.now.beginning_of_week..Time.zone.now.end_of_week).count
  end

  def users_last_logged_in
    @users = User.where.not(last_sign_in_at: nil).order(last_sign_in_at: :desc).limit(15)
  end
end
