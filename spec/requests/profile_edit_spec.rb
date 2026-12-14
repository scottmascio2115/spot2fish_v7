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

      it 'does not render the Emails section when trophy_beaten_notice is off too' do
        allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, anything).and_return(false)

        get edit_my_profile_path

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('user[email_preferences]')
        expect(response.body).not_to include('Reminders about my saved spots and catches')
      end

      it 'shows the Emails section with only the trophy switch while trophy_beaten_notice is on' do
        get edit_my_profile_path

        expect(response.parsed_body.at_css('fieldset legend', text: 'Emails')).to be_present
        expect(response.body).not_to include('user[email_preferences][winback]')
        expect(response.parsed_body.at_css('md-checkbox[name="user[email_preferences][trophy_beaten]"]')).to be_present
      end

      it 'ignores every submitted email preference when trophy_beaten_notice is off too' do
        allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, anything).and_return(false)
        user.opt_out_of_email!(:trophy_beaten)

        save_profile('winback' => '0', 'trophy_beaten' => '1')

        expect(response).to redirect_to(profile_path(user))
        expect(user.reload.email_opt_outs).to eq(%w[trophy_beaten])
        expect(user.display_name).to eq('Reel Deal')
      end

      it 'ignores submitted email preferences' do
        save_profile('winback' => '0')

        expect(response).to redirect_to(profile_path(user))
        expect(user.reload.email_opt_outs).to eq([])
        expect(user.display_name).to eq('Reel Deal')
      end
    end
  end

  describe 'trophy notice switch' do
    let(:user) { create(:user, email_enrolled: true) }

    def save_profile(preferences)
      patch my_profile_path, params: { user: { display_name: 'Reel Deal', email_preferences: preferences } }
    end

    def trophy_flag(on)
      allow(FeatureFlag).to receive(:enabled?).and_call_original
      allow(FeatureFlag).to receive(:enabled?).with(:trophy_beaten_notice, anything).and_return(on)
    end

    it 'gives every email type a switch flag, so a new type cannot reach the form unflagged' do
      expect(ProfilesController::EMAIL_SWITCH_FLAGS.keys).to eq(EmailPreferences::TYPES)
    end

    it 'shows the trophy switch after the reminder switch, reflecting the current preference' do
      get edit_my_profile_path

      fieldset = response.parsed_body.css('fieldset').find { |f| f.at_css('legend')&.text == 'Emails' }
      names = fieldset.css('md-checkbox').pluck('name')
      expect(names).to eq(%w[user[email_preferences][winback] user[email_preferences][trophy_beaten]])
      box = fieldset.at_css('md-checkbox[name="user[email_preferences][trophy_beaten]"]')
      expect(box['value']).to eq('1')
      expect(box['checked']).to be_present
      hidden = fieldset.at_css('input[type="hidden"][name="user[email_preferences][trophy_beaten]"]')
      expect(hidden['value']).to eq('0')
      expect(fieldset.text).to include('When another angler beats my trophy record')
      expect(fieldset.text).to include('Email and app notification, at most one a day.')

      user.opt_out_of_email!(:trophy_beaten)
      get edit_my_profile_path

      box = response.parsed_body.at_css('md-checkbox[name="user[email_preferences][trophy_beaten]"]')
      expect(box['checked']).to be_nil
      winback = response.parsed_body.at_css('md-checkbox[name="user[email_preferences][winback]"]')
      expect(winback['checked']).to be_present
    end

    it 'PATCH /me toggles the trophy_beaten preference both ways' do
      user.opt_out_of_email!(:winback)

      save_profile('winback' => '0', 'trophy_beaten' => '0')

      expect(response).to redirect_to(profile_path(user))
      user.reload
      expect(user.email_opt_outs).to contain_exactly('winback', 'trophy_beaten')
      expect(user.email_enrolled).to be(true)
      expect(user.display_name).to eq('Reel Deal')

      save_profile('winback' => '0', 'trophy_beaten' => '1')

      user.reload
      expect(user.email_opt_outs).to eq(%w[winback])
      expect(user.email_enrolled).to be(true)

      user.opt_in_to_email!(:winback)
      save_profile('trophy_beaten' => '0')
      expect(user.reload.email_opt_outs).to eq(%w[trophy_beaten])

      save_profile('trophy_beaten' => '1')
      expect(user.reload.email_opt_outs).to eq([])
      expect(user.email_enrolled).to be(true)
    end

    it 'PATCH /me leaves a trophy opt-out alone when the switch is not sent' do
      user.opt_out_of_email!(:trophy_beaten)

      save_profile('winback' => '0')

      expect(user.reload.email_opt_outs).to contain_exactly('trophy_beaten', 'winback')
    end

    it 'shows the switch under FEATURE_TROPHY_BEATEN_NOTICE=admins only to admins, like the notice itself' do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('FEATURE_TROPHY_BEATEN_NOTICE', anything).and_return('admins')

      get edit_my_profile_path
      expect(response.body).not_to include('user[email_preferences][trophy_beaten]')

      sign_in create(:user, admin: true)
      get edit_my_profile_path
      expect(response.parsed_body.at_css('md-checkbox[name="user[email_preferences][trophy_beaten]"]')).to be_present
    end

    context 'with trophy_beaten_notice off for the member' do
      before { trophy_flag(false) }

      it 'does not render the trophy switch but keeps the reminder switch' do
        get edit_my_profile_path

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('user[email_preferences][trophy_beaten]')
        expect(response.body).not_to include('When another angler beats my trophy record')
        expect(response.parsed_body.at_css('md-checkbox[name="user[email_preferences][winback]"]')).to be_present
      end

      it 'PATCH /me without the trophy switch leaves its opt-out alone' do
        user.opt_out_of_email!(:trophy_beaten)

        save_profile('winback' => '0')
        expect(response).to redirect_to(profile_path(user))
        expect(user.reload.email_opt_outs).to contain_exactly('trophy_beaten', 'winback')

        save_profile('winback' => '1', 'trophy_beaten' => '1')
        expect(response).to redirect_to(profile_path(user))
        expect(user.reload.email_opt_outs).to eq(%w[trophy_beaten])
        expect(user.display_name).to eq('Reel Deal')
      end

      it 'ignores a submitted trophy switch for a member without an opt-out' do
        save_profile('trophy_beaten' => '0')

        expect(response).to redirect_to(profile_path(user))
        expect(user.reload.email_opt_outs).to eq([])
      end
    end
  end
end
