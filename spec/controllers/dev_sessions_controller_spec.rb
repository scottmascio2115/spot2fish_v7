# frozen_string_literal: true

require 'rails_helper'

# The dev quick-login route is only mounted in development, so request specs
# can't reach it; this drives the controller directly with its own route.
RSpec.describe DevSessionsController, type: :controller do
  before do
    @routes = ActionDispatch::Routing::RouteSet.new.tap do |set|
      set.draw { post 'dev/login', to: 'dev_sessions#create' }
    end
    allow(Rails.env).to receive(:development?).and_return(true)
  end

  it 'signs in the dev user' do
    user = create(:user)

    post :create

    expect(response).to redirect_to('/feed')
    expect(controller.current_user).to eq(user)
  end

  it 'still signs in when failed sign-ins have locked the dev account' do
    user = create(:user)
    user.lock_access!

    post :create

    expect(response).to redirect_to('/feed')
    expect(controller.current_user).to eq(user)
    expect(user.reload).to have_attributes(locked_at: nil, failed_attempts: 0)
  end

  it 'is forbidden outside development' do
    allow(Rails.env).to receive(:development?).and_return(false)
    create(:user)

    post :create

    expect(response).to have_http_status(:forbidden)
  end
end
