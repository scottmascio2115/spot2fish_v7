# frozen_string_literal: true

require 'rails_helper'

# Devise's cancel-account action (DELETE /users). Regression coverage for the
# FK crash: chats.user_id restricts, so a user who had ever opened Skipper
# (which creates a chat) couldn't delete their account until User cascaded
# chats (and trip memberships) on destroy.
RSpec.describe 'Account deletion', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  # allow_n_plus_one: AR dependent-destroy cascades load each destroyed
  # post/catch's reports/likes/attachments individually. Bounded by the
  # account's own content and runs once, ever, per user — not a feed-style N+1.
  it 'deletes an account with a full history, including Skipper chats', allow_n_plus_one: true do
    chat = create(:chat, user: user)
    chat.messages.create!(role: 'user', content: 'What lures for stripers?')
    post = create(:post, user: user)
    create(:comment, user: create(:user), commentable: post)
    create(:catch, user: user)
    create(:spot_share, user: user)
    user.follow(create(:user))
    create(:user).follow(user)

    expect { delete user_registration_path }.to change(User, :count).by(-1)

    expect(response).to redirect_to(root_path)
    expect(User.exists?(user.id)).to be(false)
    expect(Chat.exists?(chat.id)).to be(false)
    expect(Message.where(chat_id: chat.id)).to be_empty
  end

  it 'removes trip memberships but keeps the trip for its other anglers' do
    buddy = create(:user)
    trip = create(:trip)
    trip.users << [user, buddy]

    delete user_registration_path

    expect(Trip.exists?(trip.id)).to be(true)
    expect(trip.reload.users).to contain_exactly(buddy)
    expect(TripUser.where(user_id: user.id)).to be_empty
  end

  it 'destroys solely-owned spots but only unlinks co-owned ones' do
    solo_spot = create(:spot, users: [user])
    co_owner = create(:user)
    shared_spot = create(:spot, users: [user, co_owner])

    delete user_registration_path

    expect(Spot.exists?(solo_spot.id)).to be(false)
    expect(Spot.exists?(shared_spot.id)).to be(true)
    expect(shared_spot.reload.users).to contain_exactly(co_owner)
  end
end
