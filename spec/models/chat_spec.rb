# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Chat, type: :model do
  include QueryCounter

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

    # S2F-182: a long Skipper history must not cost one DELETE per message.
    it 'deletes its messages in one statement' do
      chat = create(:chat)
      create_list(:message, 5, chat: chat)
      other_chat = create(:chat)
      kept = create(:message, chat: other_chat)

      statements = sql_queries { chat.destroy }

      expect(statements.grep(/\ADELETE FROM "messages"/).size).to eq(1)
      expect(Message.where(chat_id: chat.id)).to be_empty
      expect(Message.exists?(kept.id)).to be(true)
    end
  end
end
