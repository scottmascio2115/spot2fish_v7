# frozen_string_literal: true

namespace :db_integrity do
  desc 'Read-only diagnostic: count rows violating the join-table constraints (exit 1 if any)'
  task preflight: :environment do
    preflight = DbIntegrity::Preflight.new.run
    puts preflight.report
    exit 1 unless preflight.clean?
  end
end
