# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EmailProspect, type: :model do
  describe 'validations' do
    it 'is valid with a well-formed, unique email' do
      expect(build(:email_prospect)).to be_valid
    end

    it 'requires an email' do
      prospect = build(:email_prospect, email: nil)
      expect(prospect).not_to be_valid
      expect(prospect.errors[:email]).to be_present
    end

    it 'rejects a malformed email' do
      prospect = build(:email_prospect, email: 'not-an-email')
      expect(prospect).not_to be_valid
      expect(prospect.errors[:email]).to include('must be a valid email address')
    end

    it 'rejects a duplicate email' do
      create(:email_prospect, email: 'dup@example.com')
      duplicate = build(:email_prospect, email: 'dup@example.com')
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:email]).to be_present
    end
  end

  describe '.enrolled' do
    it 'returns only prospects that have opted in' do
      enrolled = create(:email_prospect, email_enrolled: true)
      create(:email_prospect, email_enrolled: false)

      expect(described_class.enrolled).to contain_exactly(enrolled)
    end
  end
end
