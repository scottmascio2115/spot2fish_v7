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

  it 'prunes deleted catch uuids every day, keeping the retention window' do
    task = tasks.fetch('prune_deleted_catch_uuids')
    user = create(:user)
    ages = { old: DeletedCatchUuid::KEEP_FOR + 1.minute, recent: DeletedCatchUuid::KEEP_FOR - 1.minute }
    records = ages.transform_values do |age|
      DeletedCatchUuid.create!(user:, client_uuid: SecureRandom.uuid, deleted_at: age.ago)
    end

    expect(task.fetch('schedule')).to match(/\Aevery day at /)
    minutes = tasks.values.pluck('schedule').filter_map { |schedule| schedule[/(?::|minute )(\d+)/, 1] }
    expect(minutes.tally.fetch(task.fetch('schedule')[/:(\d+)/, 1])).to eq(1)
    eval(task.fetch('command')) # rubocop:disable Security/Eval -- the same string Solid Queue evaluates

    expect(DeletedCatchUuid.ids).to eq([records[:recent].id])
  end

  # QA (S2F-015): the generic example above accepts any valid schedule, so it
  # would not notice the win-back run moving off 3:05pm UTC (10:05am Eastern).
  it 'sends the win-back recap every day at 3:05pm, and nothing while the flag is unset' do
    task = tasks.fetch('winback_email')
    allow(FeatureFlag).to receive(:default_value).and_return('')
    stub_const('ENV', ENV.to_h.except('FEATURE_WINBACK_EMAIL'))
    ActionMailer::Base.deliveries.clear

    expect(task).to eq('command' => 'WinbackEmailJob.perform_now', 'schedule' => 'every day at 3:05pm')
    eval(task.fetch('command')) # rubocop:disable Security/Eval -- the same string Solid Queue evaluates

    expect(ActionMailer::Base.deliveries).to be_empty
  end
end
