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

  # A trophy from before catches under review were excluded: the report is
  # written without callbacks, as old rows were.
  def plant_holder_under_review(length:)
    catch = create(:catch, :public, :with_photo, fish: fish, length: length, weight: nil)
    Report.insert!({ user_id: create(:user).id, reportable_type: 'Catch', reportable_id: catch.id,
                     status: Report.statuses[:pending], created_at: Time.current, updated_at: Time.current })
    catch.trophies.first
  end

  describe 'a trophy held by a catch that is under review' do
    it 'is listed by the dry run and left alone' do
      create(:catch, :public, :with_photo, fish: fish, length: 20, weight: nil)
      trophy = plant_holder_under_review(length: 30)
      ENV['APPLY'] = nil

      expect { task.invoke }
        .to output(/1 trophy\(ies\) held by a catch that cannot hold one.*trophy #{trophy.id} .*Dry run/m).to_stdout

      expect(trophy.reload.catch).to be_under_review
    end

    it 'passes to the next eligible public catch' do
      runner_up = create(:catch, :public, :with_photo, fish: fish, length: 20, weight: nil)
      trophy = plant_holder_under_review(length: 30)
      ENV['APPLY'] = '1'

      expect { task.invoke }.to output(/1 re-awarded to an eligible catch, 0 removed/).to_stdout

      expect(trophy.reload.catch).to eq(runner_up)
    end

    it 'is not listed when no other catch can take it: it stays parked, and a second run agrees' do
      trophy = plant_holder_under_review(length: 30)
      ENV['APPLY'] = '1'

      2.times do
        expect { task.invoke }.to output(/^0 trophy\(ies\) held by a catch that cannot hold one/).to_stdout
        task.reenable
      end

      expect(trophy.reload.catch).to be_under_review
    end
  end

  it 'lists a trophy still held by a catch whose trophy was revoked' do
    trophy = create(:catch, :public, :with_photo, fish: fish, length: 30, weight: nil).trophies.first
    trophy.catch.update_column(:trophy_revoked_at, Time.current)
    ENV['APPLY'] = '1'

    expect { task.invoke }.to output(/0 re-awarded to an eligible catch, 1 removed/).to_stdout
  end

  it 'only reports by default (dry run)' do
    trophy = plant_private_holder(length: 30)
    ENV['APPLY'] = nil

    expect { task.invoke }
      .to output(/1 trophy\(ies\) held by a catch that cannot hold one.*trophy #{trophy.id} .*Dry run/m).to_stdout

    expect(trophy.reload.catch).not_to be_public
  end

  it 'removes the trophy when no public catch is eligible' do
    trophy = plant_private_holder(length: 30)
    ENV['APPLY'] = '1'

    expect { task.invoke }.to output(/0 re-awarded to an eligible catch, 1 removed \(ids: #{trophy.id}\)/).to_stdout

    expect(Trophy.where(fish: fish)).to be_empty
  end

  it 're-awards to the next eligible public catch' do
    runner_up = create(:catch, :public, :with_photo, fish: fish, length: 20, weight: nil)
    trophy = plant_private_holder(length: 30)
    ENV['APPLY'] = '1'

    expect { task.invoke }.to output(/1 re-awarded to an eligible catch, 0 removed/).to_stdout

    expect(trophy.reload.catch).to eq(runner_up)
  end

  it 'leaves trophies held by public catches alone and is idempotent' do
    public_trophy = create(:catch, :public, :with_photo, length: 25, weight: nil).trophies.first
    plant_private_holder(length: 30)
    ENV['APPLY'] = '1'
    expect { task.invoke }.to output.to_stdout
    task.reenable

    expect { task.invoke }.to output(/^0 trophy\(ies\) held by a catch that cannot hold one/).to_stdout
    expect(public_trophy.reload).to be_present
  end
end
