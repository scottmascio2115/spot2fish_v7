# frozen_string_literal: true

# "Your 2026 on the water" (S2F-240, flag season_review): one angler's year,
# summed up from their own logbook: private, public and under-review catches
# alike, never another angler's, co-owners included.
#
# Three queries at most, whatever the number of catches: one pluck of the
# year's catch columns, summed in Ruby; the species ranking
# (PersonalBests#species_summary over those catches); the top spot. All
# memoised, so the view can ask for each part again.
class SeasonReview
  READY_AT = 3
  TOP_BAITS = 3
  # Catches a spot needs before the page calls it the top one.
  TOP_SPOT_AT = 2
  # How often an angler's "opened" marker may be rewritten (S2F-241).
  SEEN_THROTTLE = 1.hour
  COLUMNS = %i[id spot_id bait_used caught_at caught_at_zone].freeze

  Row = Struct.new(*COLUMNS)
  # Only what the page shows: no place or coordinate is ever loaded.
  TopSpot = Data.define(:id, :name, :count)

  # Only this year and the one before have a page. "This year" is the server's
  # UTC year.
  def self.open_year?(year) = year.between?(Date.current.year - 1, Date.current.year)

  # The year the logbook's link opens: this one, but in January and February
  # last year for an angler with a catch dated last year.
  def self.linked_year(user)
    today = Date.current
    last_year = today.year - 1
    today.month <= 2 && new(user, last_year).any? ? last_year : today.year
  end

  # Records that `user` opened a season page, for the admin Season review panel
  # (S2F-241): users.season_review_seen_at, written at most once per
  # SEEN_THROTTLE and without bumping updated_at. Only
  # SeasonReviewsController#show calls it, once the page is going to render.
  def self.mark_shown!(user, now: Time.current)
    seen_at = user.season_review_seen_at
    return if seen_at && seen_at > now - SEEN_THROTTLE

    user.update_column(:season_review_seen_at, now)
  end

  attr_reader :year

  def initialize(user, year)
    @user = user
    @year = year
  end

  # The other year that has a page.
  def other_year = year == Date.current.year ? year - 1 : year + 1

  def count = rows.size

  def any? = count.positive?

  def ready? = count >= READY_AT

  # PersonalBests::SpeciesRow for each species of the year, its best ranked
  # over the year's catches only: most catches first, then by name.
  def species
    @species ||= PersonalBests.new(@user).species_summary(within: rows.map(&:id))
                              .sort_by { |row| [-row.catch_count, row.name.downcase] }
  end

  # Twelve counts, January first.
  def catches_by_month
    @catches_by_month ||= rows.map { |row| day_of(row).month }.tally.then do |counts|
      (1..12).map { |month| counts.fetch(month, 0) }
    end
  end

  def busiest_month_count = catches_by_month.max

  # [[bait, count], ...]
  def top_baits = @top_baits ||= BaitTally.top(rows.map(&:bait_used), TOP_BAITS)

  # The spot with the most catches this year among those the angler still owns
  # (ties to the lower id), or nil when none has TOP_SPOT_AT of them.
  def top_spot
    return @top_spot if defined?(@top_spot)

    @top_spot = find_top_spot
  end

  private

  def find_top_spot
    counts = rows.filter_map(&:spot_id).tally.select { |_, size| size >= TOP_SPOT_AT }
    return if counts.empty?

    owned = @user.spots.where(id: counts.keys, deleted_at: nil).pluck(:id, :name)
    id, name = owned.min_by { |spot_id, _| [-counts[spot_id], spot_id] }
    TopSpot.new(id:, name:, count: counts[id]) if id
  end

  # A day wider than the year on each side: more than any zone is from UTC, so
  # #day_of alone decides which rows are the year's.
  def rows
    @rows ||= @user.catches.where(caught_at: Time.utc(year).advance(days: -1)...Time.utc(year + 1).advance(days: 1))
                   .pluck(*COLUMNS).map { |values| Row.new(*values) }
                   .select { |row| day_of(row).year == year }
  end

  # The day a catch counts on, for the year and the month alike: the one its
  # logbook card shows (Catch#local_caught_at). Change them together.
  def day_of(row) = CatchTime.local(row.caught_at, row.caught_at_zone).to_date
end
