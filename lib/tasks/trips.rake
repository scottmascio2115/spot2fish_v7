# frozen_string_literal: true

namespace :trips do
  desc 'Backfill trips.creator_id for trips created before the column existed (idempotent). ' \
       'trip_users has no id and no timestamps, so join order is unknowable: only trips with ' \
       'exactly one member are filled in (that member is the creator); trips with several ' \
       'members are listed and left alone. Dry run by default — APPLY=1 to write.'
  task backfill_creators: :environment do
    apply = ENV['APPLY'].present?
    scope = Trip.where(creator_id: nil)
    total = scope.count
    puts "#{total} trip(s) without a creator."

    filled = 0
    ambiguous = 0
    memberless = 0
    scope.find_in_batches.with_index do |trips, batch|
      members = TripUser.where(trip_id: trips.map(&:id)).where.not(user_id: nil)
                        .distinct.pluck(:trip_id, :user_id)
                        .group_by(&:first).transform_values { |rows| rows.map(&:last).sort }
      trips.each_with_index do |trip, index|
        user_ids = members.fetch(trip.id, [])
        position = "[#{(batch * 1000) + index + 1}/#{total}] trip #{trip.id}"
        case user_ids.size
        when 0
          memberless += 1
          puts "  #{position}: no members, skipped"
        when 1
          filled += 1
          trip.update_column(:creator_id, user_ids.first) if apply
          puts "  #{position}: creator #{apply ? 'set to' : 'would be'} user #{user_ids.first}"
        else
          ambiguous += 1
          puts "  #{position}: #{user_ids.size} members (users #{user_ids.join(', ')}), left without a creator"
        end
      end
    end

    summary = "#{filled} single-member trip(s) #{apply ? 'updated' : 'to update'}, " \
              "#{ambiguous} multi-member trip(s) left without a creator (any member can still delete them), " \
              "#{memberless} with no members."
    puts apply ? "Done: #{summary}" : "Dry run: nothing changed. #{summary} Re-run with APPLY=1 to write."
  end
end
