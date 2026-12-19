# frozen_string_literal: true

require 'rails_helper'

# S2F-012: who the "Your spots are waiting" recap is for. Every example builds
# its anglers with the clock frozen at `now`, so the 30- and 90-day windows are
# measured from a fixed instant.
RSpec.describe WinbackAudience do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 12, 13, 12) }

  def log_catch(user, at:)
    create(:catch, :spotless, user: user, created_at: at, caught_at: at)
  end

  def save_spot(user, at:)
    UserSpot.create!(user: user, spot: create(:spot), created_at: at)
  end

  # A member who saved a spot and logged a catch, both 60 days ago.
  def lapsed_angler(**attrs)
    create(:user, created_at: now - 1.year, **attrs).tap do |user|
      log_catch(user, at: now - 60.days)
      save_spot(user, at: now - 60.days)
    end
  end

  def audience = described_class.call(now: now)

  around { |example| travel_to(now) { example.run } }

  it 'returns a relation' do
    expect(audience).to be_a(ActiveRecord::Relation)
  end

  it 'includes a lapsed angler' do
    angler = lapsed_angler

    expect(audience).to contain_exactly(angler)
  end

  it 'includes a lapsed angler with only a catch, and one with only a saved spot' do
    catcher = create(:user).tap { |u| log_catch(u, at: now - 45.days) }
    saver = create(:user).tap { |u| save_spot(u, at: now - 45.days) }

    expect(audience).to contain_exactly(catcher, saver)
  end

  it 'excludes an angler who logged a catch in the last 30 days' do
    angler = lapsed_angler
    log_catch(angler, at: now - 29.days)

    expect(audience).to be_empty
  end

  it 'counts when a catch was logged, not its back-dated caught_at' do
    angler = lapsed_angler
    create(:catch, :spotless, user: angler, created_at: now - 2.days, caught_at: now - 200.days)

    expect(audience).to be_empty
  end

  it 'excludes an angler who saved a spot in the last 30 days' do
    angler = lapsed_angler
    save_spot(angler, at: now - 29.days)

    expect(audience).to be_empty
  end

  # S2F-092: a bite report (on someone else's public spot, so no save comes
  # with it) only ever takes an angler out of the audience.
  def post_bite_report(user, at:)
    create(:spot_report, user: user, spot: create(:spot, :public), created_at: at)
  end

  it 'a bite report in the last 30 days keeps an angler out' do
    angler = lapsed_angler
    post_bite_report(angler, at: now - 29.days)
    still_lapsed = lapsed_angler
    post_bite_report(still_lapsed, at: now - 30.days)

    expect(audience).to contain_exactly(still_lapsed)
  end

  it 'a bite report alone does not put an angler in the audience' do
    create(:user, created_at: now - 1.year).tap { |u| post_bite_report(u, at: now - 45.days) }

    expect(audience).to be_empty
  end

  it 'treats activity exactly 30 days ago as lapsed' do
    angler = create(:user).tap { |u| log_catch(u, at: now - 30.days) }

    expect(audience).to contain_exactly(angler)
  end

  it 'excludes a member who never logged a catch or saved a spot' do
    create(:user, created_at: now - 1.year)

    expect(audience).to be_empty
  end

  it 'excludes a member who opted out of winback emails' do
    angler = lapsed_angler
    angler.opt_out_of_email!(:winback)

    expect(audience).to be_empty
  end

  it 'keeps a member whose only opt-out is another type' do
    angler = lapsed_angler
    angler.update_column(:email_opt_outs, ['crew'])

    expect(audience).to contain_exactly(angler)
  end

  it 'excludes a member with email_enrolled false' do
    lapsed_angler(email_enrolled: false)

    expect(audience).to be_empty
  end

  it 'excludes an official persona' do
    lapsed_angler(official: true)

    expect(audience).to be_empty
  end

  it 'keeps the founder (official and founder)' do
    founder = lapsed_angler(official: true, founder: true)

    expect(audience).to contain_exactly(founder)
  end

  it 'excludes a smoke account' do
    lapsed_angler(smoke_test: true)

    expect(audience).to be_empty
  end

  it 'excludes an unconfirmed member' do
    angler = lapsed_angler
    angler.update_column(:confirmed_at, nil)

    expect(audience).to be_empty
  end

  it 'excludes a member sent the email 89 days ago' do
    lapsed_angler(winback_email_sent_at: now - 89.days)

    expect(audience).to be_empty
  end

  it 'includes a member sent the email 91 days ago' do
    angler = lapsed_angler(winback_email_sent_at: now - 91.days)

    expect(audience).to contain_exactly(angler)
  end

  # "More than 90 days before now": exactly 90 days is still too soon, a second
  # past it is not (pins the boundary; 89/91 alone let 89.days or <= survive).
  it 'excludes a member sent the email exactly 90 days ago, and includes one sent a second earlier' do
    lapsed_angler(winback_email_sent_at: now - 90.days)
    expect(audience).to be_empty

    angler = lapsed_angler(winback_email_sent_at: now - 90.days - 1.second)
    expect(audience).to contain_exactly(angler)
  end

  it 'measures both windows from now:, not the wall clock' do
    angler = lapsed_angler(winback_email_sent_at: now - 91.days)

    expect(described_class.call(now: now - 2.days)).to be_empty
    expect(described_class.call(now: now - 31.days)).to be_empty
    expect(described_class.call(now: now)).to contain_exactly(angler)
  end

  it 'filters in SQL and returns each member once' do
    angler = lapsed_angler
    log_catch(angler, at: now - 70.days)
    save_spot(angler, at: now - 70.days)

    expect(audience.to_a).to eq([angler])
    expect(audience.to_sql).to include('EXISTS')
  end
end
