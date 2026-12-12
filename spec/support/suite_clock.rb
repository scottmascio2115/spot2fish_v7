# frozen_string_literal: true

require 'date'
require 'time'

# Runs the suite as if it had started at another moment, with the clock still
# ticking: `SPEC_CLOCK=utc-midnight bundle exec rspec spec/models`.
#
# Why: a spec that passes at 3pm and fails at 23:59, on the last day of a
# month or on 29 February fails for whoever happens to push then. The nightly
# flake-detection workflow runs the non-system leg at each of the named moments
# below so those failures show up on a schedule instead. See
# docs/test_reliability.md.
#
# The clock is moved, not frozen: `Time.now`, `Date.today` and `DateTime.now`
# (and so everything ActiveSupport derives from them) report the real time plus
# a fixed offset. `travel_to` and `freeze_time` keep working inside an example
# and return to the moved clock afterwards. Only this Ruby process is moved,
# not the database server and not a browser, so this is for the non-system
# leg; nothing in the app reads the database's clock.
#
# Named moments are always in the future (cookies and tokens issued "now" stay
# valid) and start one minute before the boundary, so a run walks across it.
module SuiteClock
  LEAD = 60 # seconds before the boundary

  class << self
    attr_reader :offset, :started_at

    def active? = !@offset.nil?

    def start(spec, real_now: Time.now.utc)
      @started_at = resolve(spec, real_now.utc)
      @offset = @started_at - real_now
      install
    end

    # An ISO 8601 time, or one of the named moments.
    def resolve(spec, now)
      case spec
      when 'utc-midnight' then next_day_start(now) - LEAD
      when 'month-end' then next_month_start(now) - LEAD
      when 'year-end' then Time.utc(now.year + 1, 1, 1) - LEAD
      when 'leap-day' then Time.utc(next_leap_year(now), 3, 1) - LEAD
      else Time.iso8601(spec).utc
      end
    end

    private

    def next_day_start(now) = Time.utc(now.year, now.month, now.day) + 86_400

    def next_month_start(now)
      now.month == 12 ? Time.utc(now.year + 1, 1, 1) : Time.utc(now.year, now.month + 1, 1)
    end

    # The next 29 February that has not ended yet.
    def next_leap_year(now)
      year = now.year
      year += 1 until Date.leap?(year) && now < Time.utc(year, 3, 1) - LEAD
      year
    end

    # Plain singleton methods over aliases (not `prepend`): ActiveSupport's
    # time helpers stub these same methods the same way, so `travel_to` layers
    # on top of the moved clock and `travel_back` uncovers it again.
    def install
      return if @installed

      Time.singleton_class.class_eval do
        alias_method :__suite_clock_real_now, :now
        define_method(:now) { |*args, **opts| __suite_clock_real_now(*args, **opts) + SuiteClock.offset }
      end
      # rubocop:disable Rails/TimeZone -- this is the clock itself: Date and DateTime follow the moved Time.now
      Date.singleton_class.send(:define_method, :today) { |*| Time.now.to_date }
      DateTime.singleton_class.send(:define_method, :now) { |*| Time.now.to_datetime }
      # rubocop:enable Rails/TimeZone
      @installed = true
    end
  end
end

# Plain Ruby on purpose: this file loads before (and without) ActiveSupport.
unless ENV.fetch('SPEC_CLOCK', '').empty?
  SuiteClock.start(ENV.fetch('SPEC_CLOCK', nil))
  warn "[suite clock] running as if started at #{SuiteClock.started_at.iso8601} (SPEC_CLOCK=#{ENV.fetch('SPEC_CLOCK')})"

  RSpec.configure do |config|
    # A browser keeps real time; a moved server clock would only produce
    # failures that mean nothing.
    config.before(:each, type: :system) do
      raise 'SPEC_CLOCK moves only the Ruby process: do not run system specs with it (docs/test_reliability.md)'
    end
  end
end
