# frozen_string_literal: true

require 'rails_helper'

# Delivery rules for the password-changed / email-changed security notices at
# the model level: every path that is not a web form (console, rake, seeds).
# Real mailer, real ActionMailer::Base.deliveries.
RSpec.describe AccountChangeNotices do
  let(:password_subject) { 'Your Spot2Fish password was changed' }
  let(:email_subject) { 'Your Spot2Fish email address was changed' }

  def deliveries
    ActionMailer::Base.deliveries
  end

  def change_password(user, to: 'a-new-password')
    user.update!(password: to, password_confirmation: to)
  end

  let!(:user) { create(:user, email: 'angler@example.com') }

  before { deliveries.clear }

  describe 'a console or rake update through the model' do
    it 'sends exactly one password notice to the account' do
      change_password(user)

      expect(deliveries.map { |m| [m.to, m.subject] }).to eq([[['angler@example.com'], password_subject]])
    end

    it 'sends exactly one email notice, to the old address only' do
      user.update!(email: 'new@example.com')

      expect(deliveries.map { |m| [m.to, m.cc, m.bcc, m.subject] })
        .to eq([[['angler@example.com'], nil, nil, email_subject]])
    end

    it 'sends nothing more on later saves of the same record' do
      change_password(user)
      user.update!(display_name: 'Captain')
      user.update!(bio: 'Trout, mostly.')

      expect(deliveries.size).to eq(1)
    end

    it 'sends one notice per change when the password changes twice' do
      change_password(user)
      change_password(user, to: 'another-password')

      expect(deliveries.map(&:subject)).to eq([password_subject, password_subject])
    end

    it 'does not treat a re-cased or padded copy of the same email as a change' do
      user.update!(email: '  ANGLER@example.com ')

      expect(user.reload.email).to eq('angler@example.com')
      expect(deliveries).to be_empty
    end
  end

  describe 'saves that must stay silent' do
    it 'sends nothing when an account is created' do
      create(:user, email: 'rookie@example.com')

      expect(deliveries).to be_empty
    end

    it 'sends nothing for saves that touch neither field' do
      user.update!(display_name: 'Captain', admin: true, email_enrolled: false)
      user.touch

      expect(deliveries).to be_empty
    end

    it 'sends nothing for callback-free maintenance writes' do
      user.update_column(:encrypted_password, Devise::Encryptor.digest(User, 'maintenance-pw'))
      user.update_columns(email: 'moved@example.com')
      User.where(id: user.id).update_all(email: 'moved-again@example.com')

      expect(deliveries).to be_empty
    end

    it 'sends nothing when the save opts out' do
      user.skip_password_change_notification!
      user.skip_email_changed_notification!
      user.update!(email: 'new@example.com', password: 'a-new-password', password_confirmation: 'a-new-password')

      expect(deliveries).to be_empty
    end

    it 'sends nothing when the change is rolled back' do
      User.transaction do
        change_password(user)
        user.update!(email: 'new@example.com')
        raise ActiveRecord::Rollback
      end

      expect(user.reload.email).to eq('angler@example.com')
      expect(deliveries).to be_empty

      # ...and the discarded notices do not ride along on the next commit.
      user.update!(display_name: 'Captain')
      expect(deliveries).to be_empty
    end

    it 'holds the notice until an outer transaction commits' do
      User.transaction do
        change_password(user)
        expect(deliveries).to be_empty
      end

      expect(deliveries.map(&:subject)).to eq([password_subject])
    end

    it 'sends nothing when the save is invalid' do
      expect(user.update(password: 'short', password_confirmation: 'short')).to be(false)

      expect(deliveries).to be_empty
    end
  end

  describe 'house accounts' do
    it 'never mails a house persona (made-up mailbox)' do
      persona = create(:user, :official)
      change_password(persona)
      persona.update!(email: 'persona-moved@example.com')

      expect(deliveries).to be_empty
    end

    it 'never mails the smoke-test account' do
      smoke = create(:user, :smoke_test)
      change_password(smoke)
      smoke.update!(email: 'smoke-moved@example.com')

      expect(deliveries).to be_empty
    end

    it 'does mail the founder, who is official but a real person' do
      founder = create(:user, :founder, email: 'founder@example.com')
      change_password(founder)

      expect(deliveries.map { |m| [m.to, m.subject] }).to eq([[['founder@example.com'], password_subject]])
    end

    it 'draws the same line as marketing mail' do
      accounts = [user, create(:user, :official), create(:user, :smoke_test), create(:user, :founder)]

      expect(accounts.select(&:account_change_notices_deliverable?))
        .to match_array(User.marketing_recipients.where(id: accounts))
    end

    it 'the starter-feed backfill stays silent, first run and re-run' do
      2.times { StarterFeed::Backfill.new.send(:upsert_accounts) }

      expect(User.official.count).to be_positive
      expect(deliveries).to be_empty
    end
  end

  describe 'when delivery fails' do
    # A real delivery method that fails the way an SMTP outage does.
    let(:failing_delivery) do
      Class.new do
        def initialize(*); end

        def deliver!(_mail)
          raise Net::SMTPServerBusy, 'mail server unavailable'
        end
      end
    end

    around do |example|
      ActionMailer::Base.add_delivery_method(:failing, failing_delivery)
      original = [ActionMailer::Base.delivery_method, ActionMailer::Base.raise_delivery_errors]
      ActionMailer::Base.delivery_method = :failing
      ActionMailer::Base.raise_delivery_errors = true # as in production
      example.run
    ensure
      ActionMailer::Base.delivery_method, ActionMailer::Base.raise_delivery_errors = original
    end

    it 'keeps the change and reports the failure instead of raising' do
      allow(Sentry).to receive(:capture_exception)

      expect { change_password(user) }.not_to raise_error

      expect(user.reload.valid_password?('a-new-password')).to be(true)
      expect(Sentry).to have_received(:capture_exception).with(instance_of(Net::SMTPServerBusy), anything).once
    end
  end

  describe 'other Devise mail' do
    it 'is still delivered inline by Devise' do
      user.send_reset_password_instructions

      expect(deliveries.map(&:subject)).to eq(['Reset password instructions'])
    end
  end
end
