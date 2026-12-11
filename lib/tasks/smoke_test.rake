# frozen_string_literal: true

# Provisioning and cleanup for the dedicated end-to-end smoke-test account used by
# the Playwright suite (see e2e/ and Users::SessionsController#smoke_login_bypass?).
# Both tasks are idempotent and safe to run repeatedly in any environment.
#
#   bundle exec rake smoke_test:setup     # create/refresh the throwaway account
#   bundle exec rake smoke_test:cleanup   # delete content the suite left behind
#
# Credentials come from ENV first, then Rails credentials (same lookup the
# controller uses): SMOKE_TEST_EMAIL, SMOKE_TEST_PASSWORD.
namespace :smoke_test do
  def smoke_email
    ENV['SMOKE_TEST_EMAIL'].presence || Rails.application.credentials.SMOKE_TEST_EMAIL.presence
  end

  def smoke_password
    ENV['SMOKE_TEST_PASSWORD'].presence || Rails.application.credentials.SMOKE_TEST_PASSWORD.presence
  end

  desc 'Create/refresh the dedicated smoke-test account (idempotent)'
  task setup: :environment do
    email = smoke_email or abort('SMOKE_TEST_EMAIL is not set (ENV or credentials).')
    password = smoke_password or abort('SMOKE_TEST_PASSWORD is not set (ENV or credentials).')

    user = User.find_or_initialize_by(email: email)
    if user.new_record?
      user.agreed_to_terms = true
      user.skip_confirmation!
    end
    user.password = password
    user.password_confirmation = password
    # Re-hashing the same secret still changes the stored digest; this is a
    # house-managed account, so don't mail it a "password changed" notice on
    # every run.
    user.skip_password_change_notification!
    # A fresh setup also clears any sign-in lock left by failed attempts.
    user.update!(smoke_test: true, official: false, admin: false, failed_attempts: 0, locked_at: nil,
                 display_name: user.display_name.presence || 'Smoke Test')

    puts "Smoke account ready: #{user.email} (smoke_test=#{user.smoke_test?})."
  end

  desc 'Delete content created by smoke-test accounts, leaving the accounts intact (idempotent)'
  task cleanup: :environment do
    totals = Hash.new(0)
    User.smoke_accounts.find_each do |user|
      user.purge_smoke_content!.each { |key, count| totals[key] += count }
    end

    summary = totals.map { |key, count| "#{count} #{key}" }.join(', ')
    puts "Smoke cleanup done. Removed #{summary.presence || 'nothing'}."
  end
end
