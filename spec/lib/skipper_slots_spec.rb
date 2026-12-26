# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SkipperSlots do
  def hold_until(release, held)
    described_class.hold do
      held.push(true)
      release.pop
    end
  end

  # Takes every slot in threads of their own, runs the block, lets them go.
  def with_all_slots_taken
    release = Queue.new
    held = Queue.new
    holders = Array.new(described_class.limit) { Thread.new { hold_until(release, held) } }
    holders.size.times { held.pop }
    yield
  ensure
    release.close
    holders.each(&:join)
  end

  it 'leaves at least one web thread for everyone who is not asking Skipper' do
    expect(described_class.limit('3')).to eq(2)
    expect(described_class.limit('5')).to eq(4)
  end

  it 'still lets one question through on a single thread' do
    expect(described_class.limit('1')).to eq(1)
  end

  it 'counts threads the way config/puma.rb does when the variable is unset' do
    expect(described_class.limit(nil)).to eq(2)
  end

  it "returns the block's value" do
    expect(described_class.hold { 'an answer' }).to eq('an answer')
  end

  it 'refuses at once when every slot is taken, without running the block' do
    ran = false
    with_all_slots_taken { expect { described_class.hold { ran = true } }.to raise_error(described_class::Busy) }
    expect(ran).to be(false)
  end

  it 'frees the slot when the question fails' do
    (described_class.limit + 1).times do
      expect { described_class.hold { raise IOError, 'Azure hung up' } }.to raise_error(IOError)
    end
    expect(described_class.hold { :free }).to eq(:free)
  end

  it 'frees the slots when the questions are answered' do
    with_all_slots_taken { nil }
    expect(described_class.hold { :free }).to eq(:free)
  end
end
