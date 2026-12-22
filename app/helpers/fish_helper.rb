# frozen_string_literal: true

# Builds readable copy for species pages from the Fish catalog's structured
# fields, so the pages aren't thin even without hand-written prose. A per-species
# `description` (from db/data/fish_species.yml) overrides the templated intro.
module FishHelper
  WATER_LABEL = {
    'freshwater' => 'a freshwater species',
    'saltwater' => 'a saltwater species',
    'both' => 'found in both freshwater and saltwater'
  }.freeze

  WINTER_HEADING = {
    'ice' => 'In winter and through the ice',
    'cold_water' => 'In winter and cold water'
  }.freeze

  # Heading of the winter section (fish/_winter) for a WinterSpeciesNotes note.
  def winter_heading(note)
    WINTER_HEADING.fetch(note.setting)
  end

  def species_intro(fish)
    return fish.description if fish.description.present?

    parts = ["#{fish.name} is #{WATER_LABEL.fetch(fish.water_type, 'a popular game fish')}"]
    parts << "(#{fish.scientific_name})" if fish.scientific_name.present?
    intro = "#{parts.join(' ')}."
    intro += " Adults typically run #{fish.typical_size_range}." if fish.typical_size_range.present?
    intro
  end

  # Same array feeds the visible accordion and the FAQPage JSON-LD, so schema and
  # page text never drift. Only includes questions we have data to answer.
  def species_faqs(fish)
    [
      [fish.common_baits, "What is the best bait for #{fish.name}?",
       "Anglers commonly catch #{fish.name} on #{fish.common_baits&.downcase}."],
      [fish.fishing_techniques, "How do you catch #{fish.name}?",
       "Effective techniques for #{fish.name} include #{fish.fishing_techniques&.downcase}."],
      [fish.typical_size_range, "How big does #{fish.name} get?",
       "#{fish.name} typically ranges #{fish.typical_size_range}."]
    ].filter_map do |value, question, answer|
      { question: question, answer: answer } if value.present?
    end
  end
end
