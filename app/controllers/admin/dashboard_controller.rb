# frozen_string_literal: true

module Admin
  # Overview dashboard (KPIs + headline charts) plus the simple user-list and
  # message-audit utility pages.
  class DashboardController < BaseController
    def index
      @metrics = AdminMetrics.new
    end

    def top_users
      @top_users = User.joins(:spots)
                       .select('users.*, COUNT(spots.id) AS spots_count')
                       .group('users.id')
                       .order('spots_count DESC')
                       .limit(100)
      @top_users.each { |user| user.spots_count = user.read_attribute(:spots_count) }
    end

    def new_users
      @new_users = User.order(created_at: :desc).limit(20)
    end

    def last_logged_in
      @users = User.where.not(last_sign_in_at: nil).order(last_sign_in_at: :desc).limit(15)
    end

    def messages
      @messages = Message.order(created_at: :desc)
    end

    # Fires the welcome / AI demo / announcement emails to the signed-in admin so
    # they can preview them — no hardcoded recipient.
    def send_welcome_email
      mail = preview_email_for(current_user.id)
      mail&.deliver_now
      redirect_to admin_root_path, notice: 'Email sent to your account.'
    end

    private

    def preview_email_for(user_id)
      if params[:welcome_email]
        WelcomeEmailer.send_welcome_email(user_id)
      elsif params[:ai_email]
        AiMailer.ai_email(user_id)
      elsif params[:announcement]
        FeatureAnnouncementMailer.announce(user_id)
      elsif params[:ios_announcement]
        user = User.find(user_id)
        IosAnnouncementMailer.announce(email: user.email, name: user.name)
      end
    end
  end
end
