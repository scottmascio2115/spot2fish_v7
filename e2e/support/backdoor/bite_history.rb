# frozen_string_literal: true

# The bite-mode journey's species buttons (S2F-042). BiteModeSpecies offers the
# species an angler catches most at the spot first, and the e2e catalog holds
# only one species of its fallback list, so a journey that taps three
# different buttons plants their history here.
module E2eBackdoor
  module_function

  # payload: { run:, user_id:, spot_id:, count: } -- `count` species of the
  # journey's own, each caught once at the angler's spot a day ago (private,
  # before any bite session the journey opens). Returns their names, which is
  # also the buttons' order (equal counts break by name). With `names:` it is
  # those species instead, for a journey about how real names fit: never one of
  # BiteModeSpecies::FALLBACK, which would change every other angler's buttons.
  def bite_history(payload)
    user = User.find(payload.fetch('user_id'))
    spot = user.spots.find(payload.fetch('spot_id'))
    names = payload['names'] || Array.new(payload.fetch('count')) do |index|
      "Bitefish #{payload.fetch('run')} #{(index + 65).chr}"
    end
    names.each do |name|
      caught_yesterday(user, spot, Fish.find_or_create_by!(name:) { |fish| fish.water_type = 'freshwater' })
    end
  end

  def caught_yesterday(user, spot, fish)
    user.catches.create!(spot: spot, fish: fish, caught_at: 1.day.ago, created_at: 1.day.ago, public: false)
  end
end
