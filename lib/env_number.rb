# frozen_string_literal: true

# Strict parsing for numeric settings read while the app boots (the shutdown
# timeout, the Sentry traces sample rate, the job thread and process counts).
#
# Each call site reads its own variable and hands the raw string in, so this
# module never looks at the process environment itself. A blank value means
# "use the default" and is quiet. A value that is not a plain number, or is
# outside the allowed range, also gives the default, with one warning line on
# stderr naming the variable and the default used. The raw value is never
# printed: it could be anything, a pasted secret included.
#
# Plain Ruby on purpose (no Rails, no ActiveSupport): config/application.rb
# requires it before Rails is loaded, and the ERB in config/queue.yml and
# config/database.yml calls it.
module EnvNumber
  module_function

  # A whole number in base 10, at least `min`. "15s", "1.5", "0x10" and "1e3"
  # are refused rather than half-read.
  def integer(raw, name:, default:, min:)
    return default if blank?(raw)

    value = Integer(raw.strip, 10)
    return value if value >= min

    fallback(name, default, 'whole number')
  rescue ArgumentError, TypeError
    fallback(name, default, 'whole number')
  end

  # A finite number inside `range`. Nothing is clamped: an out-of-range value
  # gives the default, like a non-number does.
  def float(raw, name:, default:, range:)
    return default if blank?(raw)

    value = Float(raw.strip)
    return value if value.finite? && range.cover?(value)

    fallback(name, default, "number in #{range}")
  rescue ArgumentError, TypeError
    fallback(name, default, "number in #{range}")
  end

  def blank?(raw)
    raw.nil? || raw.strip.empty?
  end

  def fallback(name, default, kind)
    warn "[boot] #{name} is not a valid #{kind}; using #{default}"
    default
  end
end
