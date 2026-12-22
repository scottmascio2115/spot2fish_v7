# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Marketing', type: :request do
  describe 'GET /fishing-spot-finder' do
    it 'renders publicly with keyword copy and structured data' do
      get fishing_spot_finder_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Fishing Spot Finder')
      expect(response.body).to include('"@type":"SoftwareApplication"')
      expect(response.body).to include('"@type":"FAQPage"')
    end

    it 'links to state hubs for existing public spots' do
      create(:spot, :public, name: 'Erie Access', state: 'Ohio')

      get fishing_spot_finder_path

      expect(response.body).to include(public_spots_state_path('ohio'))
    end
  end

  describe 'GET /best-times-to-fish' do
    it 'renders the solunar tool publicly with a moon phase and FAQ schema' do
      get best_times_to_fish_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Best Times to Fish Today')
      expect(response.body).to include('"@type":"FAQPage"')
      expect(response.body).to match(MoonPhase::PHASES.join('|'))
    end
  end

  # S2F-087: the "Fishing this winter?" line. The notes come from a fixed file
  # (not the hand-written db/data/fish_winter.yml) so these examples don't move
  # when the copy is edited. They run under prosopite with no opt-out.
  describe 'GET /best-times-to-fish winter line' do
    before do
      create(:fish, name: 'Walleye')
      create(:fish, name: 'Bluegill')
      create(:fish, name: 'Northern Pike')
      create(:fish, name: 'Red Drum') # in the catalog, no winter notes
      allow(YAML).to receive(:safe_load_file).and_call_original
      allow(YAML).to receive(:safe_load_file).with(WinterSpeciesNotes::PATH).and_return(
        ['Walleye', 'Northern Pike', 'Bluegill', 'Muskellunge'].map do |name|
          { 'name' => name, 'setting' => 'ice', 'text' => "#{name} under the ice.",
            'sources' => ['https://www.dnr.state.mn.us/'] }
        end
      )
      WinterSpeciesNotes.reset!
    end

    after { WinterSpeciesNotes.reset! }

    def winter_line
      response.parsed_body.css('section.m3-public-faq > p').find { |p| p.text.include?('Fishing this winter?') }
    end

    def winter_links
      winter_line.css('a').map { |a| [a.text, a['href']] }
    end

    it 'best-times page links each species with winter notes to its #winter section' do
      get best_times_to_fish_path

      expect(response).to have_http_status(:ok)
      expect(winter_line).to be_present
      expect(winter_line.text.squish).to eq(
        'Fishing this winter? Read our cold-water and ice tips for Bluegill, Northern Pike, and Walleye.'
      )
      expect(winter_links).to eq([
                                   ['Bluegill', '/fish/bluegill#winter'],
                                   ['Northern Pike', '/fish/northern-pike#winter'],
                                   ['Walleye', '/fish/walleye#winter']
                                 ])
      # At the end of the solunar section, before the FAQ list (the visible
      # accordion, which comes after the FAQPage JSON-LD: hence rindex).
      body = response.body
      line_at = body.index('Fishing this winter?')
      expect(line_at).to be > body.index('Understanding solunar fishing')
      expect(line_at).to be < body.rindex(MarketingController::SOLUNAR_FAQS.first[:question])
    end

    it 'best-times page builds the winter links with one query for the linked species' do
      fish_queries = []
      callback = lambda do |*, payload|
        fish_queries << payload[:sql] if payload[:sql].include?('"fishes"')
      end
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { get best_times_to_fish_path }

      expect(fish_queries.size).to eq(1)
    end

    it 'best-times page skips winter notes for species missing from the catalog' do
      get best_times_to_fish_path

      expect(winter_links.map(&:first)).not_to include('Muskellunge')
      expect(response.body).not_to include('/fish/muskellunge')
      expect(winter_links.map(&:first)).not_to include('Red Drum')
    end

    it 'best-times page shows no winter line when no winter species is in the catalog' do
      Fish.where(name: ['Walleye', 'Bluegill', 'Northern Pike']).delete_all

      get best_times_to_fish_path

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Fishing this winter?')
    end

    it 'best-times page hides the winter line when winter_species_content is off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:winter_species_content, anything).and_return(false)

      get best_times_to_fish_path

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Fishing this winter?', '#winter')
      expect(response.body).to include('Best Times to Fish Today', 'Understanding solunar fishing', '"@type":"FAQPage"')
    end

    it 'shows the winter line only to admins at the admins stage' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'admins'))

      get best_times_to_fish_path
      expect(response.body).not_to include('Fishing this winter?')

      sign_in create(:user)
      get best_times_to_fish_path
      expect(response.body).not_to include('Fishing this winter?')

      sign_in create(:user, :admin)
      get best_times_to_fish_path
      expect(winter_line).to be_present
    end
  end

  # QA (S2F-087): the same line against the real db/data/fish_winter.yml, so a
  # note whose name does not match the catalog spelling shows up here.
  describe 'GET /best-times-to-fish winter line with the real winter notes' do
    before { WinterSpeciesNotes.reset! }
    after { WinterSpeciesNotes.reset! }

    it 'links every catalog species that has a real winter note, by name, and nothing else' do
      WinterSpeciesNotes.names.each { |name| create(:fish, name: name) }
      create(:fish, name: 'Aaa No Winter Notes')

      get best_times_to_fish_path

      line = response.parsed_body.css('section.m3-public-faq > p').find { |p| p.text.include?('Fishing this winter?') }
      expected = WinterSpeciesNotes.names.sort.map { |name| [name, "/fish/#{name.parameterize}#winter"] }
      expect(expected.size).to be >= 2
      expect(line.css('a').map { |a| [a.text, a['href']] }).to eq(expected)
      expect(line.text.squish).to end_with("#{WinterSpeciesNotes.names.max}.")
      expect(response.body).not_to include('aaa-no-winter-notes#winter')
    end

    it 'escapes a species name in the link text' do
      allow(WinterSpeciesNotes).to receive(:names).and_return(['Bass <b>& Co</b>'])
      create(:fish, name: 'Bass <b>& Co</b>')

      get best_times_to_fish_path

      expect(response.body).to include('Bass &lt;b&gt;&amp; Co&lt;/b&gt;')
      expect(response.body).not_to include('<b>& Co</b>')
    end
  end

  # QA (S2F-088): with the whole seeded catalog and the committed notes, the
  # best-times winter line lists the five S2F-086 species and the seven added
  # by S2F-088 (pinned here, not read back from the YAML), alphabetically, and
  # every link lands on a species page whose #winter section has the right heading.
  describe 'GET /best-times-to-fish winter line with the S2F-088 species (seeded catalog)' do
    before do
      WinterSpeciesNotes.reset!
      YAML.safe_load_file(Rails.root.join('db/data/fish_species.yml')).each do |attrs|
        Fish.find_or_initialize_by(name: attrs['name']).update!(attrs.except('name'))
      end
    end

    after { WinterSpeciesNotes.reset! }

    let(:expected_links) do
      {
        'Black Crappie' => ['/fish/black-crappie#winter', 'In winter and through the ice'],
        'Bluegill' => ['/fish/bluegill#winter', 'In winter and through the ice'],
        'Brook Trout' => ['/fish/brook-trout#winter', 'In winter and through the ice'],
        'Channel Catfish' => ['/fish/channel-catfish#winter', 'In winter and cold water'],
        'Lake Trout' => ['/fish/lake-trout#winter', 'In winter and through the ice'],
        'Largemouth Bass' => ['/fish/largemouth-bass#winter', 'In winter and cold water'],
        'Northern Pike' => ['/fish/northern-pike#winter', 'In winter and through the ice'],
        'Pumpkinseed' => ['/fish/pumpkinseed#winter', 'In winter and through the ice'],
        'Rainbow Trout' => ['/fish/rainbow-trout#winter', 'In winter and through the ice'],
        'Smallmouth Bass' => ['/fish/smallmouth-bass#winter', 'In winter and cold water'],
        'Walleye' => ['/fish/walleye#winter', 'In winter and through the ice'],
        'Yellow Perch' => ['/fish/yellow-perch#winter', 'In winter and through the ice']
      }
    end

    def best_times_winter_links
      line = response.parsed_body.css('section.m3-public-faq > p').find { |p| p.text.include?('Fishing this winter?') }
      expect(line).to be_present
      [line, line.css('a').map { |a| [a.text, a['href']] }]
    end

    it 'links exactly the twelve winter species in name order, ending the sentence with "and Yellow Perch."' do
      get best_times_to_fish_path

      line, links = best_times_winter_links
      expect(links).to eq(expected_links.map { |name, (href, _)| [name, href] })
      expect(line.text.squish).to end_with('Smallmouth Bass, Walleye, and Yellow Perch.')
      expect(links.map(&:first)).not_to include('Brown Trout', 'Blue Catfish', 'Striped Bass', 'White Bass')
    end

    it 'every link opens a species page with one #winter section under the setting heading' do
      get best_times_to_fish_path
      _, links = best_times_winter_links

      links.each do |name, href|
        path = href.delete_suffix('#winter')
        get path
        expect(response).to have_http_status(:ok), path
        sections = response.parsed_body.css('section#winter')
        expect(sections.size).to eq(1), "#{path}: #{sections.size} winter sections"
        expect(sections.first.at_css('h2').text.squish).to eq(expected_links.fetch(name).last), path
      end
    end
  end

  describe 'GET /faq' do
    it 'renders publicly and keeps schema text in sync with the visible accordion' do
      get faq_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('"@type":"FAQPage"')
      # Every FAQ question appears both as visible text and in the schema.
      MarketingController::FAQS.each do |faq|
        expect(response.body).to include(ERB::Util.html_escape(faq[:question]))
      end
    end
  end
end
