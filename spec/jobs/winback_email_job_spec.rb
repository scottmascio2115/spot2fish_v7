# frozen_string_literal: true

require 'rails_helper'

# S2F-015: the daily job that sends the win-back recap (WinbackMailer) to the
# WinbackAudience. Every example builds its anglers with the clock frozen, so
# the audience's 30- and 90-day windows are measured from a fixed instant.
#
# In the test environment an unset flag counts as on (FeatureFlag.default_value),
# so the "unset" example stubs the default to production's empty value.
RSpec.describe WinbackEmailJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.utc(2026, 12, 13, 15, 5) }
  let(:deliveries) { ActionMailer::Base.deliveries }

  around { |example| travel_to(now) { example.run } }

  before { ActionMailer::Base.deliveries.clear }

  # A member who logged a catch 60 days ago and nothing since.
  def lapsed_angler(*traits, **attrs)
    create(:user, *traits, created_at: now - 1.year, **attrs).tap do |user|
      create(:catch, :spotless, user: user, created_at: now - 60.days, caught_at: now - 60.days)
    end
  end

  def with_flag(value)
    stub_const('ENV', ENV.to_h.merge('FEATURE_WINBACK_EMAIL' => value))
  end

  def recipients = deliveries.map { |mail| mail.to.sole }

  describe 'the winback_email flag' do
    it 'flag unset sends nothing' do
      angler = lapsed_angler
      admin = lapsed_angler(:admin)
      stub_const('ENV', ENV.to_h.except('FEATURE_WINBACK_EMAIL'))
      allow(FeatureFlag).to receive(:default_value).and_return('')

      described_class.perform_now

      expect(deliveries).to be_empty
      expect(User.where(id: [angler.id, admin.id]).pluck(:winback_email_sent_at)).to all(be_nil)
    end

    it 'flag off sends nothing and runs no query' do
      lapsed_angler
      with_flag('off')
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }

      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { described_class.perform_now }

      expect(deliveries).to be_empty
      expect(queries).to be_empty
    end

    it 'flag admins sends only to admins' do
      lapsed_angler
      admin = lapsed_angler(:admin)
      with_flag('admins')

      described_class.perform_now

      expect(recipients).to eq([admin.email])
    end

    it 'flag on sends to the audience' do
      first = lapsed_angler
      second = lapsed_angler(:admin)
      create(:user, created_at: now - 1.year) # never active: not in the audience
      with_flag('on')

      described_class.perform_now

      expect(recipients).to eq([first.email, second.email])
      expect(first.reload.winback_email_sent_at).to eq(now)
    end

    it 'skips members who opted out of win-back emails or never confirmed their address' do
      lapsed_angler(email_opt_outs: ['winback'])
      lapsed_angler(:unconfirmed)
      with_flag('on')

      described_class.perform_now

      expect(deliveries).to be_empty
    end
  end

  it 'stops at the per-run cap' do
    stub_const("#{described_class}::PER_RUN_CAP", 2)
    anglers = Array.new(3) { lapsed_angler }
    with_flag('on')

    described_class.perform_now

    expect(recipients).to eq(anglers.first(2).map(&:email))

    deliveries.clear
    described_class.perform_now

    expect(recipients).to eq([anglers.last.email])
  end

  it 'caps real sends at 50 a run' do
    expect(described_class::PER_RUN_CAP).to eq(50)
  end

  it 'does not count members skipped for the flag toward the cap' do
    stub_const("#{described_class}::PER_RUN_CAP", 1)
    skipped = lapsed_angler
    admin = lapsed_angler(:admin)
    with_flag('admins')

    described_class.perform_now

    expect(recipients).to eq([admin.email])
    expect(skipped.reload.winback_email_sent_at).to be_nil
  end

  it 'running twice sends once' do
    angler = lapsed_angler
    with_flag('on')

    described_class.perform_now
    travel 2.hours
    described_class.perform_now

    expect(recipients).to eq([angler.email])
  end

  it 'sends again once the 90 days have passed' do
    angler = lapsed_angler
    angler.update_columns(winback_email_sent_at: now - 91.days)
    with_flag('on')

    described_class.perform_now

    expect(recipients).to eq([angler.email])
  end

  it 'does not send when another run claimed the member after this run loaded it' do
    angler = lapsed_angler
    with_flag('on')
    other_run_claimed_at = now - 1.minute
    calls = 0
    allow(WinbackAudience).to receive(:call).and_wrap_original do |original, **kwargs|
      calls += 1
      # This run has loaded its batch (call 1); another run claims the member
      # just before this run's claim (call 2).
      User.where(id: angler.id).update_all(winback_email_sent_at: other_run_claimed_at) if calls == 2
      original.call(**kwargs)
    end

    described_class.perform_now

    expect(calls).to eq(2)
    expect(deliveries).to be_empty
    expect(angler.reload.winback_email_sent_at).to eq(other_run_claimed_at)
  end

  it 'does not send to a member who opted out after this run loaded its batch' do
    angler = lapsed_angler
    with_flag('on')
    calls = 0
    allow(WinbackAudience).to receive(:call).and_wrap_original do |original, **kwargs|
      calls += 1
      angler.update_columns(email_opt_outs: ['winback']) if calls == 2
      original.call(**kwargs)
    end

    described_class.perform_now

    expect(deliveries).to be_empty
    expect(angler.reload.winback_email_sent_at).to be_nil
  end

  it 'a failed delivery releases the claim and continues' do
    failing = lapsed_angler
    failing.update_columns(winback_email_sent_at: now - 100.days)
    working = lapsed_angler
    with_flag('on')
    allow(WinbackMailer).to receive(:recap).and_call_original
    allow(WinbackMailer).to receive(:recap).with(failing.id).and_raise(Net::ReadTimeout)
    allow(Sentry).to receive(:capture_exception)

    expect { described_class.perform_now }.not_to raise_error

    expect(recipients).to eq([working.email])
    expect(failing.reload.winback_email_sent_at).to eq(now - 100.days)
    expect(working.reload.winback_email_sent_at).to eq(now)
    expect(Sentry).not_to have_received(:capture_exception)
  end

  it 'logs counts only' do
    lapsed_angler # not an admin: skipped for the flag
    named = lapsed_angler(:admin, display_name: 'Walleye Wanda')
    failing = lapsed_angler(:admin)
    with_flag('admins')
    allow(WinbackMailer).to receive(:recap).and_call_original
    allow(WinbackMailer).to receive(:recap).with(failing.id).and_raise(Net::ReadTimeout, failing.email)
    allow(Sentry).to receive(:capture_exception)
    logged = []
    allow(Rails.logger).to receive(:info).and_wrap_original do |original, message = nil, &block|
      logged << message
      original.call(message, &block)
    end

    described_class.perform_now

    runs = logged.select { |line| line.is_a?(Hash) && line[:event] == 'winback_email.run' }
    # Exactly these keys: no address, name or user id rides along.
    expect(runs).to eq([{ event: 'winback_email.run', sent: 1, failed: 1, skipped_flag: 1 }])
    text = logged.join("\n")
    expect(text).not_to include(named.email, failing.email, 'Walleye Wanda')
    expect(Sentry).not_to have_received(:capture_exception)
  end

  # QA (S2F-015): the example above watches Rails.logger.info and
  # Sentry.capture_exception only. This one captures every log level into a
  # buffer and every Sentry entry point, and gives members ids that are easy to
  # spot, so a user id, address or name in any line or report fails it.
  it 'writes no address, name or user id at any log level and reports nothing to Sentry' do
    sent = lapsed_angler(:admin, id: 987_654_321, display_name: 'Walleye Wanda')
    failing = lapsed_angler(:admin, id: 987_654_322)
    skipped = lapsed_angler(id: 987_654_323)
    with_flag('admins')
    allow(WinbackMailer).to receive(:recap).and_call_original
    allow(WinbackMailer).to receive(:recap).with(failing.id).and_raise(Net::ReadTimeout, failing.email)
    %i[capture_exception capture_message capture_event].each { |name| allow(Sentry).to receive(name) }
    buffer = StringIO.new
    allow(Rails).to receive(:logger).and_return(ActiveSupport::Logger.new(buffer))

    described_class.perform_now

    expect(recipients).to eq([sent.email])
    text = buffer.string
    expect(text.lines.grep(/winback_email\.run/).size).to eq(1)
    [sent, failing, skipped].each do |member|
      expect(text).not_to include(member.email, member.id.to_s)
    end
    expect(text).not_to include('Walleye Wanda')
    %i[capture_exception capture_message capture_event].each do |name|
      expect(Sentry).not_to have_received(name)
    end
  end

  # QA (S2F-015): the release puts back the old value only where the column
  # still holds this run's claim, so it never undoes a later write by someone
  # else (another run, an admin fix-up) made while the delivery was failing.
  it 'a failed delivery does not undo a value written by someone else meanwhile' do
    failing = lapsed_angler
    written_meanwhile = now - 1.second
    with_flag('on')
    allow(WinbackMailer).to receive(:recap).with(failing.id) do
      User.where(id: failing.id).update_all(winback_email_sent_at: written_meanwhile)
      raise Net::ReadTimeout
    end

    described_class.perform_now

    expect(deliveries).to be_empty
    expect(failing.reload.winback_email_sent_at).to eq(written_meanwhile)
  end

  it 'logs zero counts when the flag is off' do
    with_flag('off')
    allow(Rails.logger).to receive(:info)

    described_class.perform_now

    expect(Rails.logger).to have_received(:info)
      .with({ event: 'winback_email.run', sent: 0, failed: 0, skipped_flag: 0 }).once
  end

  # QA (S2F-092): the send itself, flag on. A bite report in the last 30 days
  # (even one under review) keeps a lapsed angler out; an older one does not;
  # a bite-report-only angler is never sent the recap.
  describe 'bite reports (QA S2F-092)' do
    def post_bite_report(user, at:)
      create(:spot_report, user: user, spot: create(:spot, :public), created_at: at)
    end

    it 'sends only to the lapsed angler without a recent bite report' do
      recent = lapsed_angler.tap { |user| post_bite_report(user, at: now - 5.days) }
      under_review = lapsed_angler.tap do |user|
        create(:report, reportable: post_bite_report(user, at: now - 2.days), user: create(:user))
      end
      old_report = lapsed_angler.tap { |user| post_bite_report(user, at: now - 45.days) }
      create(:user, created_at: now - 1.year).tap { |user| post_bite_report(user, at: now - 45.days) }
      with_flag('on')

      described_class.perform_now

      expect(recipients).to eq([old_report.email])
      expect(User.where(id: [recent.id, under_review.id]).pluck(:winback_email_sent_at)).to all(be_nil)
    end
  end
end
