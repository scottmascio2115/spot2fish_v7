# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Reports', type: :request do
  let(:user) { create(:user) }

  before do
    sign_in user
    # Keep the async notifier deterministic; specific examples assert on it.
    allow(ReportNotificationJob).to receive(:perform_async)
  end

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

  describe 'notifying the content author that it is under review' do
    it 'emails the author the first time their content is reported' do
      target = create(:post)
      post reports_path, params: { reportable_type: 'Post', reportable_id: target.id }
      expect(ReportNotificationJob).to have_received(:perform_async).with('Post', target.id)
    end

    it 'notifies for catches and comments too' do
      catch_target = create(:catch, :public)
      post reports_path, params: { reportable_type: 'Catch', reportable_id: catch_target.id }
      expect(ReportNotificationJob).to have_received(:perform_async).with('Catch', catch_target.id)
    end

    it 'does not notify again once the content is already under review' do
      target = create(:post)
      create(:report, reportable: target) # another member already flagged it
      post reports_path, params: { reportable_type: 'Post', reportable_id: target.id }
      expect(ReportNotificationJob).not_to have_received(:perform_async)
    end

    it 'does not notify when an author reports their own content' do
      own_post = create(:post, user: user)
      post reports_path, params: { reportable_type: 'Post', reportable_id: own_post.id }
      expect(ReportNotificationJob).not_to have_received(:perform_async)
    end

    it 'does not notify for reported trophies (auto-awarded, not authored)' do
      trophy = create(:trophy)
      post reports_path, params: { reportable_type: 'Trophy', reportable_id: trophy.id }
      expect(ReportNotificationJob).not_to have_received(:perform_async)
    end
  end

  # Reporting auto-hides content and emails its author, so it must be limited
  # to content the reporter can actually see.
  describe 'content the reporter cannot see' do
    it 'does not report a private spot' do
      spot = create(:spot, users: [create(:user)], visibility: :private_spot)

      expect do
        post reports_path, params: { reportable_type: 'Spot', reportable_id: spot.id }
      end.not_to change(Report, :count)
      expect(spot.reload).not_to be_under_review
      expect(ReportNotificationJob).not_to have_received(:perform_async)
    end

    it 'does not report a private catch' do
      target = create(:catch)

      expect do
        post reports_path, params: { reportable_type: 'Catch', reportable_id: target.id }
      end.not_to change(Report, :count)
      expect(ReportNotificationJob).not_to have_received(:perform_async)
    end

    it 'does not report a comment on a private spot' do
      spot = create(:spot, users: [create(:user)], visibility: :private_spot)
      comment = create(:comment, commentable: spot, user: spot.users.first)

      expect do
        post reports_path, params: { reportable_type: 'Comment', reportable_id: comment.id }
      end.not_to change(Report, :count)
      expect(comment.reload).not_to be_under_review
      expect(ReportNotificationJob).not_to have_received(:perform_async)
    end

    it 'still reports a comment on a spot shared with the reporter' do
      spot = create(:spot, users: [create(:user)], visibility: :shared)
      create(:spot_share, spot: spot, user: user)
      comment = create(:comment, commentable: spot, user: spot.users.first)

      expect do
        post reports_path, params: { reportable_type: 'Comment', reportable_id: comment.id }
      end.to change(Report, :count).by(1)
    end

    it 'still reports a public spot' do
      spot = create(:spot, :public, users: [create(:user)])

      expect do
        post reports_path, params: { reportable_type: 'Spot', reportable_id: spot.id }
      end.to change(Report, :count).by(1)
    end

    it 'still reports a spot shared with the reporter' do
      spot = create(:spot, users: [create(:user)], visibility: :shared)
      create(:spot_share, spot: spot, user: user)

      expect do
        post reports_path, params: { reportable_type: 'Spot', reportable_id: spot.id }
      end.to change(Report, :count).by(1)
    end
  end
end
