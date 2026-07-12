# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'spots:normalize_states rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['spots:normalize_states'] }

  before { task.reenable }

  # Every ActiveRecord write path (even update_column) normalizes state now,
  # so legacy two-letter rows must be planted with raw SQL.
  def plant_legacy_state(spot, code)
    Spot.connection.execute(
      Spot.sanitize_sql(['UPDATE spots SET state = ? WHERE id = ?', code, spot.id])
    )
    spot.reload
  end

  it 'expands two-letter US codes and bumps updated_at to bust public caches' do
    spot = plant_legacy_state(create(:spot, :public, state: 'Alabama'), 'AL')
    spot.update_column(:updated_at, 1.week.ago)

    expect { task.invoke }.to output(/"AL" -> "Alabama"/).to_stdout

    expect(spot.reload.state).to eq('Alabama')
    expect(spot.updated_at).to be > 1.minute.ago
  end

  it 'leaves full names and unrecognized two-letter values alone' do
    named = create(:spot, state: 'Ontario')
    unknown = plant_legacy_state(create(:spot, state: 'Quebec'), 'QC')

    expect { task.invoke }.to output(/0 updated, 1 skipped/).to_stdout

    expect(named.reload.state).to eq('Ontario')
    expect(unknown.reload.state).to eq('QC')
  end

  it 'is idempotent across repeated runs' do
    spot = plant_legacy_state(create(:spot, state: 'Texas'), 'TX')
    task.invoke
    task.reenable

    expect { task.invoke }.not_to(change { spot.reload.attributes })
  end
end
