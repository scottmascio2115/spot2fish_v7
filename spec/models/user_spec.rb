# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, type: :model do
  describe 'email confirmation (:confirmable)' do
    it 'leaves a new account unconfirmed and blocked from authenticating' do
      user = create(:user, :unconfirmed)

      expect(user).not_to be_confirmed
      expect(user.active_for_authentication?).to be(false)
    end

    it 'unblocks authentication once the email is confirmed' do
      user = create(:user, :unconfirmed)

      user.confirm

      expect(user).to be_confirmed
      expect(user.active_for_authentication?).to be(true)
    end
  end

  describe 'welcome email' do
    it 'is sent only after the angler confirms their email' do
      user = create(:user, :unconfirmed)

      expect(user).to receive(:send_welcome_email)
      user.confirm
    end

    it 'is not sent on account creation alone' do
      expect_any_instance_of(described_class).not_to receive(:send_welcome_email)

      create(:user, :unconfirmed)
    end
  end

  describe 'validations' do
    context 'when email is not unique' do
      let!(:existing_user) { create(:user, email: 'test@example.com') }
      let(:user) { build(:user, email: 'test@example.com') }

      it 'is not valid' do
        expect(user.valid?).to be false
      end

      it 'adds an error to the email attribute' do
        user.valid?
        expect(user.errors[:email]).to include('has already been taken')
      end
    end

    context 'when email is unique' do
      let(:user) { build(:user, email: 'test@example.com') }

      it 'is valid' do
        expect(user.valid?).to be true
      end

      it 'does not add any errors to the email attribute' do
        user.valid?
        expect(user.errors[:email]).to be_empty
      end
    end
  end

  describe 'signup_source' do
    it 'accepts nil or a known signup source and refuses others' do
      expect(build(:user, signup_source: nil)).to be_valid
      expect(described_class::SIGNUP_SOURCES).to eq(%w[catch_share])
      described_class::SIGNUP_SOURCES.each { |word| expect(build(:user, signup_source: word)).to be_valid }

      ['', 'direct', 'unknown', 'Catch_Share', ' catch_share', "catch_share\n"].each do |word|
        user = build(:user, signup_source: word)
        expect(user).not_to be_valid, "#{word.inspect} was accepted"
        expect(user.errors).to include(:signup_source)
      end
    end

    it 'fits every known word in the column' do
      limit = described_class.columns_hash.fetch('signup_source').limit
      expect(described_class::SIGNUP_SOURCES.map(&:length)).to all(be <= limit)
    end
  end

  describe '#name' do
    it 'returns the display_name when present' do
      user = create(:user, display_name: 'Reel Big Fish')
      expect(user.name).to eq('Reel Big Fish')
    end

    it 'derives a friendly handle from the email when display_name is blank' do
      user = create(:user, display_name: nil, email: 'scottmascio@gmail.com')
      expect(user.name).to eq('Scottmascio')
    end

    it 'stops the derived handle at the first separator (no full local-part)' do
      user = create(:user, display_name: nil, email: 'john.doe@example.com')
      expect(user.name).to eq('John')
    end

    it 'ignores trailing digits when deriving the handle' do
      user = create(:user, display_name: nil, email: 'sarah.smith.1985@gmail.com')
      expect(user.name).to eq('Sarah')
    end

    it 'falls back to the angler id tag when the email has no usable letters' do
      user = create(:user, display_name: nil, email: '12345@example.com')
      expect(user.name).to eq("Angler ##{user.id}")
    end
  end

  describe 'official accounts' do
    it '.official returns only official accounts' do
      official = create(:user, :official)
      create(:user)
      expect(User.official).to contain_exactly(official)
    end

    describe '#follow_official_accounts' do
      it 'follows every official account except itself' do
        official_a = create(:user, :official)
        official_b = create(:user, :official)
        create(:user) # a non-official account should be ignored
        newbie = create(:user)

        newbie.follow_official_accounts

        expect(newbie.following).to contain_exactly(official_a, official_b)
      end

      it 'does not duplicate follows when run twice' do
        create(:user, :official)
        newbie = create(:user)

        newbie.follow_official_accounts
        expect { newbie.follow_official_accounts }.not_to change(Follow, :count)
      end

      it 'never self-follows an official account' do
        official = create(:user, :official)
        official.follow_official_accounts
        expect(official.following).to be_empty
      end
    end
  end

  # The one-way follow graph lives in the FollowGraph concern.
  describe 'follow graph' do
    let(:user)  { create(:user) }
    let(:other) { create(:user) }

    it 'creates an edge and populates both sides' do
      user.follow(other)

      expect(user.following).to contain_exactly(other)
      expect(other.followers).to contain_exactly(user)
      expect(user.following?(other)).to be(true)
    end

    it 'is idempotent on repeated follows' do
      user.follow(other)
      expect { user.follow(other) }.not_to change(Follow, :count)
    end

    it 'is a no-op for self or a blank target' do
      expect { user.follow(user) }.not_to change(Follow, :count)
      expect { user.follow(nil) }.not_to change(Follow, :count)
    end

    it 'unfollows, removing the edge' do
      user.follow(other)
      expect { user.unfollow(other) }.to change { user.following.count }.by(-1)
      expect(user.following?(other)).to be(false)
    end
  end

  context 'terms of service' do
    subject(:user) { build(:user, agreed_to_terms: false) }

    it 'validates agreement to terms' do
      expect(user).not_to be_valid
      expect(user.errors[:agreed_to_terms]).to include('must be accepted')

      user.agreed_to_terms = true
      expect(user).to be_valid
    end
  end

  describe 'COPPA age gate' do
    it 'requires a birthdate for self-service sign-up' do
      user = build(:user, birthdate: nil, age_gated: true)
      expect(user).not_to be_valid
      expect(user.errors[:birthdate]).to include("can't be blank")
    end

    it 'exempts system-created accounts from the birthdate requirement' do
      user = build(:user, birthdate: nil)
      expect(user).to be_valid
    end

    it 'rejects applicants under the minimum age' do
      user = build(:user, birthdate: (User::MIN_AGE - 1).years.ago.to_date)
      expect(user).not_to be_valid
      expect(user.errors[:base]).to include('You must be at least 13 years old to use Spot2fish.')
    end

    it 'accepts an applicant who turns the minimum age today' do
      user = build(:user, birthdate: User::MIN_AGE.years.ago.to_date)
      expect(user).to be_valid
    end

    it 'rejects an applicant who is one day short of the minimum age' do
      user = build(:user, birthdate: User::MIN_AGE.years.ago.to_date + 1)
      expect(user).not_to be_valid
    end

    it 'does not re-validate age when updating an existing record' do
      user = create(:user, birthdate: 30.years.ago.to_date)
      user.update_column(:birthdate, nil)
      user.display_name = 'Angler'
      expect(user.save).to be true
    end
  end

  describe '#posting_suspended?' do
    let(:user) { create(:user) }

    it 'is false below three reported items' do
      2.times { create(:report, reportable: create(:post, user: user)) }
      expect(user).not_to be_posting_suspended
    end

    it 'counts reported posts and spots toward the threshold' do
      2.times { create(:report, reportable: create(:post, user: user)) }
      create(:report, reportable: create(:spot, users: [user]))
      expect(user).to be_posting_suspended
    end

    it 'ignores extra reports on the same item (distinct items only)' do
      post = create(:post, user: user)
      3.times { create(:report, reportable: post, user: create(:user)) }
      expect(user).not_to be_posting_suspended
    end

    it 'auto-lifts once reports are resolved below the threshold' do
      reports = Array.new(3) { create(:report, reportable: create(:post, user: user)) }
      expect(user).to be_posting_suspended
      reports.first.dismissed!
      expect(user).not_to be_posting_suspended
    end
  end

  describe '#age' do
    it 'returns nil when birthdate is blank' do
      expect(build(:user, birthdate: nil).age).to be_nil
    end

    it 'computes whole years since birthdate' do
      expect(build(:user, birthdate: 20.years.ago.to_date).age).to eq(20)
    end
  end
end
