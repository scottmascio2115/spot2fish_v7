# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Message, type: :model do
  let(:chat) { create(:chat) }

  describe 'associations' do
    it 'belongs to a chat' do
      expect(build(:message, chat: nil)).not_to be_valid
    end
  end

  describe 'validations' do
    it 'is valid with a role and content' do
      expect(build(:message, chat: chat)).to be_valid
    end

    it 'requires content' do
      expect(build(:message, chat: chat, content: nil)).not_to be_valid
    end

    it 'requires a role' do
      expect(build(:message, chat: chat, role: nil)).not_to be_valid
    end

    %w[user system assistant logger].each do |role|
      it "accepts the #{role} role" do
        expect(build(:message, chat: chat, role: role)).to be_valid
      end
    end

    it 'rejects an unknown role' do
      expect(build(:message, chat: chat, role: 'captain')).not_to be_valid
    end
  end
end
