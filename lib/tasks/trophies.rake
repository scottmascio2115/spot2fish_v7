# frozen_string_literal: true

namespace :trophies do
  desc 'Re-evaluate trophies held by PRIVATE catches: only public catches are trophy-eligible, ' \
       'so each one passes to the next eligible public catch or is removed (idempotent). ' \
       'Dry run by default — prints counts and ids only; APPLY=1 to write.'
  task reevaluate_private: :environment do
    apply = ENV['APPLY'].present?
    scope = Trophy.where.not(id: Trophy.held_by_public_catch.select(:id))
    total = scope.count
    fish_ids = scope.distinct.pluck(:fish_id).sort
    puts "#{total} trophy(ies) held by a private catch, across #{fish_ids.size} species."
    scope.order(:id).pluck(:id, :catch_id, :fish_id, :category).each do |id, catch_id, fish_id, category|
      puts "  trophy #{id} (#{category}) catch #{catch_id} fish #{fish_id}"
    end

    unless apply
      puts 'Dry run: nothing changed. Re-run with APPLY=1 to re-award.'
      next
    end

    before = Trophy.where(fish_id: fish_ids).pluck(:id)
    fish_ids.each_with_index do |fish_id, index|
      TrophyAwarder.reevaluate_for(fish_id)
      puts "  [#{index + 1}/#{fish_ids.size}] fish #{fish_id} re-evaluated"
    end
    removed = before - Trophy.where(fish_id: fish_ids).pluck(:id)

    puts "Done: #{total - removed.size} re-awarded to a public catch, #{removed.size} removed " \
         "(ids: #{removed.sort.join(', ').presence || 'none'})."
  end
end
