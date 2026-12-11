# frozen_string_literal: true

require 'rails_helper'

# config/recurring.yml is the production scheduler: nothing else runs these.
# A typo in a schedule or a command would only show as a table that quietly
# grows, so each entry is built the way Solid Queue builds it and its command
# is run for real.
RSpec.describe 'config/recurring.yml' do
  tasks = YAML.load_file(Rails.root.join('config/recurring.yml')).fetch('production')

  tasks.each do |key, options|
    it "#{key}: Solid Queue accepts the schedule and the command" do
      task = SolidQueue::RecurringTask.from_configuration(key, **options.symbolize_keys)

      expect(task).to be_valid, task.errors.full_messages.to_sentence
    end
  end

  it 'prunes throttle logs every day, keeping the retention window' do
    task = tasks.fetch('prune_throttle_logs')
    old = ThrottleLog.create!(timestamp: (ThrottleLog::RETENTION + 1.day).ago)
    recent = ThrottleLog.create!(timestamp: (ThrottleLog::RETENTION - 1.day).ago)

    expect(task.fetch('schedule')).to match(/\Aevery day at /)
    eval(task.fetch('command')) # rubocop:disable Security/Eval -- the same string Solid Queue evaluates

    expect(ThrottleLog.where(id: [old.id, recent.id]).ids).to eq([recent.id])
  end
end
