# frozen_string_literal: true

# Ruby's own deprecation warnings (category :deprecated) are off by default, so
# a construct the next Ruby removes can sit in our code unnoticed until the
# upgrade breaks it. In the suite they are switched on, and one whose location
# is our code (anything under Rails.root except vendor/, where CI may install
# gems) raises. Gem warnings and every other category pass through to Ruby's
# own Warning.warn. Rails' own deprecations raise separately
# (config/environments/test.rb). Added with the Ruby 3.4 upgrade (S2F-075).
module RubyDeprecationGuard
  class DeprecatedInOurCode < StandardError; end

  LOCATION = /\A(?<path>[^\n]+?):\d+:/

  def self.ours?(message)
    path = message.to_s[LOCATION, :path]
    return false unless path

    relative = path.delete_prefix(Rails.root.to_s)
    relative != path && relative.start_with?('/') && !relative.start_with?('/vendor/')
  end

  def warn(message, category: nil, **)
    raise DeprecatedInOurCode, message.to_s.strip if category == :deprecated && RubyDeprecationGuard.ours?(message)

    super
  end
end

Warning[:deprecated] = true
Warning.singleton_class.prepend(RubyDeprecationGuard)
