# frozen_string_literal: true

class EmailProspect < ApplicationRecord
  validates :email, presence: true, uniqueness: true,
                    format: { with: URI::MailTo::EMAIL_REGEXP, message: 'must be a valid email address' }
  scope :enrolled, -> { where(email_enrolled: true) }
end
