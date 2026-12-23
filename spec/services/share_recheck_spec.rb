# frozen_string_literal: true

require 'rails_helper'

# Who is still to be asked to check their shared catches (S2F-172): anyone with
# a public catch from before the fix for "unticking share did nothing" went
# live. Every date is explicit, so the clock the suite runs at never matters.
RSpec.describe ShareRecheck do
  include QueryCounter
  include ActiveSupport::Testing::TimeHelpers

  let(:fixed_at) { Time.utc(2026, 12, 22, 11, 0) }
  let(:now) { Time.utc(2027, 1, 5, 12) }
  let(:angler) { create(:user, created_at: fixed_at - 90.days) }

  around { |example| travel_to(now) { example.run } }

  def log_catch(at:, user: angler, **attrs)
    create(:catch, :spotless, user: user, created_at: at, updated_at: at, caught_at: at, **attrs)
  end

  def due?(user = angler) = described_class.new(user).due?

  it 'takes the fix to be live at 11:00 UTC on December 22, 2026' do
    expect(described_class::FIXED_AT).to eq(fixed_at)
  end

  it 'is due while a catch from before the fix is public' do
    old = log_catch(at: fixed_at - 1.second, public: true)

    2.times { expect(due?).to be(true) }
    expect(angler.reload.share_recheck_done_at).to be_nil

    old.update!(public: false)
    expect(due?).to be(false)
  end

  it 'counts a catch whose updated_at never moved' do
    old = log_catch(at: fixed_at - 30.days, public: true)

    expect(old.reload.updated_at).to eq(old.created_at)
    expect(due?).to be(true)
  end

  it 'counts a catch under review' do
    old = log_catch(at: fixed_at - 30.days, public: true)
    create(:report, reportable: old, user: create(:user))

    expect(due?).to be(true)
  end

  it 'ignores catches logged after the fix' do
    log_catch(at: fixed_at, public: true)
    log_catch(at: fixed_at - 30.days, public: false)
    log_catch(at: fixed_at - 30.days, public: true, user: create(:user, created_at: fixed_at - 90.days))

    expect(due?).to be(false)
  end

  it 'remembers an angler with nothing to check, without touching updated_at' do
    updated_at = angler.reload.updated_at

    travel 1.hour
    expect(due?).to be(false)

    expect(angler.reload).to have_attributes(share_recheck_done_at: now + 1.hour, updated_at: updated_at)
    expect(count_queries { due? }).to eq(0)
  end

  it 'asks the database nothing for an account created at or after the fix' do
    created_then = create(:user, created_at: fixed_at)
    just_before = create(:user, created_at: fixed_at - 1.second)

    expect(count_queries { expect(due?(created_then)).to be(false) }).to eq(0)
    expect(created_then.reload.share_recheck_done_at).to be_nil
    # One lookup and one write.
    expect(count_queries { expect(due?(just_before)).to be(false) }).to eq(2)
  end

  it 'is never due again once done, even with an old catch still public' do
    log_catch(at: fixed_at - 30.days, public: true)

    described_class.new(angler).done!

    expect(angler.reload.share_recheck_done_at).to eq(now)
    expect(count_queries { expect(due?).to be(false) }).to eq(0)
  end
end
