# frozen_string_literal: true

# The trophies journey's trophy (S2F-211): a public catch with a photo, a length
# and a weight at one of the angler's own spots, of a species of its own, so it
# holds both of that species' records in the Trophy Case at once.
module E2eBackdoor
  module_function

  TROPHY_PHOTO = Rails.root.join('app/assets/images/avatars/default-01.png')

  # payload: { user_id:, spot_id:, run: } -- returns the length trophy's id.
  def trophy_catch(payload)
    user = User.find(payload.fetch('user_id'))
    fish = Fish.create!(name: "Trophyfish #{payload.fetch('run')}", water_type: 'freshwater')
    record = user.catches.new(spot: user.spots.find(payload.fetch('spot_id')), fish: fish, caught_at: 1.day.ago,
                              weight: 5.5, length: 20.0, public: true)
    attach_trophy_photo(record)
    record.save!
    { id: record.trophies.find_by!(category: :length).id }
  end

  # A committed house asset: no moderation job, so nothing to wait for.
  def attach_trophy_photo(record)
    record.skip_photo_moderation = true
    record.photo.attach(io: TROPHY_PHOTO.open, filename: 'trophy.png', content_type: 'image/png')
  end
end
