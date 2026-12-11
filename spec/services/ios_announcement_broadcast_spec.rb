# frozen_string_literal: true

require 'rails_helper'

RSpec.describe IosAnnouncementBroadcast do
  # Stand in for the live Net::SMTP session so specs never touch a real server.
  let(:smtp) { instance_double(Net::SMTP) }

  before do
    allow(Net::SMTP).to receive(:new).and_return(smtp)
    allow(smtp).to receive(:enable_starttls_auto)
    allow(smtp).to receive(:start).and_yield(smtp)
    allow(smtp).to receive(:send_message)
  end

  it 'authenticates once and reuses a single connection for users and prospects' do
    create_list(:user, 2, email_enrolled: true)
    create_list(:email_prospect, 2)

    described_class.run

    expect(Net::SMTP).to have_received(:new).once
    expect(smtp).to have_received(:start).once
    expect(smtp).to have_received(:send_message).exactly(4).times
  end

  it 'sends only to enrolled, non-smoke members not yet sent, and stamps them' do
    enrolled = create(:user, email_enrolled: true, email: 'enrolled@example.com')
    create(:user, email_enrolled: true, ios_announcement_sent_at: 1.hour.ago)
    create(:user, email_enrolled: false)
    create(:user, :smoke_test, email_enrolled: true)

    result = described_class.run

    expect(smtp).to have_received(:send_message).once
    expect(smtp).to have_received(:send_message).with(anything, anything, ['enrolled@example.com'])
    expect(result.sent).to eq(1)
    expect(enrolled.reload.ios_announcement_sent_at).to be_present
  end

  it 'sends to enrolled prospects not yet sent and stamps them' do
    prospect = create(:email_prospect, email: 'lead@example.com', email_enrolled: true)
    create(:email_prospect, email_enrolled: false)
    create(:email_prospect, ios_announcement_sent_at: 1.hour.ago)

    result = described_class.run

    expect(smtp).to have_received(:send_message).once
    expect(smtp).to have_received(:send_message).with(anything, anything, ['lead@example.com'])
    expect(result.sent).to eq(1)
    expect(prospect.reload.ios_announcement_sent_at).to be_present
  end

  it 'does not double-send a prospect whose email is already a member' do
    create(:user, email_enrolled: true, email: 'both@example.com')
    create(:email_prospect, email: 'both@example.com', email_enrolled: true)

    result = described_class.run

    expect(smtp).to have_received(:send_message).once
    expect(result.sent).to eq(1)
  end

  it 'skips the house personas but still reaches the founder' do
    persona = create(:user, :official, email_enrolled: true, email: 'jake.marsh@spot2fish.example')
    create(:user, :founder, email_enrolled: true, email: 'founder@example.com')

    described_class.run

    expect(smtp).to have_received(:send_message).once
    expect(smtp).to have_received(:send_message).with(anything, anything, ['founder@example.com'])
    expect(persona.reload.ios_announcement_sent_at).to be_nil
  end

  it 'does not double-send a prospect whose address matches a member in a different letter case' do
    create(:user, email_enrolled: true, email: 'both@example.com')
    prospect = create(:email_prospect, email: 'Both@Example.com', email_enrolled: true)

    described_class.run

    expect(smtp).to have_received(:send_message).once
    expect(prospect.reload.ios_announcement_sent_at).to be_nil
  end

  it 'mails one address once even when it was captured as two prospects' do
    first = create(:email_prospect, email: 'lead@example.com', email_enrolled: true)
    create(:email_prospect, email: 'Lead@Example.com', email_enrolled: true)

    described_class.run
    described_class.run # a re-run must not pick up the duplicate either

    expect(smtp).to have_received(:send_message).once
    expect(smtp).to have_received(:send_message).with(anything, anything, ['lead@example.com'])
    expect(first.reload.ios_announcement_sent_at).to be_present
  end

  it 'does not mail a prospect who is a member that unsubscribed' do
    create(:user, email_enrolled: false, email: 'gone@example.com')
    create(:email_prospect, email: 'Gone@Example.com', email_enrolled: true)

    described_class.run

    expect(smtp).not_to have_received(:send_message)
  end

  it 'is idempotent: a second run sends nothing new' do
    create(:user, email_enrolled: true)
    create(:email_prospect)

    described_class.run
    expect(smtp).to have_received(:send_message).twice

    described_class.run # second pass — everyone already claimed
    expect(smtp).to have_received(:send_message).twice
  end

  it 'releases the claim and keeps going when one recipient fails' do
    good = create(:user, email_enrolled: true, email: 'good@example.com')
    bad  = create(:email_prospect, email: 'bad@example.com', email_enrolled: true)
    allow(smtp).to receive(:send_message).with(anything, anything, ['bad@example.com'])
                                         .and_raise(Net::SMTPServerBusy, 'rate limited')

    result = described_class.run

    expect(result.sent).to eq(1)
    expect(result.failed).to eq(1)
    expect(good.reload.ios_announcement_sent_at).to be_present
    expect(bad.reload.ios_announcement_sent_at).to be_nil # released for retry
  end
end
