# frozen_string_literal: true

namespace :trophies do
  desc 'Re-evaluate trophies held by a catch that cannot hold one (private, under review, or revoked ' \
       'by a moderator; Catch.can_hold_trophy): each passes to the next eligible catch or is removed; ' \
       'one under review with no other catch to pass to stays put, hidden ' \
       '(idempotent). Dry run by default — prints counts and ids only; APPLY=1 to write.'
  task reevaluate_private: :environment do
    apply = ENV['APPLY'].present?
    # Rows whose catch is not eligible, minus the ones the awarder leaves in
    # place on purpose (parked for a review with no other catch to pass to).
    misplaced = Trophy.where.not(catch_id: Catch.can_hold_trophy.select(:id)).order(:id).reject do |trophy|
      TrophyAwarder.new(trophy.fish_id).rightful_holder(trophy.category)&.id == trophy.catch_id
    end
    total = misplaced.size
    fish_ids = misplaced.map(&:fish_id).uniq.sort
    puts "#{total} trophy(ies) held by a catch that cannot hold one, across #{fish_ids.size} species."
    misplaced.each do |trophy|
      puts "  trophy #{trophy.id} (#{trophy.category}) catch #{trophy.catch_id} fish #{trophy.fish_id}"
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

    puts "Done: #{total - removed.size} re-awarded to an eligible catch, #{removed.size} removed " \
         "(ids: #{removed.sort.join(', ').presence || 'none'})."
  end
end
