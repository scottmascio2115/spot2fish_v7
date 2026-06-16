# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Report, type: :model do
  it 'defaults to pending status' do
    expect(create(:report)).to be_pending
  end

  it 'exposes review statuses' do
    expect(Report.statuses.keys).to contain_exactly('pending', 'reviewed', 'dismissed')
  end

  it 'prevents a user from reporting the same item twice' do
    post = create(:post)
    user = create(:user)
    create(:report, user: user, reportable: post)
    expect(build(:report, user: user, reportable: post)).not_to be_valid
  end

  it 'stores an optional reason' do
    expect(create(:report, reason: 'Spam').reason).to eq('Spam')
  end

  it 'is valid without a reason' do
    expect(build(:report, reason: nil)).to be_valid
  end
end
