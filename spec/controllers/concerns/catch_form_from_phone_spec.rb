# frozen_string_literal: true

require 'rails_helper'

# CatchFormFromPhone (S2F-200) in the one controller that includes it: what a
# JSON save checks before it logs a fish, and what it leaves alone. Page
# forms, the iOS app and races are in spec/requests/catch_client_uuid_spec.rb.
RSpec.describe CatchesController, 'with CatchFormFromPhone', type: :controller do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.local(2026, 6, 1, 6, 0, 0) }
  let(:user) { create(:user) }
  let(:spot) { create(:spot, users: [user]) }
  let(:bass) { create(:fish, name: 'Largemouth Bass') }
  let(:uuid) { '0b1e6c1e-7a52-4c55-9d0c-3f6f0a5f2a11' }
  let(:fields) { { fish_id: bass.id, spot_id: spot.id, caught_at: now.iso8601 } }

  around { |example| travel_to(now) { example.run } }

  before { sign_in user }

  def body = response.parsed_body

  def save(sent = fields, **top)
    post :create, params: { client_uuid: uuid, angler_id: user.id, catch: sent }.merge(top), format: :json
  end

  def expect_refused(status, error, **more)
    expect(response).to have_http_status(status)
    expect(body).to eq({ client_uuid: uuid, error: error, **more }.as_json)
  end

  it 'logs the catch and answers saved' do
    expect { save }.to change(user.catches, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(body).to eq('client_uuid' => uuid, 'result' => 'saved')
    expect(user.catches.sole).to have_attributes(client_uuid: uuid, spot: spot, fish: bass, caught_at: now,
                                                 sent_late: false)
  end

  it "refuses a spot that is not the angler's, public or shared with them, and logs nothing" do
    stranger = create(:user)
    shared = create(:spot, users: [stranger])
    create(:spot_share, spot: shared, user: user)

    [create(:spot, :public, users: [stranger]), shared].each do |other|
      expect { save(fields.merge(spot_id: other.id)) }.not_to change(Catch, :count)
      expect_refused(:not_found, 'spot_gone')
    end
  end

  it 'refuses a species that does not exist and logs nothing' do
    expect { save(fields.merge(fish_id: 0)) }.not_to change(Catch, :count)

    expect_refused(:not_found, 'species_gone')
  end

  it 'refuses a save with no catch fields and logs nothing' do
    ['', 'bass'].each do |sent|
      expect { save(sent) }.not_to change(Catch, :count)
      expect_refused(:unprocessable_content, 'invalid', messages: ['Catch is missing'])
    end
  end

  it 'answers a repeat already_saved and changes nothing, even when the spot sent is gone' do
    save
    saved = user.catches.sole

    expect { save(fields.merge(spot_id: 0, weight: '9')) }.not_to change(Catch, :count)

    expect(response).to have_http_status(:ok)
    expect(body).to eq('client_uuid' => uuid, 'result' => 'already_saved')
    expect(saved.reload).to have_attributes(spot: spot, weight: nil)
  end

  describe 'late=1' do
    it 'keeps the time sent and marks the catch' do
      save(fields.merge(caught_at: 2.days.ago.iso8601), late: '1')

      expect(user.catches.sole).to have_attributes(sent_late: true, caught_at: 2.days.ago)
    end

    it 'refuses a catch over 7 days old and logs nothing' do
      expect { save(fields.merge(caught_at: (7.days + 1.second).ago.iso8601), late: '1') }
        .not_to change(Catch, :count)

      expect_refused(:unprocessable_content, 'too_old')
    end

    it 'never guesses a missing time' do
      expect { save(fields.except(:caught_at), late: '1') }.not_to change(Catch, :count)

      expect_refused(:unprocessable_content, 'invalid', messages: ["Caught at can't be blank"])
    end
  end

  it 'guards only create: an edit that carries a saved uuid still edits the catch it names' do
    create(:catch, user: user, client_uuid: uuid)
    edited = create(:catch, user: user, fish: bass, spot: spot, weight: 2)

    patch :update, params: { id: edited.id, client_uuid: uuid, catch: { weight: '4' } }

    expect(response).to redirect_to(catches_path)
    expect(edited.reload).to have_attributes(weight: 4, client_uuid: nil)
  end
end
