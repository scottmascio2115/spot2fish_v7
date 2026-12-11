# frozen_string_literal: true

require 'rails_helper'

# The Rails 8.1 behaviours this app has switched on (see
# config/initializers/new_framework_defaults_8_1.rb) and the test-environment
# rule that keeps the next upgrade honest.
RSpec.describe 'Rails 8.1 settings' do
  describe 'order-dependent finders on tables without a primary key' do
    it 'raise instead of returning an arbitrary row' do
      expect(SpotTrip.primary_key).to be_nil
      expect { SpotTrip.first }.to raise_error(ActiveRecord::MissingRequiredOrderError)
      expect { TripUser.last }.to raise_error(ActiveRecord::MissingRequiredOrderError)
    end

    it 'still work with an explicit order' do
      expect { SpotTrip.order(:spot_id).first }.not_to raise_error
    end
  end

  describe 'redirects', type: :controller do
    controller(ActionController::Base) do
      def index
        redirect_to params[:to]
      end
    end

    it 'refuse a relative target with no leading slash, the open-redirect shape' do
      expect { get :index, params: { to: 'evil.example.com' } }
        .to raise_error(ActionController::Redirecting::UnsafeRedirectError)
    end

    it 'allow an absolute path' do
      get :index, params: { to: '/feed' }

      expect(response).to redirect_to('/feed')
    end
  end

  it 'turns every Rails deprecation into a spec failure' do
    expect { Rails.deprecator.warn('something Rails is about to remove') }
      .to raise_error(ActiveSupport::DeprecationException)
    expect { ActiveRecord.deprecator.warn('same for each framework') }
      .to raise_error(ActiveSupport::DeprecationException)
  end

  it 'keeps the 8.0 framework defaults as the baseline' do
    expect(Rails.root.join('config/application.rb').read).to include('config.load_defaults 8.0')
  end
end
