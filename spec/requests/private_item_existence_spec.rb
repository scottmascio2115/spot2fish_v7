# frozen_string_literal: true

require 'rails_helper'

# Ids are sequential, so anyone can walk them. The page of something that is
# not yours to see must answer exactly as an id that was never used does:
# otherwise the answers alone say which ids are another angler's private spot
# or catch.
RSpec.describe 'Pages of private items give nothing away', type: :request do
  let(:owner) { create(:user) }
  let(:stranger) { create(:user) }

  before { sign_in stranger }

  def answer_for(path, headers = {})
    get path, headers: headers
    [response.status, response.location, flash.to_h, response.body]
  end

  shared_examples 'indistinguishable from a missing record' do
    it 'answers an HTML request exactly like an unused id' do
      expect(answer_for(private_path)).to eq(answer_for(missing_path))
      expect(flash[:alert]).to eq('Record not found')
    end

    it 'answers a Turbo Stream request exactly like an unused id' do
      turbo = { 'Accept' => 'text/vnd.turbo-stream.html' }

      expect(answer_for(private_path, turbo)).to eq(answer_for(missing_path, turbo))
      expect(response).to have_http_status(:not_found)
    end

    it 'still opens for its owner' do
      sign_in owner

      get private_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'a private spot' do
    let(:private_path) { spot_path(create(:spot, users: [owner], name: 'Honey Hole')) }
    let(:missing_path) { spot_path(Spot.maximum(:id).to_i + 1000) }

    it_behaves_like 'indistinguishable from a missing record'
  end

  describe 'a spot shared with somebody else' do
    let(:spot) { create(:spot, users: [owner], visibility: :shared) }
    let(:private_path) { spot_path(spot) }
    let(:missing_path) { spot_path(Spot.maximum(:id).to_i + 1000) }

    before { create(:spot_share, spot: spot, user: create(:user)) }

    it_behaves_like 'indistinguishable from a missing record'
  end

  describe 'a private catch' do
    let(:private_path) { catch_path(create(:catch, user: owner)) }
    let(:missing_path) { catch_path(Catch.maximum(:id).to_i + 1000) }

    it_behaves_like 'indistinguishable from a missing record'
  end

  describe 'a trophy left on a private catch' do
    let(:private_path) { trophy_path(create(:trophy, catch: create(:catch, user: owner))) }
    let(:missing_path) { trophy_path(Trophy.maximum(:id).to_i + 1000) }

    it_behaves_like 'indistinguishable from a missing record'
  end
end
