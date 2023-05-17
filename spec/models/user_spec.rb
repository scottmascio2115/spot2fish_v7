# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, type: :model do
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

  describe '#terms_of_service_value' do
    let(:user) { User.new }

    context 'when agreed_to_terms is not true' do
      it 'adds an error to the agreed_to_terms attribute' do
        user.terms_of_service_value
        expect(user.errors[:agreed_to_terms]).to include('Should be selected/True')
      end
    end

    context 'when agreed_to_terms is true' do
      it 'does not add an error to the agreed_to_terms attribute' do
        user.agreed_to_terms = true
        user.terms_of_service_value
        expect(user.errors[:agreed_to_terms]).to be_empty
      end
    end
  end
end
