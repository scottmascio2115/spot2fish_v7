# frozen_string_literal: true

require 'rails_helper'

# The join tables and email_prospects carry unique indexes, so a repeated or
# concurrent submit that used to write a second row is now turned away by the
# database. Every path that inserts into them must answer that without a 500
# and without a duplicate.
RSpec.describe 'Double submits against the unique indexes', type: :request do
  let(:user) { create(:user) }

  # What a lost race looks like from inside one request: the other request's
  # row is already there, but this request's uniqueness check ran before it
  # landed and saw nothing. Only the unique index is left to object.
  def uniqueness_check_misses_the_other_request
    allow_any_instance_of(ActiveRecord::Validations::UniquenessValidator).to receive(:validate_each)
  end

  describe 'POST /trips' do
    let(:trip_attrs) { { name: 'Weekend Trip', start_date: '2026-07-01 08:00', end_date: '2026-07-02 17:00' } }

    before { sign_in user }

    it 'adds a spot once when the form lists it twice' do
      spot = create(:spot, users: [user])
      twice = { '0' => { id: spot.id }, '1' => { id: spot.id } }

      post trips_path, params: { trip: trip_attrs.merge(spots_attributes: twice) }

      expect(response).to redirect_to(trips_path)
      expect(SpotTrip.where(trip_id: user.trips.last.id, spot_id: spot.id).count).to eq(1)
    end

    it 'puts the creator on each trip once when the form is submitted twice' do
      spot = create(:spot, users: [user])
      params = { trip: trip_attrs.merge(spots_attributes: { '0' => { id: spot.id } }) }

      2.times do
        post trips_path, params: params
        expect(response).to redirect_to(trips_path)
      end

      user.trips.each do |trip|
        expect(TripUser.where(trip_id: trip.id, user_id: user.id).count).to eq(1)
        expect(SpotTrip.where(trip_id: trip.id, spot_id: spot.id).count).to eq(1)
      end
    end
  end

  describe 'POST /spots' do
    before { sign_in user }

    it 'records the owner once per spot when the form is submitted twice' do
      params = { spot: { name: 'Pier', lat: 27.9, long: -82.5, visibility: 'private_spot' } }

      2.times do
        post spots_path, params: params
        expect(response).to have_http_status(:found)
      end

      expect(user.spots.count).to eq(2)
      expect(UserSpot.where(user_id: user.id).group(:spot_id).count.values).to eq([1, 1])
    end
  end

  describe 'POST /email (unsubscribe)' do
    it 'keeps one opted-out prospect when an unknown address is submitted twice' do
      2.times do
        post email_path, params: { email: 'stranger@example.com' }
        expect(response).to redirect_to(root_path)
      end

      expect(EmailProspect.where(email: 'stranger@example.com').pluck(:email_enrolled)).to eq([false])
    end

    it 'still opts the address out when a concurrent request inserts it first' do
      uniqueness_check_misses_the_other_request
      allow(EmailProspect).to receive(:create).and_wrap_original do |create, **attributes|
        EmailProspect.insert_all!([{ email: attributes[:email], email_enrolled: true }]) # the other request wins
        create.call(**attributes)
      end

      post email_path, params: { email: 'stranger@example.com' }

      expect(response).to redirect_to(root_path)
      expect(flash[:notice]).to include('unsubscribed')
      expect(EmailProspect.where(email: 'stranger@example.com').pluck(:email_enrolled)).to eq([false])
    end
  end

  describe 'POST /admin/email_prospects' do
    before { sign_in create(:user, :admin) }

    it 'keeps one prospect when the form is submitted twice' do
      2.times do
        post admin_email_prospects_path, params: { email_prospect: { email: 'lead@example.com' } }
        expect(response).to redirect_to(admin_email_prospects_path)
      end

      expect(EmailProspect.where(email: 'lead@example.com').count).to eq(1)
      expect(flash[:alert]).to include('already been taken')
    end

    it 'answers a concurrent duplicate the same way instead of raising' do
      create(:email_prospect, email: 'lead@example.com')
      uniqueness_check_misses_the_other_request

      post admin_email_prospects_path, params: { email_prospect: { email: 'lead@example.com' } }

      expect(response).to redirect_to(admin_email_prospects_path)
      expect(flash[:alert]).to include('already been taken')
      expect(EmailProspect.where(email: 'lead@example.com').count).to eq(1)
    end
  end
end
