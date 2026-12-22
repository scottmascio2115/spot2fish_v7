# frozen_string_literal: true

require 'rails_helper'

# Every Rack::Attack throttle is a limit someone chose on purpose: Skipper's
# Azure spend, Nominatim's usage policy, password guessing, inboxes flooded
# with reset emails. Line coverage cannot tell whether one is tested, because
# the initializer's blocks all run while the app boots. So each throttle must
# be named, as a quoted string, by a spec that sends the request it refuses
# (the convention is `expect(request.env['rack.attack.matched']).to eq('<name>')`
# on the refused request). This mirrors e2e/route_coverage.yml for pages.
RSpec.describe 'Rack::Attack throttle coverage' do
  this_file = File.expand_path(__FILE__)

  def spec_sources(except:)
    Rails.root.glob('spec/**/*_spec.rb').map(&:to_s).reject { |path| File.expand_path(path) == except }
                                         .map { |path| File.read(path) }
  end

  # The names no source mentions as a quoted literal ('name' or "name").
  def unnamed_throttles(names, sources)
    names.reject do |name|
      quoted = /(['"])#{Regexp.escape(name)}\1/
      sources.any? { |source| source.match?(quoted) }
    end
  end

  it 'names every Rack::Attack throttle in some spec' do
    names = Rack::Attack.throttles.keys
    # An initializer that failed to load would leave nothing to check.
    expect(names).to include('ai/ip')

    missing = unnamed_throttles(names, spec_sources(except: this_file))

    expect(missing).to be_empty, <<~MSG
      Rack::Attack throttles that no spec names: #{missing.join(', ')}.
      Every throttle in config/initializers/rack_attack.rb needs a request spec that sends
      the request it refuses and asserts the throttle by name, e.g.
        expect(request.env['rack.attack.matched']).to eq('#{missing.first}')
    MSG
  end

  it 'reports a throttle no spec names' do
    sources = ["expect(matched).to eq('ai/ip')", 'expect(matched).to eq("ai/global")', 'logins/ip without quotes']

    expect(unnamed_throttles(%w[ai/ip ai/global logins/ip made-up/throttle], sources))
      .to eq(%w[logins/ip made-up/throttle])
  end
end
