# frozen_string_literal: true

require 'rails_helper'

# The corners of ModeratePhotoJob that decide whether an unsafe photo is hidden
# and who is told: no photo, no admin to file the report, the author being the
# reporter, and content that is already under review.
RSpec.describe ModeratePhotoJob, :photo_moderation, type: :job do
  let(:unsafe)  { ContentModerationService::Result.new(flagged: [{ category: 'Violence', severity: 6 }]) }
  let(:service) { instance_double(ContentModerationService, analyze_image: unsafe) }
  let(:author)  { create(:user) }

  before do
    allow(ContentModerationService).to receive_messages(configured?: true, new: service)
    allow(Sentry).to receive(:capture_message)
  end

  def post_with_photo(user)
    create(:post, user: user).tap do |post|
      post.photo.attach(io: StringIO.new('img'), filename: 'x.png', content_type: 'image/png')
    end
  end

  def run(record, attachment = 'photo')
    described_class.new.perform(record.class.name, record.id, attachment)
  end

  it 'does not call the moderation service for a record with no photo attached' do
    run(create(:post, user: author))

    expect(service).not_to have_received(:analyze_image)
  end

  context 'with an admin to own the automatic report' do
    let!(:admin) { create(:user, :admin) }

    it 'files the report as the oldest admin, with the flagged categories as the reason' do
      create(:user, :admin) # a newer admin must not be picked
      post = post_with_photo(author)

      expect { run(post) }.to change(Report, :count).by(1)

      expect(Report.last).to have_attributes(user_id: admin.id, reportable: post, status: 'pending',
                                             reason: a_string_starting_with('Auto-flagged (image):'))
      expect(post).to be_under_review
    end

    it 'does not email the author again when the photo was already under review' do
      post = post_with_photo(author)
      create(:report, reportable: post, user: create(:user))

      expect { run(post) }.not_to have_enqueued_job(ReportNotificationJob)
      expect(post.reports.pending.count).to eq(2)
    end

    it "hides an admin's own unsafe photo without emailing them about their own report" do
      post = post_with_photo(admin)

      expect { run(post) }.not_to have_enqueued_job(ReportNotificationJob)
      expect(post).to be_under_review
    end
  end

  context 'with no admin account at all' do
    it 'leaves the photo up instead of crashing (fails open) and files nothing' do
      post = post_with_photo(author)

      expect { run(post) }.not_to change(Report, :count)
      expect(post).not_to be_under_review
    end
  end
end
