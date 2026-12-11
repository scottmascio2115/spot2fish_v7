# frozen_string_literal: true

namespace :storage do
  desc 'Prove the Active Storage service works (release phase): round trip, signed URL, existing files'
  task verify: :environment do
    if ENV['SKIP_STORAGE_VERIFY'].present?
      puts 'storage:verify skipped (SKIP_STORAGE_VERIFY is set)'
      next
    end

    begin
      lines = StorageVerifier.run
      puts 'storage:verify: not an Azure service, nothing to verify' if lines.empty?
      lines.each { |line| puts "storage:verify: #{line}" }
    rescue StorageVerifier::Failure => e
      abort("storage:verify FAILED, release aborted and nothing was changed: #{e.message}")
    end
  end
end
