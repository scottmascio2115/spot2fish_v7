# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ReportNotificationJob, type: :job do
  describe '#perform' do
    it 'delivers the under-review email to the content author' do
      target = create(:post)

      expect { described_class.new.perform('Post', target.id) }
        .to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(ActionMailer::Base.deliveries.last.to).to eq([target.user.email])
    end

    it 'does nothing when the content was already removed' do
      expect { described_class.new.perform('Post', -1) }
        .not_to(change { ActionMailer::Base.deliveries.size })
    end
  end
end
