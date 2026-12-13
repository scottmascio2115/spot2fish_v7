# frozen_string_literal: true

require 'rails_helper'

# Per-type email opt-outs on User (EmailPreferences). email_enrolled stays the
# global switch: off means no email of any type.
RSpec.describe EmailPreferences do
  let(:user) { create(:user, email_enrolled: true) }

  it 'lists winback and trophy_beaten as the known types' do
    expect(EmailPreferences::TYPES).to eq(%w[winback trophy_beaten])
    expect(EmailPreferences::TYPES).to be_frozen
  end

  it 'email_type_enabled? honours the type opt-out and the global opt-out' do
    expect(user.email_type_enabled?(:winback)).to be(true)
    expect(user.email_type_enabled?('winback')).to be(true)

    user.opt_out_of_email!(:winback)
    expect(user.email_type_enabled?(:winback)).to be(false)
    expect(user.reload.email_type_enabled?(:winback)).to be(false)
    expect(user.email_enrolled).to be(true)

    user.opt_in_to_email!(:winback)
    expect(user.email_type_enabled?(:winback)).to be(true)
    expect(user.reload.email_opt_outs).to eq([])

    user.update_column(:email_enrolled, false)
    expect(user.email_type_enabled?(:winback)).to be(false)
  end

  it 'treats a nil email_enrolled as enrolled, as the column default does' do
    user.email_enrolled = nil

    expect(user.email_type_enabled?(:winback)).to be(true)
  end

  it 'rejects unknown types' do
    expect { user.email_type_enabled?(:newsletter) }.to raise_error(ArgumentError, /newsletter/)
    expect { user.opt_out_of_email!(:newsletter) }.to raise_error(ArgumentError)
    expect { user.opt_in_to_email!(nil) }.to raise_error(ArgumentError)
    expect(user.reload.email_opt_outs).to eq([])
  end

  it 'opting out twice keeps a single entry, opting in twice is harmless' do
    2.times { user.opt_out_of_email!(:winback) }
    expect(user.reload.email_opt_outs).to eq(%w[winback])

    2.times { user.opt_in_to_email!(:winback) }
    expect(user.reload.email_opt_outs).to eq([])
  end

  it 'writes the opt-out on a record that no longer passes validation, without touching other members' do
    other = create(:user)
    user.update_column(:agreed_to_terms, false)
    expect(user.reload).not_to be_valid

    user.opt_out_of_email!(:winback)

    expect(user.reload.email_opt_outs).to eq(%w[winback])
    expect(other.reload.email_opt_outs).to eq([])
  end

  it 'keeps another opt-out written concurrently by a stale copy' do
    stale = User.find(user.id)
    user.update_column(:email_opt_outs, %w[lapsed])

    stale.opt_out_of_email!(:winback)

    expect(user.reload.email_opt_outs).to eq(%w[lapsed winback])
  end

  it 'opt_out_of_all_email! clears email_enrolled for this member only' do
    other = create(:user, email_enrolled: true)
    user.update_column(:agreed_to_terms, false)

    user.opt_out_of_all_email!

    expect(user.email_enrolled).to be(false)
    expect(user.reload.email_enrolled).to be(false)
    expect(user.email_opt_outs).to eq([])
    expect(other.reload.email_enrolled).to be(true)
  end

  describe '#email_preferences=' do
    it 'sets the opt-outs in memory and leaves saving to the caller' do
      user.email_preferences = { 'winback' => '0' }

      expect(user.email_opt_outs).to eq(%w[winback])
      expect(user.reload.email_opt_outs).to eq([])

      user.update!(email_preferences: { 'winback' => '0' })
      expect(user.reload.email_opt_outs).to eq(%w[winback])

      user.update!(email_preferences: { 'winback' => '1' })
      expect(user.reload.email_opt_outs).to eq([])
      expect(user.email_enrolled).to be(true)
    end

    it 'does not add a type twice and keeps types it was not given' do
      user.update_column(:email_opt_outs, %w[winback])

      user.email_preferences = { 'winback' => '0' }
      expect(user.email_opt_outs).to eq(%w[winback])

      user.email_preferences = {}
      expect(user.email_opt_outs).to eq(%w[winback])
    end

    it 'drops unknown types and values other than "0" and "1"' do
      user.email_preferences = { 'newsletter' => '0', 'admin' => '1', 'winback' => 'yes' }

      expect(user.email_opt_outs).to eq([])
    end

    it 'accepts nil' do
      user.email_preferences = nil

      expect(user.email_opt_outs).to eq([])
    end
  end
end
