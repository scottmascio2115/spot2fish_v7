# frozen_string_literal: true

# The shared-catch journeys (S2F-160). No page hands out a link yet (the Share
# button is S2F-162), so the link comes from here.
module E2eBackdoor
  module_function

  # payload: { user_id:, fish_id:, spot_id:, notes: } -- a public catch and the
  # path of its share link. spot_id is optional.
  def shared_catch(payload)
    user = User.find(payload.fetch('user_id'))
    record = user.catches.create!(spot: user.spots.find_by(id: payload['spot_id']),
                                  fish: Fish.find(payload.fetch('fish_id')), notes: payload.fetch('notes'),
                                  length: 24, weight: 5.5, caught_at: 1.day.ago, public: true)
    { id: record.id, path: Rails.application.routes.url_helpers.catch_share_path(CatchShare.token_for(record)) }
  end
end
