# frozen_string_literal: true

# Rack::Attack counts each throttle in fixed windows aligned to the clock: a
# 20-minute limit starts a fresh count at :00, :20 and :40. A burst that
# happens to straddle one of those moments is split between two windows, so a
# spec asserting "the 6th attempt is refused" fails when it runs across one.
# That is rare for any single run and certain over enough of them.
#
# Include this context in any example group that counts throttled requests. It
# moves the clock to the top of the next hour, which is the start of a window
# for every period the app uses (1, 5 and 20 minutes, 1 hour), and holds it
# there. `travel_to(21.minutes.from_now) { ... }` inside an example still
# works and lands in a later window every time.
RSpec.shared_context 'at the start of a throttle window' do
  include ActiveSupport::Testing::TimeHelpers

  before { travel_to Time.zone.at(((Time.current.to_i / 3600) + 1) * 3600) }
  after { travel_back }
end
