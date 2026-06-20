# frozen_string_literal: true

require 'rails_helper'

# Belt-and-suspenders: even if a smoke-test account leaves public content behind,
# it must never surface to real users on any public discovery surface.
RSpec.describe 'Smoke-test content exclusion', type: :request do
  let(:viewer) { create(:user) }
  let(:smoke)  { create(:user, :smoke_test, display_name: 'Smoke Bot') }
  let(:real)   { create(:user, display_name: 'Real Angler') }

  before { sign_in viewer }

  describe 'GET /discover' do
    it 'hides a smoke account public spot but shows a real one' do
      create(:spot, :public, users: [smoke], name: 'Smoke Honey Hole')
      create(:spot, :public, users: [real], name: 'Real Honey Hole')

      get discover_path

      expect(response.body).to include('Real Honey Hole')
      expect(response.body).not_to include('Smoke Honey Hole')
    end
  end

  describe 'GET /profiles (anglers directory)' do
    it 'excludes smoke accounts from the people-to-follow directory' do
      real # ensure a real candidate exists

      get profiles_path

      expect(response.body).to include('Real Angler')
      expect(response.body).not_to include('Smoke Bot')
    end
  end
end
