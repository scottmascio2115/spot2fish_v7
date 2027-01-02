# frozen_string_literal: true

require 'rails_helper'

# The one place baits are folded and counted (S2F-240): SpotPatterns ("What
# works here") and SeasonReview ("Your 2026 on the water") both list its top.
RSpec.describe BaitTally do
  it 'folds case and spacing and shows the first letter capitalised' do
    baits = ['  Green Pumpkin  Senko', 'green pumpkin senko', "GREEN pumpkin\tsenko ", 'spinnerbait']

    expect(described_class.top(baits, 3)).to eq([['Green pumpkin senko', 3], ['Spinnerbait', 1]])
  end

  it 'ignores blanks' do
    expect(described_class.top([nil, '', "  \t", 'Worm'], 3)).to eq([['Worm', 1]])
  end

  it 'breaks ties by the folded text, so upper case does not come first' do
    expect(described_class.top(%w[Nightcrawler crankbait Worm worm], 3))
      .to eq([['Worm', 2], ['Crankbait', 1], ['Nightcrawler', 1]])
  end

  it 'lists no more than the limit' do
    expect(described_class.top(%w[a b b c c c], 2)).to eq([['C', 3], ['B', 2]])
  end

  it 'is empty without a bait' do
    expect(described_class.top([], 3)).to eq([])
    expect(described_class.top([nil, ' '], 3)).to eq([])
  end

  it 'folds one bait to its key, nil for a blank' do
    expect([" Green  PUMPKIN\tSenko ", 'jig & minnow'].map { |bait| described_class.fold(bait) })
      .to eq(['green pumpkin senko', 'jig & minnow'])
    expect([nil, '', " \t "].map { |bait| described_class.fold(bait) }).to all(be_nil)
  end

  it 'labels a key with its first letter capitalised' do
    expect(described_class.label('green pumpkin senko')).to eq('Green pumpkin senko')
    expect(described_class.label('3 inch grub')).to eq('3 inch grub')
  end
end
