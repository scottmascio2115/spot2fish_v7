# frozen_string_literal: true

module Admin
  # Overview dashboard (KPIs + headline charts) plus the simple user-list and
  # message-audit utility pages.
  class DashboardController < BaseController
    MESSAGES_PER_PAGE = 50

    def index
      @metrics = AdminMetrics.new
    end

    def top_users
      @top_users = User.joins(:spots)
                       .select('users.*, COUNT(spots.id) AS spots_count')
                       .group('users.id')
                       .order('spots_count DESC') # rubocop:disable Rails/OrderArguments -- a select alias, not a column
                       .limit(100)
      @top_users.each { |user| user.spots_count = user.read_attribute(:spots_count) }
    end

    def new_users
      @new_users = User.real.order(created_at: :desc).limit(20)
    end

    def last_logged_in
      @users = User.real.where.not(last_sign_in_at: nil).order(last_sign_in_at: :desc).limit(15)
    end

    def messages
      # Paged: the audit trail grows with every Skipper prompt. The id
      # tie-break keeps rows written in the same instant on one page only.
      @messages = Message.order(created_at: :desc, id: :desc)
                         .page(params[:page]).per(MESSAGES_PER_PAGE)
    end

    # Each preview's mail is built for the signed-in admin, its only recipient.
    # The first param present picks it; an unknown param sends nothing.
    PREVIEWS = {
      welcome_email: ->(user) { WelcomeEmailer.send_welcome_email(user.id) },
      ai_email: ->(user) { AiMailer.ai_email(user.id) },
      announcement: ->(user) { FeatureAnnouncementMailer.announce(user.id) },
      ios_announcement: ->(user) { IosAnnouncementMailer.announce(email: user.email, name: user.name) },
      winback: ->(user) { WinbackMailer.recap(user.id) }
    }.freeze

    # Fires the welcome / AI demo / announcement / win-back emails to the
    # signed-in admin so they can preview them — no hardcoded recipient.
    # The win-back recap (flag winback_email) is enqueued rather than sent
    # inline (its logbook recap runs queries), and nothing here sets
    # winback_email_sent_at, so the admin's own audience state is untouched.
    def send_welcome_email
      mail = preview_email_for(current_user)
      params[:winback] ? mail&.deliver_later : mail&.deliver_now
      redirect_to admin_root_path, notice: 'Email sent to your account.'
    end

    private

    # nil (nothing delivered) for an unknown param, and for winback while the
    # winback_email flag is off for this admin.
    def preview_email_for(user)
      name = PREVIEWS.keys.find { |key| params[key] }
      return if name.nil? || (name == :winback && !FeatureFlag.enabled?(:winback_email, user))

      PREVIEWS.fetch(name).call(user)
    end
  end
end
