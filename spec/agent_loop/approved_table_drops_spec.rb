# frozen_string_literal: true

require 'spec_helper'
require_relative '../../script/agent_loop/approved_table_drops'

RSpec.describe AgentLoop::ApprovedTableDrops do
  let(:entry) do
    { 'migration' => 'db/migrate/20270101000000_drop_things.rb', 'table' => 'things',
      'date' => '2026-12-17', 'scott' => 'drop it' }
  end

  def parse(*entries) = described_class.parse(YAML.dump('approved' => entries))

  it 'reads complete entries' do
    expect(parse(entry)).to eq([entry])
  end

  it 'ignores an entry with a field missing, blank or malformed: no approval, not a wider one' do
    entry.each_key do |field|
      expect(parse(entry.except(field))).to eq([]), field
      expect(parse(entry.merge(field => ' '))).to eq([]), field
    end
    expect(parse(entry.merge('migration' => 'db/migrate/*.rb'))).to eq([])
    expect(parse(entry.merge('table' => '\\w+'))).to eq([])
    expect(parse(entry.merge('date' => 'last week'))).to eq([])
    expect(parse('things')).to eq([])
  end

  it 'approves nothing when the text is empty, not the expected shape or not YAML' do
    ['', nil, '[]', 'approved: yes', "approved: [\n"].each do |text|
      expect(described_class.parse(text)).to eq([]), text.inspect
    end
  end

  describe 'the committed list' do
    let(:text) { File.read(File.expand_path("../../#{described_class::PATH}", __dir__)) }

    it 'holds only complete entries' do
      expect(described_class.parse(text)).to eq(YAML.safe_load(text)['approved'])
    end

    it 'approves the drop of trip_emails in its own migration (Scott, 2026-12-17)' do
      expect(described_class.parse(text)).to include(
        a_hash_including('migration' => 'db/migrate/20261228100000_drop_trip_emails.rb', 'table' => 'trip_emails',
                         'date' => '2026-12-17')
      )
    end
  end
end
