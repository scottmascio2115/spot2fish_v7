# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'send_email:ai_email_to_users rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['send_email:ai_email_to_users'] }
  let(:recipients) { ActionMailer::Base.deliveries.flat_map(&:to) }

  before { task.reenable }

  it 'emails enrolled members' do
    create(:user, email: 'in@example.com', email_enrolled: true)

    task.invoke

    expect(recipients).to eq(['in@example.com'])
  end

  it 'skips members who unsubscribed' do
    create(:user, email: 'in@example.com', email_enrolled: true)
    create(:user, email: 'out@example.com', email_enrolled: false)

    task.invoke

    expect(recipients).to eq(['in@example.com'])
  end

  it 'skips the house personas' do
    create(:user, :official, email: 'persona@example.com', email_enrolled: true)

    task.invoke

    expect(recipients).to be_empty
  end

  it 'skips smoke-test accounts' do
    create(:user, email: 'smoke@example.com', email_enrolled: true, smoke_test: true)

    task.invoke

    expect(recipients).to be_empty
  end
end
