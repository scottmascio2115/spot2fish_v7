# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Profile editing', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it 'renders the edit form for the current user' do
    get edit_my_profile_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Edit profile')
  end

  it 'updates the display name and bio' do
    patch my_profile_path, params: { user: { display_name: 'Reel Deal', bio: 'Inshore slammer' } }
    expect(response).to redirect_to(profile_path(user))
    expect(user.reload.display_name).to eq('Reel Deal')
    expect(user.bio).to eq('Inshore slammer')
  end
end
