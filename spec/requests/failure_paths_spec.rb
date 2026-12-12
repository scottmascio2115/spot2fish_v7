# frozen_string_literal: true

require 'rails_helper'

# What a member gets when a write does NOT go through: the record is unchanged,
# the form comes back with a 422, and nothing half-saved is left behind. These
# are the branches the coverage report showed no request reaching.
RSpec.describe 'Writes that are refused', type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  describe 'POST /spots/quick (one-tap mark from the device location)' do
    {
      'NaN' => { lat: 'NaN', long: '-82.5' },
      'Infinity' => { lat: 'Infinity', long: '-82.5' },
      'a latitude off the globe' => { lat: '91', long: '-82.5' },
      'a longitude off the globe' => { lat: '27.9', long: '181' },
      'text' => { lat: 'here', long: 'there' },
      'no coordinates at all' => {}
    }.each do |description, coordinates|
      it "saves nothing for #{description}" do
        expect { post quick_spots_path, params: coordinates }.not_to change(Spot, :count)

        expect(response).to redirect_to(spots_path)
        expect(flash[:alert]).to eq("Couldn't mark this spot — your location wasn't available.")
      end
    end

    it 'says so, and keeps nothing, when the spot cannot be saved' do
      allow_any_instance_of(Spot).to receive(:save).and_return(false)

      expect { post quick_spots_path, params: { lat: '27.9', long: '-82.5' } }.not_to change(Spot, :count)

      expect(response).to redirect_to(spots_path)
      expect(flash[:alert]).to eq("Couldn't mark this spot. Please try again.")
    end
  end

  describe 'PATCH /catches/:id with values that do not validate' do
    let(:catch_record) { create(:catch, user: user, weight: 4.5, notes: 'Before') }

    it 'changes nothing and shows the form again' do
      patch catch_path(catch_record), params: { catch: { weight: '-3', notes: 'After' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('Weight must be greater than 0')
      expect(catch_record.reload).to have_attributes(weight: 4.5, notes: 'Before')
    end

    it 'does not make the catch public as a side effect of the failed save' do
      patch catch_path(catch_record), params: { catch: { caught_at: '', public: '1' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(catch_record.reload.public).to be(false)
    end
  end

  describe 'PATCH /me with values that do not validate' do
    it 'changes nothing, swaps no avatar and shows the form again' do
      user.update!(display_name: 'Before')

      patch my_profile_path, params: { user: { display_name: 'After', experience_level: 'wizard',
                                               default_avatar: DefaultAvatars.keys.first } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(user.reload.display_name).to eq('Before')
      expect(user.avatar).not_to be_attached
    end
  end
end
