# frozen_string_literal: true

require 'rails_helper'

# Every page the app serves is opened by an end-to-end spec, and every public
# page is opened by one that also runs against production after each deploy.
#
# A page can render in CI and still be broken once deployed (a missing asset,
# a host or proxy rule, an env-only crash), so a public page that is only in
# the CI-only journeys is not covered where it matters. The manifest
# e2e/route_coverage.yml names the specs for each GET route; this checks that
# it is complete, current, and honest:
#   * every GET route the app defines has an entry, and no entry is stale;
#   * every named spec file exists;
#   * a `smoke` file really mentions the route's path (so the list cannot claim
#     a page the sweep does not open);
#   * a public page has a `smoke` spec, or says why it cannot (`no_smoke`);
#   * a route with no browser spec at all says why (`other`).
RSpec.describe 'End-to-end coverage of every page' do
  manifest = YAML.safe_load_file(Rails.root.join('e2e/route_coverage.yml'))
  smoke_files = %w[e2e/smoke.spec.ts e2e/pages.spec.ts e2e/features.spec.ts e2e/turbo.spec.ts e2e/guard.spec.ts]

  get_routes = RouteCoverage.entries
                            .select { |entry| entry.verb.to_s.include?('GET') }
                            .reject { |entry| RouteCoverage.framework?(entry.key) }
  routed = get_routes.group_by(&:key)

  def path_parts(entry)
    entry.route.path.spec.to_s.delete_suffix('(.:format)').split('/').reject { |s| s.empty? || s.start_with?(':') }
  end

  it 'lists every GET route' do
    missing = (routed.keys - manifest.keys).sort
    expect(missing).to be_empty,
                       "GET routes with no entry in e2e/route_coverage.yml: #{missing.join(', ')}. Write the e2e " \
                       'spec that opens the page (public pages go in e2e/pages.spec.ts), then list it there.'
  end

  it 'lists no route that no longer exists' do
    expect(manifest.keys - routed.keys).to be_empty
  end

  manifest.each do |key, entry|
    describe key do
      let(:files) { Array(entry['smoke']) + Array(entry['ci']) }

      it 'states whether it is public and how it is covered' do
        expect(entry['public']).to be_in([true, false])
        expect(entry.keys - %w[public smoke ci other no_smoke]).to be_empty
        expect(files.any? || entry['other'].present?)
          .to be(true), "#{key}: name a spec under smoke/ci, or say why there is none under other"
      end

      it 'names spec files that exist' do
        files.each { |file| expect(Rails.root.join(file)).to exist, "#{key}: #{file} does not exist" }
      end

      it 'is in a read-safe spec that runs against production when public', if: entry['public'] do
        expect(entry['smoke'].present? || entry['no_smoke'].present?)
          .to be(true), "#{key} is public: open it in e2e/pages.spec.ts, or say under no_smoke why it cannot be"
      end

      it 'names only read-safe specs under smoke' do
        expect(Array(entry['smoke']) - smoke_files).to be_empty
      end

      it 'is really opened by each smoke spec it names' do
        parts = routed.fetch(key, []).map { |route| path_parts(route) }
        Array(entry['smoke']).each do |file|
          source = Rails.root.join(file).read
          opened = parts.any? { |segments| segments.all? { |segment| source.include?("/#{segment}") } }
          expect(opened).to be(true), "#{file} does not mention the path of #{key}"
        end
      end
    end
  end
end
