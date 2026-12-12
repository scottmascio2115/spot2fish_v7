# frozen_string_literal: true

require_relative 'cop_helper'

RSpec.describe RuboCop::Cop::Spot2fish::UnverifiedOwnerParam, :config do
  it 'flags a permitted user_id' do
    expect_offense(<<~RUBY)
      def post_params
        params.require(:post).permit(:body, :user_id)
                                            ^^^^^^^^ Do not permit `:user_id` from the request. Set the owner from `current_user`.
      end
    RUBY
  end

  it 'flags a permitted spot_id that the method never checks' do
    expect_offense(<<~RUBY)
      def catch_params
        params.require(:catch).permit(:fish_id, :spot_id, photos: [])
                                                ^^^^^^^^ Permitting `:spot_id` trusts a spot the user may not own. Check it against `current_user.spots` in this method.
      end

      def nested_params
        params.expect(trip: [:name, { stops: [:spot_id] }])
                                              ^^^^^^^^ Permitting `:spot_id` trusts a spot the user may not own. Check it against `current_user.spots` in this method.
      end
    RUBY
  end

  it 'accepts a spot_id checked against the signed-in user in the same method' do
    expect_no_offenses(<<~RUBY)
      def catch_params
        permitted = params.require(:catch).permit(:fish_id, :spot_id)
        permitted[:spot_id] = nil unless current_user.spots.exists?(id: permitted[:spot_id])
        permitted
      end
    RUBY
  end

  it 'ignores RSpec expect and other keys' do
    expect_no_offenses(<<~RUBY)
      expect(:spot_id).to eq(:spot_id)
      params.require(:spot).permit(:name, :lat, :long)
    RUBY
  end
end
