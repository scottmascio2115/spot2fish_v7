# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'email:feature_announcement rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['email:feature_announcement'] }

  before { task.reenable }

  it 'runs the broadcast and reports how many were sent and failed' do
    result = FeatureAnnouncementBroadcast::Result.new(sent: 7, failed: 2)
    allow(FeatureAnnouncementBroadcast).to receive(:run).and_return(result)

    expect { task.invoke }.to output(/sent 7 member\(s\); 2 failed/).to_stdout

    expect(FeatureAnnouncementBroadcast).to have_received(:run).with(logger: kind_of(Proc))
  end
end
