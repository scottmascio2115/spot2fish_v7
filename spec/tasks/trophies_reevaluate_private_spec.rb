# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'trophies:reevaluate_private rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['trophies:reevaluate_private'] }
  let(:fish) { create(:fish) }

  before { task.reenable }

  around do |example|
    original = ENV.fetch('APPLY', nil)
    example.run
  ensure
    ENV['APPLY'] = original
  end

  # A trophy awarded before private catches were excluded: win it publicly,
  # then flip the catch private without callbacks.
  def plant_private_holder(length:)
    catch = create(:catch, :public, :with_photo, fish: fish, length: length, weight: nil)
    catch.update_column(:public, false)
    catch.trophies.first
  end

  it 'only reports by default (dry run)' do
    trophy = plant_private_holder(length: 30)
    ENV['APPLY'] = nil

    expect { task.invoke }
      .to output(/1 trophy\(ies\) held by a private catch.*trophy #{trophy.id} .*Dry run/m).to_stdout

    expect(trophy.reload.catch).not_to be_public
  end

  it 'removes the trophy when no public catch is eligible' do
    trophy = plant_private_holder(length: 30)
    ENV['APPLY'] = '1'

    expect { task.invoke }.to output(/0 re-awarded to a public catch, 1 removed \(ids: #{trophy.id}\)/).to_stdout

    expect(Trophy.where(fish: fish)).to be_empty
  end

  it 're-awards to the next eligible public catch' do
    runner_up = create(:catch, :public, :with_photo, fish: fish, length: 20, weight: nil)
    trophy = plant_private_holder(length: 30)
    ENV['APPLY'] = '1'

    expect { task.invoke }.to output(/1 re-awarded to a public catch, 0 removed/).to_stdout

    expect(trophy.reload.catch).to eq(runner_up)
  end

  it 'leaves trophies held by public catches alone and is idempotent' do
    public_trophy = create(:catch, :public, :with_photo, length: 25, weight: nil).trophies.first
    plant_private_holder(length: 30)
    ENV['APPLY'] = '1'
    expect { task.invoke }.to output.to_stdout
    task.reenable

    expect { task.invoke }.to output(/^0 trophy\(ies\) held by a private catch/).to_stdout
    expect(public_trophy.reload).to be_present
  end
end
