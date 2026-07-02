# frozen_string_literal: true

# Batch-prefetches the aggregate counts shown on angler directory cards
# (followers/following/public spots/public catches) for a page of users, so
# the cards render without one COUNT query per angler (see
# ProfilesHelper#angler_stat). Shape: { key => { user_id => count } }.
class AnglerStats
  def self.for(users)
    ids = users.map(&:id)
    {
      followers: Follow.where(followed_id: ids).group(:followed_id).count,
      following: Follow.where(follower_id: ids).group(:follower_id).count,
      public_spots: Spot.public_spots.joins(:user_spots)
                        .where(user_spots: { user_id: ids }).group('user_spots.user_id').count,
      public_catches: Catch.shared_publicly.where(user_id: ids).group(:user_id).count
    }
  end
end
