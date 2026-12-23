# frozen_string_literal: true

# A catch the phone named (S2F-200): the phone gives each fish a UUID and
# sends it until the server says it has it. The rules BiteModeController and
# CatchesController share: what a UUID looks like, which catch it names, and
# which spot, species and time a sent catch may have. The answers are in the
# ClientCatchAnswers concern.
module ClientCatch
  # A refused save or undo: `code` is the answer's `error`, `messages` (for
  # :invalid only) say what to fix.
  class Refused < StandardError
    attr_reader :code, :messages

    def initialize(code, messages = nil)
      @code = code
      @messages = messages
      super(code.to_s)
    end
  end

  FORMAT = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
  # An older time is refused, never changed: the angler logs that fish by hand.
  MAX_AGE = 7.days

  module_function

  # The UUID as Postgres spells it (lower case), or nil for anything else.
  def uuid(raw) = raw.to_s[FORMAT]&.downcase

  # The angler's own catch with this UUID; another angler's is never looked at.
  def find(user, uuid) = uuid && user.catches.find_by(client_uuid: uuid)

  def spot!(user, id) = user.spots.find_by(id: id.to_s) || raise(Refused, :spot_gone)

  def fish!(id) = Fish.find_by(id: id.to_s) || raise(Refused, :species_gone)

  # When the fish was caught, from an ISO 8601 time: missing means now, and a
  # time in the future (a phone clock that runs fast) becomes now.
  def caught_at(raw)
    now = Time.current
    return now if raw.blank?

    time = parse(raw)
    raise Refused, :too_old if time < now - MAX_AGE

    [time, now].min
  end

  def parse(raw)
    Time.zone.iso8601(raw.to_s)
  rescue ArgumentError
    raise Refused.new(:invalid, ['Caught at is not a time we can read'])
  end
  private_class_method :parse
end
