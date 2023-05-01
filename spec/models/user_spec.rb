# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, type: :model do
  describe '#name' do
    let(:user) { create(:user, email: 'john.doe@example.com') }

    it 'returns the capitalized email username' do
      expect(user.name).to eq('John.doe')
    end
  end
end
