# frozen_string_literal: true

# An APNs token registered by the iOS app after the user grants notification
# permission. A token identifies a device, not a person: it's globally unique
# and re-registers to whoever is currently signed in on that device.
class DeviceToken < ApplicationRecord
  # APNs tokens are 32 bytes today and Apple allows up to 100; the iOS shell
  # sends them as hex, so 200 characters covers any real token.
  MAX_TOKEN_LENGTH = 200

  belongs_to :user

  validates :token, presence: true, uniqueness: true, length: { maximum: MAX_TOKEN_LENGTH }
  validates :platform, presence: true
end
