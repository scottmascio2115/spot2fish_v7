# frozen_string_literal: true

require 'rails_helper'

# SignInLock at the model level: what a lock does and does not change about an
# account, and the schema :lockable relies on.
RSpec.describe SignInLock do
  let(:user) { create(:user, password: 'password') }

  it 'sits above Devise::Models::Lockable, which it narrows' do
    ancestors = User.ancestors

    expect(ancestors.index(described_class)).to be < ancestors.index(Devise::Models::Lockable)
  end

  describe 'a locked account' do
    before { user.lock_access! }

    it 'is locked, yet still active for the sessions it already has' do
      expect(user).to be_access_locked
      expect(user).to be_active_for_authentication
    end

    it 'refuses a password check, right or wrong, and counts it' do
      expect(user.valid_for_authentication? { true }).to be(false)
      expect(user.valid_for_authentication? { false }).to be(false)
      expect(user.reload.failed_attempts).to eq(2)
    end

    it 'accepts authentication that involves no password (remember-me), without counting it' do
      expect(user.valid_for_authentication?).to be(true)
      expect(user.reload.failed_attempts).to eq(0)
    end

    it 'is unlocked by a successful password reset, not by a failed one' do
      expect(user.reset_password('short', 'short')).to be(false)
      expect(user.reload).to be_access_locked

      expect(user.reset_password('a-new-password', 'a-new-password')).to be(true)
      expect(user.reload).to have_attributes(locked_at: nil, failed_attempts: 0)
    end

    it 'is unlocked by an ordinary password check once 30 minutes have passed' do
      user.update_column(:locked_at, 31.minutes.ago)

      expect(user.valid_for_authentication? { true }).to be(true)
      expect(user.reload.locked_at).to be_nil
    end
  end

  describe 'an account inactive for another reason' do
    it 'stays inactive, with that reason, locked or not' do
      user.update_column(:confirmed_at, nil)
      expect(user).not_to be_active_for_authentication
      expect(user.inactive_message).to eq(:unconfirmed)

      user.lock_access!
      expect(user).not_to be_active_for_authentication
      expect(user.inactive_message).to eq(:unconfirmed)
    end
  end

  describe 'an unlocked account' do
    it 'has nothing to unlock on a password reset, so its record of failed attempts stands' do
      user.update_column(:failed_attempts, 3)
      allow(user).to receive(:unlock_access!).and_call_original

      expect(user.reset_password('a-new-password', 'a-new-password')).to be(true)

      expect(user).not_to have_received(:unlock_access!)
      expect(user.reload.failed_attempts).to eq(3)
    end

    it 'behaves as plain Devise' do
      expect(user).to be_active_for_authentication
      expect(user.valid_for_authentication? { true }).to be(true)
      expect(user.valid_for_authentication? { false }).to be(false)
      expect(user.reload.failed_attempts).to eq(1)
    end
  end

  describe 'schema' do
    it 'has the columns time-based locking needs and no unlock token' do
      columns = User.columns_hash

      expect(columns['failed_attempts']).to have_attributes(type: :integer, default: '0', null: false)
      expect(columns['locked_at']).to have_attributes(type: :datetime, null: true)
      expect(columns).not_to have_key('unlock_token')
    end

    it 'gives accounts created without the column (older code mid-deploy) a zero count' do
      User.connection.execute(<<~SQL.squish)
        INSERT INTO users (email, encrypted_password, created_at, updated_at)
        VALUES ('mid-deploy@example.com', 'x', now(), now())
      SQL

      expect(User.find_by(email: 'mid-deploy@example.com').failed_attempts).to eq(0)
    end
  end
end
