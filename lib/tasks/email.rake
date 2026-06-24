# frozen_string_literal: true

namespace :email do
  desc 'Broadcast feature-announcement email to enrolled members not yet sent (idempotent; safe to re-run)'
  task feature_announcement: :environment do
    # Real (non-smoke) members who opted into email and haven't been sent yet.
    scope = User.real.where(email_enrolled: true, feature_announcement_sent_at: nil)
                .where.not(email: [nil, ''])

    sent = 0
    failed = 0
    # Deliver synchronously in this process so a one-off dyno can't exit before
    # SuckerPunch drains. Each send is claimed idempotently in the job, and a
    # per-member rescue keeps one bad address from aborting the whole batch —
    # re-running only retries the members that failed (never re-sends a success).
    scope.find_each do |user|
      FeatureAnnouncementJob.new.perform(user.id)
      sent += 1
    rescue StandardError => e
      failed += 1
      warn "  ! #{user.email}: #{e.class}: #{e.message}"
    end

    puts "Feature-announcement: sent #{sent} member(s); #{failed} failed (re-run to retry)."
  end
end
