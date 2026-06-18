# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Reports', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it 'reports a post' do
    target = create(:post)
    expect do
      post reports_path, params: { reportable_type: 'Post', reportable_id: target.id, reason: 'Spam' }
    end.to change(Report, :count).by(1)
    expect(response).to redirect_to(feed_path)
  end

  it 'stores the submitted reason' do
    target = create(:post)
    post reports_path, params: { reportable_type: 'Post', reportable_id: target.id, reason: 'Spam' }
    expect(Report.last.reason).to eq('Spam')
  end

  it 'stores a nil reason when the field is left blank' do
    target = create(:post)
    post reports_path, params: { reportable_type: 'Post', reportable_id: target.id, reason: '' }
    expect(Report.last.reason).to be_nil
  end

  it 'is idempotent — reporting twice keeps a single report' do
    target = create(:post)
    2.times { post reports_path, params: { reportable_type: 'Post', reportable_id: target.id } }
    expect(Report.where(reportable: target, user: user).count).to eq(1)
  end

  it 'responds with a turbo stream that removes the now-hidden item from the page' do
    target = create(:post)
    post reports_path, params: { reportable_type: 'Post', reportable_id: target.id },
                       as: :turbo_stream
    expect(response.media_type).to eq('text/vnd.turbo-stream.html')
    expect(response.body).to include("target=\"#{ActionView::RecordIdentifier.dom_id(target)}\"")
    expect(response.body).to include('action="remove"')
  end

  it 'reports a public catch' do
    target = create(:catch, :public)
    expect do
      post reports_path, params: { reportable_type: 'Catch', reportable_id: target.id, reason: 'Spam' }
    end.to change(Report, :count).by(1)
    expect(Report.last.reportable).to eq(target)
  end

  it 'reports a comment' do
    target = create(:comment)
    expect do
      post reports_path, params: { reportable_type: 'Comment', reportable_id: target.id, reason: 'Spam' }
    end.to change(Report, :count).by(1)
    expect(Report.last.reportable).to eq(target)
  end

  it 'rejects an unsupported reportable type' do
    expect do
      post reports_path, params: { reportable_type: 'User', reportable_id: user.id }
    end.not_to change(Report, :count)
  end
end
