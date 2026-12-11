# frozen_string_literal: true

require 'rails_helper'

# Trip invites are off (Trip::INVITES_ENABLED). The job is kept for the day
# they are revisited, but running it must do nothing at all.
RSpec.describe TripSummaryKickoffJob, type: :job do
  let(:trip) { create(:trip) }

  before do
    create(:trip_email, trip: trip, email: 'first@example.com')
    create(:trip_email, trip: trip, email: 'second@example.com')
    allow(PushNotifier).to receive(:notify)
    allow(Sentry).to receive(:capture_exception)
  end

  it 'invites nobody: no follow-up job, account, membership, push or email' do
    ActionMailer::Base.deliveries.clear

    users = User.count
    members = TripUser.count

    perform_enqueued_jobs { described_class.perform_later(trip.id) }

    expect([User.count, TripUser.count]).to eq([users, members])
    expect(AddUserToTrip).not_to have_been_enqueued
    expect(performed_jobs.pluck('job_class')).to eq(['TripSummaryKickoffJob'])
    expect(PushNotifier).not_to have_received(:notify)
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it 'raises nothing and reports nothing, so it can never become a failed job' do
    expect { described_class.perform_now(trip.id) }.not_to raise_error
    expect { described_class.perform_now(-1) }.not_to raise_error

    expect(Sentry).not_to have_received(:capture_exception)
    expect(enqueued_jobs).to be_empty
  end

  it 'is not enqueued when a trip is created' do
    expect { create(:trip) }.not_to have_enqueued_job(described_class)
  end
end
