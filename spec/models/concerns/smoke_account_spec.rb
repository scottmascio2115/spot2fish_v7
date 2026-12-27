# frozen_string_literal: true

require 'rails_helper'

# SmokeAccount, as rules: the reserved sign-up address pattern, the exact
# smoke_signups scope and the purge. spec/models/user_smoke_test_spec.rb has
# the older scope and purge examples; some overlap with it is deliberate.
RSpec.describe SmokeAccount, type: :model do
  let(:hex) { '0123456789abcdef' }
  let(:reserved) { "smoke-signup-#{hex}@#{SmokeGate::SIGNUP_DOMAIN}" }

  it 'reserves the smoke sign-up address pattern for flagged accounts on create' do
    expect(reserved).to match(SmokeGate::SIGNUP_EMAIL)

    taken = build(:user, email: reserved)
    expect(taken).not_to be_valid
    expect(taken.errors[:email]).to include('is reserved')

    # The match ignores case and surrounding whitespace, as SmokeGate.signup_email? does.
    [reserved.upcase, "  #{reserved}\n", "smoke-signup-#{hex.upcase}@#{SmokeGate::SIGNUP_DOMAIN}"].each do |variant|
      expect(SmokeGate.signup_email?(variant)).to be(true)
      user = build(:user, email: variant)
      expect(user).not_to be_valid, "#{variant.inspect} should be reserved"
      expect(user.errors[:email]).to include('is reserved')
    end

    # A flagged smoke account may use it.
    expect(build(:user, :smoke_test, email: reserved)).to be_valid

    # Close to the pattern, but not it.
    near_misses = [
      "smoke-signup-#{hex[0, 15]}@#{SmokeGate::SIGNUP_DOMAIN}",          # 15 hex digits
      "smoke-signup-#{hex}0@#{SmokeGate::SIGNUP_DOMAIN}",                # 17 hex digits
      "smoke-signup-0123456789abcdeg@#{SmokeGate::SIGNUP_DOMAIN}",       # not hex
      "smoke-signup-#{hex}@spot2fish-smoke.example",                     # another domain
      "smoke-signup-#{hex}@sub.#{SmokeGate::SIGNUP_DOMAIN}",             # a subdomain
      "xsmoke-signup-#{hex}@#{SmokeGate::SIGNUP_DOMAIN}"                 # another prefix
    ]
    near_misses.each do |email|
      user = build(:user, email: email)
      expect(user).to be_valid, "#{email.inspect}: #{user.errors.full_messages.inspect}"
    end

    # Only on create: an existing account is not checked when it is updated.
    existing = create(:user)
    existing.email = reserved
    expect(existing).to be_valid
    expect(existing.valid?(:create)).to be(false)
    expect { existing.save! }.not_to raise_error
    expect(existing.reload.email).to eq(reserved)
  end

  it 'smoke_signups is flagged AND exact-pattern only' do
    signup = create(:user, :smoke_test, email: reserved)
    dedicated = create(:user, :smoke_test, email: 'dedicated-smoke@example.com')
    unflagged = create(:user, email: 'someone@example.com')
    # An unflagged row on the pattern, which the validation would refuse at create.
    unflagged.update_column(:email, "smoke-signup-#{hex.reverse}@#{SmokeGate::SIGNUP_DOMAIN}")

    # Flagged, and matching the LIKE prefix/suffix, but not the regex.
    like_only = %W[
      smoke-signup-#{hex[0, 15]}@#{SmokeGate::SIGNUP_DOMAIN}
      smoke-signup-#{hex.upcase}@#{SmokeGate::SIGNUP_DOMAIN}
      smoke-signup-#{hex}-x@#{SmokeGate::SIGNUP_DOMAIN}
    ].map.with_index do |email, index|
      user = create(:user, :smoke_test, email: "near-miss-#{index}@example.com")
      # Devise downcases on save; the near miss must reach the table as written.
      user.update_column(:email, email)
      expect(User.where('email LIKE ?', SmokeGate::SIGNUP_EMAIL_LIKE)).to include(user)
      user
    end

    expect(User.smoke_signups).to contain_exactly(signup)
    expect(User.smoke_signups).not_to include(dedicated, unflagged, *like_only)
    expect(User.smoke_accounts).to include(signup, dedicated, *like_only)
  end

  it "purge returns per-type counts, is idempotent, and only destroys the account's own spots" do
    smoke = create(:user, :smoke_test)
    other = create(:user)
    own_spot = create(:spot, :public, users: [smoke])
    other_spot = create(:spot, :public, users: [other])
    other_post = create(:post, user: other)

    create(:post, user: smoke)
    create(:catch, user: smoke, spot: own_spot)
    create(:comment, user: smoke, commentable: other_post)
    create(:like, user: smoke, likeable: other_post)
    create(:spot_report, user: smoke, spot: other_spot)

    expect(UserSpot.where(user: smoke).count).to eq(1)

    counts = smoke.purge_smoke_content!

    expect(counts).to eq(posts: 1, catches: 1, comments: 1, likes: 1, spot_reports: 1, spots: 1)
    # A second run (a fresh load, as a re-run of the rake task would do) removes nothing.
    # The same in-memory user still reports spots: 1, from its cached `spots`
    # association: recorded as a finding on S2F-127, not pinned here.
    expect(User.find(smoke.id).purge_smoke_content!)
      .to eq(posts: 0, catches: 0, comments: 0, likes: 0, spot_reports: 0, spots: 0)

    expect(Spot.exists?(own_spot.id)).to be(false)
    expect(UserSpot.where(user: smoke)).to be_empty
    expect(UserSpot.where(spot_id: own_spot.id)).to be_empty
    expect(other_spot.reload.users).to contain_exactly(other)
    expect(Post.exists?(other_post.id)).to be(true)
    expect(User.exists?(smoke.id)).to be(true)
  end

  # QA (S2F-127): "purges only its own content" for every type it counts, not
  # just spots: another angler's rows of each kind survive, even on the same
  # spot and post the smoke account touched.
  it "purge leaves every other user's posts, catches, comments, likes and spot reports alone" do
    smoke = create(:user, :smoke_test)
    other = create(:user)
    shared_spot = create(:spot, :public, users: [other])
    other_post = create(:post, user: other)
    smoke_post = create(:post, user: smoke)

    kept = [
      other_post,
      create(:catch, user: other, spot: shared_spot),
      create(:comment, user: other, commentable: other_post),
      create(:like, user: other, likeable: other_post),
      create(:spot_report, user: other, spot: shared_spot)
    ]
    create(:comment, user: smoke, commentable: other_post)
    create(:like, user: smoke, likeable: other_post)
    create(:spot_report, user: smoke, spot: shared_spot)

    counts = smoke.purge_smoke_content!

    expect(counts).to eq(posts: 1, catches: 0, comments: 1, likes: 1, spot_reports: 1, spots: 0)
    expect(Post.exists?(smoke_post.id)).to be(false)
    kept.each { |record| expect(record.class.exists?(record.id)).to be(true), "#{record.class} was destroyed" }
    expect(Spot.exists?(shared_spot.id)).to be(true)
  end
end
