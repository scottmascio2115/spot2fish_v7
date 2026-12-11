# frozen_string_literal: true

namespace :db_integrity do
  desc 'Read-only: count rows violating the proposed unique indexes, foreign keys and NOT NULLs (exit 1 if any)'
  task preflight: :environment do
    preflight = DbIntegrity::Preflight.new.run
    puts preflight.report
    exit 1 unless preflight.clean?
  end
end
