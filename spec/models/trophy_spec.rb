# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Trophy, type: :model do
  it 'is valid with a fish, catch and category' do
    expect(build(:trophy)).to be_valid
  end

  it 'exposes category as a length/weight enum' do
    expect(described_class.categories.keys).to contain_exactly('length', 'weight')
  end

  it 'enforces one trophy per (species, category)' do
    fish = create(:fish)
    create(:trophy, fish: fish, category: :length)
    expect(build(:trophy, fish: fish, category: :length)).not_to be_valid
  end

  it 'allows both a length and a weight trophy for the same species' do
    fish = create(:fish)
    create(:trophy, fish: fish, category: :length)
    expect(build(:trophy, fish: fish, category: :weight)).to be_valid
  end

  describe '#value and #unit' do
    it 'reads length and inches for a length trophy' do
      catch = create(:catch, length: 21.5, weight: 4.0)
      trophy = create(:trophy, category: :length, fish: catch.fish, catch: catch)
      expect(trophy.value).to eq(21.5)
      expect(trophy.unit).to eq(Catch::LENGTH_UNIT)
    end

    it 'reads weight and pounds for a weight trophy' do
      catch = create(:catch, length: 21.5, weight: 4.0)
      trophy = create(:trophy, category: :weight, fish: catch.fish, catch: catch)
      expect(trophy.value).to eq(4.0)
      expect(trophy.unit).to eq(Catch::WEIGHT_UNIT)
    end
  end

  describe '#public_spot?' do
    it 'is true when the winning catch sits on a public spot' do
      spot = create(:spot, visibility: :public_spot)
      catch = create(:catch, spot: spot)
      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(true)
    end

    it 'is false when the winning catch sits on a private spot' do
      spot = create(:spot, visibility: :private_spot)
      catch = create(:catch, spot: spot)
      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(false)
    end

    it 'is false when the winning catch has no spot' do
      catch = create(:catch, :spotless)
      expect(create(:trophy, fish: catch.fish, catch: catch).public_spot?).to be(false)
    end
  end

  it 'is reportable (auto-hidden once flagged)' do
    trophy = create(:trophy)
    expect(described_class.include?(Reportable)).to be(true)
    create(:report, reportable: trophy)
    expect(described_class.not_under_review).not_to include(trophy)
  end

  it 'is commentable' do
    trophy = create(:trophy)
    comment = create(:comment, commentable: trophy)
    expect(trophy.comments).to include(comment)
  end

  it 'is likeable' do
    trophy = create(:trophy)
    like = create(:like, likeable: trophy)
    expect(trophy.likes).to include(like)
  end

  it 'destroys its likes when destroyed' do
    trophy = create(:trophy)
    create(:like, likeable: trophy)
    expect { trophy.destroy }.to change(Like, :count).by(-1)
  end
end
