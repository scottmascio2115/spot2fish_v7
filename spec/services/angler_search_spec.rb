# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AnglerSearch do
  def angler(name)
    build_stubbed(:user, display_name: name)
  end

  describe '.call' do
    it 'returns the list unchanged for a blank query' do
      users = [angler('Bass Bob'), angler('Trout Tina')]
      expect(described_class.call(users, '   ')).to eq(users)
    end

    it 'drops anglers whose name does not match' do
      bob = angler('Bass Bob')
      tina = angler('Trout Tina')

      expect(described_class.call([bob, tina], 'bass')).to eq([bob])
    end

    it 'is case-insensitive' do
      bob = angler('Bass Bob')
      expect(described_class.call([bob], 'BASS')).to eq([bob])
    end

    it 'matches a subsequence for typo/abbreviation tolerance' do
      mary = angler('Marlin Mary')
      expect(described_class.call([mary], 'mrln')).to eq([mary])
    end

    it 'orders better matches first (exact > prefix > substring > subsequence)' do
      exact     = angler('carp')
      prefix    = angler('carp captain')
      substring = angler('mega carp angler')
      subseq    = angler('c a r p e t') # 'carp' only as a subsequence

      shuffled = [subseq, substring, exact, prefix]
      expect(described_class.call(shuffled, 'carp')).to eq([exact, prefix, substring, subseq])
    end
  end
end
