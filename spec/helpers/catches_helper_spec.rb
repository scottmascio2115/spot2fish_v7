# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CatchesHelper do
  include ActiveSupport::Testing::TimeHelpers
  include QueryCounter

  let(:user) { create(:user) }
  let(:fish) { create(:fish) }

  around { |example| travel_to(Time.zone.local(2026, 12, 21, 12, 0, 0)) { example.run } }

  describe '#personal_best_chip?' do
    it 'personal_best_chip? is false and queries nothing without @personal_bests' do
      record = create(:catch, user: user, fish: fish, length: 20)
      create(:catch, user: user, fish: fish, length: 10)

      answer = nil
      expect(count_queries { answer = helper.personal_best_chip?(record) }).to eq(0)
      expect(answer).to be(false)
    end

    it 'reads @personal_bests when the page set it' do
      best = create(:catch, user: user, fish: fish, length: 20)
      other = create(:catch, user: user, fish: fish, length: 10)
      assign(:personal_bests, PersonalBests.for_catches([best, other], viewer: user))

      expect(helper.personal_best_chip?(best)).to be(true)
      expect(helper.personal_best_chip?(other)).to be(false)
    end
  end

  describe '#personal_best_replacements' do
    it 'is empty without @personal_bests' do
      expect(helper.personal_best_replacements).to eq([])
    end

    it 'lists the changed catches other than the one the page already renders' do
      create(:catch, user: user, fish: fish, length: 12)
      previous = create(:catch, user: user, fish: fish, length: 14)
      change = PersonalBests::Change.new(user, [fish.id]).tap(&:capture_before)
      second = create(:catch, user: user, fish: fish, length: 20)
      change.capture_after
      assign(:personal_bests, change)
      assign(:catch, second)

      expect(helper.personal_best_replacements).to eq([previous])
    end
  end
end
