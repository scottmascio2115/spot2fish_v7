# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeatureAnnouncementBroadcast do
  # Stand in for the live Net::SMTP session so specs never touch a real server.
  let(:smtp) { instance_double(Net::SMTP) }

  before do
    allow(Net::SMTP).to receive(:new).and_return(smtp)
    allow(smtp).to receive(:enable_starttls_auto)
    allow(smtp).to receive(:start).and_yield(smtp)
    allow(smtp).to receive(:send_message)
  end

  it 'authenticates once and reuses a single connection for the whole batch' do
    create_list(:user, 3, email_enrolled: true)

    described_class.run

    expect(Net::SMTP).to have_received(:new).once
    expect(smtp).to have_received(:start).once
    expect(smtp).to have_received(:send_message).exactly(3).times
  end

  it 'sends only to enrolled, non-smoke members not yet sent, and stamps them' do
    enrolled     = create(:user, email_enrolled: true, email: 'enrolled@example.com')
    create(:user, email_enrolled: true, feature_announcement_sent_at: 1.hour.ago)
    create(:user, email_enrolled: false)
    create(:user, :smoke_test, email_enrolled: true)

    result = described_class.run

    expect(smtp).to have_received(:send_message).once
    expect(smtp).to have_received(:send_message).with(anything, anything, ['enrolled@example.com'])
    expect(result.sent).to eq(1)
    expect(enrolled.reload.feature_announcement_sent_at).to be_present
  end

  it 'skips the house personas but still reaches the founder' do
    persona = create(:user, :official, email_enrolled: true, email: 'jake.marsh@spot2fish.example')
    create(:user, :founder, email_enrolled: true, email: 'founder@example.com')

    described_class.run

    expect(smtp).to have_received(:send_message).once
    expect(smtp).to have_received(:send_message).with(anything, anything, ['founder@example.com'])
    expect(persona.reload.feature_announcement_sent_at).to be_nil
  end

  it 'is idempotent: a second run sends nothing new' do
    create(:user, email_enrolled: true)

    described_class.run
    expect(smtp).to have_received(:send_message).once

    described_class.run # second pass — everyone already claimed
    expect(smtp).to have_received(:send_message).once
  end

  it 'releases the claim and keeps going when one member fails' do
    good = create(:user, email_enrolled: true, email: 'good@example.com')
    bad  = create(:user, email_enrolled: true, email: 'bad@example.com')
    allow(smtp).to receive(:send_message).with(anything, anything, ['bad@example.com'])
                                         .and_raise(Net::SMTPServerBusy, 'rate limited')

    result = described_class.run

    expect(result.sent).to eq(1)
    expect(result.failed).to eq(1)
    expect(good.reload.feature_announcement_sent_at).to be_present
    expect(bad.reload.feature_announcement_sent_at).to be_nil # released for retry
  end
end
