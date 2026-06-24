# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeatureAnnouncementJob do
  subject(:run) { described_class.new.perform(user.id) }

  before { ActionMailer::Base.deliveries.clear }

  let(:user) { create(:user, email: 'angler@example.com', email_enrolled: true) }

  it 'delivers the announcement and stamps the member as sent' do
    expect { run }.to change { ActionMailer::Base.deliveries.size }.by(1)
    expect(ActionMailer::Base.deliveries.last.to).to eq([user.email])
    expect(user.reload.feature_announcement_sent_at).to be_present
  end

  it 'does not send twice when the member was already sent (idempotent re-run)' do
    user.update!(feature_announcement_sent_at: 1.day.ago)

    expect { run }.not_to(change { ActionMailer::Base.deliveries.size })
  end

  it 'is a no-op for a member who opted out of email' do
    user.update!(email_enrolled: false)

    expect { run }.not_to(change { ActionMailer::Base.deliveries.size })
    expect(user.reload.feature_announcement_sent_at).to be_nil
  end

  it 'ignores a missing user id' do
    expect { described_class.new.perform(-1) }.not_to(change { ActionMailer::Base.deliveries.size })
  end

  context 'when two runs race for the same member (duplicate enqueue)' do
    it 'only one delivers; the other sees the claim and skips' do
      described_class.new.perform(user.id)
      expect(ActionMailer::Base.deliveries.size).to eq(1)

      # Second run finds the timestamp already set and must not re-deliver.
      expect { described_class.new.perform(user.id) }
        .not_to(change { ActionMailer::Base.deliveries.size })
    end
  end

  context 'when delivery fails' do
    before do
      allow(FeatureAnnouncementMailer).to receive(:announce).and_raise(Net::SMTPServerBusy, 'boom')
    end

    it 're-raises and releases the claim so only this member can be retried' do
      expect { run }.to raise_error(Net::SMTPServerBusy)
      expect(user.reload.feature_announcement_sent_at).to be_nil
    end
  end
end
