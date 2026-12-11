# frozen_string_literal: true

# N+1 query regression guard. ApplicationController wraps every action in a
# Prosopite scan (so factories/model callbacks in test setup stay out of
# scope); here we make detections raise inside the request. Opt a spec out
# with `allow_n_plus_one: true` metadata (sparingly, with a comment saying why).
RSpec.configure do |config|
  config.before(:suite) do
    Prosopite.raise = true
    # Deliberate bounded repeats, allowed by call-site path:
    Prosopite.allow_stack_paths = [
      # Bounded one-query-per-commentable-type batching (<= 3 types per page),
      # which prosopite fingerprints as repetition.
      'app/services/comment_preload.rb',
      # Bounded loop over trophy dimensions (length/weight) when a catch is
      # created/updated — two upserts, not a per-record N+1.
      'app/services/trophy_awarder.rb',
      # Signup connects the new angler to each curated official account
      # (a handful) — bounded onboarding loop.
      'follow_official_accounts'
    ]
  end

  # Disable outright rather than pause: in prosopite 2.2.0 pause just clears
  # the same thread-local that the per-action Prosopite.scan sets back, so a
  # pause taken before the request doesn't survive into the action.
  config.around(:each, allow_n_plus_one: true) do |example|
    Prosopite.enabled = false
    example.run
  ensure
    Prosopite.enabled = true
  end
end
