# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AddUserToTrip, type: :job do
  before do
    allow(TripSummaryMailer).to receive(:summary_email).and_return(double(deliver_now: true))
  end
  describe '#perform' do
    context 'when user email is provided' do
      let!(:trip_email) { create(:trip_email, email: params[:user_email]) }
      let(:params) { { user_email: 'test@example.com' } }

      it 'creates the user since it is not found' do
        expect { AddUserToTrip.new.perform(params) }.to change(User, :count).by(1)
      end

      it 'associates the user with the trip' do
        AddUserToTrip.new.perform(params)
        user = User.find_by(email: params[:user_email])
        expect(trip_email.trip.users).to include(user)
      end
    end

    context 'when the trip is not found' do
      let(:params) { { user_email: 'junk' } }

      it 'does not create a new user' do
        expect { AddUserToTrip.new.perform(params) }.not_to change(User, :count)
      end

      it 'does not associate the user with the trip' do
        AddUserToTrip.new.perform(params)
        expect(AddUserToTrip.new.perform(params)).to eql(false)
      end
    end
  end
end
