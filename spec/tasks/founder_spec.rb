# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'founder:backfill rake task' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:task) { Rake::Task['founder:backfill'] }

  before { task.reenable }

  it 'sets up the founder account, its video posts, and follows existing users' do
    other = create(:user)

    task.invoke

    founder = User.find_by(email: 'scott@spot2fish.com')
    expect(founder).to have_attributes(founder?: true, official?: true, display_name: 'Captain Scott')
    expect(founder.posts.count).to eq(5)
    expect(founder.posts.pluck(:link_provider).uniq).to eq(['youtube'])
    expect(founder.following?(other)).to be(true)
  end

  it 'is idempotent across repeated runs' do
    create(:user)
    task.invoke
    task.reenable

    expect { task.invoke }.not_to(change { [User.count, Post.count, Follow.count] })
  end
end
