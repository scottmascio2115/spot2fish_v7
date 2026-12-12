# frozen_string_literal: true

require_relative 'cop_helper'

RSpec.describe RuboCop::Cop::Spot2fish::UnscopedParamsFinder, :config do
  it 'flags a bare-model lookup by a spot or user id from the request' do
    expect_offense(<<~RUBY)
      Spot.find(params[:spot_id])
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^ `Spot.find` with `params[:spot_id]` reaches any record. Scope it to the owner (`current_user.…`) or to a visibility scope.
      User.find_by(id: params[:user_id])
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ `User.find_by` with `params[:user_id]` reaches any record. Scope it to the owner (`current_user.…`) or to a visibility scope.
      Catch.where(spot_id: params.fetch(:spot_id).to_i)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ `Catch.where` with `params[:spot_id]` reaches any record. Scope it to the owner (`current_user.…`) or to a visibility scope.
    RUBY
  end

  it 'accepts lookups through the owner or a scope, and other param keys' do
    expect_no_offenses(<<~RUBY)
      current_user.spots.find(params[:spot_id])
      Spot.publicly_listed.find(params[:spot_id])
      Post.find(params[:post_id])
      Spot.find(params[:id])
      Spot.find(spot_id)
    RUBY
  end

  context 'with another key list' do
    let(:cop_config) { { 'Keys' => %w[trip_id] } }

    it 'checks the configured keys only' do
      expect_offense(<<~RUBY)
        Trip.find(params[:trip_id])
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^ `Trip.find` with `params[:trip_id]` reaches any record. Scope it to the owner (`current_user.…`) or to a visibility scope.
        Spot.find(params[:spot_id])
      RUBY
    end
  end
end
