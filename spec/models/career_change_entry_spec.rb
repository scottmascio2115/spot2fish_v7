# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CareerChangeEntry do
  # Scott, 2026-12-28: "keep the pages the same". These are his words from 2014,
  # typos included, so no agent, linter or editor corrects them. Only change a
  # fingerprint when Scott himself asks for a change to that page.
  fingerprints = {
    'week-1' => 'e174e0e89dfba948',
    'week-2' => '548eb3bb53075f0f',
    'week-3' => 'e65e8fff4037e46e',
    'week-4' => '3d9817889816d967',
    'week-5' => '91d1768524afb90c',
    'week-6' => 'aa677047cc788b2d',
    'week-7' => 'dc353449ef869123',
    'weeks-8-11' => '4eed10bd4dff7242',
    'welcome' => 'a5f2ad09a8a2873b'
  }.freeze

  let(:entries) { described_class.all }

  it 'keeps every page as Scott wrote it in 2014' do
    texts = described_class::DIR.glob('*.html').to_h do |file|
      text = file.read(encoding: Encoding::UTF_8)
      [file.basename('.html').to_s, Digest::SHA256.hexdigest((text[BlogPost::FRONT_MATTER, 2] || text).strip)[0, 16]]
    end
    expect(texts).to eq(fingerprints)
  end

  it 'has the weeks in the order they were written, without a gap' do
    expect(entries.map(&:slug)).to eq([*(1..7).map { |week| "week-#{week}" }, 'weeks-8-11'])
    entries.each_cons(2) { |week, following| expect(following.from - week.to).to eq(3) } # Friday to Monday
    expect(entries.map { |entry| entry.previous&.slug }).to eq([nil, *entries[0..-2].map(&:slug)])
    expect(entries.map { |entry| entry.following&.slug }).to eq([*entries.drop(1).map(&:slug), nil])
  end

  it 'titles each week with a line from its own text' do
    entries.each do |entry|
      expect(entry.text.squish.downcase).to include(entry.quote.downcase.delete_suffix('.'))
    end
  end

  it 'points each principle at the paragraph that uses it' do
    entries.each do |entry|
      expect(entry.patterns.map(&:anchor) - entry.body.scan(/ id="([^"]+)"/).flatten).to eq([])
    end
  end

  it 'reads the files once in production, where they cannot change' do
    allow(Rails.env).to receive(:production?).and_return(true)
    allow(described_class).to receive(:load_all).and_call_original
    2.times { described_class.all }
    expect(described_class).to have_received(:load_all).once
  ensure
    described_class.instance_variable_set(:@all, nil)
  end

  it 'counts views apart from the posts' do
    expect(described_class.find!('week-1').view_key).to eq('career-change/week-1')
  end
end
