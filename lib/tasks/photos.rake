# frozen_string_literal: true

namespace :photos do
  desc 'Remove GPS position metadata from stored post photos, catch photos and avatars (idempotent). ' \
       'New uploads are scrubbed as they arrive; this covers files stored before that.'
  task scrub_locations: :environment do
    result = StoredPhotoLocationScrub.call { |line| puts "  #{line}" }
    puts "Checked #{result.checked} photo(s): #{result.scrubbed} scrubbed, #{result.failed} failed."
    abort 'Some photos could not be processed; see above. It is safe to run again.' if result.failed.positive?
  end
end
