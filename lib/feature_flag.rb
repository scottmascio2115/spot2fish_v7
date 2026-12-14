# frozen_string_literal: true

require 'zlib'

# Env-backed feature flags, so a change from the feature loop can be turned on,
# widened, or switched off again, without a deploy:
#   heroku config:set FEATURE_TIDE_TIMES=on -a integration-spot2fish
#
#   FEATURE_TIDE_TIMES unset or off -> off for everyone
#   FEATURE_TIDE_TIMES=admins       -> on for admins only (dark launch)
#   FEATURE_TIDE_TIMES=pct:25       -> on for admins and for 25% of members
#   FEATURE_TIDE_TIMES=on           -> on for everyone
#
# A percentage picks members by a stable hash of the flag name and the user
# id, so a member who has the feature at pct:25 keeps it at pct:50, and two
# flags at the same percentage reach different members. Without a user (or a
# user without an id) only an admin counts as in.
#
# The stages and who may move a flag between them: docs/feature_flags.yml and
# the flag-rollout skill (bin/flag).
#
# In the test environment an unset flag counts as on, so specs exercise the
# new code path by default; stub FeatureFlag.enabled? to cover the old one.
#
#   <% if FeatureFlag.enabled?(:tide_times, current_user) %>
module FeatureFlag
  ON = %w[on true 1 all].freeze
  PERCENT = /\Apct:(\d{1,3})\z/

  module_function

  def enabled?(name, user = nil, env: ENV)
    value = env.fetch(key(name), default_value).to_s.strip.downcase
    return true if ON.include?(value)
    return admin?(user) if value == 'admins'

    percent = value[PERCENT, 1]
    return false unless percent

    admin?(user) || in_percent?(name, user, percent.to_i)
  end

  def key(name) = "FEATURE_#{name.to_s.upcase.gsub(/[^A-Z0-9]+/, '_')}"

  # 0..99, the same for a flag and a user every time.
  def bucket(name, id) = Zlib.crc32("#{key(name)}:#{id}") % 100

  def admin?(user) = user.respond_to?(:admin?) && user.admin? == true

  def in_percent?(name, user, percent)
    id = user.respond_to?(:id) ? user.id : nil
    return false if id.nil?

    bucket(name, id) < percent
  end

  def default_value
    defined?(Rails) && Rails.env.test? ? 'on' : ''
  end
end
