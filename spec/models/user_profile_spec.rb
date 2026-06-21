# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, type: :model do
  describe '#name' do
    it 'prefers the display name when set' do
      expect(build(:user, display_name: 'Captain Ahab').name).to eq('Captain Ahab')
    end

    it 'falls back to an anonymous angler handle (never leaks the email)' do
      user = create(:user, display_name: nil, email: 'reelbig@example.com')
      expect(user.name).to eq("Angler ##{user.id}")
    end
  end

  describe 'angler profile fields' do
    it 'sanitizes fishing styles down to the known vocabulary' do
      user = build(:user, fishing_styles: ['Fly', '', ' Kayak ', 'Wizardry'])
      user.valid?
      expect(user.fishing_styles).to eq(%w[Fly Kayak])
    end

    it 'rejects an experience level outside the allowed set' do
      user = build(:user, experience_level: 'Wizard')
      expect(user).not_to be_valid
      expect(user.errors[:experience_level]).to be_present
    end

    it 'allows a blank experience level' do
      expect(build(:user, experience_level: '')).to be_valid
    end

    it '#angler_details? is true once any detail is present' do
      expect(build(:user).angler_details?).to be(false)
      expect(build(:user, home_water: 'Lake Fork').angler_details?).to be(true)
    end
  end

  describe '#liked?' do
    it 'is true once the user likes the item' do
      user = create(:user)
      post = create(:post)
      expect(user.liked?(post)).to be(false)
      create(:like, user: user, likeable: post)
      expect(user.liked?(post)).to be(true)
    end
  end
end
