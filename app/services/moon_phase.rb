# frozen_string_literal: true

# Deterministic, offline moon-phase calculator for the "Best times to fish" page.
#
# The `moonphases` gem is deliberately NOT used here: it scrapes NASA over the
# network (open-uri) at call time, which is too slow/fragile for a crawlable,
# cacheable page. This computes the phase from the mean synodic month since a
# known new-moon epoch — accurate to well within a day for phase/illumination,
# which is all the page needs.
class MoonPhase
  SYNODIC_MONTH = 29.530_588_853 # days between new moons (mean)
  # A reference new moon: 2000-01-06. Age is measured forward from here.
  EPOCH = Date.new(2000, 1, 6)

  PHASES = [
    'New Moon', 'Waxing Crescent', 'First Quarter', 'Waxing Gibbous',
    'Full Moon', 'Waning Gibbous', 'Last Quarter', 'Waning Crescent'
  ].freeze

  attr_reader :date, :age, :illumination, :name, :rating

  def self.for(date)
    new(date)
  end

  def initialize(date)
    @date = date
    @age = ((date - EPOCH).to_f % SYNODIC_MONTH)
    @illumination = compute_illumination
    @name = compute_name
    @rating = compute_rating
  end

  # A fraction 0..1 through the lunar cycle (0 = new, 0.5 = full).
  def cycle_fraction
    age / SYNODIC_MONTH
  end

  private

  def compute_illumination
    ((1 - Math.cos(2 * Math::PI * cycle_fraction)) / 2 * 100).round
  end

  def compute_name
    # Eight equal segments centered so the New Moon straddles the 0/1 wrap.
    index = ((cycle_fraction * 8).round % 8)
    PHASES[index]
  end

  # Fishing folklore: activity peaks around the new and full moon. Distance to the
  # nearest of those two points drives a simple Excellent/Good/Fair rating.
  def compute_rating
    distance_to_peak = [cycle_fraction, (cycle_fraction - 0.5).abs, 1 - cycle_fraction].min
    if distance_to_peak <= 0.06
      'Excellent'
    elsif distance_to_peak <= 0.15
      'Good'
    else
      'Fair'
    end
  end
end
