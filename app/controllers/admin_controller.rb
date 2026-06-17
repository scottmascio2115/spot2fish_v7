# frozen_string_literal: true

class AdminController < ApplicationController
  before_action :authenticate_user!
  before_action :ensure_eula!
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

  def send_welcome_email
    user_id = User.where(email: 'scottmascio@gmail.com').first.id
    if params[:welcome_email]
      WelcomeEmailer.send_welcome_email(user_id).deliver_now
    elsif params[:ai_email]
      AiMailer.ai_email(user_id).deliver_now
    end
    redirect_to root_path, notice: 'Custom task successfully executed.'
  end

  def messages
    @messages = Message.order(created_at: :desc)
  end

  def create_email_prospect
    @prospect = EmailProspect.new(email_prospect_params)
    if @prospect.save
      redirect_to admin_index_path, notice: 'Email Prospect Created.'
    else
      redirect_to admin_index_path, alert: @prospect.errors.full_messages.to_sentence.to_s
    end
  end

  def email_prospects_index
    @prospect = EmailProspect.new
    @prospects = EmailProspect.order(created_at: :desc)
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

  def set_counts
    spot_count_day
    spot_count_week
    user_count_day
    user_count_week
    message_count
    message_count_user
    message_count_assistant
    message_count_logger
    message_count_system
    @pending_reports_count = Report.pending.count
  end

  def message_count
    @message_count = Message.count
  end

  def message_count_user
    @message_count_user = Message.where(role: 'user').count
  end

  def message_count_assistant
    @message_count_assistant = Message.where(role: 'assistant').count
  end

  def message_count_logger
    @message_count_logger = Message.where(role: 'logger').count
  end

  def message_count_system
    @message_count_system = Message.where(role: 'system').count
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

  def email_prospect_params
    params.require(:email_prospect).permit(:email)
  end
end
