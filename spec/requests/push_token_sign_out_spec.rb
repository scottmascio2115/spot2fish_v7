# frozen_string_literal: true

require 'rails_helper'

# A phone that has been signed out must stop receiving that account's
# notifications. The token it registered used to stay on the account until
# somebody else signed in on the same phone.
RSpec.describe 'Push token and signing out', type: :request do
  let(:user) { create(:user, password: 'password') }

  def sign_in_through_the_form
    post user_session_path, params: { user: { email: user.email, password: 'password' } }
  end

  before { sign_in_through_the_form }

  it "removes the device's token when the angler signs out on it" do
    post api_v1_device_tokens_path, params: { token: 'this-phone' }
    expect(user.device_tokens.pluck(:token)).to eq(['this-phone'])

    delete destroy_user_session_path

    expect(user.device_tokens.reload).to be_empty
  end

  it 'no longer queues a push for the signed-out phone' do
    post api_v1_device_tokens_path, params: { token: 'this-phone' }
    delete destroy_user_session_path

    expect { PushNotifier.notify(user, title: 'New like', body: 'Someone liked your post') }
      .not_to have_enqueued_job(SendPushNotificationJob)
  end

  it "keeps the tokens of the angler's other devices" do
    other_device = create(:device_token, user: user, token: 'the-tablet')
    post api_v1_device_tokens_path, params: { token: 'this-phone' }

    delete destroy_user_session_path

    expect(user.device_tokens.reload).to contain_exactly(other_device)
  end

  it 'leaves the token with its new owner when the phone has since been registered to another account' do
    post api_v1_device_tokens_path, params: { token: 'this-phone' }
    DeviceToken.find_by(token: 'this-phone').update!(user: create(:user))

    expect { delete destroy_user_session_path }.not_to change(DeviceToken, :count)
  end

  it 'signs out normally from a browser that never registered a token' do
    create(:device_token, user: user, token: 'the-phone')

    delete destroy_user_session_path

    expect(response).to have_http_status(:see_other)
    expect(user.device_tokens.count).to eq(1)
  end

  it 'does nothing for a sign-out request with no session' do
    delete destroy_user_session_path

    expect { delete destroy_user_session_path }.not_to raise_error
  end
end
