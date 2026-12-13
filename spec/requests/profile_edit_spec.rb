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

  describe 'email preferences' do
    let(:user) { create(:user, email_enrolled: true) }

    def save_profile(preferences)
      patch my_profile_path, params: { user: { display_name: 'Reel Deal', email_preferences: preferences } }
    end

    it 'shows the reminder switch on the edit form, reflecting the current preference' do
      user.opt_out_of_email!(:winback)

      get edit_my_profile_path

      box = response.parsed_body.at_css('md-checkbox[name="user[email_preferences][winback]"]')
      expect(box['value']).to eq('1')
      expect(box['checked']).to be_nil
      hidden = response.parsed_body.at_css('input[type="hidden"][name="user[email_preferences][winback]"]')
      expect(hidden['value']).to eq('0')
      expect(response.body).to include('Reminders about my saved spots and catches')
    end

    it 'PATCH /me toggles the winback email preference both ways' do
      save_profile('winback' => '0')

      expect(response).to redirect_to(profile_path(user))
      user.reload
      expect(user.email_opt_outs).to eq(%w[winback])
      expect(user.email_enrolled).to be(true)
      expect(user.display_name).to eq('Reel Deal')

      save_profile('winback' => '0')
      expect(user.reload.email_opt_outs).to eq(%w[winback])

      save_profile('winback' => '1')

      user.reload
      expect(user.email_opt_outs).to eq([])
      expect(user.email_enrolled).to be(true)
    end

    it 'keeps a global opt-out when the reminder switch is turned back on' do
      user.opt_out_of_all_email!

      save_profile('winback' => '1')

      expect(user.reload.email_enrolled).to be(false)
    end

    it 'ignores unknown email preference keys' do
      save_profile('admin' => '1', 'newsletter' => '0', 'winback' => '0')

      expect(response).to redirect_to(profile_path(user))
      user.reload
      expect(user.email_opt_outs).to eq(%w[winback])
      expect(user.email_opt_outs - EmailPreferences::TYPES).to be_empty
      expect(user.admin).to be(false)

      save_profile('newsletter' => '0')

      expect(response).to redirect_to(profile_path(user))
      expect(user.reload.email_opt_outs).to eq(%w[winback])
    end

    it 'ignores a value that is neither on nor off' do
      user.opt_out_of_email!(:winback)

      save_profile('winback' => 'maybe')

      expect(user.reload.email_opt_outs).to eq(%w[winback])
    end

    it 'PATCH /me without email preferences leaves opt-outs alone' do
      user.opt_out_of_email!(:winback)

      patch my_profile_path, params: { user: { display_name: 'Reel Deal' } }

      expect(response).to redirect_to(profile_path(user))
      expect(user.reload.email_opt_outs).to eq(%w[winback])
      expect(user.email_enrolled).to be(true)
    end

    it 'keeps the submitted switch state when the save fails validation' do
      patch my_profile_path, params: { user: { experience_level: 'Wizard', email_preferences: { 'winback' => '0' } } }

      expect(response).to have_http_status(:unprocessable_content)
      box = response.parsed_body.at_css('md-checkbox[name="user[email_preferences][winback]"]')
      expect(box['checked']).to be_nil
      expect(user.reload.email_opt_outs).to eq([])
    end

    context 'with winback_email off for the member' do
      before do
        allow(FeatureFlag).to receive(:enabled?).and_call_original
        allow(FeatureFlag).to receive(:enabled?).with(:winback_email, anything).and_return(false)
      end

      it 'does not render the Emails section' do
        get edit_my_profile_path

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('user[email_preferences]')
        expect(response.body).not_to include('Reminders about my saved spots and catches')
      end

      it 'ignores submitted email preferences' do
        save_profile('winback' => '0')

        expect(response).to redirect_to(profile_path(user))
        expect(user.reload.email_opt_outs).to eq([])
        expect(user.display_name).to eq('Reel Deal')
      end
    end
  end
end
