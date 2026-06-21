# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TripSummaryMailer, type: :mailer do
  before(:all) do
    # Setting default URL options for ActionMailer in tests
    Rails.application.routes.default_url_options[:host] = 'localhost:3000'
  end

  describe 'invite_email' do
    let(:user) { create(:user, email: 'user@example.com') }
    let(:other_user) { create(:user, email: 'other@example.com') }
    let(:trip) do
      create(:trip, name: 'Trip to Everglades', start_date: '2024-05-08', end_date: '2024-05-12',
                    users: [user, other_user])
    end
    let(:spot) { create(:spot, name: 'Fishing Spot 1', lat: '25.7617', long: '-80.1918') }
    let(:mail) { TripSummaryMailer.summary_email(trip.id) }

    before do
      trip.spots << spot
    end

    it 'renders the headers' do
      expect(mail.subject).to eq('Spot2Fish - You are invited to a fishing trip!')
      # Recipient order isn't guaranteed (no ORDER BY on trip.users), so compare
      # as a set rather than asserting a specific order.
      expect(mail.to).to match_array([user.email, other_user.email])
      expect(mail.from).to eq(['scott@spot2fish.com'])
    end

    it 'renders the body' do
      expect(mail.body.encoded).to match("You're Invited!")
      expect(mail.body.encoded).to match('Trip to Everglades')
      expect(mail.body.encoded).to match('May 08, 2024')
      expect(mail.body.encoded).to match('May 12, 2024')
      # Participants are listed by display name only — never their email address.
      expect(mail.body.encoded).to match(Regexp.escape(user.name))
      expect(mail.body.encoded).to match(Regexp.escape(other_user.name))
      expect(mail.body.encoded).not_to include(user.email)
      expect(mail.body.encoded).not_to include(other_user.email)
      expect(mail.body.encoded).to match('Fishing Spot 1')
      expect(mail.body.encoded).to match('View on Google Maps')
    end

    it 'includes an unsubscribe link' do
      expect(mail.body.encoded).to include('https://www.spot2fish.com/email_enroll')
    end

    context 'when there are no spots' do
      before do
        trip.spots.destroy_all
      end

      it 'does not include the spots section' do
        expect(mail.body.encoded).not_to match('Fishing Spots:')
      end
    end
  end
end
