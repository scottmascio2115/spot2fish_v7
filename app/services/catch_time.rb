# frozen_string_literal: true

# The one place for the rules of a catch's time (S2F-230): which time zones
# count, how "When?" on the catch form becomes a moment, and how a moment is
# shown on the day it was where the fish was caught. A catch without a zone
# (every one from before, and one logged without JavaScript) is read and shown
# in UTC.
#
# The phone reads a typed time the same way when it keeps a catch without
# signal (offline_catch_form_controller.js).
module CatchTime
  # The names browsers still report for zones that were renamed since. The
  # server may not have them: Ubuntu keeps them in a package of their own
  # (tzdata-legacy).
  RENAMED = {
    'Africa/Asmera' => 'Africa/Asmara',
    'America/Buenos_Aires' => 'America/Argentina/Buenos_Aires',
    'America/Catamarca' => 'America/Argentina/Catamarca',
    'America/Cordoba' => 'America/Argentina/Cordoba',
    'America/Godthab' => 'America/Nuuk',
    'America/Indianapolis' => 'America/Indiana/Indianapolis',
    'America/Jujuy' => 'America/Argentina/Jujuy',
    'America/Louisville' => 'America/Kentucky/Louisville',
    'America/Mendoza' => 'America/Argentina/Mendoza',
    'Asia/Calcutta' => 'Asia/Kolkata',
    'Asia/Katmandu' => 'Asia/Kathmandu',
    'Asia/Rangoon' => 'Asia/Yangon',
    'Asia/Saigon' => 'Asia/Ho_Chi_Minh',
    'Atlantic/Faeroe' => 'Atlantic/Faroe',
    'Europe/Kiev' => 'Europe/Kyiv',
    'Pacific/Enderbury' => 'Pacific/Kanton',
    'Pacific/Ponape' => 'Pacific/Pohnpei',
    'Pacific/Truk' => 'Pacific/Chuuk'
  }.freeze

  # A datetime-local field's own format.
  FIELD_FORMAT = '%Y-%m-%dT%H:%M'
  FIELD_TEXT = /\A\d{4}-\d\d-\d\dT\d\d:\d\d(:\d\d)?\z/

  module_function

  # The zone's current IANA name, or nil for anything else. Rails' own names
  # ("Eastern Time (US & Canada)") don't count.
  def zone_name(name)
    TZInfo::Timezone.get(RENAMED.fetch(name, name)).identifier
  rescue TZInfo::InvalidTimezoneIdentifier
    nil
  end

  # What "When?" sent, as the moment it was in `zone`. Without a zone this
  # server knows, or not in the field's own format (an ISO time with Z), it is
  # returned as it came, for Rails to read (in UTC). A stored zone can be one
  # the server knew once: its zone data changes with the stack.
  def read(text, zone)
    name = zone_name(zone)
    return text unless name && text.is_a?(String) && text.match?(FIELD_TEXT)

    moment(ActiveSupport::TimeZone['UTC'].parse(text).to_time, TZInfo::Timezone.get(name))
  rescue ArgumentError # a month 13
    text
  end

  # `time` in the zone, or in UTC without one this server knows, as `read` does.
  def local(time, zone) = time&.in_time_zone(zone_name(zone) || 'UTC')

  # What "When?" shows for a catch: its time in its zone, or now when it has
  # none (a refused save that came without one).
  def field_text(record)
    (record.local_caught_at || local(Time.current, record.caught_at_zone)).strftime(FIELD_FORMAT)
  end

  # As a browser reads a local time: in the hour that a clock change repeats the
  # first of the two, and a time it skips by the clock from before the change,
  # which moves it on by as much as the clocks moved.
  def moment(time, timezone)
    timezone.local_to_utc(time, &:first)
  rescue TZInfo::PeriodNotFound
    timezone.local_to_utc(time - 1.day, &:first) + 1.day
  end
  private_class_method :moment
end
