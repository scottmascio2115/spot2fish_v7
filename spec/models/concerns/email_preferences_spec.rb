# frozen_string_literal: true

require 'rails_helper'

# The EmailPreferences concern as User includes it: the signed unsubscribe
# token it declares and the marketing_recipients scope it now owns. The
# per-type opt-out writers are covered in spec/models/email_preferences_spec.rb.
RSpec.describe EmailPreferences, type: :model do
  describe 'the unsubscribe token' do
    let(:member) { create(:user, email_enrolled: true) }
    let(:token) { member.generate_token_for(:unsubscribe) }

    it 'resolves to its own member and nobody else' do
      other = create(:user)

      expect(User.find_by_token_for(:unsubscribe, token)).to eq(member)
      expect(User.find_by_token_for(:unsubscribe, other.generate_token_for(:unsubscribe))).to eq(other)
    end

    it 'keeps working after the member has opted out, so a link in an old email still answers' do
      member.opt_out_of_email!(:winback)
      member.opt_out_of_all_email!
      member.opt_in_to_email!(:winback)

      expect(User.find_by_token_for(:unsubscribe, token)).to eq(member)
    end

    it 'is not a credential for any other purpose' do
      expect(User.find_signed(token)).to be_nil
      expect(User.find_signed(token, purpose: :unsubscribe)).to be_nil
      expect(User.find_by_token_for(:unsubscribe, member.signed_id(purpose: :unsubscribe))).to be_nil
      expect(User.find_by_token_for(:unsubscribe, member.signed_id)).to be_nil
    end

    it 'does not carry the email address or id in readable form' do
      expect(token).not_to include(member.email)
      expect(token).not_to include(CGI.escape(member.email))
      expect(Base64.urlsafe_decode64(token.split('--').first)).not_to include(member.email)
    end
  end

  describe '.marketing_recipients' do
    it 'reaches real, enrolled members with an address, and the founder, and nobody else' do
      angler = create(:user, email_enrolled: true)
      founder = create(:user, :founder)
      persona = create(:user, :official)
      unenrolled = create(:user, :not_email_enrolled)
      smoke = create(:user, :smoke_test)
      blank = create(:user)
      blank.update_column(:email, '')

      expect(User.marketing_recipients).to include(angler, founder)
      expect(User.marketing_recipients).not_to include(persona, unenrolled, smoke, blank)
    end

    it 'drops a member who opts out of all email, but not one who opts out of a single type' do
      typed = create(:user, email_enrolled: true)
      all = create(:user, email_enrolled: true)

      typed.opt_out_of_email!(:winback)
      all.opt_out_of_all_email!

      expect(User.marketing_recipients).to include(typed)
      expect(User.marketing_recipients).not_to include(all)
    end
  end

  describe 'the email switches' do
    let(:member) { create(:user) }

    before { allow(FeatureFlag).to receive(:enabled?).and_call_original }

    def flags(winback:, trophy:, user: member)
      allow(FeatureFlag).to receive(:enabled?).with(:winback_email, user).and_return(winback)
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, user).and_return(trophy)
    end

    it 'SWITCH_FLAGS covers every TYPE' do
      expect(EmailPreferences::SWITCH_FLAGS.keys).to eq(EmailPreferences::TYPES)
      expect(EmailPreferences::SWITCH_FLAGS.values).to all(be_a(Symbol))
      expect(EmailPreferences::SWITCH_FLAGS).to be_frozen
    end

    it 'email_switch_types lists the types whose flag is on for the member' do
      flags(winback: true, trophy: true)
      expect(member.email_switch_types).to eq(%w[winback trophy_beaten])

      flags(winback: false, trophy: true)
      expect(member.email_switch_types).to eq(%w[trophy_beaten])

      flags(winback: true, trophy: false)
      expect(member.email_switch_types).to eq(%w[winback])

      flags(winback: false, trophy: false)
      expect(member.email_switch_types).to eq([])
    end

    it 'asks each flag about this member, not anyone else' do
      other = create(:user)
      flags(winback: false, trophy: false)
      flags(winback: true, trophy: true, user: other)

      expect(member.email_switch_types).to eq([])
      expect(other.email_switch_types).to eq(%w[winback trophy_beaten])
    end

    it 'does not depend on the member still getting email: a switch shows to turn it back on' do
      member.opt_out_of_all_email!
      member.opt_out_of_email!(:trophy_beaten)
      flags(winback: false, trophy: true)

      expect(member.email_switch_types).to eq(%w[trophy_beaten])
    end
  end
end
