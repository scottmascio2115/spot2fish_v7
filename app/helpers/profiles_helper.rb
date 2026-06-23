# frozen_string_literal: true

module ProfilesHelper
  # Reads an angler's aggregate count for the directory cards. Prefers the
  # batch-prefetched `@angler_stats` bundle (set by ProfilesController to avoid
  # N+1 across the page), falling back to a live association count when the card
  # is rendered without a prefetch (e.g. Discover's short suggestions rail).
  def angler_stat(angler, key)
    bucket = @angler_stats&.dig(key)
    return bucket.fetch(angler.id, 0) if bucket

    case key
    when :followers then angler.followers.count
    when :following then angler.following.count
    when :public_spots then angler.spots.public_spots.count
    when :public_catches then angler.catches.shared_publicly.count
    end
  end
end
