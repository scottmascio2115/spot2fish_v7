# frozen_string_literal: true

# An APNs token registered by the iOS app after the user grants notification
# permission. A token identifies a device, not a person: it's globally unique
# and re-registers to whoever is currently signed in on that device.
class DeviceToken < ApplicationRecord
  belongs_to :user

  validates :token, presence: true, uniqueness: true
  validates :platform, presence: true
end
