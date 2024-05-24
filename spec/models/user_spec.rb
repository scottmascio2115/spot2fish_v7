# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, type: :model do
  # describe 'callbacks' do
  #   it 'triggers UserWelcomeJob with correct params after create' do
  #     user = build(:user)
  #     expect(UserWelcomeJob).to receive(:perform_async).with(anything)
  #     user.save
  #   end
  # end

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

  describe '#name' do
    let(:user) { create(:user, email: 'john.doe@example.com') }

    it 'returns the capitalized email username' do
      expect(user.name).to eq('John.doe')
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
end
