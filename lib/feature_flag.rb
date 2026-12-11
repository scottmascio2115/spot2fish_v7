# frozen_string_literal: true

# Env-backed feature flags, so a change from the feature loop can be turned on,
# or switched off again, without a deploy:
#   heroku config:set FEATURE_TIDE_TIMES=on -a integration-spot2fish
#
#   FEATURE_TIDE_TIMES unset or off -> off for everyone
#   FEATURE_TIDE_TIMES=admins       -> on for admins only (dark launch)
#   FEATURE_TIDE_TIMES=on           -> on for everyone
#
# In the test environment an unset flag counts as on, so specs exercise the
# new code path by default; stub FeatureFlag.enabled? to cover the old one.
#
#   <% if FeatureFlag.enabled?(:tide_times, current_user) %>
module FeatureFlag
  ON = %w[on true 1 all].freeze

  module_function

  def enabled?(name, user = nil, env: ENV)
    value = env.fetch(key(name), default_value).to_s.strip.downcase
    return true if ON.include?(value)
    return false unless value == 'admins'

    user.respond_to?(:admin?) && user.admin? == true
  end

  def key(name) = "FEATURE_#{name.to_s.upcase.gsub(/[^A-Z0-9]+/, '_')}"

  def default_value
    defined?(Rails) && Rails.env.test? ? 'on' : ''
  end
end
