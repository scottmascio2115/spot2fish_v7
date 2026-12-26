# frozen_string_literal: true

class Chat < ApplicationRecord
  belongs_to :user
  # delete_all, not destroy: Message has no callbacks, attachments or children,
  # so a long Skipper history goes in one DELETE instead of one per message.
  has_many :messages, dependent: :delete_all
end
