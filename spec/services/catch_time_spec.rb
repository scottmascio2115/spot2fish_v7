# frozen_string_literal: true

require 'rails_helper'

# S2F-230: how a time typed on the catch form becomes a moment, and how a
# moment is shown on the catch's own day.
RSpec.describe CatchTime do
  let(:new_york) { 'America/New_York' }
  let(:los_angeles) { 'America/Los_Angeles' }

  describe '.zone_name' do
    it 'accepts only IANA names' do
      ['America/New_York', 'America/Los_Angeles', 'America/Indiana/Indianapolis', 'Etc/UTC', 'UTC'].each do |name|
        expect(described_class.zone_name(name)).to eq(name)
      end

      [nil, '', ' ', 'Eastern Time (US & Canada)', 'Pacific Time (US & Canada)', 'america/new_york', 'Etc/Unknown',
       'Mars/Olympus', '../../etc/passwd', "America/New_York\n", "\0", 'x' * 5_000, 5].each do |name|
        expect(described_class.zone_name(name)).to be_nil, "#{name.inspect} was accepted"
      end
    end

    it 'knows the old names browsers still send' do
      old_names = {
        'Africa/Asmera' => 'Africa/Asmara', 'America/Buenos_Aires' => 'America/Argentina/Buenos_Aires',
        'America/Catamarca' => 'America/Argentina/Catamarca', 'America/Cordoba' => 'America/Argentina/Cordoba',
        'America/Godthab' => 'America/Nuuk', 'America/Indianapolis' => 'America/Indiana/Indianapolis',
        'America/Jujuy' => 'America/Argentina/Jujuy', 'America/Louisville' => 'America/Kentucky/Louisville',
        'America/Mendoza' => 'America/Argentina/Mendoza', 'Asia/Calcutta' => 'Asia/Kolkata',
        'Asia/Katmandu' => 'Asia/Kathmandu', 'Asia/Rangoon' => 'Asia/Yangon', 'Asia/Saigon' => 'Asia/Ho_Chi_Minh',
        'Atlantic/Faeroe' => 'Atlantic/Faroe', 'Europe/Kiev' => 'Europe/Kyiv',
        'Pacific/Enderbury' => 'Pacific/Kanton',
        'Pacific/Ponape' => 'Pacific/Pohnpei', 'Pacific/Truk' => 'Pacific/Chuuk'
      }

      # Production may not have the old names at all (Ubuntu's tzdata-legacy).
      allow(TZInfo::Timezone).to receive(:get).and_call_original
      old_names.each_key do |old|
        allow(TZInfo::Timezone).to receive(:get).with(old).and_raise(TZInfo::InvalidTimezoneIdentifier)
      end

      expect(old_names.keys.index_with { |old| described_class.zone_name(old) }).to eq(old_names)
    end
  end

  describe '.read' do
    it 'reads a typed time in the zone' do
      expect(described_class.read('2026-12-26T20:14', los_angeles)).to eq(Time.utc(2026, 12, 27, 4, 14))
      expect(described_class.read('2026-07-04T20:30', new_york)).to eq(Time.utc(2026, 7, 5, 0, 30))
      expect(described_class.read('2026-07-04T20:30:45', new_york)).to eq(Time.utc(2026, 7, 5, 0, 30, 45))
    end

    it 'reads the repeated hour as the first' do
      expect(described_class.read('2026-11-01T01:30', new_york)).to eq(Time.utc(2026, 11, 1, 5, 30))
      expect(described_class.read('2026-11-01T01:30', los_angeles)).to eq(Time.utc(2026, 11, 1, 8, 30))
      # Either side of it is ordinary.
      expect(described_class.read('2026-11-01T00:59', new_york)).to eq(Time.utc(2026, 11, 1, 4, 59))
      expect(described_class.read('2026-11-01T02:00', new_york)).to eq(Time.utc(2026, 11, 1, 7, 0))
    end

    # Ireland's winter time is the one its zone data calls daylight time.
    it 'reads the repeated hour as the first where winter is the "daylight" time' do
      expect(described_class.read('2026-10-25T01:30', 'Europe/Dublin')).to eq(Time.utc(2026, 10, 25, 0, 30))
    end

    it 'moves a skipped time an hour on' do
      expect(described_class.read('2026-03-08T02:30', new_york)).to eq(Time.utc(2026, 3, 8, 7, 30)) # 3:30 AM EDT
      expect(described_class.read('2026-03-08T02:30', los_angeles)).to eq(Time.utc(2026, 3, 8, 10, 30)) # 3:30 AM PDT
      expect(described_class.read('2026-03-08T01:59', new_york)).to eq(Time.utc(2026, 3, 8, 6, 59))
      expect(described_class.read('2026-03-08T03:00', new_york)).to eq(Time.utc(2026, 3, 8, 7, 0))
    end

    # Lord Howe Island moves its clocks by 30 minutes; a phone does the same.
    it 'moves a skipped time by as much as the clocks did' do
      expect(described_class.read('2026-10-04T02:15', 'Australia/Lord_Howe')).to eq(Time.utc(2026, 10, 3, 15, 45))
    end

    it 'leaves anything else to Rails, as it came' do
      ['2026-12-27T04:14:00.000Z', '2026-12-26T20:14-08:00', '2026-12-26 20:14', '2026-12-26', '', 'soon',
       '2026-13-26T20:14', '2026-12-26T25:14', "2026-12-26T20:14\nx", nil, 7].each do |value|
        expect(described_class.read(value, los_angeles)).to equal(value)
      end
      expect(described_class.read('2026-12-26T20:14', nil)).to eq('2026-12-26T20:14')
    end

    # Zone data changes with the server's stack: a stored name may leave it.
    it 'leaves a time to Rails, so UTC, with a zone this server no longer knows' do
      expect(described_class.read('2026-12-26T20:14', 'Gone/Zone')).to eq('2026-12-26T20:14')
    end
  end

  describe '.local' do
    let(:moment) { Time.utc(2026, 12, 27, 4, 14) }

    it 'is the time in the zone, UTC without one or with one this server no longer knows' do
      expect(described_class.local(moment, los_angeles).to_s).to eq('2026-12-26 20:14:00 -0800')
      expect(described_class.local(moment, nil).to_s).to eq('2026-12-27 04:14:00 UTC')
      expect(described_class.local(moment, 'Gone/Zone').to_s).to eq('2026-12-27 04:14:00 UTC')
      expect(described_class.local(nil, los_angeles)).to be_nil
    end
  end

  describe '.field_text' do
    include ActiveSupport::Testing::TimeHelpers

    it "is the catch's time in its zone, as the field writes it" do
      record = build(:catch, caught_at: Time.utc(2026, 12, 27, 4, 14, 59), caught_at_zone: los_angeles)
      expect(described_class.field_text(record)).to eq('2026-12-26T20:14')
      record.caught_at_zone = nil
      expect(described_class.field_text(record)).to eq('2026-12-27T04:14')
    end

    it 'is now in its zone when the time is missing' do
      travel_to(Time.utc(2026, 6, 1, 3, 5)) do
        expect(described_class.field_text(build(:catch, caught_at: nil, caught_at_zone: new_york)))
          .to eq('2026-05-31T23:05')
        expect(described_class.field_text(build(:catch, caught_at: nil))).to eq('2026-06-01T03:05')
      end
    end
  end
end
