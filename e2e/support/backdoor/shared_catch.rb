# frozen_string_literal: true

# The shared-catch journeys (S2F-160): a catch and its link, without a tap on
# the Share button (S2F-162, which has journeys of its own).
module E2eBackdoor
  module_function

  # payload: { user_id:, fish_id:, spot_id:, notes: } -- a public catch and the
  # path of its share link. spot_id is optional.
  def shared_catch(payload)
    user = User.find(payload.fetch('user_id'))
    record = user.catches.create!(payload.slice('fish_id', 'spot_id', 'notes')
                                         .merge(length: 24, weight: 5.5, caught_at: 1.day.ago, public: true))
    { id: record.id, path: Rails.application.routes.url_helpers.catch_share_path(CatchShare.token_for(record)) }
  end
end
