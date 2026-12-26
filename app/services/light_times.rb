# frozen_string_literal: true

# First light, sunrise, sunset, last light and the moon at a spot (S2F-220,
# flag spot_light_times), for the "Light and moon" card on its page.
#
#   LightTimes.visible_to?(viewer, spot)  # => flag on and a usable position
#   LightTimes.for_spot(spot, viewer)     # => [#<data LightTimes::Day ...>] * 4, or nil
#   LightTimes.mark_shown!(viewer, spot)  # records an owner as shown the card
#
# The server knows neither the phone's time zone nor the spot's, so it never
# says which day is today: it works out four days around the spot's own solar
# date, as UTC instants, and light_times_controller.js picks the phone's today
# and tomorrow from them.
#
# The sums use Spot#display_lat/display_long, so a viewer who only sees an
# approximate position gets times for that position. Nothing here is logged.
class LightTimes
  # Degrees from straight up. Sunrise and sunset allow for refraction and the
  # sun's radius; first and last light are civil twilight.
  SUNRISE_ZENITH = 90.833
  TWILIGHT_ZENITH = 96.0
  ROUNDS = 4
  SECONDS_PER_DEGREE = 240
  RADIANS = Math::PI / 180 # in a degree
  # How long a recorded showing is kept (S2F-221): by then its next day at the
  # spot is over, so opening the page again cannot erase a catch logged on it.
  SHOWING_KEPT_FOR = 48.hours

  # Instants are nil when they do not happen that day; `notes` then says why.
  Day = Data.define(:date, :noon, :first_light, :sunrise, :sunset, :last_light, :notes, :moon)

  # Whether the card is on this spot's page for this viewer: the one place the
  # rule lives.
  def self.visible_to?(viewer, spot)
    usable_position?(spot) && FeatureFlag.enabled?(:spot_light_times, viewer)
  end

  # Records that `user` was shown the card at their own spot, for the admin
  # Light and moon panel (S2F-221): one UPDATE of the user_spots row alone, no
  # updated_at. A viewer who does not own the spot has no row to match.
  def self.mark_shown!(user, spot, now: Time.current)
    return unless visible_to?(user, spot)

    row = UserSpot.where(user_id: user.id, spot_id: spot.id)
    row.where(light_times_seen_at: nil).or(row.where(light_times_seen_at: ...(now - SHOWING_KEPT_FOR)))
       .update_all(light_times_seen_at: now)
  end

  # The raw position is checked, never used: display_lat turns a missing one
  # into 0.0 for a non-owner.
  def self.usable_position?(spot)
    [[spot.lat, 90], [spot.long, 180]].all? { |degrees, limit| degrees && degrees.to_f.abs <= limit }
  end
  private_class_method :usable_position?

  # The day before the spot's solar date to two days after it, which holds the
  # phone's today and tomorrow in any time zone.
  def self.for_spot(spot, viewer, now: Time.current)
    return unless usable_position?(spot)

    new(spot.display_lat(viewer).to_f, spot.display_long(viewer).to_f).days(now)
  end

  def initialize(lat, long)
    @lat = lat
    @long = long
  end

  def days(now)
    solar_date = (now.utc + (@long * SECONDS_PER_DEGREE)).to_date
    (-1..2).map { |offset| day(solar_date + offset) }
  end

  private

  def day(date)
    noon = solar_noon(date)
    sun = crossing(noon, SUNRISE_ZENITH)
    twilight = crossing(noon, TWILIGHT_ZENITH)

    Day.new(date: date, noon: to_minute(noon),
            first_light: event(date, noon, TWILIGHT_ZENITH, -1, twilight),
            sunrise: event(date, noon, SUNRISE_ZENITH, -1, sun),
            sunset: event(date, noon, SUNRISE_ZENITH, 1, sun),
            last_light: event(date, noon, TWILIGHT_ZENITH, 1, twilight),
            notes: notes(sun, twilight), moon: moon(date))
  end

  def notes(sun, twilight)
    return ['Sun up all day'] if sun == :always_above
    return ['Sun stays down all day, no first light'] if twilight == :always_below

    [('Sun stays down all day' if sun == :always_below),
     ('Light all night' if twilight == :always_above)].compact
  end

  # "About": MoonPhase works from an average month.
  def moon(date)
    phase = MoonPhase.for(date)
    "#{phase.name.capitalize}, about #{phase.illumination}% lit"
  end

  # Whether the sun crosses `zenith` that day, from its declination at noon.
  def crossing(noon, zenith)
    cosine = hour_angle_cosine(noon, zenith)
    return :always_below if cosine > 1
    return :always_above if cosine < -1

    :crosses
  end

  # The morning (-1) or evening (1) crossing, refined at its own estimated time.
  def event(date, noon, zenith, side, crossing)
    return unless crossing == :crosses

    estimate = noon
    ROUNDS.times do
      hour_angle = Math.acos(hour_angle_cosine(estimate, zenith).clamp(-1.0, 1.0)) / RADIANS
      estimate = transit(date, estimate) + (side * hour_angle * SECONDS_PER_DEGREE)
    end
    to_minute(estimate)
  end

  def solar_noon(date) = transit(date, mean_noon(date))

  # When the sun is highest on `date`, with the equation of time as it is at `at`.
  def transit(date, at) = mean_noon(date) - Sun.new(at).equation_of_time

  def mean_noon(date) = Time.utc(date.year, date.month, date.day, 12).to_f - (@long * SECONDS_PER_DEGREE)

  def hour_angle_cosine(at, zenith)
    declination = Sun.new(at).declination
    latitude = @lat * RADIANS
    (Math.cos(zenith * RADIANS) - (Math.sin(latitude) * Math.sin(declination))) /
      (Math.cos(latitude) * Math.cos(declination))
  end

  def to_minute(seconds) = Time.at((seconds / 60).round * 60).utc

  # Where the sun is at an instant (epoch seconds), by NOAA's solar equations.
  # Angles are in radians, and @century counts centuries from noon UTC on 2000-01-01.
  class Sun
    J2000 = Time.utc(2000, 1, 1, 12).to_f
    SECONDS_PER_CENTURY = 36_525 * 86_400.0
    # The orbit is an ellipse: [multiple of the anomaly, degrees, change a century].
    CENTER_TERMS = [[1, 1.914602, -0.004817], [2, 0.019993, -0.000101], [3, 0.000289, 0]].freeze

    def initialize(at)
      @century = (at - J2000) / SECONDS_PER_CENTURY
    end

    def declination = Math.asin(Math.sin(obliquity) * Math.sin(longitude))

    # How far a sundial runs ahead of the clock, in seconds.
    def equation_of_time = (tilt_terms + orbit_terms - ellipse_term) / RADIANS * SECONDS_PER_DEGREE

    private

    def mean_longitude = (280.46646 + (@century * (36_000.76983 + (@century * 0.0003032)))) * RADIANS

    def anomaly = (357.52911 + (@century * (35_999.05029 - (0.0001537 * @century)))) * RADIANS

    def eccentricity = 0.016708634 - (@century * 0.000042037)

    # Where the moon's orbit crosses the sun's path, for the small nutation terms.
    def node = (125.04 - (1934.136 * @century)) * RADIANS

    def obliquity = (23.4392911 - (0.0130042 * @century) + (0.00256 * Math.cos(node))) * RADIANS

    def longitude
      mean_longitude + equation_of_center - ((0.00569 + (0.00478 * Math.sin(node))) * RADIANS)
    end

    def equation_of_center
      CENTER_TERMS.sum { |times, size, change| (size + (change * @century)) * Math.sin(times * anomaly) } * RADIANS
    end

    def tilt = Math.tan(obliquity / 2)**2

    def tilt_terms
      (tilt * Math.sin(2 * mean_longitude)) - (0.5 * (tilt**2) * Math.sin(4 * mean_longitude))
    end

    def orbit_terms
      2 * eccentricity * Math.sin(anomaly) * ((2 * tilt * Math.cos(2 * mean_longitude)) - 1)
    end

    def ellipse_term = 1.25 * (eccentricity**2) * Math.sin(2 * anomaly)
  end
  private_constant :Sun
end
