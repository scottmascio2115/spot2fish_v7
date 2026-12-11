# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'trips:backfill_creators rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['trips:backfill_creators'] }
  let(:solo) { create(:user) }
  let(:pal) { create(:user) }

  let!(:solo_trip) { create(:trip, users: [solo]) }
  let!(:shared_trip) { create(:trip, users: [solo, pal]) }
  let!(:owned_trip) { create(:trip, users: [solo, pal], creator: pal) }

  before { task.reenable }

  around do |example|
    original = ENV.fetch('APPLY', nil)
    example.run
  ensure
    ENV['APPLY'] = original
  end

  def run_task(apply:)
    ENV['APPLY'] = apply ? '1' : nil
    task.reenable
    task.invoke
  end

  it 'only reports by default (dry run)' do
    expect { run_task(apply: false) }
      .to output(/2 trip\(s\) without a creator.*trip #{solo_trip.id}: creator would be user #{solo.id}.*Dry run/m)
      .to_stdout

    expect(Trip.where.not(creator_id: nil)).to contain_exactly(owned_trip)
  end

  it 'sets the sole member as creator with APPLY=1' do
    expect { run_task(apply: true) }
      .to output(/trip #{solo_trip.id}: creator set to user #{solo.id}.*Done: 1 single-member trip\(s\) updated/m)
      .to_stdout

    expect(solo_trip.reload.creator).to eq(solo)
  end

  it 'leaves multi-member trips without a creator and lists their members' do
    members = [solo.id, pal.id].sort.join(', ')

    expect { run_task(apply: true) }
      .to output(/trip #{shared_trip.id}: 2 members \(users #{members}\), left without a creator/).to_stdout

    expect(shared_trip.reload.creator_id).to be_nil
  end

  it 'never overwrites a creator that is already set' do
    expect { run_task(apply: true) }.to output.to_stdout

    expect(owned_trip.reload.creator).to eq(pal)
  end

  it 'skips a trip with no members' do
    empty = create(:trip)

    expect { run_task(apply: true) }.to output(/trip #{empty.id}: no members, skipped/).to_stdout

    expect(empty.reload.creator_id).to be_nil
  end

  it 'is idempotent' do
    expect { run_task(apply: true) }.to output.to_stdout
    updated_at = solo_trip.reload.updated_at

    expect { run_task(apply: true) }
      .to output(/1 trip\(s\) without a creator.*Done: 0 single-member trip\(s\) updated/m).to_stdout

    expect(solo_trip.reload).to have_attributes(creator: solo, updated_at: updated_at)
  end
end
