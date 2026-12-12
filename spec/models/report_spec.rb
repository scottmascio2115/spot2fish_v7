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

  # The reported record can be gone already (a row from before reports were
  # deleted with their record).
  it 'can still be resolved and deleted when what it reported no longer exists' do
    report = create(:report)
    Post.where(id: report.reportable_id).delete_all

    expect { report.reload.dismissed! }.not_to raise_error
    expect { report.destroy! }.to change(Report, :count).by(-1)
  end

  it 'tells the reported record when its review state changes' do
    landed = create(:catch)
    allow(TrophyAwarder).to receive(:reevaluate_for).and_call_original

    report = create(:report, reportable: landed)
    report.dismissed!
    report.destroy!

    expect(TrophyAwarder).to have_received(:reevaluate_for).with(landed.fish_id).exactly(3).times
  end

  it 'is valid without a reason' do
    expect(build(:report, reason: nil)).to be_valid
  end
end
