# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Fish (species pages)', type: :request do
  describe 'GET /fish' do
    it 'renders publicly and lists species grouped by water type' do
      create(:fish, name: 'Largemouth Bass', water_type: 'freshwater')
      create(:fish, name: 'Red Drum', water_type: 'saltwater')

      get fish_index_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Largemouth Bass')
      expect(response.body).to include('Red Drum')
      expect(response.body).to include('Freshwater Fish')
    end
  end

  describe 'GET /fish/:slug' do
    let!(:fish) do
      create(:fish, name: 'Largemouth Bass', water_type: 'freshwater',
                    common_baits: 'Plastic worms, crankbaits', fishing_techniques: 'Topwater at dawn')
    end

    it 'renders a species page with catalog facts and FAQ structured data' do
      get fish_page_path('largemouth-bass')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('How to Catch Largemouth Bass')
      expect(response.body).to include('Plastic worms, crankbaits')
      expect(response.body).to include('"@type":"FAQPage"')
      expect(response.body).to include('<link rel="canonical"')
    end

    it 'returns a real 404 (not a redirect) for an unknown species' do
      get fish_page_path('loch-ness-monster')

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('it may have moved or never existed')
    end

    it 'lists only publicly-listed spots with public, non-under-review catches' do
      public_spot = create(:spot, :public, name: 'Bass Lake')
      private_spot = create(:spot, name: 'Hidden Pond')
      create(:catch, :public, spot: public_spot, fish: fish, user: create(:user))
      create(:catch, :public, spot: private_spot, fish: fish, user: create(:user))

      get fish_page_path('largemouth-bass')

      expect(response.body).to include('Bass Lake')
      expect(response.body).not_to include('Hidden Pond')
    end

    it 'excludes spots whose catch of the species is under review' do
      public_spot = create(:spot, :public, name: 'Flagged Lake')
      reported = create(:catch, :public, spot: public_spot, fish: fish, user: create(:user))
      create(:report, reportable: reported)

      get fish_page_path('largemouth-bass')

      expect(response.body).not_to include('Flagged Lake')
    end
  end

  # The winter section (S2F-086). The notes come from db/data/fish_winter.yml
  # through WinterSpeciesNotes; these examples give the loader a fixed file so
  # they don't move when the hand-written copy is edited. They run under
  # prosopite with no opt-out: the section must add no query.
  describe 'GET /fish/:slug winter section' do
    let(:notice) do
      'Spot2Fish does not report or judge ice conditions. Before you go out on any ice, check current ' \
        "conditions and guidance from your state's fish and wildlife agency and local officials."
    end
    let(:winter_text) { 'Walleye hold on deep breaks and feed at dusk under the ice.' }

    before do
      create(:fish, name: 'Walleye', water_type: 'freshwater')
      create(:fish, name: 'Red Drum', water_type: 'saltwater', fishing_techniques: 'Sight fishing the flats')
      allow(YAML).to receive(:safe_load_file).and_call_original
      allow(YAML).to receive(:safe_load_file).with(WinterSpeciesNotes::PATH).and_return(
        [{ 'name' => 'Walleye', 'setting' => 'ice', 'text' => winter_text,
           'sources' => ['https://www.dnr.state.mn.us/'] }]
      )
      WinterSpeciesNotes.reset!
    end

    after { WinterSpeciesNotes.reset! }

    def winter_section
      response.parsed_body.at_css('section#winter')
    end

    it 'shows the winter section with its anchor and the ice notice for a species with winter notes' do
      get fish_page_path('walleye')

      expect(response).to have_http_status(:ok)
      expect(winter_section).to be_present
      expect(winter_section.at_css('h2').text.strip).to eq('In winter and through the ice')
      expect(winter_section.text).to include(winter_text)
      expect(winter_section.text.squish).to include(notice)
      expect(winter_section.text).not_to include('dnr.state.mn.us')
      expect(response.body).not_to include('"text":"Walleye hold') # not in the FAQPage JSON-LD
    end

    it 'shows no winter section for a species without winter notes' do
      get fish_page_path('red-drum')

      expect(response).to have_http_status(:ok)
      expect(winter_section).to be_nil
      expect(response.body).not_to include('does not report or judge ice conditions')
      expect(response.body).to include('How to Catch Red Drum', 'Sight fishing the flats')
    end

    it 'hides the winter section when winter_species_content is off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:winter_species_content, anything).and_return(false)

      get fish_page_path('walleye')

      expect(response).to have_http_status(:ok)
      expect(winter_section).to be_nil
      expect(response.body).not_to include('does not report or judge ice conditions')
      expect(response.body).to include('How to Catch Walleye')
    end

    it 'shows the winter section only to admins at the admins stage' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'admins'))

      get fish_page_path('walleye')
      expect(winter_section).to be_nil

      sign_in create(:user)
      get fish_page_path('walleye')
      expect(winter_section).to be_nil

      sign_in create(:user, :admin)
      get fish_page_path('walleye')
      expect(winter_section).to be_present
    end
  end

  # QA (S2F-086): the examples above run on a fixed file. These render the
  # committed db/data/fish_winter.yml itself, so a real entry that breaks the
  # page (markup in the copy, a source URL leaking, a missing heading) fails here.
  describe 'GET /fish/:slug winter section with the committed copy' do
    before { WinterSpeciesNotes.reset! }
    after { WinterSpeciesNotes.reset! }

    it 'shows each committed entry on its species page, under its heading, with no source URL' do
      expect(WinterSpeciesNotes.all).not_to be_empty

      WinterSpeciesNotes.all.to_a.each do |note|
        fish = create(:fish, name: note.name, water_type: 'freshwater')
        get fish_page_path(fish.slug)

        section = response.parsed_body.at_css('section#winter')
        expect(section).to be_present, note.name
        expect(section.at_css('h2').text.strip).to eq(FishHelper::WINTER_HEADING.fetch(note.setting))
        expect(section.css('p').first.text).to eq(note.text)
        expect(section.text).to include('does not report or judge ice conditions')
        expect(response.parsed_body.css('section#winter').size).to eq(1)

        sources = YAML.safe_load_file(WinterSpeciesNotes::PATH).find { |e| e['name'] == note.name }['sources']
        sources.each { |url| expect(response.body).not_to include(URI.parse(url).host), "#{note.name}: #{url}" }
      end
    end

    it 'places the section after the facts list and before "Where to catch"' do
      angler = create(:user)
      walleye = create(:fish, name: 'Walleye', water_type: 'freshwater')
      create(:catch, :public, user: angler, fish: walleye, spot: create(:spot, :public, name: 'Ice Bay'))

      get fish_page_path('walleye')

      body = response.body
      expect(body.index('id="winter"')).to be > body.index('</dl>')
      expect(body.index('id="winter"')).to be < body.index('Where to catch Walleye')
    end

    it 'shows the section in the iOS app variant too' do
      native_ua = 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone'
      create(:fish, name: 'Walleye', water_type: 'freshwater')

      get fish_page_path('walleye'), headers: { 'User-Agent' => native_ua }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.at_css('section#winter h2').text).to eq('In winter and through the ice')
    end

    # S2F-088: the committed copy gives these two species their own headings.
    it 'a cold-water species gets the cold-water heading' do
      create(:fish, name: 'Largemouth Bass', water_type: 'freshwater')

      get fish_page_path('largemouth-bass')

      section = response.parsed_body.at_css('section#winter')
      expect(response).to have_http_status(:ok)
      expect(section).to be_present
      expect(section.at_css('h2').text.strip).to eq('In winter and cold water')
      expect(section.text).to include('does not report or judge ice conditions')
    end

    it 'an ice species gets the ice heading' do
      create(:fish, name: 'Lake Trout', water_type: 'freshwater')

      get fish_page_path('lake-trout')

      section = response.parsed_body.at_css('section#winter')
      expect(response).to have_http_status(:ok)
      expect(section).to be_present
      expect(section.at_css('h2').text.strip).to eq('In winter and through the ice')
      expect(section.text).to include('does not report or judge ice conditions')
    end

    it 'shows a signed-in member the section when the flag is on' do
      create(:fish, name: 'Walleye', water_type: 'freshwater')
      sign_in create(:user)

      get fish_page_path('walleye')

      expect(response.parsed_body.at_css('section#winter')).to be_present
    end
  end

  # QA (S2F-088): independent of FishHelper::WINTER_HEADING and of the setting
  # in the file, each new species is pinned to the heading the card names, so
  # flipping a setting or the heading map fails here. Also checks the copy is
  # never the other heading and never reaches the FAQPage JSON-LD.
  describe 'GET /fish/:slug winter section for the S2F-088 species (committed copy)' do
    expected_headings = {
      'pumpkinseed' => ['Pumpkinseed', 'In winter and through the ice'],
      'lake-trout' => ['Lake Trout', 'In winter and through the ice'],
      'rainbow-trout' => ['Rainbow Trout', 'In winter and through the ice'],
      'brook-trout' => ['Brook Trout', 'In winter and through the ice'],
      'largemouth-bass' => ['Largemouth Bass', 'In winter and cold water'],
      'smallmouth-bass' => ['Smallmouth Bass', 'In winter and cold water'],
      'channel-catfish' => ['Channel Catfish', 'In winter and cold water']
    }.freeze
    headings = ['In winter and through the ice', 'In winter and cold water'].freeze

    before do
      WinterSpeciesNotes.reset!
      expected_headings.each_value { |(name, _)| create(:fish, name: name, water_type: 'freshwater') }
    end

    after { WinterSpeciesNotes.reset! }

    it 'shows each one under its own heading only, with the notice, and keeps the copy out of JSON-LD' do
      expected_headings.each do |slug, (name, heading)|
        get fish_page_path(slug)

        expect(response).to have_http_status(:ok)
        page = response.parsed_body
        section = page.at_css('section#winter')
        expect(section).to be_present, slug
        expect(section.at_css('h2').text.strip).to eq(heading), slug
        (headings - [heading]).each { |other| expect(response.body).not_to include(other), "#{slug}: #{other}" }
        expect(section.css('p').first.text).to start_with(WinterSpeciesNotes.for(Fish.find_by!(name: name)).text[0, 20])
        expect(section.text).to include('does not report or judge ice conditions')
        json_ld = page.css('script[type="application/ld+json"]').map(&:text).join
        expect(json_ld).not_to include(section.css('p').first.text[0, 40]), slug
      end
    end

    it 'shows none of them, and no ice notice, when winter_species_content is off' do
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:winter_species_content, anything).and_return(false)

      expected_headings.each do |slug, (name, _)|
        get fish_page_path(slug)

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.at_css('section#winter')).to be_nil, slug
        expect(response.body).not_to include('does not report or judge ice conditions')
        headings.each { |heading| expect(response.body).not_to include(heading), slug }
        expect(response.body).to include("How to Catch #{name}")
      end
    end

    it 'shows a guest none of them at the admins stage, and shows an admin the cold-water section' do
      stub_const('ENV', ENV.to_h.merge('FEATURE_WINTER_SPECIES_CONTENT' => 'admins'))

      get fish_page_path('channel-catfish')
      expect(response.parsed_body.at_css('section#winter')).to be_nil

      sign_in create(:user, :admin)
      get fish_page_path('channel-catfish')
      expect(response.parsed_body.at_css('section#winter h2').text.strip).to eq('In winter and cold water')
    end
  end
end
