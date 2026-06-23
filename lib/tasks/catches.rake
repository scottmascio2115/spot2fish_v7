# frozen_string_literal: true

namespace :catches do
  desc 'Seed/refresh the fish species catalog from db/data/fish_species.yml (idempotent, keyed on name).'
  task seed_fishes: :environment do
    path = Rails.root.join('db/data/fish_species.yml')
    species = YAML.safe_load_file(path)

    created = 0
    updated = 0
    species.each do |attrs|
      fish = Fish.find_or_initialize_by(name: attrs['name'])
      fish.new_record? ? created += 1 : updated += 1
      fish.update!(attrs.except('name'))
    end

    puts "Fish catalog: #{created} created, #{updated} updated (#{Fish.count} total)."
  end
end
