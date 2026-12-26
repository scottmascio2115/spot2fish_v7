# frozen_string_literal: true

require 'rails_helper'

# Devise's cancel-account action (DELETE /users). Regression coverage for the
# FK crash: chats.user_id restricts, so a user who had ever opened Skipper
# (which creates a chat) couldn't delete their account until User cascaded
# chats (and trip memberships) on destroy.
RSpec.describe 'Account deletion', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }

  before { sign_in user }

  # S2F-182 safety net: every table, before and after DELETE /users. Pinned on
  # the code before the cascade moved to delete_all, so the switch is proven to
  # remove exactly the rows it removed before.
  #
  # allow_n_plus_one: a full history runs the cascades that stay row by row on
  # purpose (posts, catches and comments are Reportable and carry likes and
  # photos; spots cascade their own children), one lookup per record. Bounded by
  # the account and run once, ever, per angler. The Skipper, like, recast,
  # follow, block, device-token, share and membership cascades are held flat
  # by the query-budget examples below, which carry no tag.
  describe 'with a full history', :allow_n_plus_one do
    def row_counts
      connection = ActiveRecord::Base.connection
      # Rails' own bookkeeping tables are the only ones left out.
      tables = connection.tables - %w[schema_migrations ar_internal_metadata]
      tables.sort.index_with do |table|
        connection.select_value("SELECT COUNT(*) FROM #{connection.quote_table_name(table)}").to_i
      end
    end

    # Everything an engaged angler leaves behind, and what others left on it.
    def build_full_history(angler)
      others = create_list(:user, 3)
      create_list(:message, 3, chat: create(:chat, user: angler))
      build_own_posts(angler, others)
      build_spots(angler, others)
      build_engagement_elsewhere(angler, others)
      build_graph_and_account(angler, others)
    end

    # Two posts; the first liked, commented on, recast and reported by others.
    def build_own_posts(angler, others)
      post = create(:post, user: angler)
      create(:like, user: others[0], likeable: post)
      create(:comment, user: others[0], commentable: post)
      create(:recast, user: others[1], post: post)
      create(:report, user: others[2], reportable: post)
      create(:post, user: angler)
    end

    # A solely-owned spot with a catch, a co-owned one with a bite report, and
    # a spot another angler shared with this one.
    def build_spots(angler, others)
      create(:catch, user: angler, spot: create(:spot, users: [angler]))
      co_owned = create(:spot, :public, users: [angler, others[0]])
      create(:spot_report, user: angler, spot: co_owned)
      create(:spot_share, user: angler, spot: create(:spot, :shared, users: [others[1]]))
    end

    # A like, recast, comment and report the angler left on others' content.
    def build_engagement_elsewhere(angler, others)
      their_post = create(:post, user: others[1])
      create(:like, user: angler, likeable: their_post)
      create(:recast, user: angler, post: their_post)
      create(:comment, user: angler, commentable: their_post)
      create(:report, user: angler, reportable: create(:post, user: others[2]))
    end

    def build_graph_and_account(angler, others)
      angler.follow(others[0])
      others[1].follow(angler)
      angler.block(create(:user))
      create(:user).block(angler)
      create(:device_token, user: angler)
      create(:trip).users << [angler, others[0]]
      angler.avatar.attach(io: file_fixture('sample.png').open, filename: 'sample.png', content_type: 'image/png')
    end

    it 'removes the same rows from every table as before' do
      freeze_time do
        build_full_history(user)
        before = row_counts

        delete user_registration_path

        after = row_counts
        removed = before.to_h { |table, count| [table, count - after.fetch(table)] }.reject { |_, n| n.zero? }
        expect(removed).to eq(
          'users' => 1,
          'chats' => 1,
          'messages' => 3,
          'posts' => 2,
          'likes' => 2,                      # one on the angler's post, one the angler gave
          'comments' => 2,                   # one on the angler's post, one the angler wrote
          'recasts' => 2,                    # one of the angler's post, one the angler made
          'reports' => 2,                    # one on the angler's post, one the angler filed
          'catches' => 1,
          'spots' => 1,                      # the solely-owned one; the co-owned spot stays
          'user_spots' => 2,                 # both memberships
          'spot_reports' => 1,
          'spot_shares' => 1,
          'follows' => 2,
          'blocks' => 2,
          'device_tokens' => 1,
          'trip_users' => 1,                 # the trip itself stays for the other angler
          'active_storage_attachments' => 1  # the avatar; its blob is purged later by a job
        )
      end
    end

    it 'leaves no row in any table pointing at the deleted angler' do
      freeze_time do
        build_full_history(user)
        connection = ActiveRecord::Base.connection
        columns = connection.tables.flat_map do |table|
          connection.foreign_keys(table).select { |fk| fk.to_table == 'users' }.map { |fk| [table, fk.column] }
        end
        expect(columns).not_to be_empty

        delete user_registration_path

        expect(User.exists?(user.id)).to be(false)
        leftovers = columns.select do |table, column|
          connection.select_value(
            "SELECT 1 FROM #{connection.quote_table_name(table)} " \
            "WHERE #{connection.quote_column_name(column)} = #{connection.quote(user.id)} LIMIT 1"
          )
        end
        expect(leftovers).to be_empty
      end
    end
  end

  # allow_n_plus_one: posts, catches and comments are still destroyed row by
  # row on purpose: each is Reportable (its reports go through Report's
  # callbacks), carries likes of its own and may hold a photo attachment, so
  # each one loads its own reports, likes and attachment. Bounded by the
  # account's own content and run once, ever, per angler: not a feed-style N+1.
  it 'deletes an account with a full post, catch and comment history', :allow_n_plus_one do
    post = create(:post, user: user)
    create(:comment, user: create(:user), commentable: post)
    create(:catch, user: user)
    create(:spot_share, user: user)
    user.follow(create(:user))
    create(:user).follow(user)

    expect { delete user_registration_path }.to change(User, :count).by(-1)

    expect(response).to redirect_to(root_path)
    expect(User.exists?(user.id)).to be(false)
    expect(Post.exists?(post.id)).to be(false)
  end

  # S2F-182: the cascades that moved to delete_all are one statement each, so
  # a longer history costs no more statements. An account can be deleted only
  # once, so each example deletes two anglers, a small and a large one.
  describe 'statement budget' do
    # Drop the file-wide sign-in queued above: it would add its own Devise
    # trackable UPDATE to whichever deletion comes first.
    before { Warden.test_reset! }

    def statements_to_delete(angler)
      sign_in angler
      count_queries(cached: true) { delete user_registration_path }.tap do
        expect(User.exists?(angler.id)).to be(false)
      end
    end

    it 'deletes a Skipper history in the same number of statements however many messages it holds' do
      small = create(:user)
      create_list(:message, 10, chat: create(:chat, user: small))
      large = create(:user)
      create_list(:message, 40, chat: create(:chat, user: large))

      expect(statements_to_delete(large)).to eq(statements_to_delete(small))
      expect(Message.count).to eq(0)
    end

    # `count` of each: likes and recasts given, follows and blocks both ways,
    # device tokens, spots shared with the angler and co-owned memberships.
    def build_social_history(angler, count)
      count.times do
        build_engagement_and_graph(angler)
        build_tokens_and_spots(angler)
      end
    end

    # Blocks use their own anglers: a block severs any follow between the pair.
    def build_engagement_and_graph(angler)
      their_post = create(:post)
      create(:like, user: angler, likeable: their_post)
      create(:recast, user: angler, post: their_post)
      angler.follow(create(:user))
      create(:user).follow(angler)
      angler.block(create(:user))
      create(:user).block(angler)
    end

    def build_tokens_and_spots(angler)
      create(:device_token, user: angler)
      owner = create(:user)
      create(:spot_share, user: angler, spot: create(:spot, :shared, users: [owner]))
      create(:spot, users: [angler, owner])
    end

    it 'deletes likes, recasts, follows, blocks, device tokens, shares and memberships ' \
       'in the same number of statements however many there are' do
      small = create(:user)
      build_social_history(small, 3)
      large = create(:user)
      build_social_history(large, 6)

      expect(statements_to_delete(large)).to eq(statements_to_delete(small))
      expect([Like, Recast, Follow, Block, DeviceToken, SpotShare].map(&:count)).to all(eq(0))
      expect(UserSpot.where(user_id: [small.id, large.id])).to be_empty
    end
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

  # S2F-182 QA: the bulk deletes are scoped to the deleted angler. Every row on
  # a delete_all table that belongs to two other anglers, including the
  # follow, block, like and recast that the deleted angler's crew made with
  # each other, survives by id.
  it "bulk-deletes only the angler's own rows, never a bystander's" do
    alice = create(:user)
    bob = create(:user)
    bystander_chat = create(:chat, user: alice)
    bystander_messages = create_list(:message, 2, chat: bystander_chat)
    bobs_post = create(:post, user: bob)
    kept = [
      create(:like, user: alice, likeable: bobs_post),
      create(:recast, user: alice, post: bobs_post),
      create(:device_token, user: alice),
      create(:spot_share, user: alice, spot: create(:spot, :shared, users: [bob])),
      UserSpot.find_by!(user: bob, spot: create(:spot, users: [bob, alice])),
      Follow.create!(follower: alice, followed: bob),
      Block.create!(blocker: bob, blocked: create(:user))
    ]
    # The angler's own rows on the same tables, tied to the same bystanders.
    create(:message, chat: create(:chat, user: user))
    create(:like, user: user, likeable: bobs_post)
    create(:recast, user: user, post: bobs_post)
    create(:device_token, user: user)
    create(:spot_share, user: user, spot: create(:spot, :shared, users: [alice]))
    create(:spot, users: [user, bob])
    user.follow(alice)
    bob.follow(user)
    user.block(create(:user))

    delete user_registration_path

    expect(User.exists?(user.id)).to be(false)
    expect(Chat.exists?(bystander_chat.id)).to be(true)
    expect(Message.where(id: bystander_messages.map(&:id)).count).to eq(2)
    kept.each { |row| expect(row.class.exists?(row.id)).to be(true), "#{row.class.name} #{row.id} was deleted" }
    expect([Like, Recast, DeviceToken, SpotShare, Follow].map { |m| m.where(user_column(m) => user.id).count })
      .to all(eq(0))
  end

  def user_column(model)
    model == Follow ? :follower_id : :user_id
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
