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

  it 'updates the angler detail fields' do
    patch my_profile_path, params: { user: {
      experience_level: 'Advanced',
      favorite_species: 'Largemouth bass',
      home_water: 'Lake Fork',
      fishing_styles: ['', 'Fly', 'Kayak']
    } }

    user.reload
    expect(user.experience_level).to eq('Advanced')
    expect(user.favorite_species).to eq('Largemouth bass')
    expect(user.home_water).to eq('Lake Fork')
    expect(user.fishing_styles).to eq(%w[Fly Kayak])
  end

  it 'rejects unknown fishing styles' do
    patch my_profile_path, params: { user: { fishing_styles: %w[Fly Wizardry] } }
    expect(user.reload.fishing_styles).to eq(%w[Fly])
  end

  describe 'preset avatar selection' do
    let(:upload) do
      Rack::Test::UploadedFile.new(DefaultAvatars::DIR.join('default-01.png'), 'image/png')
    end

    it 'attaches the chosen preset for a user without an avatar' do
      patch my_profile_path, params: { user: { default_avatar: 'default-03' } }
      expect(response).to redirect_to(profile_path(user))
      expect(user.reload.avatar).to be_attached
      expect(user.avatar.filename.to_s).to eq('default-03.png')
    end

    it 'ignores an unknown/forged key' do
      patch my_profile_path, params: { user: { default_avatar: '../../etc/passwd' } }
      expect(user.reload.avatar).not_to be_attached
    end

    it 'does not enqueue photo moderation for a trusted preset', :photo_moderation do
      expect { patch my_profile_path, params: { user: { default_avatar: 'default-02' } } }
        .not_to have_enqueued_job(ModeratePhotoJob)
    end

    it 'lets an uploaded file win over a preset in the same submit' do
      patch my_profile_path, params: { user: { avatar: upload, default_avatar: 'default-03' } }
      expect(user.reload.avatar.filename.to_s).to eq('default-01.png')
    end

    it 'does not clobber an existing avatar' do
      user.avatar.attach(io: DefaultAvatars::DIR.join('default-05.png').open,
                         filename: 'default-05.png', content_type: 'image/png')

      patch my_profile_path, params: { user: { default_avatar: 'default-03' } }
      expect(user.reload.avatar.filename.to_s).to eq('default-05.png')
    end
  end
end
