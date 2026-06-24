# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'email:feature_announcement rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['email:feature_announcement'] }

  before do
    task.reenable
    ActionMailer::Base.deliveries.clear
  end

  it 'sends only to enrolled, non-smoke members who have not been sent yet' do
    enrolled     = create(:user, email_enrolled: true)
    already_sent = create(:user, email_enrolled: true, feature_announcement_sent_at: 1.hour.ago)
    not_enrolled = create(:user, email_enrolled: false)
    smoke        = create(:user, :smoke_test, email_enrolled: true)

    task.invoke

    recipients = ActionMailer::Base.deliveries.flat_map(&:to)
    expect(recipients).to contain_exactly(enrolled.email)
    expect(recipients).not_to include(already_sent.email, not_enrolled.email, smoke.email)
    expect(enrolled.reload.feature_announcement_sent_at).to be_present
  end

  it 'is safe to re-run: a second invocation sends nothing new' do
    create(:user, email_enrolled: true)

    task.invoke
    expect(ActionMailer::Base.deliveries.size).to eq(1)

    task.reenable
    expect { task.invoke }.not_to(change { ActionMailer::Base.deliveries.size })
  end
end
