# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'smoke_test rake tasks' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  around do |example|
    original = ENV.values_at('SMOKE_TEST_EMAIL', 'SMOKE_TEST_PASSWORD')
    ENV['SMOKE_TEST_EMAIL'] = 'smoke@example.test'
    ENV['SMOKE_TEST_PASSWORD'] = 'sup3r-secret-pw'
    example.run
  ensure
    ENV['SMOKE_TEST_EMAIL'], ENV['SMOKE_TEST_PASSWORD'] = original
  end

  describe 'smoke_test:setup' do
    let(:task) { Rake::Task['smoke_test:setup'] }

    before { task.reenable }

    it 'creates a confirmed, non-admin, flagged smoke account' do
      task.invoke

      user = User.find_by(email: 'smoke@example.test')
      expect(user).to have_attributes(smoke_test?: true, admin?: false, official?: false)
      expect(user.confirmed?).to be(true)
      expect(user.valid_password?('sup3r-secret-pw')).to be(true)
    end

    it 'does not mail the account a password-change notice when it re-sets the password' do
      task.invoke
      task.reenable

      expect { task.invoke }.not_to(change { ActionMailer::Base.deliveries.size })
    end

    it 'clears a sign-in lock left on the account by failed attempts' do
      task.invoke
      User.find_by(email: 'smoke@example.test').lock_access!
      task.reenable

      task.invoke

      expect(User.find_by(email: 'smoke@example.test')).to have_attributes(locked_at: nil, failed_attempts: 0)
    end

    it 'is idempotent across repeated runs' do
      task.invoke
      task.reenable

      expect { task.invoke }.not_to(change { User.count })
    end
  end

  describe 'smoke_test:cleanup' do
    let(:task) { Rake::Task['smoke_test:cleanup'] }

    before { task.reenable }

    it 'removes smoke content but keeps the account' do
      smoke = create(:user, :smoke_test)
      create(:spot, :public, users: [smoke])

      task.invoke

      expect(Spot.count).to eq(0)
      expect(User.exists?(smoke.id)).to be(true)
    end
  end
end
