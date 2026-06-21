# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AvatarModerationNotificationJob, type: :job do
  describe '#perform' do
    it 'delivers the avatar-removed notice to the user' do
      user = create(:user)

      expect { described_class.new.perform(user.id) }
        .to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(ActionMailer::Base.deliveries.last.to).to eq([user.email])
    end

    it 'does nothing when the user was already removed' do
      expect { described_class.new.perform(-1) }
        .not_to(change { ActionMailer::Base.deliveries.size })
    end
  end
end
