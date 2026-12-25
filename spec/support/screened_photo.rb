# frozen_string_literal: true

# Stores a real image on a record the way an old release did, with nothing
# removed from it (an io, not a form upload, so accepts_image leaves it alone),
# and gives the file a screening row. `verdict: nil` leaves it unscreened.
module ScreenedPhoto
  def attach_screened_photo(record, bytes: file_fixture('gps.jpg').binread, filename: 'photo.jpg', verdict: 'safe')
    record.photo.attach(io: StringIO.new(bytes), filename: filename)
    PhotoScreening.create!(blob: record.photo.blob, status: verdict) if verdict
    record.photo.blob
  end
end

RSpec.configure { |config| config.include ScreenedPhoto }
