# frozen_string_literal: true

# A catch the phone named (S2F-200): the phone gives each fish a UUID and
# sends it until the server says it has it. The rules BiteModeController and
# CatchesController share: what a UUID looks like, which catch it names, and
# which spot, species and time a sent catch may have. The answers are in the
# ClientCatchAnswers concern.
#
# A deleted catch stays deleted (S2F-205): its UUID is kept in
# DeletedCatchUuid, and an undo that arrives before its create leaves it there
# too. Saving and undoing one UUID take turns (in_turn).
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

  # The UUID was sent before: `saved` is its catch, nil when that was deleted.
  class Repeated < StandardError
    attr_reader :saved

    def initialize(saved)
      @saved = saved
      super('this catch was sent before')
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

  # A Repeated when the angler's UUID was sent before, else nil. The live catch
  # is always looked for first: a delete commits the missing catch and its
  # record together, so in the other order both looks could miss.
  def repeat(user, uuid)
    return unless uuid

    live = find(user, uuid)
    Repeated.new(live) if live || DeletedCatchUuid.exists?(user_id: user.id, client_uuid: uuid)
  end

  # Runs the block, which saves the catch, unless its UUID was sent before:
  # then raises Repeated. A catch without a UUID is just saved.
  def once(user, uuid)
    return yield unless uuid

    in_turn(user, uuid) do
      repeated = repeat(user, uuid)
      raise repeated if repeated

      yield
    end
  end

  # Deletes the angler's bite-mode catch with this UUID and returns it. With no
  # catch there, the UUID is remembered, so its create cannot land later. A
  # catch logged with the form is left alone.
  def undo(user, uuid)
    in_turn(user, uuid) do
      live = find(user, uuid)
      remember_deleted(user.id, uuid) unless live
      live.destroy! if live&.logged_via == 'bite_mode'
    end
  end

  # Keeps the first time. Never insert_all or upsert: they write the UUID into
  # the SQL text, which goes to logs and Sentry. Catch calls this from its delete, which
  # must not wait for the lock of in_turn: an undo takes the lock and then the
  # catch row, so the two could deadlock.
  def remember_deleted(user_id, uuid)
    DeletedCatchUuid.find_or_create_by!(user_id: user_id, client_uuid: uuid) do |record|
      record.deleted_at = Time.current
    end
  end

  # One transaction at a time for an angler and UUID. The lock ends with the
  # transaction. Uncached, because the request has already asked whether the
  # catch is there, and the query cache would repeat that old answer.
  def in_turn(user, uuid)
    Catch.transaction do
      Catch.uncached do
        Catch.connection.select_value(
          Catch.sanitize_sql_array(['SELECT 1 FROM pg_advisory_xact_lock(?)', lock_key(user, uuid)])
        )
        yield
      end
    end
  end

  # A number, never the UUID itself: SQL text goes to logs and Sentry.
  def lock_key(user, uuid) = Digest::SHA256.digest("client_catch:#{user.id}:#{uuid}").unpack1('q')
  private_class_method :lock_key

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
