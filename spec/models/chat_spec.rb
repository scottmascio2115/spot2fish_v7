# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Chat, type: :model do
  describe 'associations' do
    it 'belongs to a user' do
      expect(build(:chat, user: nil)).not_to be_valid
    end

    it 'has many messages' do
      chat = create(:chat)
      first = create(:message, chat: chat)
      second = create(:message, chat: chat)

      expect(chat.messages).to contain_exactly(first, second)
    end

    it 'destroys its messages when destroyed' do
      chat = create(:chat)
      create(:message, chat: chat)

      expect { chat.destroy }.to change(Message, :count).by(-1)
    end
  end
end
