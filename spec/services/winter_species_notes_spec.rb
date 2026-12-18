# frozen_string_literal: true

require 'rails_helper'

# db/data/fish_winter.yml is hand-written copy shown on public species pages.
# These examples are its gate: every entry must name a catalog species, say
# something specific in 3 or 4 sentences, cite an agency or university page,
# and never say anything about ice conditions (the page's fixed notice is the
# only thing it says about the ice).
RSpec.describe WinterSpeciesNotes do
  include QueryCounter

  # The five S2F-086 ice species, then S2F-088's four ice and three cold-water species.
  expected_names = ['Yellow Perch', 'Walleye', 'Black Crappie', 'Bluegill', 'Northern Pike',
                    'Pumpkinseed', 'Lake Trout', 'Rainbow Trout', 'Brook Trout',
                    'Largemouth Bass', 'Smallmouth Bass', 'Channel Catfish'].freeze

  let(:entries) { YAML.safe_load_file(described_class::PATH) }
  let(:catalog_names) { YAML.safe_load_file(Rails.root.join('db/data/fish_species.yml')).pluck('name') }

  it 'every entry names a catalog species, has 3 or 4 sentences, a valid setting and an agency or university source' do
    expect(entries).to be_an(Array)

    entries.each do |entry|
      name = entry.fetch('name')
      text = entry.fetch('text')
      sentences = text.strip.split(/(?<=[.!?])\s+/)

      expect(catalog_names).to include(name)
      expect(%w[ice cold_water]).to include(entry.fetch('setting')), name
      expect(sentences.size).to be_between(3, 4), "#{name}: #{sentences.size} sentences"
      expect(text.length).to be_between(200, 700), "#{name}: #{text.length} characters"

      hosts = Array(entry.fetch('sources')).map { |url| URI.parse(url) }
                                           .select { |uri| uri.scheme == 'https' }
                                           .map(&:host)
      expect(hosts).to include(match(/\.(gov|edu|us)\z/)), "#{name}: no https .gov/.edu/.us source"
    end

    names = entries.map { |entry| entry.fetch('name') }
    expect(names).to eq(names.uniq)
  end

  it 'covers exactly the expected species' do
    expect(entries.map { |entry| entry.fetch('name') }).to match_array(expected_names)
  end

  # S2F-088: the bass and catfish are open-water winter notes, never ice targets.
  it 'files the trouts and pumpkinseed under ice and the basses and channel catfish under cold water' do
    settings = entries.to_h { |entry| [entry.fetch('name'), entry.fetch('setting')] }

    expect(settings.values_at('Pumpkinseed', 'Lake Trout', 'Rainbow Trout', 'Brook Trout')).to eq(%w[ice] * 4)
    expect(settings.values_at('Largemouth Bass', 'Smallmouth Bass', 'Channel Catfish')).to eq(%w[cold_water] * 3)
  end

  it 'no winter text makes an ice-safety or thickness claim' do
    forbidden = /\b(safe\w*|safety|thick\w*)\b|\d+(\.\d+)?\s*(-\s*)?(inch(es)?\b|in\.|")/i

    entries.each do |entry|
      expect(entry.fetch('text')).not_to match(forbidden), entry.fetch('name')
    end
  end

  # The pattern above is the whole of criterion 6, so pin what it catches.
  it 'treats safety words and inch measurements as ice claims' do
    forbidden = /\b(safe\w*|safety|thick\w*)\b|\d+(\.\d+)?\s*(-\s*)?(inch(es)?\b|in\.|")/i

    claims = ['Ice is SAFE here.', 'Safely walk out.', 'Thickness varies.', 'It thickens in January.',
              'Wait for 4 inches.', 'At 5 inch.', 'Drill 8 in. holes.', 'Need 6" of ice.', 'About 4-inch ice.']
    advice = ['Fish 20 feet down.', 'Use small jigs at dusk.', 'Within reach of weeds.']

    expect(claims.grep(forbidden)).to eq(claims)
    expect(advice.grep(forbidden)).to be_empty
  end

  # QA (S2F-086): the pattern above needs a digit before an inch unit and a word
  # boundary before "safe". Ice-safety copy can dodge both ("unsafe ice",
  # "four inches of clear ice"), so the committed copy is also held to a plain
  # substring check, and to plain text (the partial prints it as one paragraph).
  it 'no winter text mentions safety, thickness or inches in any form, and it is plain text' do
    entries.each do |entry|
      text = entry.fetch('text')

      expect(text).not_to match(/safe|thick|inch|thin ice/i), entry.fetch('name')
      expect(text).not_to match(%r{[<>*_#\[\]]|https?://}), entry.fetch('name')
      expect(text.strip).not_to include("\n"), entry.fetch('name')
    end
  end

  # QA (S2F-088): the card says the basses and channel catfish get open-water
  # winter notes and must not be framed as ice targets. Channel catfish may
  # mention ice-out (when fish move to the flats); nothing may send the reader
  # onto the ice for them.
  it 'frames no cold-water entry as an ice target' do
    ice_fishing = Regexp.union(['through the ice', 'under the ice', 'on the ice', 'ice fish', 'ice-fish', 'ice angl',
                                'tip-up', 'tip up', 'tipup', 'auger', 'first ice', 'late ice', 'hard water',
                                'hardwater', 'drill'].map { |phrase| /#{phrase}/i })
    cold_water = entries.select { |entry| entry.fetch('setting') == 'cold_water' }

    expect(cold_water.map { |entry| entry.fetch('name') })
      .to contain_exactly('Largemouth Bass', 'Smallmouth Bass', 'Channel Catfish')
    cold_water.each do |entry|
      expect(entry.fetch('text')).not_to match(ice_fishing), entry.fetch('name')
    end
  end

  # QA (S2F-088): copy only; no spot, coordinate or user data in the text
  # (card invariant). Numbers are written as words, so any digit is suspect.
  it 'carries no digits, coordinates or links to spots or users in any entry' do
    entries.each do |entry|
      text = entry.fetch('text')

      expect(text).not_to match(/\d|°|\b(lat|lng|latitude|longitude|gps|coordinates?)\b/i), entry.fetch('name')
      expect(text).not_to match(%r{/spots|/fishing-spots|/users|/profiles|@}i), entry.fetch('name')
    end
  end

  describe '.for' do
    let(:data) do
      [{ 'name' => 'Walleye', 'setting' => 'ice', 'text' => 'Walleye text.',
         'sources' => ['https://www.dnr.state.mn.us/'] },
       { 'name' => 'Largemouth Bass', 'setting' => 'cold_water', 'text' => 'Bass text.',
         'sources' => ['https://example.edu/'] }]
    end

    before do
      allow(YAML).to receive(:safe_load_file).and_call_original
      allow(YAML).to receive(:safe_load_file).with(described_class::PATH).and_return(data)
      described_class.reset!
    end

    after { described_class.reset! }

    it 'returns the note for a species with an entry and nil otherwise' do
      note = described_class.for(build(:fish, name: 'Walleye'))

      expect(note).to have_attributes(name: 'Walleye', setting: 'ice', text: 'Walleye text.')
      expect(note).not_to respond_to(:sources)
      expect(described_class.for(build(:fish, name: 'Red Drum'))).to be_nil
      expect(described_class.for(nil)).to be_nil
    end

    it 'lists every note and its names, frozen' do
      expect(described_class.names).to eq(['Walleye', 'Largemouth Bass'])
      expect(described_class.all.map(&:setting)).to eq(%w[ice cold_water])
      expect(described_class.all).to be_frozen
    end

    it 'reads the file once per process and runs no query' do
      fish = build(:fish, name: 'Walleye')

      expect(sql_queries(cached: true) { 3.times { described_class.for(fish) } }).to be_empty
      expect(YAML).to have_received(:safe_load_file).with(described_class::PATH).once
    end

    it 'fails loudly when an entry is missing a required key' do
      data.first.delete('text')

      expect { described_class.all }.to raise_error(KeyError)
    end

    it 'fails loudly on a setting it does not know' do
      data.first['setting'] = 'spring'

      expect { described_class.all }.to raise_error(ArgumentError, /spring/)
    end
  end
end
