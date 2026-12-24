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
  it 'deletes an account with a full history, including Skipper chats', :allow_n_plus_one do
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

  # allow_n_plus_one: as above, dependent-destroy loads each report's own
  # moderation reports; bounded by the account and run once.
  it "removes the angler's bite reports", :allow_n_plus_one do
    co_owner = create(:user)
    co_owned = create(:spot, :public, users: [user, co_owner])
    elsewhere = create(:spot, :public, users: [create(:user)])
    on_co_owned = create(:spot_report, user: user, spot: co_owned)
    on_elsewhere = create(:spot_report, user: user, spot: elsewhere)
    create(:report, reportable: on_elsewhere)
    on_own_spot = create(:spot_report, user: user)
    crew_report = create(:spot_report, user: co_owner, spot: co_owned)

    expect { delete user_registration_path }.to change(SpotReport, :count).by(-3)

    expect(SpotReport.where(id: [on_co_owned.id, on_elsewhere.id, on_own_spot.id])).to be_empty
    expect(Report.where(reportable_type: 'SpotReport', reportable_id: on_elsewhere.id)).to be_empty
    expect(SpotReport.exists?(crew_report.id)).to be(true)
  end

  # S2F-205: the foreign key takes the remembered UUIDs with the account. An
  # INSERT while it is going would be work for nothing, so none may be sent.
  it 'removes remembered catch uuids and writes none' do
    create(:catch, :spotless, user: user, client_uuid: SecureRandom.uuid)
    create(:catch, :spotless, user: user, client_uuid: SecureRandom.uuid).destroy!
    theirs = create(:catch, client_uuid: SecureRandom.uuid).tap(&:destroy!)
    expect(DeletedCatchUuid.pluck(:user_id)).to contain_exactly(user.id, theirs.user_id)

    inserts = []
    record = ->(*, payload) { inserts << payload[:sql] if payload[:sql].match?(/INSERT INTO "deleted_catch_uuids"/i) }
    ActiveSupport::Notifications.subscribed(record, 'sql.active_record') { delete user_registration_path }

    expect(User.exists?(user.id)).to be(false)
    expect(inserts).to be_empty
    expect(DeletedCatchUuid.pluck(:user_id, :client_uuid)).to eq([[theirs.user_id, theirs.client_uuid]])
  end

  it 'cascades blocks in both directions' do
    user.block(create(:user))
    create(:user).block(user)

    expect { delete user_registration_path }.to change(Block, :count).by(-2)
  end

  # S2F-129: what the browser journey in e2e/journeys.spec.ts walks, pinned at
  # the endpoint. Devise answers a web deletion with 303 See Other so Turbo
  # follows it with a GET (config.responder.redirect_status).
  it 'answers the web deletion with a 303 See Other to the root page and ends the session' do
    delete user_registration_path

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(root_path)
    expect(flash[:notice]).to start_with('Bye! Your account has been successfully cancelled.')

    get feed_path
    expect(response).to redirect_to(new_user_session_path)
  end

  # A failed sign-in goes back to the landing page's login tab
  # (LandingFailureApp) with Devise's paranoid message.
  it "refuses a sign-in with the deleted account's email and password" do
    email = user.email
    delete user_registration_path

    post user_session_path, params: { user: { email: email, password: 'password' } }

    expect(response).to redirect_to(root_path(auth: 'login'))
    expect(flash[:alert]).to match(/\AInvalid email or password\.\z/i)
    get feed_path
    expect(response).to redirect_to(new_user_session_path)
  end

  it 'refuses a signed-out DELETE /users without deleting anyone' do
    sign_out user

    expect { delete user_registration_path }.not_to change(User, :count)

    expect(response).to redirect_to(new_user_session_path)
    expect(User.exists?(user.id)).to be(true)
  end

  # S2F-129 QA: DELETE /users acts on the signed-in angler only. An id smuggled
  # into the params never reaches another account, and that angler can still
  # sign in afterwards.
  it 'deletes only the signed-in angler, whatever id the request carries' do
    other = create(:user)

    expect do
      delete user_registration_path, params: { id: other.id, user: { id: other.id, email: other.email } }
    end.to change(User, :count).by(-1)

    expect(User.exists?(user.id)).to be(false)
    expect(User.exists?(other.id)).to be(true)

    post user_session_path, params: { user: { email: other.email, password: 'password' } }
    get feed_path
    expect(response).to have_http_status(:ok)
  end

  # S2F-129 QA: a second device still signed in to the deleted account is cut
  # off on its next request, not left browsing as a user that no longer exists.
  it "signs out the deleted account's other sessions" do
    other_device = open_session
    other_device.post user_session_path, params: { user: { email: user.email, password: 'password' } }
    other_device.get feed_path
    expect(other_device.response).to have_http_status(:ok)

    delete user_registration_path

    other_device.get feed_path
    expect(other_device.response).to redirect_to(new_user_session_path)
  end

  # App Store guideline 5.1.1(v): account deletion must be reachable in-app.
  describe 'the Delete Account control' do
    it 'is offered on the account page with a confirmation' do
      get edit_user_registration_path

      expect(response.body).to include('Delete Account')
      expect(response.body).to include('data-turbo-confirm="Permanently delete your account?')
    end

    it 'lands native users on the sign-in screen after deletion' do
      delete user_registration_path,
             headers: { 'User-Agent' => 'Spot2Fish iOS/1.0 Hotwire Native iOS; Turbo Native iOS; iPhone' }

      expect(User.exists?(user.id)).to be(false)
      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
